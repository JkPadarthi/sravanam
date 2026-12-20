import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';

// No Flutter imports here: `dart run tool/smoke.dart` uses this file as plain
// Dart. Bilingual text for ApiException lives in strings.dart.

/// Anything the server said, or failed to say, in a form the UI can show.
///
/// [message] is the raw reason (server `detail`, socket error) and belongs in
/// the diagnostics block only. People see [friendlyIn]: one plain sentence in
/// their language, chosen from [code] and [status], never the raw text.
class ApiException implements Exception {
  ApiException(this.status, this.message, {this.code});

  /// 0 means the request never reached the server.
  final int status;
  final String message;

  /// The server's machine-readable `code` (`password_breached`,
  /// `invalid_code`, `verify_email`, ...), or a client-side one
  /// (`session_ended`).
  final String? code;

  bool get unauthorized => status == 401;

  bool get offline => status == 0;

  /// The server wants the email address verified before this action.
  bool get needsVerification => code == 'verify_email';

  /// The refresh token was refused: this phone is signed out.
  bool get sessionEnded => code == 'session_ended';

  /// Key into strings.dart for [friendlyIn].
  String get messageKey {
    switch (code) {
      case 'password_breached':
        return 'errBreached';
      case 'password_too_short':
        return 'shortPassword';
      case 'password_too_long':
        return 'errPasswordLong';
      case 'invalid_code':
        return 'errInvalidCode';
      case 'wrong_password':
        return 'errWrongPassword';
      case 'same_email':
        return 'errSameEmail';
      case 'signup_closed':
        return 'errSignupClosed';
      case 'pending_approval':
        return 'errPending';
      case 'verify_email':
        return 'errVerifyEmail';
      case 'session_ended':
        return 'errSessionEnded';
      case 'turnstile_failed':
        return 'errTryAgain';
    }
    // The one plain-detail 400 the app can hit on purpose (no `code` on it).
    if (status == 400 && message == 'Email already registered') return 'errEmailTaken';
    switch (status) {
      case 0:
        return 'errNetwork';
      case 401:
        return 'errSessionEnded';
      case 403:
        return 'errForbidden';
      case 404:
        return 'errNotFound';
      case 422:
        return 'errCheckFields';
      case 429:
        return 'errRateLimit';
    }
    if (status >= 500) return 'errServer';
    return 'errGeneric';
  }

  @override
  String toString() =>
      'ApiException($status${code == null ? '' : ' $code'}): $message';
}

/// A short access token plus the refresh token that renews it.
///
/// [refresh] is null only for a legacy token (v1.8.9, 7 days, no session):
/// such a phone is upgraded with `POST /auth/upgrade` at the next chance.
class TokenPair {
  const TokenPair({required this.access, this.refresh, this.accessExpiresAt});

  final String access;
  final String? refresh;

  /// On this phone's clock, from `expires_in` — not the JWT's `exp`, so a phone
  /// whose clock is off still refreshes on time.
  final DateTime? accessExpiresAt;

  static TokenPair fromJson(Map<String, dynamic> j, DateTime now) {
    final access = j['access_token'];
    if (access is! String || access.isEmpty) {
      throw ApiException(500, 'The server sent an unexpected sign-in response.');
    }
    final refresh = j['refresh_token'];
    final expiresIn = (j['expires_in'] as num?)?.toInt();
    return TokenPair(
      access: access,
      refresh: refresh is String && refresh.isNotEmpty ? refresh : null,
      accessExpiresAt: expiresIn == null ? null : now.add(Duration(seconds: expiresIn)),
    );
  }
}

/// One signed-in phone, as `GET /auth/sessions` lists it.
class DeviceSession {
  const DeviceSession({
    required this.id,
    required this.deviceName,
    required this.lastUsedAt,
    required this.current,
  });

  final String id;
  final String deviceName;
  final DateTime? lastUsedAt;
  final bool current;

  factory DeviceSession.fromJson(Map<String, dynamic> j) => DeviceSession(
    id: (j['id'] as String?) ?? '',
    deviceName: (j['device_name'] as String?) ?? '',
    lastUsedAt: DateTime.tryParse((j['last_used_at'] as String?) ?? ''),
    current: j['current'] == true,
  );
}

/// Thin, explicit client over the FastAPI surface at `/openapi.json`.
///
/// Routers are mounted at the root (`/catalog/series`, not `/api/catalog/...`).
class Api {
  Api({http.Client? client, DateTime Function()? clock})
    : _client = client ?? http.Client(),
      _now = clock ?? DateTime.now;

  /// Always the single production host; there is nothing to configure.
  /// [baseUrlOverride] exists only for `tool/smoke.dart` and tests.
  String get baseUrl => baseUrlOverride ?? Config.apiBase;

  String? baseUrlOverride;

  final http.Client _client;
  final DateTime Function() _now;

  static const Duration _timeout = Duration(seconds: 25);

  /// Refresh this long before the access token runs out, so a request never
  /// leaves with a token that dies on the way.
  static const Duration refreshMargin = Duration(seconds: 60);

  // ------------------------------------------------------------ the session

  String? _accessValue;
  final List<void Function(String? token)> _tokenListeners = [];

  /// Hears about every change of access token (rotation, sign-in, sign-out):
  /// the native player re-reads its Authorization header from here.
  void addTokenListener(void Function(String? token) listener) =>
      _tokenListeners.add(listener);

  void removeTokenListener(void Function(String? token) listener) =>
      _tokenListeners.remove(listener);

  void _setAccess(String? value) {
    if (_accessValue == value) return;
    _accessValue = value;
    for (final l in List.of(_tokenListeners)) {
      l(value);
    }
  }

  String? get token => _accessValue;

  /// Setting a bare token means a legacy (v1.8.9) token: no refresh, no expiry
  /// known. app2 tokens come in through [adoptPair].
  set token(String? value) {
    refreshToken = null;
    accessExpiresAt = null;
    _setAccess(value);
  }

  String? refreshToken;
  DateTime? accessExpiresAt;

  /// True for a v1.8.9 token that still needs `POST /auth/upgrade`.
  bool get isLegacy => token != null && refreshToken == null;

  /// Sent as `device_name` on sign-in, so "Phones signed in" reads like a phone.
  String deviceName = 'Android phone';

  /// The app's language, 'te' or 'en' (AppState keeps it current). Sent on
  /// sign-in, sign-up and the legacy upgrade so the server mails this account
  /// in it; null sends nothing and the server keeps what it had.
  String? lang;

  /// Called with every new pair BEFORE it is used. The old refresh token is
  /// already dead on the server once rotation answers; if the app died with
  /// only the old one on disk, the next launch would replay it, trip reuse
  /// detection and sign the user out.
  Future<void> Function(TokenPair pair)? persistTokens;

  /// Called once when the server refuses the refresh token (signed out on
  /// another phone, password reset, reuse detected).
  void Function()? onSessionEnded;

  /// The last raw failure, for Settings → diagnostics. Never shown as an error.
  String? lastError;

  /// The one refresh in flight, if any. Everything that needs a fresh token
  /// awaits this same future: two refreshes with the same refresh token would
  /// look like a stolen token to the server and end the session.
  Future<void>? _refreshing;

  /// Number of `/auth/refresh` calls made — read by tests and diagnostics.
  int refreshCount = 0;

  /// Persist, then use. See [persistTokens].
  Future<void> adoptPair(TokenPair pair) async {
    final persist = persistTokens;
    if (persist != null) {
      try {
        await persist(pair);
      } on Object catch (e) {
        // Still use it: refusing would sign the user out right now, which is
        // worse than the small chance of a replay after a crash.
        lastError = 'Could not save the session: $e';
      }
    }
    refreshToken = pair.refresh;
    accessExpiresAt = pair.accessExpiresAt;
    _setAccess(pair.access);
  }

  /// Restores a pair read back from secure storage (already persisted).
  void restorePair(TokenPair pair) {
    refreshToken = pair.refresh;
    accessExpiresAt = pair.accessExpiresAt;
    _setAccess(pair.access);
  }

  void clearSession() {
    refreshToken = null;
    accessExpiresAt = null;
    _setAccess(null);
  }

  bool get _expiringSoon {
    final exp = accessExpiresAt;
    return refreshToken != null &&
        exp != null &&
        exp.difference(_now()) < refreshMargin;
  }

  /// Single-flight refresh: concurrent callers share one `/auth/refresh`.
  Future<void> refreshSession() {
    final running = _refreshing;
    if (running != null) return running;
    final next = _doRefresh().whenComplete(() => _refreshing = null);
    _refreshing = next;
    return next;
  }

  Future<void> _doRefresh() async {
    final presented = refreshToken;
    if (presented == null) {
      throw ApiException(401, 'No refresh token', code: 'session_ended');
    }
    refreshCount++;
    http.Response res;
    try {
      res = await _client
          .post(
            _uri('/auth/refresh'),
            headers: _baseHeaders,
            body: jsonEncode({'refresh_token': presented}),
          )
          .timeout(_timeout);
    } on Exception catch (e) {
      // Offline is not signed out: the pair stays, the next call tries again.
      lastError = 'Refresh failed: $e';
      throw ApiException(0, 'Refresh failed: $e');
    }
    final decoded = _decodeBody(res.body);
    if (res.statusCode == 401 || res.statusCode == 400 || res.statusCode == 422) {
      lastError = 'Refresh refused (${res.statusCode})';
      // Only if nobody adopted a newer pair meanwhile (a sign-in on this
      // screen while the refresh was in flight).
      if (refreshToken == presented) {
        clearSession();
        onSessionEnded?.call();
      }
      throw ApiException(401, 'Session ended', code: 'session_ended');
    }
    if (res.statusCode >= 400) {
      throw ApiException(res.statusCode, _detail(decoded) ?? 'Refresh failed', code: _code(decoded));
    }
    if (decoded is! Map<String, dynamic>) {
      throw ApiException(500, 'The server sent an unexpected refresh response.');
    }
    await adoptPair(TokenPair.fromJson(decoded, _now()));
  }

  /// For requests made outside [_send] — downloads and the native player —
  /// that came back 401 with [usedAuthorization] (`Bearer …`). Refreshes only
  /// if that is still the current token; if another caller already rotated
  /// it, the fresh one is already in place. Throws if the session is over.
  Future<void> recoverFromUnauthorized(String? usedAuthorization) async {
    if (refreshToken == null) {
      throw ApiException(401, 'Session ended', code: 'session_ended');
    }
    final current = token == null ? null : 'Bearer $token';
    if (usedAuthorization == null || usedAuthorization == current) {
      await refreshSession();
    }
  }

  /// Refreshes first if the access token is about to run out. A network
  /// failure here is not fatal: the token may still have a few seconds, and if
  /// not the request itself reports "offline".
  Future<void> ensureFresh() async {
    if (!_expiringSoon) return;
    try {
      await refreshSession();
    } on ApiException catch (e) {
      if (e.offline || e.status == 429 || e.status >= 500) return;
      rethrow;
    }
  }

  // --------------------------------------------------------------- requests

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse('$baseUrl$path');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: {...base.queryParameters, ...query});
  }

  /// `X-Client: app2` on everything: the server reads it on sign-in to hand out
  /// a refresh token instead of a 7-day token, and ignores it elsewhere.
  static const Map<String, String> _baseHeaders = {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'X-Client': 'app2',
  };

  /// Headers a media request needs. ExoPlayer can send these; a browser's
  /// `<audio>` element cannot, which is why the web client uses signed links.
  ///
  /// The User-Agent matters: this host is behind Cloudflare, whose bot
  /// heuristics treat a library's default agent (`ExoPlayerLib/1.5.1`) as a
  /// crawler and answer with a challenge page instead of audio — which is
  /// exactly the shape of the bug: the origin log shows no /media request at
  /// all, while the app reports a source error. A browser agent is the
  /// pragmatic, reversible fix; the request is still authenticated by the
  /// bearer token, and the origin does not care who is asking.
  static const String mediaUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  Map<String, String> get mediaHeaders => {
    if (token != null) 'Authorization': 'Bearer $token',
    'User-Agent': mediaUserAgent,
  };

  /// [mediaHeaders] with a token that has at least [refreshMargin] left.
  Future<Map<String, String>> freshMediaHeaders() async {
    await ensureFresh();
    return mediaHeaders;
  }

  Uri streamUri(int itemId) => _uri('/media/$itemId/stream');

  /// Used for offline downloads: this is the audited endpoint, so the server
  /// records who took a copy of what (DESIGN §9 — light protection, real audit).
  Uri downloadUri(int itemId) => _uri('/media/$itemId/download');

  /// Short-lived signed link for the same stream, no Authorization header.
  ///
  /// `GET /media/{id}/url` returns a relative path with `uid`, `exp` and `sig`
  /// signed by the server, valid for hours (MEDIA_URL_TTL, 6 h today) — far
  /// longer than one chapter, and independent of the 15-minute access token.
  /// See PlaybackService for why playback uses these.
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
      final headers = await freshMediaHeaders();
      final res = await _client
          .get(
            streamUri(itemId),
            headers: {...headers, 'Range': 'bytes=0-$lastByte'},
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

  Future<http.Response> _raw(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    String? bearer,
  }) async {
    final request = http.Request(method, _uri(path, query))
      ..headers.addAll(_baseHeaders);
    if (bearer != null) request.headers['Authorization'] = 'Bearer $bearer';
    if (body != null) request.body = jsonEncode(body);
    try {
      final streamed = await _client.send(request).timeout(_timeout);
      return await http.Response.fromStream(streamed);
    } on SocketException catch (e) {
      throw _offline('Network unreachable: ${e.message}');
    } on HttpException catch (e) {
      throw _offline('Network error: ${e.message}');
    } on Exception catch (e) {
      // Timeouts, TLS failures and closed sockets all land here; keep the reason
      // instead of a bare "Request failed", which tells nobody anything.
      throw _offline('Request failed: $e');
    }
  }

  ApiException _offline(String why) {
    lastError = why;
    return ApiException(0, why);
  }

  /// [auth] false for the sign-in endpoints, which must not carry an old token.
  /// [bearer] overrides the token (the legacy token on `/auth/upgrade`).
  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool auth = true,
    String? bearer,
  }) async {
    if (auth && bearer == null) await ensureFresh();
    final sentWith = bearer ?? (auth ? token : null);
    var response = await _raw(method, path, body: body, query: query, bearer: sentWith);

    // Reactive refresh: one retry, after at most one refresh. If another
    // request already rotated the token while this one was in flight, just
    // retry with the new token — refreshing again would replay a dead one.
    if (response.statusCode == 401 &&
        auth &&
        bearer == null &&
        sentWith != null &&
        refreshToken != null) {
      if (token == sentWith) await refreshSession();
      final now = token;
      if (now != null && now != sentWith) {
        response = await _raw(method, path, body: body, query: query, bearer: now);
      }
    }

    final decoded = _decodeBody(response.body);
    if (response.statusCode >= 400) {
      final e = ApiException(
        response.statusCode,
        _detail(decoded) ?? response.reasonPhrase ?? 'Request failed',
        code: _code(decoded),
      );
      lastError = e.toString();
      throw e;
    }
    return decoded;
  }

  static dynamic _decodeBody(String raw) {
    if (raw.isEmpty) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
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

  /// `code` from an ApiError body; the verification gate says it in `detail`.
  String? _code(dynamic decoded) {
    if (decoded is! Map) return null;
    final code = decoded['code'];
    if (code is String && code.isNotEmpty) return code;
    if (decoded['detail'] == 'verify_email') return 'verify_email';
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
      auth: false,
      body: {
        'name': name.trim(),
        'email': email.trim(),
        'password': password,
        'client': 'app2',
        'device_name': deviceName,
        if (lang != null) 'lang': lang,
      },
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
      auth: false,
      body: {
        'email': email.trim(),
        'password': password,
        'client': 'app2',
        'device_name': deviceName,
        if (lang != null) 'lang': lang,
      },
    );
    return _authResult(j);
  }

  /// Adopts (persists, then uses) the pair from a sign-in response.
  Future<({String token, User user})> _authResult(dynamic j) async {
    if (j is Map<String, dynamic> && j['code'] == 'pending_approval') {
      // A 202 from sign-up while new accounts wait for approval.
      throw ApiException(403, (j['detail'] as String?) ?? 'Pending approval', code: 'pending_approval');
    }
    if (j is! Map<String, dynamic> || j['user'] is! Map<String, dynamic>) {
      throw ApiException(500, 'The server sent an unexpected sign-in response.');
    }
    final pair = TokenPair.fromJson(j, _now());
    await adoptPair(pair);
    return (token: pair.access, user: User.fromJson(j['user'] as Map<String, dynamic>));
  }

  /// Swaps the legacy v1.8.9 token for an app2 pair (server: POST
  /// /auth/upgrade). The pair is persisted before it replaces the legacy token.
  Future<void> upgradeLegacy(String legacyToken) async {
    final j = await _send(
      'POST',
      '/auth/upgrade',
      bearer: legacyToken,
      body: {'device_name': deviceName, if (lang != null) 'lang': lang},
    );
    if (j is! Map<String, dynamic>) {
      throw ApiException(500, 'The server sent an unexpected upgrade response.');
    }
    final pair = TokenPair.fromJson(j, _now());
    if (pair.refresh == null) {
      throw ApiException(500, 'The upgrade response had no refresh token.');
    }
    await adoptPair(pair);
  }

  Future<User> me() async {
    final j = await _send('GET', '/auth/me');
    return User.fromJson(j as Map<String, dynamic>);
  }

  /// Tells the server the app's language ('te' / 'en'), so account mails
  /// (codes, reset links, new-sign-in notices) go out in it.
  Future<void> setLang(String code) async {
    await _send('PATCH', '/auth/me', body: {'lang': code});
  }

  /// Always the same answer, whether or not the address has an account.
  Future<void> requestPasswordReset(String email) async {
    await _send('POST', '/auth/reset/request', auth: false, body: {'email': email.trim()});
  }

  Future<void> requestVerificationCode(String email) async {
    await _send('POST', '/auth/verify/request', auth: false, body: {'email': email.trim()});
  }

  Future<void> confirmVerificationCode(String email, String code) async {
    await _send(
      'POST',
      '/auth/verify/confirm',
      auth: false,
      body: {'email': email.trim(), 'code': code.trim()},
    );
  }

  Future<List<DeviceSession>> sessions() async {
    final j = await _send('GET', '/auth/sessions');
    return (j as List<dynamic>)
        .map((e) => DeviceSession.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> signOutDevice(String sessionId) async {
    await _send('DELETE', '/auth/sessions/${Uri.encodeComponent(sessionId)}');
  }

  Future<void> logoutAll() async {
    await _send('POST', '/auth/logout-all');
  }

  /// The server keeps this phone's session and ends every other one. A legacy
  /// caller's own token is cut off too; the server hands back a new one, which
  /// is returned here (null for app2 sessions).
  Future<String?> changePassword({required String current, required String next}) async {
    final j = await _send('POST', '/auth/password', body: {'current': current, 'new': next});
    final fresh = j is Map<String, dynamic> ? j['access_token'] : null;
    return fresh is String && fresh.isNotEmpty ? fresh : null;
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
