import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sravanam/api.dart';
import 'package:sravanam/app_state.dart';
import 'package:sravanam/strings.dart';
import 'package:sravanam/token_store.dart';

/// A fake server: `old` is expired, `/auth/refresh` with `r1` rotates to
/// `new`/`r2`, and replaying `r1` is reuse (401) — exactly like the real one.
class FakeServer {
  FakeServer({this.refreshDelay = const Duration(milliseconds: 30)});

  final Duration refreshDelay;
  int refreshCalls = 0;
  final List<String> log = [];
  final Set<String> burnt = {};
  bool refreshRefused = false;
  bool offline = false;
  int rotation = 0;

  late final MockClient client = MockClient(handle);

  Future<http.Response> handle(http.Request req) async {
    if (offline) throw const SocketException('no route to host');
    final auth = req.headers['Authorization'];
    if (req.url.path == '/auth/refresh') {
      refreshCalls++;
      final presented = (jsonDecode(req.body) as Map<String, dynamic>)['refresh_token'] as String;
      log.add('refresh $presented');
      await Future<void>.delayed(refreshDelay);
      if (refreshRefused || burnt.contains(presented)) {
        return http.Response('{"detail":"Session ended"}', 401);
      }
      burnt.add(presented);
      rotation++;
      return http.Response(
        jsonEncode({
          'access_token': 'new$rotation',
          'refresh_token': 'r${rotation + 1}',
          'expires_in': 900,
          'token_type': 'bearer',
        }),
        200,
      );
    }
    log.add('${req.method} ${req.url.path} $auth');
    if (auth == null || !auth.startsWith('Bearer new')) {
      return http.Response('{"detail":"Invalid token"}', 401);
    }
    if (req.url.path == '/auth/me') {
      return http.Response(
        '{"id":1,"name":"Amma","email":"amma@example.org","is_admin":false,'
        '"created_at":"2026-01-01T00:00:00Z","email_verified":true}',
        200,
      );
    }
    return http.Response('[]', 200);
  }
}

Api _api(FakeServer server, {DateTime Function()? clock, Duration left = const Duration(minutes: 10)}) {
  final now = clock ?? DateTime.now;
  return Api(client: server.client, clock: now)
    ..restorePair(TokenPair(access: 'old', refresh: 'r1', accessExpiresAt: now().add(left)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('single-flight: two parallel 401s make exactly one /auth/refresh call', () async {
    final server = FakeServer();
    final api = _api(server);

    final results = await Future.wait([api.series(), api.books(), api.resume()]);

    expect(results, hasLength(3));
    expect(server.refreshCalls, 1, reason: 'a second refresh would replay r1 and kill the session');
    expect(api.token, 'new1');
    expect(api.refreshToken, 'r2');
  });

  test('a 401 that lands after another call already rotated just retries', () async {
    final server = FakeServer(refreshDelay: Duration.zero);
    final release = Completer<void>();
    var refreshes = 0;
    final client = MockClient((req) async {
      if (req.url.path == '/auth/refresh') {
        refreshes++;
        return server.handle(req);
      }
      // The slow request was sent with the old token and answers late.
      if (req.url.path == '/catalog/series' && req.headers['Authorization'] == 'Bearer old') {
        await release.future;
        return http.Response('{"detail":"Invalid token"}', 401);
      }
      return server.handle(req);
    });
    final api = Api(client: client)
      ..restorePair(TokenPair(
        access: 'old',
        refresh: 'r1',
        accessExpiresAt: DateTime.now().add(const Duration(minutes: 10)),
      ));

    final slow = api.series();
    await api.books(); // 401 -> the one refresh -> retried with new1
    expect(refreshes, 1);
    release.complete();
    await slow; // its late 401 retries with new1; no second refresh
    expect(refreshes, 1);
    expect(server.burnt, {'r1'});
  });

  test('refreshes proactively when less than 60 s are left', () async {
    final server = FakeServer(refreshDelay: Duration.zero);
    final api = _api(server, left: const Duration(seconds: 30));

    await api.series();

    expect(server.refreshCalls, 1);
    // The request itself never went out with the dying token.
    expect(server.log.where((l) => l.contains('Bearer old')), isEmpty);
  });

  test('the rotated pair is persisted before it is used', () async {
    final server = FakeServer(refreshDelay: Duration.zero);
    final api = _api(server);
    final store = MemoryTokenStore();
    api.persistTokens = (pair) async {
      server.log.add('persist ${pair.refresh}');
      await store.write(SecureKeys.refresh, pair.refresh!);
    };

    await api.series();

    final persistAt = server.log.indexOf('persist r2');
    final usedAt = server.log.indexWhere((l) => l.contains('Bearer new1'));
    expect(persistAt, greaterThanOrEqualTo(0));
    expect(usedAt, greaterThan(persistAt));
    expect(store.values[SecureKeys.refresh], 'r2');
  });

  test('offline during refresh keeps the session (never signed out for a network error)', () async {
    final server = FakeServer()..offline = true;
    final api = _api(server, left: const Duration(seconds: 10));
    var ended = false;
    api.onSessionEnded = () => ended = true;

    await expectLater(api.series(), throwsA(isA<ApiException>().having((e) => e.offline, 'offline', true)));

    expect(ended, isFalse);
    expect(api.refreshToken, 'r1');
  });

  test('login and register send client app2 and a readable device name', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
      expect(req.headers['X-Client'], 'app2');
      return http.Response(
        '{"access_token":"a","refresh_token":"r","expires_in":900,'
        '"user":{"id":1,"name":"A","email":"a@example.org","is_admin":false}}',
        200,
      );
    });
    final api = Api(client: client)..deviceName = 'Xiaomi Redmi Note 12';
    await api.login(email: 'a@example.org', password: 'pw');
    await api.register(name: 'A', email: 'a@example.org', password: 'long enough');
    for (final b in bodies) {
      expect(b['client'], 'app2');
      expect(b['device_name'], 'Xiaomi Redmi Note 12');
    }
    expect(api.refreshToken, 'r');
  });

  test('refresh 401 signs out cleanly with a friendly message', () async {
    SharedPreferences.setMockInitialValues({});
    final server = FakeServer(refreshDelay: Duration.zero)..refreshRefused = true;
    final store = MemoryTokenStore({
      SecureKeys.access: 'old',
      SecureKeys.refresh: 'r1',
      SecureKeys.accessExp: '${DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch}',
      SecureKeys.user: '{"id":1,"name":"Amma","email":"amma@example.org","is_admin":false}',
    });
    final state = AppState(
      store: store,
      api: Api(client: server.client),
      deviceName: () async => 'Test phone',
    );

    await state.boot();
    await pumpEventQueue();

    expect(state.phase, Phase.signedOut);
    expect(state.user, isNull);
    expect(state.api.token, isNull);
    expect(store.values, isEmpty, reason: 'no dead tokens left on the phone');
    expect(state.signedOutReason, 'errSessionEnded');
    expect(const S(Lang.en)(state.signedOutReason!), contains('sign in again'));
    expect(const S(Lang.te)(state.signedOutReason!), isNot(state.signedOutReason));
    expect(server.refreshCalls, 1);
    state.dispose();
  });

  test('friendly messages map server codes, never the raw text', () {
    const en = S(Lang.en);
    expect(ApiException(400, 'raw', code: 'password_breached').friendlyIn(en),
        'This password has leaked on other sites. Please pick a different one.');
    expect(ApiException(429, 'Too Many Requests').friendlyIn(en), contains('wait a minute'));
    expect(ApiException(400, 'raw', code: 'invalid_code').friendlyIn(en), contains('code'));
    expect(ApiException(0, 'SocketException: Failed host lookup').friendlyIn(en),
        isNot(contains('SocketException')));
    expect(ApiException(500, 'Traceback ...').friendlyIn(en), isNot(contains('Traceback')));
    for (final e in [
      ApiException(400, 'x', code: 'password_breached'),
      ApiException(429, 'x'),
      ApiException(400, 'x', code: 'invalid_code'),
      ApiException(0, 'x'),
    ]) {
      expect(e.friendlyIn(const S(Lang.te)), isNot(e.friendlyIn(en)), reason: e.messageKey);
    }
  });
}
