import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';

/// Anything the server said, or failed to say, in a form the UI can show.
class ApiException implements Exception {
  ApiException(this.status, this.message);

  /// 0 means the request never reached the server.
  final int status;
  final String message;

  bool get unauthorized => status == 401;

  String get friendly {
    switch (status) {
      case 0:
        return "Couldn't reach the server. Check your connection and the server address in Settings.";
      case 401:
        return 'Your session has expired. Please sign in again.';
      case 403:
        return "That account isn't allowed to do this.";
      case 404:
        return 'That item is no longer available.';
      case 429:
        return 'Too many requests just now. Try again in a moment.';
      default:
        if (status >= 500) {
          return 'The server had a problem. Try again shortly. ($status)';
        }
        return message;
    }
  }

  @override
  String toString() => 'ApiException($status): $message';
}

/// Thin, explicit client over the FastAPI surface at `/openapi.json`.
///
/// Routers are mounted at the root (`/catalog/series`, not `/api/catalog/...`).
class Api {
  Api();

  /// Always the single production host; there is nothing to configure.
  /// [baseUrlOverride] exists only for `tool/smoke.dart` and tests.
  String get baseUrl => baseUrlOverride ?? Config.apiBase;

  String? baseUrlOverride;

  String? token;

  final http.Client _client = http.Client();

  static const Duration _timeout = Duration(seconds: 25);

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse('$baseUrl$path');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: {...base.queryParameters, ...query});
  }

  Map<String, String> get _jsonHeaders => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  /// Headers a media request needs. ExoPlayer can send these; a browser's
  /// `<audio>` element cannot, which is why the web client still uses `?token=`.
  ///
  /// The User-Agent matters: this host is behind Cloudflare, whose bot
  /// heuristics treat a library's default agent (`ExoPlayerLib/1.5.1`) as a
  /// crawler and answer with a challenge page instead of audio — which is
  /// exactly the shape of the bug: the origin log shows no /media request at
  /// all, while the app reports a source error. A browser agent is the
  /// pragmatic, reversible fix; the request is still authenticated by the
  /// bearer token, and the origin does not care who is asking.
  static const String _mediaUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  Map<String, String> get mediaHeaders => {
    if (token != null) 'Authorization': 'Bearer $token',
    'User-Agent': _mediaUserAgent,
  };

  Uri streamUri(int itemId) => _uri('/media/$itemId/stream');

  /// Used for offline downloads: this is the audited endpoint, so the server
  /// records who took a copy of what (DESIGN §9 — light protection, real audit).
  Uri downloadUri(int itemId) => _uri('/media/$itemId/download');

  /// Short-lived signed link for the same stream, no Authorization header.
  ///
  /// `GET /media/{id}/url` returns a relative path with `uid`, `exp` and `sig`
  /// signed by the server. It exists for browsers whose <audio> cannot send
  /// headers; the app uses it as a fallback when a header'd request is refused.
  Future<Uri> signedMediaUri(int itemId) async {
    final j = await _send('GET', '/media/$itemId/url');
    final path = (j as Map<String, dynamic>)['stream'] as String?;
    if (path == null || path.isEmpty) {
      throw ApiException(500, 'The server did not return a signed stream link.');
    }
    return Uri.parse(path.startsWith('http') ? path : '$baseUrl$path');
  }

  /// One-shot media reachability check for Settings → Playback diagnostics.
  /// Asks for the first 4 KB only, so it costs nothing on mobile data.
  Future<String> probeMedia(int itemId, {int bytes = 4096}) async {
    final watch = Stopwatch()..start();
    final lastByte = bytes - 1;
    try {
      final res = await _client
          .get(
            streamUri(itemId),
            headers: {...mediaHeaders, 'Range': 'bytes=0-$lastByte'},
          )
          .timeout(const Duration(seconds: 20));
      watch.stop();
      return 'HTTP ${res.statusCode} · ${res.bodyBytes.length} B · '
          '${watch.elapsedMilliseconds} ms';
    } on Exception catch (e) {
      watch.stop();
      return 'FAILED after ${watch.elapsedMilliseconds} ms · $e';
    }
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final request = http.Request(method, _uri(path, query))
      ..headers.addAll(_jsonHeaders);
    if (body != null) request.body = jsonEncode(body);

    http.Response response;
    try {
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed);
    } on SocketException catch (e) {
      throw ApiException(0, 'Network unreachable: ${e.message}');
    } on HttpException catch (e) {
      throw ApiException(0, 'Network error: ${e.message}');
    } on Exception catch (e) {
      // Timeouts, TLS failures and closed sockets all land here; keep the reason
      // instead of a bare "Request failed", which tells nobody anything.
      throw ApiException(0, 'Request failed: $e');
    }

    final raw = response.body;
    dynamic decoded;
    if (raw.isNotEmpty) {
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        decoded = null;
      }
    }

    if (response.statusCode >= 400) {
      throw ApiException(response.statusCode, _detail(decoded) ?? response.reasonPhrase ?? 'Request failed');
    }
    return decoded;
  }

  /// FastAPI says either `{"detail": "..."}` or a validation array.
  String? _detail(dynamic decoded) {
    if (decoded is! Map) return null;
    final detail = decoded['detail'];
    if (detail is String) return detail;
    if (detail is List && detail.isNotEmpty) {
      final first = detail.first;
      if (first is Map && first['msg'] is String) return first['msg'] as String;
    }
    return null;
  }

  // ---------------------------------------------------------------- auth

  Future<({String token, User user})> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final j = await _send(
      'POST',
      '/auth/register',
      body: {'name': name.trim(), 'email': email.trim(), 'password': password},
    );
    return _authResult(j);
  }

  Future<({String token, User user})> login({
    required String email,
    required String password,
  }) async {
    final j = await _send(
      'POST',
      '/auth/login',
      body: {'email': email.trim(), 'password': password},
    );
    return _authResult(j);
  }

  ({String token, User user}) _authResult(dynamic j) {
    final map = j as Map<String, dynamic>;
    final t = map['access_token'] as String?;
    final u = map['user'];
    if (t == null || u is! Map<String, dynamic>) {
      throw ApiException(500, 'The server sent an unexpected sign-in response.');
    }
    return (token: t, user: User.fromJson(u));
  }

  Future<User> me() async {
    final j = await _send('GET', '/auth/me');
    return User.fromJson(j as Map<String, dynamic>);
  }

  // ------------------------------------------------------------- catalog

  Future<List<Series>> series() async {
    final j = await _send('GET', '/catalog/series');
    return (j as List<dynamic>)
        .map((e) => Series.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<SeriesDetail> seriesDetail(int id) async {
    final j = await _send('GET', '/catalog/series/$id');
    return SeriesDetail.fromJson(j as Map<String, dynamic>);
  }

  /// Every book (kanda/parva) in series order — Home shows "each series, its
  /// books", which would otherwise be one request per series.
  Future<List<Book>> books() async {
    final j = await _send('GET', '/catalog/books');
    return (j as List<dynamic>)
        .map((e) => Book.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Item> item(int id) async {
    final j = await _send('GET', '/catalog/items/$id');
    return Item.fromJson(j as Map<String, dynamic>);
  }

  // ------------------------------------------------------------ progress

  Future<List<Resume>> resume() async {
    final j = await _send('GET', '/progress');
    return (j as List<dynamic>)
        .map((e) => Resume.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// What to play next, decided by the server: the resume point of each series
  /// in progress, or — when the chapter just finished — the next chapter, at
  /// zero, flagged `up_next`. Not the same list as [resume], which is every row
  /// including finished ones.
  Future<List<Resume>> resumeContinue() async {
    final j = await _send('GET', '/progress/continue');
    return (j as List<dynamic>)
        .map((e) => Resume.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> putProgress(
    int itemId,
    double positionS, {
    bool finished = false,
    bool rewind = false,
  }) async {
    await _send(
      'PUT',
      '/progress/$itemId',
      body: {
        'position_s': positionS.isNegative ? 0 : positionS,
        'finished': finished,
        'rewind': rewind,
      },
    );
  }

  Future<void> clearProgress(int itemId) async {
    await _send('DELETE', '/progress/$itemId');
  }

  /// Google Play requires account deletion from inside the app. The server
  /// removes the user and every row that points at them.
  Future<void> deleteAccount() async {
    await _send('DELETE', '/auth/me');
  }

  // ------------------------------------------------------------ requests

  Future<List<MyRequest>> myRequests() async {
    final j = await _send('GET', '/requests/mine');
    return (j as List<dynamic>)
        .map((e) => MyRequest.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<MyRequest> createRequest({required String title, String? notes}) async {
    final j = await _send(
      'POST',
      '/requests',
      body: {'title': title.trim(), 'notes': (notes ?? '').trim()},
    );
    return MyRequest.fromJson(j as Map<String, dynamic>);
  }
}
