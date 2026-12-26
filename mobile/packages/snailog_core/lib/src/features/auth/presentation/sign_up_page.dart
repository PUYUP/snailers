import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/router.dart';
import '../../../ui/legal.dart';
import '../application/auth_controller.dart';
import 'auth_ui.dart';
import 'credentials_form.dart';
import 'google_button.dart';

class SignUpPage extends ConsumerWidget {
  const SignUpPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthScaffold(
      title: 'Start your collection',
      lead: 'Create an account to catalogue your stationery.',
      children: [
        const ContinueWithGoogle(),
        CredentialsForm(
          submitLabel: 'Create account',
          newPassword: true,
          onSubmit: ref.read(authControllerProvider.notifier).signUp,
        ),
        const SizedBox(height: 16),
        const SignUpTerms(),
        const SizedBox(height: 28),
        AuthLink(
          prompt: 'Already have an account?',
          action: 'Sign in',
          onPressed: () => context.go(Routes.signIn),
        ),
      ],
    );
  }
}
