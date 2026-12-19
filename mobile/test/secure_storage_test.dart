import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sravanam/app_state.dart';
import 'package:sravanam/models.dart';
import 'package:sravanam/token_store.dart';

/// THREAT_MODEL S-03 / G-11: tokens and the cached account live in the
/// Keystore-backed store, never in SharedPreferences.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the cached account is valid JSON in secure storage, even with quotes', () async {
    SharedPreferences.setMockInitialValues({});
    final store = MemoryTokenStore();
    final state = AppState(store: store);
    state.user = const User(
      id: 7,
      name: r'Ravi "Babu" \ Rao',
      email: 'ravi@example.org',
      isAdmin: false,
    );
    await state.persistUser();

    final raw = store.values[SecureKeys.user]!;
    final back = User.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    expect(back.name, r'Ravi "Babu" \ Rao');
    expect(back.email, 'ravi@example.org');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty, reason: 'nothing about the account in plain prefs');
    state.dispose();
  });

  test('sign-out wipes every secret, including any v1.8.9 leftovers', () async {
    SharedPreferences.setMockInitialValues({
      'auth.token': 'legacy',
      'auth.user': '{}',
      'pref.theme': 'light',
    });
    final store = MemoryTokenStore({
      SecureKeys.access: 'a',
      SecureKeys.refresh: 'r',
      SecureKeys.accessExp: '1',
      SecureKeys.user: '{}',
    });
    final state = AppState(store: store);
    await state.signOut();

    expect(store.values, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth.token'), isNull);
    expect(prefs.getString('auth.user'), isNull);
    expect(prefs.getString('pref.theme'), 'light', reason: 'preferences are not secrets');
    state.dispose();
  });
}
