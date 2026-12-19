import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where secrets live: the access token, the refresh token, its expiry and the
/// cached account JSON. Theme, language, sort and the queue snapshot are not
/// secrets and stay in SharedPreferences.
///
/// An interface so tests (and the session logic) never need the platform
/// plugin; production uses [SecureTokenStore].
abstract class TokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Keys, in one place so nothing writes a token under a stray name.
class SecureKeys {
  const SecureKeys._();

  static const String access = 'auth.access';
  static const String refresh = 'auth.refresh';

  /// Access-token expiry, epoch milliseconds on this phone's clock.
  static const String accessExp = 'auth.access_exp';
  static const String user = 'auth.user';

  static const List<String> all = [access, refresh, accessExp, user];
}

/// Android Keystore-backed storage (flutter_secure_storage). Values are
/// encrypted with a key that never leaves the Keystore, and the app has
/// `allowBackup="false"` plus data-extraction rules, so they do not travel in a
/// cloud backup or a device-to-device transfer either.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on PlatformException {
      // A Keystore key that cannot decrypt (OS restore, vendor bug) reads as
      // "nothing stored": the user signs in once instead of the app crashing.
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on PlatformException {
      // Already unreadable is as good as deleted.
    } on MissingPluginException {
      // Tests and other platforms.
    }
  }
}

/// In-memory store for tests and for platforms without a Keystore.
class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;

  /// Every write, in order — tests assert "persisted before used".
  final List<String> writes = [];

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    writes.add(key);
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}
