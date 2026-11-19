import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/router.dart';
import '../application/auth_controller.dart';
import 'auth_ui.dart';
import 'credentials_form.dart';

class SignInPage extends ConsumerWidget {
  const SignInPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthScaffold(
      title: 'Welcome back',
      lead: 'Sign in to your collection.',
      children: [
        CredentialsForm(
          submitLabel: 'Sign in',
          onSubmit: ref.read(authControllerProvider.notifier).signIn,
          belowPassword: Align(
            alignment: Alignment.centerRight,
            child: AuthLink(
              action: 'Forgot password?',
              onPressed: () => context.push(Routes.resetPassword),
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthLink(
          prompt: 'New here?',
          action: 'Create an account',
          onPressed: () => context.go(Routes.signUp),
        ),
      ],
    );
  }
}
