import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AuthTokens {
  const AuthTokens({required this.access, required this.refresh});

  final String access;
  final String refresh;
}

/// Persists the JWT pair in the platform keychain/keystore, with an in-memory
/// cache so the hot path (every API request) never hits platform channels.
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // Also behind the lock screen, for when news arrives there.
            iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
          );

  static const _accessKey = 'auth.access_token';
  static const _refreshKey = 'auth.refresh_token';

  /// What an iPhone says that's locked (`errSecInteractionNotAllowed`).
  static const _locked = -25308;

  final FlutterSecureStorage _storage;
  AuthTokens? _cached;
  bool _loaded = false;

  Future<AuthTokens?> read() async {
    if (_loaded) return _cached;
    AuthTokens? kept;
    for (var tries = 1; ; tries++) {
      try {
        final access = await _storage.read(key: _accessKey);
        final refresh = await _storage.read(key: _refreshKey);
        if (access != null && refresh != null) kept = AuthTokens(access: access, refresh: refresh);
        break;
      } on Object catch (error) {
        debugPrint('Kept tokens: $error');
        // They're there, but not before it's unlocked. The next one who asks tries again.
        if (error is PlatformException && error.details == _locked) return _cached;
        if (tries < 3) {
          // A busy keystore has often come round a moment later.
          await Future<void>.delayed(Duration(milliseconds: 250 * tries));
          if (_loaded) return _cached;
          continue;
        }
        // Written with a key this phone doesn't have (any more), as after a backup was put
        // back: nobody can read it. They sign in again, rather than wait for ever.
        await _drop();
        break;
      }
    }
    // Signed in or out while this was read: that counts.
    if (_loaded) return _cached;
    _loaded = true;
    return _cached = kept;
  }

  Future<void> _drop() async {
    try {
      await _storage.delete(key: _accessKey);
      await _storage.delete(key: _refreshKey);
    } on Object catch (error) {
      debugPrint('Kept tokens: $error');
    }
  }

  Future<void> write(AuthTokens tokens) async {
    _cached = tokens;
    _loaded = true;
    try {
      await _storage.write(key: _accessKey, value: tokens.access);
      await _storage.write(key: _refreshKey, value: tokens.refresh);
    } on Object catch (error) {
      // Signed in for as long as the app runs, at least.
      debugPrint('Kept tokens: $error');
    }
  }

  Future<void> clear() async {
    _cached = null;
    _loaded = true;
    await _drop();
  }
}
