import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/application/auth_controller.dart';
import '../features/auth/presentation/reset_password_page.dart';
import '../features/auth/presentation/sign_in_page.dart';
import '../features/auth/presentation/sign_up_page.dart';
import '../features/auth/presentation/verify_email_page.dart';
import '../features/profile/presentation/home_page.dart';

abstract final class Routes {
  static const splash = '/splash';
  static const home = '/';
  static const signIn = '/sign-in';
  static const signUp = '/sign-up';
  static const verifyEmail = '/verify-email';
  static const resetPassword = '/reset-password';
}

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AsyncValue<AuthStatus>>(const AsyncLoading());
  ref
    ..listen(authControllerProvider, (_, next) => auth.value = next, fireImmediately: true)
    ..onDispose(auth.dispose);

  final router = GoRouter(
    initialLocation: Routes.home,
    refreshListenable: auth,
    redirect: (context, state) => _redirect(auth.value, state.matchedLocation),
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const _SplashPage()),
      GoRoute(path: Routes.home, builder: (_, _) => const HomePage()),
      GoRoute(path: Routes.signIn, builder: (_, _) => const SignInPage()),
      GoRoute(path: Routes.signUp, builder: (_, _) => const SignUpPage()),
      GoRoute(path: Routes.verifyEmail, builder: (_, _) => const VerifyEmailPage()),
      GoRoute(path: Routes.resetPassword, builder: (_, _) => const ResetPasswordPage()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

String? _redirect(AsyncValue<AuthStatus> auth, String location) {
  final status = auth.value;
  if (status == null) return location == Routes.splash ? null : Routes.splash;

  const guestOnly = {Routes.signIn, Routes.signUp, Routes.resetPassword};
  return switch (status) {
    AuthStatus.signedIn =>
      guestOnly.contains(location) || location == Routes.verifyEmail || location == Routes.splash
          ? Routes.home
          : null,
    AuthStatus.verifyingEmail => location == Routes.verifyEmail ? null : Routes.verifyEmail,
    AuthStatus.signedOut => guestOnly.contains(location) ? null : Routes.signIn,
  };
}

class _SplashPage extends StatelessWidget {
  const _SplashPage();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
