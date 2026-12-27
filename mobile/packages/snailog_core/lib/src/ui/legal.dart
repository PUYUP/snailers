import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../i18n/tr.dart';

/// Opens the server's own page: the same words the app stores link to.
Future<void> openTerms() => launchUrl(Uri.parse('${AppConfig.apiBaseUrl}/terms/'));
Future<void> openPrivacy() => launchUrl(Uri.parse('${AppConfig.apiBaseUrl}/privacy/'));

/// Under "Create account": what signing up agrees to.
class SignUpTerms extends StatefulWidget {
  const SignUpTerms({super.key});

  @override
  State<SignUpTerms> createState() => _SignUpTermsState();
}

class _SignUpTermsState extends State<SignUpTerms> {
  final _terms = TapGestureRecognizer()..onTap = openTerms;
  final _privacy = TapGestureRecognizer()..onTap = openPrivacy;

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final link = TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w700);
    return Text.rich(
      TextSpan(
        text: tr('By creating an account you agree to the '),
        children: [
          TextSpan(text: tr('terms and community rules'), style: link, recognizer: _terms),
          TextSpan(text: tr(' and the ')),
          TextSpan(text: tr('privacy policy'), style: link, recognizer: _privacy),
          const TextSpan(text: '.'),
        ],
      ),
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
    );
  }
}
