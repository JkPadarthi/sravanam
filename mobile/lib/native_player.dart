import 'dart:async';

import 'package:flutter/services.dart';

/// One snapshot of what the Media3 player is doing.
class MediaSnapshot {
  const MediaSnapshot({
    required this.position,
    required this.duration,
    required this.index,
    required this.itemId,
    required this.playing,
    required this.state,
    this.error,
    this.sessionAdded = false,
    this.notifications,
  });

  final Duration position;
  final Duration? duration;

  /// -1 when the native side does not know (not bound, empty queue).
  final int index;
  final String? itemId;
  final bool playing;

  /// idle | buffering | playing | ready | completed | error
  final String state;
  final String? error;

  /// Whether the service tracks the session (needed before it can notify).
  final bool sessionAdded;

  /// Notification permission + channel importance, as the service sees them.
  final String? notifications;

  bool get completed => state == 'completed';
  bool get loading => state == 'buffering';
  bool get connecting => state == 'connecting';

  static const MediaSnapshot idle = MediaSnapshot(
    position: Duration.zero,
    duration: null,
    index: -1,
    itemId: null,
    playing: false,
    state: 'idle',
  );

  factory MediaSnapshot.fromMap(Map<Object?, Object?> m) {
    final durationMs = (m['durationMs'] as num?)?.toInt() ?? 0;
    return MediaSnapshot(
      position: Duration(milliseconds: (m['positionMs'] as num?)?.toInt() ?? 0),
      duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
      index: (m['index'] as num?)?.toInt() ?? -1,
      itemId: m['itemId'] as String?,
      playing: m['playing'] == true,
      state: (m['state'] as String?) ?? 'idle',
      error: m['error'] as String?,
      sessionAdded: m['sessionAdded'] == true,
      notifications: m['notifications'] as String?,
    );
  }
}

/// Thin client over the native Media3 service.
///
/// Everything here is a command; nothing here is the player. The service owns
/// ExoPlayer and the MediaSession, which is what makes the notification, the
/// lock screen and Bluetooth controls exist at all.
class NativeAudio {
  static const MethodChannel _methods = MethodChannel('sravanam/media');
  static const EventChannel _events = EventChannel('sravanam/media/events');

  final StreamController<MediaSnapshot> _controller =
      StreamController<MediaSnapshot>.broadcast();
  StreamSubscription<dynamic>? _sub;

  MediaSnapshot snapshot = MediaSnapshot.idle;

  /// Every state change, including a 0.5 s position tick while playing.
  Stream<MediaSnapshot> get stream => _controller.stream;

  void start() {
    _sub ??= _events.receiveBroadcastStream().listen((event) {
      if (event is! Map) return;
      final snap = MediaSnapshot.fromMap(event);
      snapshot = snap;
      if (!_controller.isClosed) _controller.add(snap);
    }, onError: (_) {});
  }

  Future<void> _call(String method, [Map<String, Object?>? args]) async {
    try {
      await _methods.invokeMethod<bool>(method, args);
    } on PlatformException {
      // A command before the service binds is refused by the native side; the
      // next attempt after the bind succeeds.
    } on MissingPluginException {
      // Tests and other platforms have no native player.
    }
  }

  Future<void> setQueue({
    required List<Map<String, Object?>> items,
    required int index,
    required Duration position,
    required Map<String, String> headers,
  }) =>
      _call('setQueue', {
        'items': items,
        'index': index,
        'positionMs': position.inMilliseconds,
        'headers': headers,
      });

  /// The Authorization header the native player stamps on every request it
  /// opens from now on — including Range requests in the middle of a chapter —
  /// without touching the queue. Null clears it.
  Future<void> setAuthorization(String? value) =>
      _call('setAuth', {'authorization': value});

  Future<void> play() => _call('play');
  Future<void> pause() => _call('pause');
  Future<void> seek(Duration position) =>
      _call('seek', {'positionMs': position.inMilliseconds});
  Future<void> seekToIndex(int index) => _call('seekToIndex', {'index': index});
  Future<void> next() => _call('next');
  Future<void> previous() => _call('previous');
  Future<void> setSpeed(double value) => _call('speed', {'value': value});
  Future<void> stop() => _call('stop');

  /// Asks Media3 to prepare [url] on a silent side player; the answer is a
  /// human-readable line for the diagnostics card.
  Future<String> probe({
    required String url,
    required Map<String, String> headers,
  }) async {
    try {
      final r = await _methods.invokeMethod<String>('probe', {
        'url': url,
        'headers': headers,
      });
      return r ?? 'no answer';
    } on PlatformException catch (e) {
      return 'FAILED: ${e.message}';
    } on MissingPluginException {
      return 'no native player on this platform';
    }
  }

  Future<MediaSnapshot?> readState() async {
    try {
      final m = await _methods.invokeMapMethod<String, Object?>('state');
      if (m == null) return null;
      final snap = MediaSnapshot.fromMap(m);
      snapshot = snap;
      return snap;
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _controller.close();
  }
}
