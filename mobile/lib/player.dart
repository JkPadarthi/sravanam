import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'config.dart';
import 'downloads.dart';
import 'models.dart';
import 'native_player.dart';
import 'strings.dart';
import 'telugu_titles.dart';

enum SleepMode { off, timed, endOfEpisode }

/// The cached cover wins: Media3 fetches artwork itself, and with the phone
/// offline the remote URL leaves the notification and lock screen blank.
String? artUriFor({Uri? local, Uri? remote}) => (local ?? remote)?.toString();

/// The queue and the listener-facing state.
///
/// The audio engine is NOT here any more: a Media3 MediaSessionService owns
/// ExoPlayer on the Android side and this class only sends commands and mirrors
/// what comes back. That is the shape Spotify, YouTube Music and audiobookshelf
/// use — a player inside the Flutter engine cannot own the notification, the
/// lock screen or Bluetooth, a media session can.
class PlaybackService extends ChangeNotifier {
  PlaybackService({
    required this.api,
    required this.downloads,
    required this.onSaveProgress,
    required this.onFinished,
    this.onNotice,
    Lang Function()? langOf,
    NativeAudio? native,
  }) : langOf = langOf ?? (() => Lang.en),
       _native = native ?? NativeAudio() {
    _native.start();
    _sub = _native.stream.listen(_onSnapshot);
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _saveNow();
      if (hasQueue) unawaited(_keepTokenFresh());
    });
    api.addTokenListener(_pushToken);
    _pushToken(api.token);
  }

  // ------------------------------------------------- media auth (15-min tokens)
  //
  // The problem: ExoPlayer is handed a queue once, but a one-hour chapter keeps
  // opening connections (Range requests after a seek, a buffer refill, a
  // dropped socket) long after a 15-minute access token has died.
  //
  // The choice, three layers deep:
  //  1. Header provider. The native side re-reads Authorization per request
  //     (AuthHeader.kt); every token rotation is pushed there at once
  //     ([_pushToken]), and while a queue is loaded the heartbeat keeps the
  //     token fresh ([_keepTokenFresh]). This alone covers the normal case —
  //     app open or screen off — with no queue reload and no audible gap.
  //  2. Signed links for the current chapter and the next few
  //     ([signedWindow]): GET /media/{id}/url is valid for hours and needs no
  //     token, so those chapters play to the end even if Android has destroyed
  //     the Flutter engine (app swiped away) and nothing can refresh tokens.
  //     Only a window: one request per chapter, and a signature older than its
  //     TTL would be no better than a stale header anyway.
  //  3. Recovery. If a request still comes back 401 (a long pause past the
  //     signature's life, a token killed server-side), refresh once and reopen
  //     at the same position ([_recoverFromAuthFailure]).
  // Rejected: one long-lived media token (that is the legacy token this phase
  // removes), and giving the native side the refresh token (two refreshers
  // racing would trip reuse detection and sign the user out).

  /// Chapters from the current one that get a signed link at open.
  static const int signedWindow = 4;

  DateTime? _authRecoveredAt;

  void _pushToken(String? token) {
    unawaited(_native.setAuthorization(token == null ? null : 'Bearer $token'));
  }

  Future<void> _keepTokenFresh() async {
    try {
      await api.ensureFresh();
    } on Object {
      // Offline or signed out: the session layer handles both.
    }
  }

  /// item id -> signed stream URL, for the not-downloaded chapters in the
  /// window. All or nothing, and never slower than a few seconds: without
  /// them the header path still works while the app is alive.
  Future<Map<int, String>> _signWindow(List<Item> items, int index) async {
    if (api.token == null) return const {};
    final ids = <int>[
      for (var i = index; i < items.length && i < index + signedWindow; i++)
        if (_localUri(items[i].id) == null) items[i].id,
    ];
    if (ids.isEmpty) return const {};
    try {
      final uris = await Future.wait(ids.map(api.signedMediaUri))
          .timeout(const Duration(seconds: 4));
      return {for (var i = 0; i < ids.length; i++) ids[i]: uris[i].toString()};
    } on Object {
      return const {};
    }
  }

  /// Only a 401 is a token problem. A 403 (Cloudflare challenge, the
  /// verification gate) would not be cured by a refresh.
  static bool _isAuthFailure(String error) => error.contains('HTTP 401');

  Future<void> _recoverFromAuthFailure() async {
    final now = DateTime.now();
    final last = _authRecoveredAt;
    if (last != null && now.difference(last) < const Duration(seconds: 60)) return;
    _authRecoveredAt = now;
    try {
      // Forced: the native side saw a 401 with the token it holds.
      await api.recoverFromUnauthorized(null);
    } on ApiException {
      // Session over (the app signs out) or offline (nothing to reopen with).
      return;
    }
    await reloadCurrent();
  }

  final Api api;
  final DownloadStore downloads;

  /// Called every few seconds while playing, and on pause/seek. [rewind] is true
  /// only when the listener deliberately moved backwards, so the server can
  /// reject a stale writer without ever blocking a real seek.
  final Future<void> Function(int itemId, double positionS, bool rewind)
  onSaveProgress;

  /// Called when an episode has been played to the end.
  final Future<void> Function(int itemId) onFinished;

  /// (key, argument) for the two moments worth announcing.
  final void Function(String key, String? arg)? onNotice;

  /// The listener's language, read whenever metadata is built. The lock
  /// screen and media notification show what the session was handed, so the
  /// titles must already be translated by then.
  final Lang Function() langOf;

  final NativeAudio _native;
  StreamSubscription<MediaSnapshot>? _sub;
  Timer? _saveTimer;
  Timer? _sleepTimer;

  List<Item> _queue = const [];
  Series? _series;
  int _index = 0;
  bool _fullSeries = false;
  bool _disposed = false;

  String? _lastError;
  String? _lastLoadFailure;
  Duration? _sleepTotal;
  Duration? _sleepRemaining;
  SleepMode _sleepMode = SleepMode.off;
  double _speed = 1.0;

  MediaSnapshot _snap = MediaSnapshot.idle;
  final Set<int> _reportedFinished = {};

  List<Item> get queue => List.unmodifiable(_queue);

  Series? get series => _series;

  int get index => _index;

  bool get hasQueue => _queue.isNotEmpty;

  /// True once a queue has been handed to the native player.
  bool get engineReady => _queue.isNotEmpty;

  bool get isPlaying => _snap.playing;

  double get speed => _speed;

  SleepMode get sleepMode => _sleepMode;

  Duration? get sleepRemaining => _sleepRemaining;

  Duration? get sleepTotal => _sleepTotal;

  Duration? get duration => _snap.duration;

  /// Position ticks every 0.5 s from the native side, so the scrubber moves
  /// without polling across the channel.
  Stream<Duration> get positionStream => _native.stream.map((s) => s.position);

  Stream<bool> get playingStream => _native.stream.map((s) => s.playing);

  Stream<MediaSnapshot> get stateStream => _native.stream;

  /// What the native player reports: position / duration / state.
  String get diagnostics {
    final d = _snap.duration;
    return '${_clock(_snap.position)} / ${d == null ? 'unknown' : _clock(d)}'
        ' · ${_snap.state}'
        ' · session ${_snap.sessionAdded ? 'tracked' : 'untracked'}'
        ' · ${_snap.notifications ?? 'notifications unknown'}';
  }

  /// The native service reports "connecting" until it binds; the UI says so
  /// instead of sitting on an unexplained loading spinner.
  bool get connecting => _snap.connecting;

  /// Why the last playback attempt failed, if it did.
  String? get lastError => _lastError ?? _snap.error;

  String? get lastLoadFailure => _lastLoadFailure;

  void clearError() {
    _lastError = null;
    _notify();
  }

  Item? get current {
    if (_queue.isEmpty) return null;
    final i = _index;
    if (i < 0 || i >= _queue.length) return null;
    return _queue[i];
  }

  bool get currentIsOffline {
    final item = current;
    return item != null && downloads.isDownloaded(item.id);
  }

  static String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  // ------------------------------------------------------------- queue loading

  /// A downloaded chapter plays from disk. The store only indexes a file after
  /// its `.part` has been renamed, and the existence check covers a file
  /// removed since; anything else falls back to the network stream. The
  /// Authorization header rides along unused — FileDataSource never sends it.
  String? _localUri(int itemId) {
    final path = downloads.pathOf(itemId);
    if (path == null || !File(path).existsSync()) return null;
    return Uri.file(path).toString();
  }

  Map<String, Object?> _payload(Item item, {String? url}) {
    final s = _series;
    final art = s == null
        ? null
        : artUriFor(
            local: downloads.coverUriOf(item.artKey) ??
                downloads.coverUriOf('s${s.id}'),
            // The kanda's own art, so the lock screen matches the app.
            remote:
                item.bookCoverUri(Config.apiBase) ?? s.coverUri(Config.apiBase),
          );
    return {
      'id': '${item.id}',
      'url': _localUri(item.id) ?? url ?? api.streamUri(item.id).toString(),
      'title': itemTitle(item.title, langOf()),
      'album': s == null ? Config.appName : seriesTitle(s.title, langOf()),
      'artist': _series?.speaker ?? '',
      'artUri': art,
      'durationMs': item.durationS > 0 ? (item.durationS * 1000).round() : 0,
    };
  }

  /// A resume point within 20 s of the end would seek to silence; start at 0.
  double _safeStart(Item selected, double startAt) {
    if (startAt <= 1) return 0;
    if (selected.durationS > 0 && startAt >= selected.durationS - 20) return 0;
    return startAt;
  }

  Future<void> openSeries({
    required Series series,
    required List<Item> items,
    required int index,
    double startAt = 0,
    bool autoplay = true,
  }) async {
    if (items.isEmpty) return;
    _series = series;
    _queue = items;
    _index = index.clamp(0, items.length - 1);
    _fullSeries = items.length >= series.itemCount;
    _reportedFinished.clear();
    _lastError = null;

    final start = _safeStart(items[_index], startAt);
    // Fresh token right before the open, then signed links for the window.
    await _keepTokenFresh();
    final signed = await _signWindow(items, _index);
    await _native.setQueue(
      items: [for (final i in items) _payload(i, url: signed[i.id])],
      index: _index,
      position: Duration(milliseconds: (start * 1000).round()),
      headers: api.mediaHeaders,
    );
    if (!autoplay) await _native.pause();
    _notify();
  }

  /// Fallback transport: signed links instead of the Authorization header. The
  /// whole series is still loaded, so auto-advance and next/previous survive.
  Future<void> openSeriesViaSignedLinks({
    required Series series,
    required List<Item> items,
    required int index,
    double startAt = 0,
  }) async {
    if (items.isEmpty) return;
    final uris = await Future.wait(items.map((it) => api.signedMediaUri(it.id)));

    _series = series;
    _queue = items;
    _index = index.clamp(0, items.length - 1);
    _fullSeries = items.length >= series.itemCount;
    _reportedFinished.clear();

    final start = _safeStart(items[_index], startAt);
    await _native.setQueue(
      items: [
        for (var i = 0; i < items.length; i++)
          _payload(items[i], url: uris[i].toString()),
      ],
      index: _index,
      position: Duration(milliseconds: (start * 1000).round()),
      headers: const {},
    );
    _notify();
  }

  Future<void> playSingle({
    required Series series,
    required Item item,
    double startAt = 0,
  }) => openSeries(series: series, items: [item], index: 0, startAt: startAt);

  /// Called when the token changes (sign-in) so headers are never stale.
  Future<void> reloadCurrent() async {
    if (!hasQueue) return;
    final position = _snap.position.inMilliseconds / 1000.0;
    await openSeries(
      series: _series!,
      items: _queue,
      index: _index,
      startAt: position,
    );
  }

  // ----------------------------------------------------------------- commands

  Future<void> playPause() async {
    if (!hasQueue) return;
    if (_snap.playing) {
      await _native.pause();
      _saveNow();
    } else {
      await _native.play();
    }
    _notify();
  }

  Future<void> next() async {
    await _native.next();
    _notify();
  }

  Future<void> previous() async {
    await _native.previous();
    _notify();
  }

  Future<void> skipBy(int seconds) async {
    var target = _snap.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    final d = _snap.duration;
    if (d != null && target > d) target = d;
    await _native.seek(target);
    _saveNow(rewind: seconds < 0);
  }

  Future<void> seekTo(Duration position) async {
    final rewound = position < _snap.position - const Duration(seconds: 60);
    await _native.seek(position);
    _saveNow(rewind: rewound);
  }

  Future<void> setSpeed(double value) async {
    _speed = value;
    await _native.setSpeed(value);
    _notify();
  }

  Future<void> stop() async {
    _saveNow();
    await _native.stop();
    _clearSleep();
    _notify();
  }

  /// Can Media3 open [itemId] the way playback would (disk first, then the
  /// stream with the same headers)? Leaves the real queue alone.
  Future<String> probe(int itemId) => _native.probe(
    url: _localUri(itemId) ?? api.streamUri(itemId).toString(),
    headers: api.mediaHeaders,
  );

  // -------------------------------------------------------------- sleep timer

  /// Fires once, after [duration]. No per-second tick: a countdown would notify
  /// the app root every second for an hour of listening.
  void sleepAfter(Duration duration) {
    _cancelSleepTimer();
    _sleepMode = SleepMode.timed;
    _sleepTotal = duration;
    _sleepRemaining = duration;
    _sleepTimer = Timer(duration, () {
      unawaited(_native.pause());
      _clearSleep();
      _notify();
    });
    _notify();
  }

  void sleepAtEndOfEpisode() {
    _cancelSleepTimer();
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
    _cancelSleepTimer();
    _sleepMode = SleepMode.off;
    _sleepRemaining = null;
    _sleepTotal = null;
  }

  void _cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
  }

  // ------------------------------------------------------------------- events

  void _onSnapshot(MediaSnapshot snap) {
    final previous = _snap;
    _snap = snap;

    if (snap.error != null && snap.error != _lastError) {
      _lastError = snap.error;
      if (_isAuthFailure(snap.error!)) unawaited(_recoverFromAuthFailure());
    }

    // ExoPlayer advances the playlist itself. An index change means the previous
    // chapter ended — but only count it as finished if it actually ran to its
    // end, never on a skip. A negative index means the native side does not
    // know; keeping the last good one stops progress landing on chapter one.
    if (snap.index >= 0 && snap.index != _index && snap.index < _queue.length) {
      final finishedNaturally = previous.duration != null &&
          previous.duration! >= const Duration(minutes: 1) &&
          previous.position >= previous.duration! - const Duration(seconds: 20);
      final leaving = current;
      _index = snap.index;
      if (finishedNaturally &&
          leaving != null &&
          !_reportedFinished.contains(leaving.id)) {
        _reportedFinished.add(leaving.id);
        unawaited(onFinished(leaving.id));
        if (_queue.isNotEmpty && _index < _queue.length) {
          onNotice?.call('upNext', _queue[_index].title);
        }
      }
      _notify();
      return;
    }

    if (snap.completed) {
      final item = current;
      if (item != null && !_reportedFinished.contains(item.id)) {
        _reportedFinished.add(item.id);
        unawaited(onFinished(item.id));
      }
      final atEnd = _queue.isNotEmpty && _index >= _queue.length - 1;
      if (atEnd && _fullSeries) onNotice?.call('seriesDone', null);
      if (_sleepMode == SleepMode.endOfEpisode) {
        unawaited(_native.pause());
        _clearSleep();
      }
    }

    // Save on the playing → stopped edge as well as on the heartbeat.
    if (previous.playing && !snap.playing) _saveNow();

    _notify();
  }

  // ------------------------------------------------------------------ saving

  void _saveNow({bool rewind = false}) {
    final item = current;
    if (item == null) return;
    final pos = _snap.position.inMilliseconds / 1000.0;
    if (pos <= 0) return;
    final d = _snap.duration;
    final finishedNaturally = d != null &&
        d >= const Duration(minutes: 1) &&
        _snap.position >= d - const Duration(seconds: 20);
    if (finishedNaturally && !_reportedFinished.contains(item.id)) {
      _reportedFinished.add(item.id);
      unawaited(onFinished(item.id));
      return;
    }
    unawaited(onSaveProgress(item.id, pos, rewind));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    api.removeTokenListener(_pushToken);
    _saveTimer?.cancel();
    _cancelSleepTimer();
    unawaited(_sub?.cancel() ?? Future.value());
    unawaited(_native.dispose());
    super.dispose();
  }
}
