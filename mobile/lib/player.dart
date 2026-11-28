import 'dart:async';

import 'package:audio_session/audio_session.dart';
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
///
/// The engine itself is created lazily, *after* the media session has settled
/// (`readyGate`). just_audio_background requires `JustAudioBackground.init()` to
/// have run before the first AudioPlayer exists, so nothing in this class may
/// touch the engine during construction.
class PlaybackService extends ChangeNotifier {
  PlaybackService({
    required this.api,
    required this.downloads,
    required this.onSaveProgress,
    required this.onFinished,
    this.onNotice,
    this.readyGate,
  });

  final Api api;
  final DownloadStore downloads;

  /// Called every few seconds while playing, and on pause/seek. [rewind] is true
  /// only when the listener deliberately moved backwards, so the server can
  /// reject a stale writer without ever blocking a real seek.
  final Future<void> Function(int itemId, double positionS, bool rewind)
  onSaveProgress;

  /// Called when an episode has been played to the end.
  final Future<void> Function(int itemId) onFinished;

  /// (key, argument) for the two moments worth announcing, exactly like the web
  /// client's toasts: an "Up next" line for the chapter that follows, and a
  /// "finished this series" line at the end.
  final void Function(String key, String? arg)? onNotice;

  /// Resolves once JustAudioBackground.init() has settled — successfully or not.
  /// Playback never waits on it longer than [ensureEngine]'s timeout.
  final Future<void> Function()? readyGate;

  AudioPlayer? _engine;

  /// True once the platform player exists.
  bool get engineReady => _engine != null;

  /// Only valid after [ensureEngine]; every method that touches audio calls it.
  AudioPlayer get player => _engine!;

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
  bool _wasPlaying = false;
  bool _userSkipped = false;
  String? _lastError;
  Duration? _sleepTotal;
  Duration? _sleepRemaining;
  SleepMode _sleepMode = SleepMode.off;
  double _speed = 1.0;

  List<StreamSubscription<dynamic>> _subs = const [];
  bool _disposed = false;

  /// The exception text from the last failed load — shown in diagnostics so a
  /// phone without a console can still report a real cause.
  String? _lastLoadFailure;
  String? get lastLoadFailure => _lastLoadFailure;

  /// True when the loaded queue is the series itself, not a single episode —
  /// only then can "you have finished this series" be true.
  bool _fullSeries = false;

  /// Items already reported finished, so the heartbeat cannot fire the same
  /// report over and over after a chapter ends.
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

  bool get isPlaying => _engine?.playing ?? false;

  SleepMode get sleepMode => _sleepMode;

  Duration? get sleepRemaining => _sleepRemaining;

  double get speed => _speed;

  /// Why the last playback attempt failed, if it did. Shown in Settings →
  /// Playback diagnostics, because a phone has no console.
  String? get lastError => _lastError;

  /// What the engine actually reports, in one line: position / duration / state.
  /// A duration of 0 means the source never loaded — the difference between
  /// "no audio because it is silent" and "no audio because nothing is playing".
  String get diagnostics {
    final e = _engine;
    if (e == null) return 'no engine yet';
    final dur = e.duration;
    return '${_clock(e.position)} / ${dur == null ? 'unknown' : _clock(dur)}'
        ' · ${e.processingState.name}';
  }

  static String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  void clearError() {
    _lastError = null;
    _notify();
  }

  /// True while the current item is coming from the phone, not the network.
  bool get currentIsOffline {
    final item = current;
    return item != null && downloads.isDownloaded(item.id);
  }

  /// Creates the platform player, but only once the media session has settled.
  /// If the session never comes up this still returns: audio in the app must not
  /// depend on the notification layer.
  Future<void> ensureEngine() async {
    if (_engine != null) return;
    final gate = readyGate;
    if (gate != null) {
      try {
        await gate().timeout(const Duration(seconds: 12));
      } on Exception catch (_) {
        // Fall through and play without a media session.
      }
    }
    if (_engine != null || _disposed) return;
    _engine = AudioPlayer();
    _wire();
  }

  void _wire() {
    final p = player;
    _subs = [
      p.currentIndexStream.listen((idx) {
        if (idx == null) return;
        if (idx == _index) return;
        final previous = _index >= 0 && _index < _queue.length ? _queue[_index] : null;
        final finished = !_loading && !_userSkipped && _completedNaturally();
        _index = idx;
        _lastPosition = Duration.zero;
        _lastDuration = null;
        _userSkipped = false;
        // Only an episode that actually ran to its end is finished. Skipping
        // (or the player shuffling indices while a new queue loads) must never
        // change the listener's record — that was deleting episodes nobody heard.
        if (finished && previous != null) {
          unawaited(onFinished(previous.id));
        }
        if (finished && _queue.isNotEmpty && _index < _queue.length) {
          onNotice?.call('upNext', _queue[_index].title);
        }
        _notify();
      }),
      p.positionStream.listen((pos) => _lastPosition = pos),
      p.durationStream.listen((d) {
        if (d != null && d > Duration.zero) _lastDuration = d;
      }),
      p.errorStream.listen((e) {
        _lastError = '${e.code}: ${e.message}';
        _notify();
      }),
      p.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed) {
          _onQueueCompleted();
        }
        // Save on the playing → not-playing edge only. Saving on every
        // not-playing event wrote stale positions while the stream was still
        // buffering.
        if (_wasPlaying && !state.playing) {
          _saveNow();
        }
        _wasPlaying = state.playing;
        _notify();
      }),
      p.speedStream.listen((_) => _notify()),
    ];

    // Timers are cheap; one tick every 10 s is enough resolution for a resume
    // position and keeps the server from being pinged per frame.
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_engine?.playing ?? false) _saveNow();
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
    // Stop the heartbeat re-reporting the same finished chapter.
    _lastPosition = Duration.zero;
    _lastDuration = null;
    if (_sleepMode == SleepMode.endOfEpisode) {
      unawaited(_engine?.pause() ?? Future.value());
      _clearSleep();
    }
  }

  /// The lock screen, the notification and Bluetooth all read this tag, so it is
  /// a MediaItem rather than a bare string.
  MediaItem _mediaItem(Item item) {
    final cover = _series?.coverUri(Config.apiBase);
    final durationS = item.durationS;
    return MediaItem(
      id: '${item.id}',
      title: item.title,
      album: _series?.title ?? Config.appName,
      artist: _series?.speaker ?? '',
      artUri: cover,
      duration: durationS > 0
          ? Duration(milliseconds: (durationS * 1000).round())
          : null,
    );
  }

  AudioSource _sourceFor(Item item) {
    final local = downloads.pathOf(item.id);
    final tag = _mediaItem(item);
    if (local != null) {
      return AudioSource.file(local, tag: tag);
    }
    return AudioSource.uri(api.streamUri(item.id), headers: api.mediaHeaders, tag: tag);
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
    bool autoplay = true,
  }) async {
    if (items.isEmpty) return;
    await ensureEngine();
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
    if (autoplay) await player.play();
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
    await ensureEngine();
    final uris = await Future.wait(items.map((it) => api.signedMediaUri(it.id)));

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
            AudioSource.uri(uris[i], tag: _mediaItem(items[i])),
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
    await ensureEngine();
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
    if (_engine == null || _index + 1 >= _queue.length) return;
    _userSkipped = true;
    await player.seekToNext();
    await player.play();
  }

  Future<void> previous() async {
    if (_engine == null) return;
    // Standard podcast behaviour: a tap restarts the episode, two taps go back.
    if (player.position > const Duration(seconds: 4)) {
      await player.seek(Duration.zero);
      _saveNow(rewind: true);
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
    if (_engine == null) return;
    final duration = player.duration;
    var target = player.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (duration != null && target > duration) target = duration;
    await player.seek(target);
    _saveNow(rewind: seconds < 0);
  }

  Future<void> seekTo(Duration position) async {
    if (_engine == null) return;
    final rewound = position < player.position - const Duration(seconds: 60);
    await player.seek(position);
    _saveNow(rewind: rewound);
  }

  Future<void> setSpeed(double value) async {
    _speed = value;
    if (_engine != null) await player.setSpeed(value);
    _notify();
  }

  Future<void> stop() async {
    _saveNow();
    await _engine?.stop();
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
      unawaited(_engine?.pause() ?? Future.value());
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

  void _saveNow({bool rewind = false}) {
    final item = current;
    if (item == null) return;
    final pos = (_engine?.position.inMilliseconds ?? 0) / 1000.0;
    if (pos <= 0) return;
    if (_completedNaturally() && !_reportedFinished.contains(item.id)) {
      _reportedFinished.add(item.id);
      unawaited(onFinished(item.id));
      return;
    }
    unawaited(onSaveProgress(item.id, pos, rewind));
  }

  /// True only when the current item has genuinely run to its end.
  ///
  /// Both guards matter: a stream whose duration is briefly reported as a second
  /// would otherwise look "finished" at position 1, and a 45-minute talk is not
  /// finished 20 seconds before the end by accident.
  bool _completedNaturally() {
    final d = _lastDuration ?? _engine?.duration;
    if (d == null || d < const Duration(minutes: 1)) return false;
    final live = _engine?.position ?? Duration.zero;
    final p = _lastPosition > live ? _lastPosition : live;
    return p >= d - const Duration(seconds: 20);
  }

  /// Called when the token changes (sign-in) so headers are never stale.
  Future<void> reloadCurrent() async {
    if (!hasQueue) return;
    final item = current;
    if (item == null) return;
    final position = _engine?.position ?? Duration.zero;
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
    final engine = _engine;
    if (engine != null) unawaited(engine.dispose());
    super.dispose();
  }
}
