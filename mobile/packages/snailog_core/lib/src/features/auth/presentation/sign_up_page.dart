import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/router.dart';
import '../../../ui/legal.dart';
import '../application/auth_controller.dart';
import 'auth_ui.dart';
import 'credentials_form.dart';
import 'google_button.dart';
import '../../../i18n/tr.dart';

class SignUpPage extends ConsumerWidget {
  const SignUpPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthScaffold(
      title: tr('Start your collection'),
      lead: tr('Create an account to catalogue your stationery.'),
      children: [
        const ContinueWithGoogle(),
        CredentialsForm(
          submitLabel: tr('Create account'),
          newPassword: true,
          onSubmit: ref.read(authControllerProvider.notifier).signUp,
        ),
        const SizedBox(height: 16),
        const SignUpTerms(),
        const SizedBox(height: 28),
        AuthLink(
          prompt: tr('Already have an account?'),
          action: tr('Sign in'),
          onPressed: () => context.go(Routes.signIn),
        ),
      ],
    );
  }
}
