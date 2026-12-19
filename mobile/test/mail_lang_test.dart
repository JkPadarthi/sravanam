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

/// Account mails go out in the app's language: the app reports it on sign-in,
/// sign-up and the legacy upgrade, and with `PATCH /auth/me` when it changes.

const _user = '{"id":1,"name":"Amma","email":"amma@example.org","is_admin":false,'
    '"created_at":"2026-01-01T00:00:00Z"}';

class LangServer {
  /// The `lang` /auth/me reports (null = never reported).
  String? serverLang;
  bool patchFails = false;
  bool offline = false;
  final List<String> calls = [];
  final Map<String, Map<String, dynamic>> bodies = {};

  late final MockClient client = MockClient((req) async {
    final call = '${req.method} ${req.url.path}';
    calls.add(call);
    if (req.body.isNotEmpty) bodies[call] = jsonDecode(req.body) as Map<String, dynamic>;
    if (offline && req.method == 'PATCH') throw const SocketException('no route to host');
    switch (call) {
      case 'POST /auth/login':
      case 'POST /auth/register':
        return http.Response(
          '{"access_token":"a1","refresh_token":"r1","expires_in":900,"user":$_user}',
          200,
        );
      case 'POST /auth/upgrade':
        return http.Response(
          '{"access_token":"a1","refresh_token":"r1","expires_in":900,"token_type":"bearer"}',
          200,
        );
      case 'GET /auth/me':
        final me = jsonDecode(_user) as Map<String, dynamic>
          ..['email_verified'] = true
          ..['lang'] = serverLang;
        return http.Response(jsonEncode(me), 200);
      case 'PATCH /auth/me':
        if (patchFails) return http.Response('{"detail":"boom"}', 500);
        serverLang = (jsonDecode(req.body) as Map<String, dynamic>)['lang'] as String?;
        final account = jsonDecode(_user) as Map<String, dynamic>;
        return http.Response(jsonEncode({...account, 'lang': serverLang}), 200);
    }
    return http.Response('[]', 200);
  });

  int get patches => calls.where((c) => c == 'PATCH /auth/me').length;
}

MemoryTokenStore _signedInStore() => MemoryTokenStore({
  SecureKeys.access: 'a0',
  SecureKeys.refresh: 'r0',
  SecureKeys.accessExp:
      '${DateTime.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch}',
  SecureKeys.user: _user,
});

AppState _state(LangServer server, MemoryTokenStore store) => AppState(
  store: store,
  api: Api(client: server.client),
  deviceName: () async => 'Test phone',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Api sends lang', () {
    test('login and register bodies carry lang', () async {
      final server = LangServer();
      final api = Api(client: server.client)..lang = 'te';
      await api.login(email: 'amma@example.org', password: 'pw');
      await api.register(name: 'Amma', email: 'amma@example.org', password: 'long enough pw');
      expect(server.bodies['POST /auth/login']!['lang'], 'te');
      expect(server.bodies['POST /auth/register']!['lang'], 'te');
    });

    test('the silent legacy upgrade carries lang', () async {
      final server = LangServer();
      final api = Api(client: server.client)..lang = 'en';
      await api.upgradeLegacy('legacy');
      expect(server.bodies['POST /auth/upgrade'], {'device_name': 'Android phone', 'lang': 'en'});
    });

    test('no lang set: the key is left out, not sent as null', () async {
      final server = LangServer();
      await Api(client: server.client).login(email: 'amma@example.org', password: 'pw');
      expect(server.bodies['POST /auth/login']!.containsKey('lang'), isFalse);
    });

    test('setLang is PATCH /auth/me {lang}', () async {
      final server = LangServer();
      final api = Api(client: server.client)..restorePair(const TokenPair(access: 'a0', refresh: 'r0'));
      await api.setLang('te');
      expect(server.calls, ['PATCH /auth/me']);
      expect(server.bodies['PATCH /auth/me'], {'lang': 'te'});
    });
  });

  group('AppState', () {
    test('sign-in sends the language the app is set to', () async {
      SharedPreferences.setMockInitialValues({'pref.lang': 'te'});
      final server = LangServer();
      final state = _state(server, MemoryTokenStore());
      await state.boot();
      expect(state.phase, Phase.signedOut);
      await state.signIn(email: 'amma@example.org', password: 'pw');
      expect(server.bodies['POST /auth/login']!['lang'], 'te');
      expect(server.patches, 0, reason: 'the sign-in itself carried it');
      state.dispose();
    });

    test('setLang while signed in calls PATCH once, without waiting for it', () async {
      SharedPreferences.setMockInitialValues({'pref.lang': 'en'});
      final server = LangServer()..serverLang = 'en';
      final state = _state(server, _signedInStore());
      await state.boot();
      expect(state.phase, Phase.signedIn);
      expect(server.patches, 0, reason: 'server already agrees');

      await state.setLang(Lang.te);
      expect(state.lang, Lang.te, reason: 'the switch never waits for the server');
      await pumpEventQueue();

      expect(server.patches, 1);
      expect(server.bodies['PATCH /auth/me'], {'lang': 'te'});
      expect(server.serverLang, 'te');
      expect(state.api.lang, 'te');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pref.lang'), 'te');
      state.dispose();
    });

    for (final failure in ['500', 'offline']) {
      test('setLang failure ($failure) is swallowed and never signs out', () async {
        SharedPreferences.setMockInitialValues({'pref.lang': 'en'});
        final server = LangServer()..serverLang = 'en';
        final state = _state(server, _signedInStore());
        await state.boot();
        server
          ..patchFails = failure == '500'
          ..offline = failure == 'offline';

        await state.setLang(Lang.te);
        await pumpEventQueue();

        expect(server.patches, 1);
        expect(state.phase, Phase.signedIn);
        expect(state.api.token, isNotNull);
        expect(state.lang, Lang.te);
        expect(state.api.lastError, contains('language'));
        state.dispose();
      });
    }

    test('signed out: setLang stays local', () async {
      SharedPreferences.setMockInitialValues({});
      final server = LangServer();
      final state = _state(server, MemoryTokenStore());
      await state.boot();
      await state.setLang(Lang.te);
      await pumpEventQueue();
      expect(server.patches, 0);
      expect(state.api.lang, 'te', reason: 'the next sign-in carries it');
      state.dispose();
    });

    test('next app start retries when the server disagrees', () async {
      SharedPreferences.setMockInitialValues({'pref.lang': 'te'});
      final server = LangServer()..serverLang = 'en';
      final state = _state(server, _signedInStore());
      await state.boot();
      await pumpEventQueue();
      expect(server.patches, 1);
      expect(server.serverLang, 'te');
      expect(state.user?.lang, 'te');
      state.dispose();

      // Agreed now: the following launch sends nothing.
      final again = _state(server, _signedInStore());
      await again.boot();
      await pumpEventQueue();
      expect(server.patches, 1);
      again.dispose();
    });

    test('never reported (server null) is reported at start', () async {
      SharedPreferences.setMockInitialValues({});
      final server = LangServer();
      final state = _state(server, _signedInStore());
      await state.boot();
      await pumpEventQueue();
      expect(server.bodies['PATCH /auth/me'], {'lang': 'en'});
      state.dispose();
    });
  });
}
