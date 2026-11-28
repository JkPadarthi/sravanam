import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import 'api.dart';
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
    this.onNotice,
  }) {
    _wire();
  }

  final Api api;
  final DownloadStore downloads;

  /// Called every few seconds while playing, and on pause/seek.
  final Future<void> Function(int itemId, double positionS) onSaveProgress;

  /// Called when an episode has been played to the end.
  final Future<void> Function(int itemId) onFinished;

  /// (key, argument) for the two moments worth announcing, exactly like the web
  /// client's toasts: an "Up next" line for the chapter that follows, and a
  /// "finished this series" line at the end.
  final void Function(String key, String? arg)? onNotice;

  /// Created on first use. Nothing in the app touches the audio engine until a
  /// listener presses play, so a slow or broken platform layer cannot affect
  /// start-up.
  late final AudioPlayer player = AudioPlayer();

  List<Item> _queue = const [];
  Series? _series;
  int _index = 0;

  Timer? _saveTimer;
  Timer? _sleepTimer;

  /// Configured once: music usage, and taken eagerly rather than politely.
  AudioSession? _session;

  /// Last real position/duration seen for the current item. Completion is only
  /// ever decided from these — never from whatever the player happens to report
  /// the instant the index changes.
  Duration _lastPosition = Duration.zero;
  Duration? _lastDuration;
  bool _loading = false;
  bool _userSkipped = false;
  String? _lastError;
  Duration? _sleepTotal;
  Duration? _sleepRemaining;
  SleepMode _sleepMode = SleepMode.off;

  List<StreamSubscription<dynamic>> _subs = const [];
  bool _disposed = false;

  /// The exception text from the last failed load — shown in diagnostics so a
  /// phone without a console can still report a real cause.
  String? _lastLoadFailure;
  String? get lastLoadFailure => _lastLoadFailure;

  /// True when the loaded queue is the series itself, not a single episode —
  /// only then can "you have finished this series" be true.
  bool _fullSeries = false;

  /// Items already reported finished, so the 10 s heartbeat cannot fire the same
  /// DELETE over and over after a chapter ends.
  final Set<int> _reportedFinished = {};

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

  /// Why the last playback attempt failed, if it did. Shown in Settings →
  /// Playback diagnostics, because a phone has no console.
  String? get lastError => _lastError;

  void clearError() {
    _lastError = null;
    _notify();
  }

  /// True while the current item is coming from the phone, not the network.
  bool get currentIsOffline {
    final item = current;
    return item != null && downloads.isDownloaded(item.id);
  }

  void _wire() {
    _subs = [
      player.currentIndexStream.listen((idx) {
        if (idx == null) return;
        if (idx == _index) return;
        final previous = _index >= 0 && _index < _queue.length ? _queue[_index] : null;
        final finished = !_loading && !_userSkipped && _completedNaturally();
        _index = idx;
        _lastPosition = Duration.zero;
        _lastDuration = null;
        _userSkipped = false;
        // Only an episode that actually ran to its end is forgotten. Skipping
        // (or the player shuffling indices while a new queue loads) must never
        // erase a resume position — that was deleting episodes nobody heard.
        if (finished && previous != null) {
          unawaited(onFinished(previous.id));
        }
        if (finished && _queue.isNotEmpty && _index < _queue.length) {
          onNotice?.call('upNext', _queue[_index].title);
        }
        _notify();
      }),
      player.positionStream.listen((pos) => _lastPosition = pos),
      player.durationStream.listen((d) {
        if (d != null && d > Duration.zero) _lastDuration = d;
      }),
      player.errorStream.listen((e) {
        _lastError = '${e.code}: ${e.message}';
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
    // Only a complete series queue can be "finished". A single-episode queue
    // (offline download, or a fallback load) reaching its end is just a chapter
    // ending.
    final atEnd = _queue.isNotEmpty && _index >= _queue.length - 1;
    if (atEnd && _fullSeries) onNotice?.call('seriesDone', null);
    // Stop the heartbeat re-reporting the same finished chapter every 10 s.
    _lastPosition = Duration.zero;
    _lastDuration = null;
    if (_sleepMode == SleepMode.endOfEpisode) {
      unawaited(player.pause());
      _clearSleep();
    }
  }

  AudioSource _sourceFor(Item item) {
    final local = downloads.pathOf(item.id);
    // The tag is just the item id now — it used to be a MediaItem for the
    // background notification, and that layer is gone until it can be trusted.
    if (local != null) {
      return AudioSource.file(local, tag: '${item.id}');
    }
    return AudioSource.uri(
      api.streamUri(item.id),
      headers: api.mediaHeaders,
      tag: '${item.id}',
    );
  }

  /// Ask Android for audio focus and make sure the output is not muted.
  ///
  /// A streaming source can load, report no error, and still play silently if
  /// the audio session was never activated (focus refused ⇒ ExoPlayer pauses or
  /// outputs to nothing) or if the player's own volume sits at 0. Both are
  /// cheap to guarantee, and neither was guaranteed before.
  Future<void> _prepareOutput() async {
    try {
      final session = _session ??= await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await session.setActive(true);
    } on Exception catch (e) {
      _lastLoadFailure = 'audio session: $e';
    }
    await player.setVolume(1.0);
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
    _lastPosition = Duration.zero;
    _lastDuration = null;
    _userSkipped = false;
    _lastError = null;
    _fullSeries = items.length >= series.itemCount;
    _reportedFinished.clear();

    // Defensive: a resume point within 20 s of the end would seek to silence.
    final selected = items[_index];
    final effectiveStart = (startAt > 1 &&
            (selected.durationS <= 0 || startAt < selected.durationS - 20))
        ? startAt
        : 0.0;

    final sources = items.map(_sourceFor).toList(growable: false);
    _loading = true;
    try {
      await player.setAudioSources(
        sources,
        initialIndex: _index,
        initialPosition: effectiveStart > 1
            ? Duration(milliseconds: (effectiveStart * 1000).round())
            : null,
      );
    } on Exception catch (e) {
      _lastLoadFailure = 'header request: $e';
      _notify();
      rethrow;
    } finally {
      _loading = false;
    }
    _notify();
    await _prepareOutput();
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

  /// Fallback transport: the same series, but every chapter fetched by a
  /// short-lived signed link instead of the Authorization header.
  ///
  /// The server signs these for browsers whose <audio> cannot send headers, and
  /// ExoPlayer accepts them identically. Crucially this loads the WHOLE queue —
  /// an earlier single-item version broke auto-advance and made the app claim
  /// the series was finished after one chapter.
  Future<void> openSeriesViaSignedLinks({
    required Series series,
    required List<Item> items,
    required int index,
    double startAt = 0,
  }) async {
    if (items.isEmpty) return;
    final uris = await Future.wait(
      items.map((it) => api.signedMediaUri(it.id)),
    );

    _series = series;
    _queue = items;
    _index = index.clamp(0, items.length - 1);
    _fullSeries = items.length >= series.itemCount;
    _lastPosition = Duration.zero;
    _lastDuration = null;
    _userSkipped = false;
    _reportedFinished.clear();

    final selected = items[_index];
    final effectiveStart =
        (startAt > 1 && (selected.durationS <= 0 || startAt < selected.durationS - 20))
        ? startAt
        : 0.0;

    _loading = true;
    try {
      await player.setAudioSources(
        [
          for (var i = 0; i < items.length; i++)
            AudioSource.uri(uris[i], tag: '${items[i].id}'),
        ],
        initialIndex: _index,
        initialPosition: effectiveStart > 1
            ? Duration(milliseconds: (effectiveStart * 1000).round())
            : null,
      );
    } on Exception catch (e) {
      _lastLoadFailure = 'signed links: $e';
      _notify();
      rethrow;
    } finally {
      _loading = false;
    }
    _notify();
    await _prepareOutput();
    await player.play();
  }

  Future<void> playPause() async {
    if (!hasQueue) return;
    if (player.playing) {
      await player.pause();
      _saveNow();
    } else {
      await _prepareOutput();
      await player.play();
    }
    _notify();
  }

  Future<void> next() async {
    if (_index + 1 >= _queue.length) return;
    _userSkipped = true;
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
      _userSkipped = true;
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
    final pos = player.position.inMilliseconds / 1000.0;
    if (pos <= 0) return;
    if (_completedNaturally() && !_reportedFinished.contains(item.id)) {
      // Finished for real — drop the resume row instead of parking at 99 %.
      _reportedFinished.add(item.id);
      unawaited(onFinished(item.id));
      return;
    }
    unawaited(onSaveProgress(item.id, pos));
  }

  /// True only when the current item has genuinely run to its end.
  ///
  /// Both guards matter: a stream whose duration is briefly reported as a second
  /// would otherwise look "finished" at position 1, and a 45-minute talk is not
  /// finished 20 seconds before the end by accident.
  bool _completedNaturally() {
    final d = _lastDuration ?? player.duration;
    if (d == null || d < const Duration(minutes: 1)) return false;
    final p = _lastPosition > player.position ? _lastPosition : player.position;
    return p >= d - const Duration(seconds: 20);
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
