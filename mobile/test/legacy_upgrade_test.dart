import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sravanam/api.dart';
import 'package:sravanam/app_state.dart';
import 'package:sravanam/token_store.dart';

/// v1.8.9 phones hold a 7-day token in plain SharedPreferences. Installing
/// v1.9.0 over it must keep them signed in with zero taps.
const _legacyUser = '{"id":1,"name":"Amma","email":"amma@example.org","is_admin":false}';

class UpgradeServer {
  bool offline = false;
  bool legacyDead = false;
  int upgradeCalls = 0;
  String? deviceName;

  late final MockClient client = MockClient((req) async {
    if (offline) throw const SocketException('no route to host');
    final auth = req.headers['Authorization'];
    if (req.url.path == '/auth/upgrade') {
      upgradeCalls++;
      deviceName = (jsonDecode(req.body) as Map<String, dynamic>)['device_name'] as String?;
      if (auth != 'Bearer legacy' || legacyDead) {
        return http.Response('{"detail":"Session ended"}', 401);
      }
      return http.Response(
        '{"access_token":"new1","refresh_token":"r1","expires_in":900,"token_type":"bearer"}',
        200,
      );
    }
    if (auth == 'Bearer legacy' && legacyDead) {
      return http.Response('{"detail":"Session ended"}', 401);
    }
    if (req.url.path == '/auth/me') {
      return http.Response(
        '{"id":1,"name":"Amma","email":"amma@example.org","is_admin":false,'
        '"created_at":"2026-01-01T00:00:00Z","email_verified":true}',
        200,
      );
    }
    return http.Response('[]', 200);
  });
}

AppState _state(UpgradeServer server, MemoryTokenStore store) => AppState(
  store: store,
  api: Api(client: server.client),
  deviceName: () async => 'Xiaomi Redmi Note 12',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('legacy token -> /auth/upgrade -> pair in secure storage -> legacy key deleted', () async {
    SharedPreferences.setMockInitialValues({
      'auth.token': 'legacy',
      'auth.user': _legacyUser,
      'pref.lang': 'te',
    });
    final server = UpgradeServer();
    final store = MemoryTokenStore();
    final state = _state(server, store);

    await state.boot();

    expect(state.phase, Phase.signedIn, reason: 'zero taps');
    expect(server.upgradeCalls, 1);
    expect(server.deviceName, 'Xiaomi Redmi Note 12');
    expect(state.api.token, 'new1');
    expect(state.api.refreshToken, 'r1');
    expect(store.values[SecureKeys.refresh], 'r1');
    expect(store.values[SecureKeys.access], 'new1');
    expect(jsonDecode(store.values[SecureKeys.user]!)['email'], 'amma@example.org');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth.token'), isNull, reason: 'the legacy key must be gone');
    expect(prefs.getString('auth.user'), isNull);
    expect(prefs.getString('pref.lang'), 'te');
    // The pair was stored before the legacy copy was removed.
    expect(store.writes.indexOf(SecureKeys.refresh), 0);
    state.dispose();
  });

  test('offline at first launch: stays signed in on the legacy token, retries next launch', () async {
    SharedPreferences.setMockInitialValues({'auth.token': 'legacy', 'auth.user': _legacyUser});
    final server = UpgradeServer()..offline = true;
    final store = MemoryTokenStore();
    final first = _state(server, store);

    await first.boot();

    expect(first.phase, Phase.signedIn, reason: 'never signed out for a network error');
    expect(first.api.token, 'legacy');
    expect(first.user?.name, 'Amma');
    expect(store.values.containsKey(SecureKeys.refresh), isFalse);
    var prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth.token'), 'legacy', reason: 'kept for the retry');
    first.dispose();

    // Next launch, back online.
    server.offline = false;
    final second = _state(server, store);
    await second.boot();

    expect(second.phase, Phase.signedIn);
    expect(second.api.token, 'new1');
    expect(store.values[SecureKeys.refresh], 'r1');
    prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth.token'), isNull);
    second.dispose();
  });

  test('after the upgrade, a relaunch uses the stored pair and never upgrades again', () async {
    SharedPreferences.setMockInitialValues({'auth.token': 'legacy', 'auth.user': _legacyUser});
    final server = UpgradeServer();
    final store = MemoryTokenStore();
    final first = _state(server, store);
    await first.boot();
    first.dispose();

    final second = _state(server, store);
    await second.boot();

    expect(server.upgradeCalls, 1);
    expect(second.api.refreshToken, 'r1');
    second.dispose();
  });

  test('a dead legacy token signs out, as v1.8.9 would have', () async {
    SharedPreferences.setMockInitialValues({'auth.token': 'legacy', 'auth.user': _legacyUser});
    final server = UpgradeServer()..legacyDead = true;
    final store = MemoryTokenStore();
    final state = _state(server, store);

    await state.boot();

    expect(state.phase, Phase.signedOut);
    expect(state.signedOutReason, 'errSessionEnded');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth.token'), isNull);
    expect(store.values, isEmpty);
    state.dispose();
  });
}
