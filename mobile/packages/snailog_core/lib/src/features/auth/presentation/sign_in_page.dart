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

class SignInPage extends ConsumerWidget {
  const SignInPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthScaffold(
      title: tr('Welcome back'),
      lead: tr('Sign in to your collection.'),
      children: [
        const ContinueWithGoogle(),
        CredentialsForm(
          submitLabel: tr('Sign in'),
          onSubmit: ref.read(authControllerProvider.notifier).signIn,
          belowPassword: Align(
            alignment: Alignment.centerRight,
            child: AuthLink(
              action: tr('Forgot password?'),
              onPressed: () => context.push(Routes.resetPassword),
            ),
          ),
        ),
        const SizedBox(height: 32),
        AuthLink(
          prompt: tr('New here?'),
          action: tr('Create an account'),
          onPressed: () => context.go(Routes.signUp),
        ),
        // Google makes an account here too, for someone new.
        if (ref.watch(googleAccountsProvider).canSignIn) ...[
          const SizedBox(height: 16),
          const SignUpTerms(),
        ],
      ],
    );
  }
}
