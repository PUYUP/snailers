import 'package:material_ui/material_ui.dart';

import 'auth_ui.dart';
import '../../../i18n/tr.dart';

/// Email + password form shared by sign-in and sign-up.
class CredentialsForm extends StatefulWidget {
  const CredentialsForm({
    required this.submitLabel,
    required this.onSubmit,
    this.newPassword = false,
    this.belowPassword,
    super.key,
  });

  final String submitLabel;

  /// Returns an error message to display, or `null` on success.
  final Future<String?> Function(String email, String password) onSubmit;

  /// Enables password-manager "new password" hints and a length check.
  final bool newPassword;

  /// Shown right under the password field (e.g. "Forgot password?").
  final Widget? belowPassword;

  @override
  State<CredentialsForm> createState() => _CredentialsFormState();
}

class _CredentialsFormState extends State<CredentialsForm> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmit(_email.text.trim(), _password.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('email'),
              controller: _email,
              decoration: InputDecoration(labelText: tr('Email')),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              validator: (v) =>
                  (v == null || !v.contains('@')) ? tr('Enter a valid email address') : null,
            ),
            const SizedBox(height: 24),
            PasswordField(
              key: const Key('password'),
              controller: _password,
              autofillHints: [
                if (widget.newPassword) AutofillHints.newPassword else AutofillHints.password,
              ],
              onFieldSubmitted: (_) => _submit(),
              validator: (v) {
                if (v == null || v.isEmpty) return tr('Enter your password');
                if (widget.newPassword && v.length < 8) return tr('Use at least 8 characters');
                return null;
              },
            ),
            ?widget.belowPassword,
            if (_error case final error?) FormMessage(error),
            const SizedBox(height: 40),
            PrimaryButton(label: widget.submitLabel, busy: _busy, onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
