import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../data/auth_repository.dart';
import '../data/google_accounts.dart';
import '../../live/application/live_outbox.dart';
import '../../home/first_steps.dart' show firstStepsProvider;
import '../../notifications/application/push_service.dart';
import '../../pro/pro_status.dart';
import '../../sound/sound_recorder.dart';
import '../../../i18n/tr.dart';

enum AuthStatus { signedOut, verifyingEmail, signedIn }

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(authApiProvider), ref.watch(tokenStorageProvider)),
);

final googleAccountsProvider = Provider<GoogleAccounts>((ref) => GoogleAccounts());

final authControllerProvider = AsyncNotifierProvider<AuthController, AuthStatus>(
  AuthController.new,
);

/// Single source of truth for "who is signed in". The router redirects on it.
///
/// Actions return a user-facing error message, or `null` on success.
class AuthController extends AsyncNotifier<AuthStatus> {
  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  Future<AuthStatus> build() async =>
      await _repository.hasSession() ? AuthStatus.signedIn : AuthStatus.signedOut;

  Future<String?> signIn(String email, String password) =>
      _run(() => _repository.signIn(email: email, password: password));

  Future<String?> continueWithGoogle() async {
    final google = ref.read(googleAccountsProvider);
    final String? token;
    try {
      token = await google.pick();
    } on Object {
      return tr('Google didn’t answer. Try again, or use your email address.');
    }
    if (token == null) return null; // they changed their mind
    return _run(() => _repository.signInWithGoogle(idToken: token!, clientId: google.clientId));
  }

  Future<String?> signUp(String email, String password) =>
      _run(() => _repository.signUp(email: email, password: password));

  Future<String?> verifyEmail(String code) => _run(() => _repository.verifyEmail(code));

  Future<String?> resendVerificationCode() => _network(_repository.resendVerificationCode);

  Future<String?> requestPasswordReset(String email) =>
      _network(() => _repository.requestPasswordReset(email));

  Future<String?> confirmPasswordResetCode(String code) =>
      _network(() => _repository.confirmPasswordResetCode(code));

  /// On success the user is signed in, unless the server asks for a fresh sign-in, in
  /// which case the status stays [AuthStatus.signedOut].
  Future<String?> resetPassword(String newPassword) =>
      _run(() => _repository.resetPassword(newPassword));

  void cancelVerification() {
    _repository.cancelPendingFlow();
    state = const AsyncData(AuthStatus.signedOut);
  }

  Future<void> signOut() async {
    await ref.read(pushServiceProvider).stop(); // while the session still works
    await ref.read(soundRecorderProvider.notifier).stop();
    await ref.read(liveOutboxProvider.notifier).signedOut();
    await _repository.signOut();
    await ref.read(googleAccountsProvider).forget();
    ref.read(firstStepsProvider.notifier).forget(); // the next one here starts anew
    ref.read(proProvider.notifier).forget();
    state = const AsyncData(AuthStatus.signedOut);
  }

  /// Called by the network layer when the refresh token is rejected.
  void sessionExpired() => state = const AsyncData(AuthStatus.signedOut);

  Future<String?> _run(Future<AuthOutcome> Function() action) async {
    try {
      switch (await action()) {
        case SignedIn():
          state = const AsyncData(AuthStatus.signedIn);
          return null;
        case EmailVerificationRequired():
          state = const AsyncData(AuthStatus.verifyingEmail);
          return null;
        case PasswordResetSignInRequired():
          state = const AsyncData(AuthStatus.signedOut);
          return null;
        case AuthFailure(:final message):
          return message;
      }
    } on DioException catch (e) {
      return describeNetworkError(e);
    }
  }

  Future<String?> _network(Future<String?> Function() action) async {
    try {
      return await action();
    } on DioException catch (e) {
      return describeNetworkError(e);
    }
  }
}

String describeNetworkError(DioException e) => switch (e.type) {
  DioExceptionType.connectionTimeout ||
  DioExceptionType.sendTimeout ||
  DioExceptionType.receiveTimeout => tr('The server is taking too long to respond.'),
  DioExceptionType.connectionError => tr('No connection. Check your internet and try again.'),
  // Cut off halfway: the network changed, or the phone just lost it.
  DioExceptionType.unknown when e.response == null => tr(
    'No connection. Check your internet and try again.',
  ),
  _ when e.response?.statusCode == 429 => tr(
    'Too many attempts. Please wait a moment and try again.',
  ),
  _ => tr('Something went wrong ({x}).', {'x': e.response?.statusCode ?? e.type.name}),
};
