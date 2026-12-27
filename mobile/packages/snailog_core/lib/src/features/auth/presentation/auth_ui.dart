import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../ui/brand.dart';
import '../../../ui/snail.dart';
import '../../modules/presentation/module_scope.dart';
import '../../../i18n/tr.dart';

/// Page for auth screens: the snail, title and optional lead text centred, then the form.
/// No top bar: every page has its own link back.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({required this.title, required this.children, this.lead, super.key});

  final String title;
  final String? lead;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 56, 32, 48),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Wordmark(),
                  const SizedBox(height: 40),
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.displaySmall,
                    ),
                  ),
                  if (lead case final lead?) ...[
                    const SizedBox(height: 12),
                    Text(
                      lead,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The snail over the app's name.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Snail(width: 88),
        const SizedBox(height: 12),
        Brand(ModuleScope.maybeOf(context)?.appName ?? 'snailog', size: 28),
      ],
    );
  }
}

/// Password input with a show/hide toggle.
class PasswordField extends StatefulWidget {
  const PasswordField({
    required this.controller,
    this.label = 'Password',
    this.autofillHints = const [AutofillHints.password],
    this.validator,
    this.onFieldSubmitted,
    this.textInputAction,
    this.autofocus = false,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final Iterable<String> autofillHints;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onFieldSubmitted;
  final TextInputAction? textInputAction;
  final bool autofocus;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: _obscured,
      enableSuggestions: false,
      autocorrect: false,
      autofocus: widget.autofocus,
      autofillHints: widget.autofillHints,
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onFieldSubmitted,
      validator: widget.validator,
      decoration: InputDecoration(
        labelText: tr(widget.label),
        suffixIcon: IconButton(
          tooltip: _obscured ? tr('Show password') : tr('Hide password'),
          icon: Icon(
            _obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 20,
          ),
          onPressed: () => setState(() => _obscured = !_obscured),
        ),
      ),
    );
  }
}

/// Full-width primary action; shows a small spinner while [busy].
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({required this.label, required this.onPressed, this.busy = false, super.key});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      child: busy
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          : Text(label),
    );
  }
}

/// Inline status line under a form: an error, or a quiet confirmation.
class FormMessage extends StatelessWidget {
  const FormMessage(this.message, {this.isError = true, super.key});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: isError ? colors.error : colors.secondary),
      ),
    );
  }
}

/// Secondary link: an optional muted prompt followed by the underlined action.
class AuthLink extends StatelessWidget {
  const AuthLink({required this.action, required this.onPressed, this.prompt, super.key});

  final String? prompt;
  final String action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onPressed,
      child: Text.rich(
        TextSpan(
          children: [
            if (prompt case final prompt?)
              TextSpan(
                text: '$prompt ',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            TextSpan(
              text: action,
              style: TextStyle(
                decoration: TextDecoration.underline,
                decorationColor: colors.outline,
                decorationThickness: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Send a new code" link that stays disabled for [cooldown] after each code sent,
/// counting down the time left. Keep [cooldown] at least as long as the server's
/// rate limit for that email, or the user gets a "too many attempts" error instead. The countdown starts when the link first appears,
/// since it is only shown right after a code went out.
class ResendCodeLink extends StatefulWidget {
  const ResendCodeLink({
    required this.onResend,
    this.prompt,
    this.action = 'Send a new code',
    this.enabled = true,
    this.cooldown = const Duration(seconds: 30),
    super.key,
  });

  /// Sends a new code; returns whether it went out (which restarts the countdown).
  final Future<bool> Function() onResend;
  final String? prompt;
  final String action;
  final bool enabled;
  final Duration cooldown;

  @override
  State<ResendCodeLink> createState() => _ResendCodeLinkState();
}

class _ResendCodeLinkState extends State<ResendCodeLink> {
  Timer? _timer;
  int _remaining = 0;

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    _remaining = widget.cooldown.inSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _remaining--);
      if (_remaining <= 0) timer.cancel();
    });
  }

  Future<void> _resend() async {
    if (await widget.onResend() && mounted) setState(_startCooldown);
  }

  /// "45s" under a minute, "2:59" above.
  String _formatRemaining() => _remaining < 60
      ? tr('{n}s', {'n': _remaining})
      : '${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final waiting = _remaining > 0;
    return AuthLink(
      prompt: widget.prompt,
      action: waiting
          ? tr('{action} in {formatRemaining}', {
              'action': widget.action,
              'formatRemaining': _formatRemaining(),
            })
          : widget.action,
      onPressed: waiting || !widget.enabled ? null : _resend,
    );
  }
}

/// Input for emailed codes (`XXXX-XXXX`). Shows the format as a placeholder and
/// formats as the user types or pastes, so the dash never has to be typed.
/// The server ignores dashes and case anyway.
class CodeField extends StatelessWidget {
  const CodeField({
    required this.controller,
    this.label = 'Code',
    this.validator,
    this.onSubmitted,
    this.autofocus = false,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  /// Validator for forms: the code must be complete.
  static String? validateComplete(String? value) =>
      (value ?? '').replaceAll('-', '').length < VerificationCodeFormatter.length
      ? tr('Enter the {length}-character code from the email', {
          'length': VerificationCodeFormatter.length,
        })
      : null;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      decoration: InputDecoration(
        labelText: tr(label),
        hintText: 'XXXX-XXXX',
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      style: const TextStyle(letterSpacing: 3, fontFeatures: [FontFeature.tabularFigures()]),
      keyboardType: TextInputType.visiblePassword, // letters and digits, no autocorrect bar
      textCapitalization: TextCapitalization.characters,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [VerificationCodeFormatter()],
      validator: validator,
      onFieldSubmitted: onSubmitted,
    );
  }
}

/// Uppercases, keeps letters and digits only, caps the length and inserts the dash
/// once a fifth character is typed (so backspace never gets stuck on it).
/// Mirrors django-allauth's default `USER_CODE_FORMAT` (8 characters, dashed).
class VerificationCodeFormatter extends TextInputFormatter {
  static const length = 8;
  static const _group = 4;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var raw = newValue.text.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (raw.length > length) raw = raw.substring(0, length);
    final text = raw.length > _group ? '${raw.substring(0, _group)}-${raw.substring(_group)}' : raw;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
