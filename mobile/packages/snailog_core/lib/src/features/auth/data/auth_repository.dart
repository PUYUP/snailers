import 'package:dio/dio.dart';
import 'package:snailog_api/auth.dart' as auth;

import '../../../core/storage/token_storage.dart';
import '../../../i18n/tr.dart';

sealed class AuthOutcome {
  const AuthOutcome();
}

final class SignedIn extends AuthOutcome {
  const SignedIn();
}

final class EmailVerificationRequired extends AuthOutcome {
  const EmailVerificationRequired();
}

/// The password was changed, but the server wants a fresh sign-in.
final class PasswordResetSignInRequired extends AuthOutcome {
  const PasswordResetSignInRequired();
}

final class AuthFailure extends AuthOutcome {
  const AuthFailure(this.message);

  final String message;
}

/// Maps django-allauth headless flows onto app-level outcomes.
///
/// allauth answers with 200 when authenticated (JWT pair in `meta`), or 401 with a
/// list of pending `flows` (e.g. `verify_email`) plus a short-lived session token
/// that must be echoed in `X-Session-Token` to continue that flow.
class AuthRepository {
  AuthRepository(this._api, this._storage);

  final auth.AuthApi _api;
  final TokenStorage _storage;

  /// Session token of an in-progress (not yet authenticated) flow. Kept in memory
  /// only: if the app is killed mid-flow the user simply signs in again.
  String? _pendingSessionToken;

  /// Password reset code the server has already accepted, sent again with the new password.
  String? _resetCode;

  Future<bool> hasSession() async => await _storage.read() != null;

  Future<AuthOutcome> signIn({required String email, required String password}) async {
    final result = await _api.authenticationAccount.postAuthLogin(
      body: auth.Login(email: auth.Email(email), password: auth.Password(password)),
    );
    return switch (result) {
      auth.PostAuthLogin200(:final value) => _authenticated(value.meta),
      auth.PostAuthLogin401(:final value) => _pending(value),
      auth.PostAuthLogin400(:final value) => _failure(value),
      auth.PostAuthLogin409() => AuthFailure(tr('You are already signed in.')),
    };
  }

  /// Signs in with an ID token from Google, made out to [clientId]. Someone new gets an
  /// account; an address that already has one opens that one.
  Future<AuthOutcome> signInWithGoogle({required String idToken, required String clientId}) async {
    final result = await _api.authenticationProviders.postAuthProviderToken(
      body: auth.ProviderToken(
        provider: const auth.ProviderID('google'),
        process: auth.Process.login,
        token: auth.ProviderTokenToken(clientId: auth.ClientID(clientId), idToken: idToken),
      ),
    );
    return switch (result) {
      auth.PostAuthProviderToken200(:final value) => _authenticated(value.meta),
      auth.PostAuthProviderToken401(:final value) => _pending(value),
      auth.PostAuthProviderToken400(:final value) => _failure(value),
      auth.PostAuthProviderToken403() => AuthFailure(tr('Sign up is currently closed.')),
    };
  }

  Future<AuthOutcome> signUp({required String email, required String password}) async {
    final result = await _api.authenticationAccount.postAuthSignup(
      body: auth.Signup(email: auth.Email(email), password: auth.Password(password)),
    );
    return switch (result) {
      auth.PostAuthSignup200(:final value) => _authenticated(value.meta),
      auth.PostAuthSignup401(:final value) => _pending(value),
      auth.PostAuthSignup400(:final value) => _failure(value),
      auth.PostAuthSignup403() => AuthFailure(tr('Sign up is currently closed.')),
      auth.PostAuthSignup409() => AuthFailure(tr('You are already signed in.')),
    };
  }

  Future<AuthOutcome> verifyEmail(String code) async {
    final result = await _api.authenticationAccount.postAuthEmailVerify(
      body: auth.VerifyEmail(key: _normalizeCode(code)),
      options: _pendingFlowOptions(),
    );
    return switch (result) {
      auth.PostAuthEmailVerify200(:final value) => _authenticated(value.meta),
      auth.PostAuthEmailVerify401(:final value) => _pending(value),
      auth.PostAuthEmailVerify400(:final value) => _failure(value),
      auth.PostAuthEmailVerify409() => AuthFailure(
        tr('This verification has expired. Please sign in again.'),
      ),
    };
  }

  /// Returns an error message, or `null` when a new code was sent.
  Future<String?> resendVerificationCode() async {
    final result = await _api.authenticationAccount.postAuthEmailVerifyResend(
      options: _pendingFlowOptions(),
    );
    return switch (result) {
      auth.PostAuthEmailVerifyResend200() => null,
      auth.PostAuthEmailVerifyResend409() => tr(
        'This verification has expired. Please sign in again.',
      ),
      auth.PostAuthEmailVerifyResend429() => tr(
        'Please wait a moment before requesting another code.',
      ),
    };
  }

  /// Emails a password reset code. Returns an error message, or `null` once the request
  /// is accepted. Unknown addresses are accepted too: the server never reveals whether an
  /// account exists (it emails that address a notice instead of a code).
  Future<String?> requestPasswordReset(String email) async {
    final result = await _api.authenticationPasswordReset.postAuthPasswordRequest(
      body: auth.RequestPassword(email: auth.Email(email)),
    );
    _resetCode = null;
    switch (result) {
      case auth.PostAuthPasswordRequest401(:final value):
        // Code-based reset is stateful: this token ties the next steps to this request.
        _pendingSessionToken = value.meta.sessionToken;
        return null;
      case auth.PostAuthPasswordRequest200():
        return null;
      case auth.PostAuthPasswordRequest400(:final value):
        return _errorMessage(value);
    }
  }

  /// Checks the emailed code before asking for a new password. Each wrong code uses up
  /// one of a few attempts, after which a new code must be requested.
  Future<String?> confirmPasswordResetCode(String code) async {
    final key = _normalizeCode(code);
    final result = await _api.authenticationPasswordReset.getAuthPasswordReset(
      xPasswordResetKey: key,
      options: _pendingFlowOptions(),
    );
    switch (result) {
      case auth.GetAuthPasswordReset200():
        _resetCode = key;
        return null;
      case auth.GetAuthPasswordReset400(:final value):
        return _errorMessage(value);
      case auth.GetAuthPasswordReset409():
        return passwordResetExpiredMessage;
    }
  }

  /// Sets the new password using the code accepted by [confirmPasswordResetCode].
  Future<AuthOutcome> resetPassword(String newPassword) async {
    final code = _resetCode;
    if (code == null) return AuthFailure(passwordResetExpiredMessage);
    final result = await _api.authenticationPasswordReset.postAuthPasswordReset(
      body: auth.ResetPassword(key: code, password: auth.Password(newPassword)),
      options: _pendingFlowOptions(),
    );
    return switch (result) {
      auth.PostAuthPasswordReset200(:final value) => _authenticated(value.meta),
      auth.PostAuthPasswordReset401(:final value) => _afterPasswordReset(value),
      auth.PostAuthPasswordReset400(:final value) => _failure(value),
      auth.PostAuthPasswordReset409() => AuthFailure(passwordResetExpiredMessage),
    };
  }

  static String get passwordResetExpiredMessage =>
      tr('This code has expired or was entered wrong too many times. Request a new code.');

  void cancelPendingFlow() {
    _pendingSessionToken = null;
    _resetCode = null;
  }

  /// Ends the server-side session (invalidating the refresh token) and forgets the
  /// local tokens. Local sign-out always succeeds, even offline.
  Future<void> signOut() async {
    final tokens = await _storage.read();
    _pendingSessionToken = null;
    await _storage.clear();
    if (tokens == null) return;
    try {
      await _api.authenticationCurrentSession.deleteAuthSession(
        options: Options(headers: {'Authorization': 'Bearer ${tokens.access}'}),
      );
    } on Object {
      // Best effort: the access token expires on its own shortly.
    }
  }

  Options _pendingFlowOptions() => Options(headers: {'X-Session-Token': ?_pendingSessionToken});

  Future<AuthOutcome> _authenticated(auth.AuthenticationMeta meta) async {
    final access = meta.accessToken;
    final refresh = meta.refreshToken;
    if (access == null || refresh == null) {
      return AuthFailure(tr('The server did not return a session. Please try again.'));
    }
    _pendingSessionToken = null;
    _resetCode = null;
    await _storage.write(AuthTokens(access: access, refresh: refresh));
    return const SignedIn();
  }

  AuthOutcome _pending(auth.AuthenticationResponse response) {
    _pendingSessionToken = response.meta.sessionToken ?? _pendingSessionToken;
    final pending = response.data.flows.where((flow) => flow.isPending != null);
    if (pending.any((flow) => flow.id == auth.FlowId.verifyEmail)) {
      return const EmailVerificationRequired();
    }
    if (pending.isEmpty) {
      return AuthFailure(tr('Incorrect email or password.'));
    }
    // A flow this build does not implement yet (e.g. MFA enabled server-side).
    return AuthFailure(
      tr('Additional verification required ({toJson}). Please update the app.', {
        'toJson': pending.first.id.toJson(),
      }),
    );
  }

  /// Only reached when the server is configured not to sign in after a reset.
  AuthOutcome _afterPasswordReset(auth.AuthenticationResponse response) {
    _resetCode = null;
    final pending = response.data.flows.where((flow) => flow.isPending != null);
    if (pending.any((flow) => flow.id == auth.FlowId.verifyEmail)) return _pending(response);
    _pendingSessionToken = null;
    return const PasswordResetSignInRequired();
  }

  AuthOutcome _failure(auth.ErrorResponse error) => AuthFailure(_errorMessage(error));

  String _errorMessage(auth.ErrorResponse error) {
    final messages = error.errors?.map((e) => e.message).where((m) => m.isNotEmpty) ?? const [];
    return messages.isEmpty ? tr('Something went wrong.') : messages.join('\n');
  }

  String _normalizeCode(String code) => code.trim().toUpperCase();
}
