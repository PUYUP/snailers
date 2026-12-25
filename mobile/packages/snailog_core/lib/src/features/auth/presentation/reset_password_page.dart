import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/router.dart';
import '../application/auth_controller.dart';
import 'auth_ui.dart';

enum _Step { email, code, newPassword }

/// Forgot password: email -> emailed code -> new password -> signed in.
///
/// The server keeps the flow for a few minutes and allows a few wrong codes; after that
/// the user requests a new code from here.
class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key});

  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  _Step _step = _Step.email;
  bool _busy = false;
  String? _message;
  bool _isError = false;

  AuthController get _controller => ref.read(authControllerProvider.notifier);

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    switch (_step) {
      case _Step.email:
        await _sendCode();
      case _Step.code:
        await _run(
          () => _controller.confirmPasswordResetCode(_code.text),
          onSuccess: () => _step = _Step.newPassword,
        );
      case _Step.newPassword:
        if (await _run(() => _controller.resetPassword(_password.text))) _finish();
    }
  }

  Future<bool> _sendCode() {
    return _run(
      () => _controller.requestPasswordReset(_email.text.trim()),
      onSuccess: () {
        _code.clear();
        _password.clear();
        _confirmation.clear();
        _step = _Step.code;
      },
      success: _step == _Step.email ? null : 'A new code is on its way.',
    );
  }

  /// Signed in: the router leaves this page by itself. Otherwise sign in manually.
  void _finish() {
    if (!mounted || ref.read(authControllerProvider).value != AuthStatus.signedOut) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Password changed. Sign in with your new password.')),
    );
    context.go(Routes.signIn);
  }

  /// Runs [action] showing progress, then its error or [success] message.
  /// Returns whether it succeeded (and the page is still shown).
  Future<bool> _run(
    Future<String?> Function() action, {
    VoidCallback? onSuccess,
    String? success,
  }) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final error = await action();
    if (!mounted) return false;
    setState(() {
      _busy = false;
      _isError = error != null;
      _message = error ?? success;
      if (error == null) onSuccess?.call();
    });
    return error == null;
  }

  void _useDifferentEmail() => setState(() {
    _message = null;
    _step = _Step.email;
  });

  @override
  Widget build(BuildContext context) {
    final (title, lead, action) = switch (_step) {
      _Step.email => (
        'Reset password',
        "Enter your account's email and we'll send you a code.",
        'Send code',
      ),
      _Step.code => (
        'Check your inbox',
        'If an account exists for ${_email.text.trim()}, we sent it a code. '
            'It expires in a few minutes.',
        'Continue',
      ),
      _Step.newPassword => (
        'New password',
        'Choose a password you have not used here before.',
        'Save password',
      ),
    };
    return AuthScaffold(
      title: title,
      lead: lead,
      children: [
        Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: switch (_step) {
                _Step.email => [
                  TextFormField(
                    key: const Key('email'),
                    controller: _email,
                    decoration: const InputDecoration(labelText: 'Email'),
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    autofillHints: const [AutofillHints.email],
                    autofocus: true,
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) =>
                        (v == null || !v.contains('@')) ? 'Enter a valid email address' : null,
                  ),
                ],
                _Step.code => [
                  CodeField(
                    key: const Key('code'),
                    controller: _code,
                    autofocus: true,
                    onSubmitted: (_) => _submit(),
                    validator: CodeField.validateComplete,
                  ),
                ],
                _Step.newPassword => [
                  // Hidden username so password managers save the new password correctly.
                  Offstage(
                    child: TextField(
                      controller: _email,
                      autofillHints: const [AutofillHints.username],
                    ),
                  ),
                  PasswordField(
                    key: const Key('password'),
                    controller: _password,
                    label: 'New password',
                    autofillHints: const [AutofillHints.newPassword],
                    textInputAction: TextInputAction.next,
                    autofocus: true,
                    validator: (v) =>
                        (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
                  ),
                  const SizedBox(height: 24),
                  PasswordField(
                    key: const Key('password-confirmation'),
                    controller: _confirmation,
                    label: 'Confirm new password',
                    autofillHints: const [AutofillHints.newPassword],
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) => (v == null || v.isEmpty)
                        ? 'Enter the password again'
                        : v != _password.text
                        ? "Passwords don't match"
                        : null,
                  ),
                ],
              },
            ),
          ),
        ),
        if (_message case final message?) FormMessage(message, isError: _isError),
        const SizedBox(height: 40),
        PrimaryButton(label: action, busy: _busy, onPressed: _submit),
        if (_step == _Step.email) ...[
          const SizedBox(height: 24),
          AuthLink(
            action: 'Back to sign in',
            onPressed: _busy ? null : () => context.go(Routes.signIn),
          ),
        ] else ...[
          const SizedBox(height: 24),
          ResendCodeLink(
            // Keyed so the countdown survives messages appearing above it.
            key: const ValueKey('resend-code'),
            prompt: _step == _Step.code ? "Didn't get it?" : null,
            enabled: !_busy,
            onResend: _sendCode,
          ),
          AuthLink(action: 'Use a different email', onPressed: _busy ? null : _useDifferentEmail),
        ],
      ],
    );
  }
}
