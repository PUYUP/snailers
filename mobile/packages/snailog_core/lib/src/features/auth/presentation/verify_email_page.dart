import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/auth_controller.dart';
import 'auth_ui.dart';
import '../../../i18n/tr.dart';

class VerifyEmailPage extends ConsumerStatefulWidget {
  const VerifyEmailPage({super.key});

  @override
  ConsumerState<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends ConsumerState<VerifyEmailPage> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _isError = false;

  AuthController get _controller => ref.read(authControllerProvider.notifier);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// Matches the server's `confirm_email` rate limit (1 per 3 minutes per address).
  static const _resendCooldown = Duration(minutes: 3);

  /// Returns whether [action] succeeded.
  Future<bool> _guard(Future<String?> Function() action, {String? success}) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return false;
    setState(() {
      _busy = false;
      _isError = error != null;
      _message = error ?? success;
    });
    return error == null;
  }

  void _verify() => _guard(() => _controller.verifyEmail(_code.text));

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: tr('Check your inbox'),
      lead: tr('We sent a verification code to your email address. Enter it below.'),
      children: [
        CodeField(
          key: const Key('code'),
          controller: _code,
          label: tr('Verification code'),
          onSubmitted: (_) => _verify(),
        ),
        if (_message case final message?) FormMessage(message, isError: _isError),
        const SizedBox(height: 40),
        PrimaryButton(label: tr('Verify'), busy: _busy, onPressed: _verify),
        const SizedBox(height: 24),
        ResendCodeLink(
          // Keyed so the countdown survives messages appearing above it.
          key: const ValueKey('resend-code'),
          prompt: tr('Didn\'t get it?'),
          action: tr('Resend code'),
          cooldown: _resendCooldown,
          enabled: !_busy,
          onResend: () =>
              _guard(_controller.resendVerificationCode, success: tr('A new code is on its way.')),
        ),
        AuthLink(action: tr('Use a different account'), onPressed: _controller.cancelVerification),
      ],
    );
  }
}
