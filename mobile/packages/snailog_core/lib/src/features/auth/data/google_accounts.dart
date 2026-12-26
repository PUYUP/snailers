import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../config/app_config.dart';

/// The Google accounts on this phone: asks which one, and brings back Google's word for it.
class GoogleAccounts {
  GoogleAccounts({this.clientId = AppConfig.googleClientId});

  /// The "Web application" OAuth client: our server only takes tokens made out to it.
  final String clientId;

  /// Only the Android app is known to Google so far, and only when built with a client ID.
  bool get canSignIn =>
      clientId.isNotEmpty && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void>? _ready;

  Future<void> _initialize() =>
      _ready ??= GoogleSignIn.instance.initialize(serverClientId: clientId);

  /// An ID token of the account they pick; null when they change their mind.
  Future<String?> pick() async {
    await _initialize();
    try {
      return (await GoogleSignIn.instance.authenticate()).authentication.idToken;
    } on GoogleSignInException catch (error) {
      debugPrint('Google sign-in: ${error.code.name} ${error.description ?? ''}');
      if (changedTheirMind(error)) return null;
      rethrow;
    }
  }

  /// Android says "canceled" too when Google refuses after they picked an account, for
  /// example because it doesn't know the app's signing key; that isn't for us to hide.
  @visibleForTesting
  static bool changedTheirMind(GoogleSignInException error) =>
      error.code == GoogleSignInExceptionCode.canceled &&
      !(error.description ?? '').contains('reauth failed');

  /// So that the next time asks which account again.
  Future<void> forget() async {
    if (!canSignIn) return;
    try {
      await _initialize();
      await GoogleSignIn.instance.signOut();
    } on Object {
      // Nothing of ours depends on it.
    }
  }
}
