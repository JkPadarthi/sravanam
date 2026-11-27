import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'api.dart';
import 'config.dart';
import 'downloads.dart';
import 'models.dart';

enum SleepMode { off, timed, endOfEpisode }

/// Owns the audio player and the queue.
///
/// One `setAudioSources` call for the whole series gives gapless next/previous
/// and lets the lock screen see the full queue; a downloaded episode swaps in a
/// local file source, everything else streams with the Authorization header.
class PlaybackService extends ChangeNotifier {
  PlaybackService({
    required this.api,
    required this.downloads,
    required this.onSaveProgress,
    required this.onFinished,
  }) {
    _wire();
  }

  final Api api;
  final DownloadStore downloads;

  /// Called every few seconds while playing, and on pause/seek.
  final Future<void> Function(int itemId, double positionS) onSaveProgress;

  /// Called when an episode has been played to the end.
  final Future<void> Function(int itemId) onFinished;

  final AudioPlayer player = AudioPlayer();

  List<Item> _queue = const [];
  Series? _series;
  int _index = 0;

  Timer? _saveTimer;
  Timer? _sleepTimer;
  Duration? _sleepTotal;
  Duration? _sleepRemaining;
  SleepMode _sleepMode = SleepMode.off;

  List<StreamSubscription<dynamic>> _subs = const [];
  bool _disposed = false;

  List<Item> get queue => List.unmodifiable(_queue);

  Series? get series => _series;

  int get index => _index;

  bool get hasQueue => _queue.isNotEmpty;

  Item? get current {
    if (_queue.isEmpty) return null;
    final i = _index;
    if (i < 0 || i >= _queue.length) return null;
    return _queue[i];
  }

  bool get isPlaying => player.playing;

  SleepMode get sleepMode => _sleepMode;

  Duration? get sleepRemaining => _sleepRemaining;

  double get speed => player.speed;

  /// True while the current item is coming from the phone, not the network.
  bool get currentIsOffline {
    final item = current;
    return item != null && downloads.isDownloaded(item.id);
  }

  void _wire() {
    _subs = [
      player.currentIndexStream.listen((idx) {
        if (idx == null || idx == _index) return;
        final previous = _index >= 0 && _index < _queue.length ? _queue[_index] : null;
        _index = idx;
        // Moving on means the previous episode was heard to its end.
        if (previous != null) {
          unawaited(onFinished(previous.id));
        }
        _notify();
      }),
      player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed) {
          _onQueueCompleted();
        }
        if (!state.playing) {
          _saveNow();
        }
        _notify();
      }),
      player.speedStream.listen((_) => _notify()),
    ];

    // Timers are cheap; one tick every 10 s is enough resolution for a resume
    // position and keeps the server from being pinged per frame.
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (player.playing) _saveNow();
    });
  }

  void _onQueueCompleted() {
    final item = current;
    if (item != null) {
      unawaited(onFinished(item.id));
    }
    if (_sleepMode == SleepMode.endOfEpisode) {
      unawaited(player.pause());
      _clearSleep();
    }
  }

  MediaItem _tag(Item item) => MediaItem(
    id: '${item.id}',
    title: item.title,
    album: _series?.title ?? Config.appName,
    artist: _series?.speaker.isNotEmpty == true ? _series!.speaker : Config.appName,
    artUri: _series?.coverUri(api.baseUrl),
  );

  AudioSource _sourceFor(Item item) {
    final local = downloads.pathOf(item.id);
    if (local != null) {
      return AudioSource.file(local, tag: _tag(item));
    }
    return AudioSource.uri(
      api.streamUri(item.id),
      headers: api.mediaHeaders,
      tag: _tag(item),
    );
  }

  /// Load a series and start at [index]; [startAt] is the saved resume position.
  Future<void> openSeries({
    required Series series,
    required List<Item> items,
    required int index,
    double startAt = 0,
  }) async {
    if (items.isEmpty) return;
    _series = series;
    _queue = items;
    _index = index.clamp(0, items.length - 1);

    final sources = items.map(_sourceFor).toList(growable: false);
    await player.setAudioSources(
      sources,
      initialIndex: _index,
      initialPosition: startAt > 1 ? Duration(milliseconds: (startAt * 1000).round()) : null,
    );
    _notify();
    await player.play();
  }

  /// Resume from a "Continue listening" card, without loading a whole series.
  Future<void> playSingle({
    required Series series,
    required Item item,
    double startAt = 0,
  }) async {
    await openSeries(series: series, items: [item], index: 0, startAt: startAt);
  }

  Future<void> playPause() async {
    if (!hasQueue) return;
    if (player.playing) {
      await player.pause();
      _saveNow();
    } else {
      await player.play();
    }
    _notify();
  }

  Future<void> next() async {
    if (_index + 1 >= _queue.length) return;
    await player.seekToNext();
    await player.play();
  }

  Future<void> previous() async {
    // Standard podcast behaviour: a tap restarts the episode, two taps go back.
    if (player.position > const Duration(seconds: 4)) {
      await player.seek(Duration.zero);
      return;
    }
    if (_index - 1 >= 0) {
      await player.seekToPrevious();
      await player.play();
    } else {
      await player.seek(Duration.zero);
    }
  }

  Future<void> skipBy(int seconds) async {
    final duration = player.duration;
    var target = player.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (duration != null && target > duration) target = duration;
    await player.seek(target);
    _saveNow();
  }

  Future<void> seekTo(Duration position) async {
    await player.seek(position);
    _saveNow();
  }

  Future<void> setSpeed(double value) async {
    await player.setSpeed(value);
    _notify();
  }

  Future<void> stop() async {
    _saveNow();
    await player.stop();
    _clearSleep();
    _notify();
  }

  // ------------------------------------------------------------ sleep timer

  /// Fires once, after [duration]. Deliberately no per-second tick: a countdown
  /// would notify the app root every second for an hour of listening.
  void sleepAfter(Duration duration) {
    _cancelTimers();
    _sleepMode = SleepMode.timed;
    _sleepTotal = duration;
    _sleepRemaining = duration;
    _sleepTimer = Timer(duration, () {
      unawaited(player.pause());
      _clearSleep();
      _notify();
    });
    _notify();
  }

  /// How long the running timer was set for (`null` in the other modes).
  Duration? get sleepTotal => _sleepTotal;

  void sleepAtEndOfEpisode() {
    _cancelTimers();
    _sleepMode = SleepMode.endOfEpisode;
    _sleepRemaining = null;
    _sleepTotal = null;
    _notify();
  }

  void cancelSleep() {
    _clearSleep();
    _notify();
  }

  void _clearSleep() {
    _cancelTimers();
    _sleepMode = SleepMode.off;
    _sleepRemaining = null;
    _sleepTotal = null;
  }

  void _cancelTimers() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
  }

  // ------------------------------------------------------------------ saving

  void _saveNow() {
    final item = current;
    if (item == null) return;
    final duration = player.duration;
    final pos = player.position.inMilliseconds / 1000.0;
    if (pos <= 0) return;
    if (duration != null &&
        duration.inMilliseconds > 0 &&
        pos / (duration.inMilliseconds / 1000.0) >= Config.finishedRatio) {
      // Effectively finished — drop the resume row instead of parking at 99 %.
      unawaited(onFinished(item.id));
      return;
    }
    unawaited(onSaveProgress(item.id, pos));
  }

  /// Called when the token changes (sign-in) so headers are never stale.
  Future<void> reloadCurrent() async {
    if (!hasQueue) return;
    final item = current;
    final position = player.position;
    if (item == null) return;
    await openSeries(
      series: _series!,
      items: _queue,
      index: _index,
      startAt: position.inMilliseconds / 1000.0,
    );
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    _cancelTimers();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(player.dispose());
    super.dispose();
  }
}
