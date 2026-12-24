import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show KindEnum, ModuleEnum, ModuleEnumValue;

import '../features/auth/application/auth_controller.dart';
import '../features/auth/presentation/reset_password_page.dart';
import '../features/auth/presentation/sign_in_page.dart';
import '../features/auth/presentation/sign_up_page.dart';
import '../features/auth/presentation/verify_email_page.dart';
import '../features/collection/presentation/history_page.dart';
import '../features/collection/presentation/item_detail_page.dart';
import '../features/collection/presentation/item_form_page.dart';
import '../features/collection/presentation/labels.dart';
import '../features/collection/presentation/tabs.dart';
import '../features/collection/presentation/use_material_page.dart';
import '../features/feed/presentation/author_page.dart';
import '../features/feed/presentation/feed_item_page.dart';
import '../features/feed/presentation/feed_tab.dart';
import '../features/live/presentation/live_session_page.dart';
import '../features/live/presentation/live_tab.dart';
import '../features/modules/hobbies.dart';
import '../features/modules/presentation/hobbies_settings_page.dart';
import '../features/modules/presentation/hobby_home_page.dart';
import '../features/profile/presentation/home_page.dart';
import '../features/profile/presentation/profile_edit_page.dart';
import '../features/shell/app_shell.dart';
import '../features/notifications/presentation/notifications_page.dart';

abstract final class Routes {
  static const splash = '/splash';

  /// The hobby grid. Each hobby's main page lives under `/m/<module>/`.
  static const home = '/';
  static const feed = '/m/journaling/feed';
  static const inventory = '/m/journaling/inventory';
  static const live = '/m/journaling/live';
  static const me = '/m/journaling/me';
  static const signIn = '/sign-in';
  static const signUp = '/sign-up';
  static const verifyEmail = '/verify-email';
  static const resetPassword = '/reset-password';
  static const profile = '/profile';
  static const editProfile = '/profile/edit';
  static const hobbies = '/settings/hobbies';

  /// An inbox: home's (every hobby) or one hobby's.
  static String notifications([ModuleEnum? module]) =>
      module == null ? '/notifications' : '/notifications?module=${module.toJson()}';
  static String feedItem(String id) => '/feed/items/$id';
  static String author(String handle) => '/authors/$handle';
  static String liveSession(String id) => '/live/sessions/$id';
  static String newItem(KindEnum kind, {ModuleEnum? module, bool wishlist = false}) {
    final query = {if (module != null) 'module': module.toJson(), if (wishlist) 'wishlist': '1'};
    final path = '/items/new/${kind.slug}';
    return query.isEmpty ? path : Uri(path: path, queryParameters: query).toString();
  }

  static String item(String id) => '/items/$id';
  static String editItem(String id) => '/items/$id/edit';
  static String itemHistory(String id) => '/items/$id/history';
  static String useMaterial(String id) => '/items/$id/use';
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
      GoRoute(path: Routes.home, builder: (_, _) => const HobbyHomePage()),
      GoRoute(path: Routes.hobbies, builder: (_, _) => const HobbiesSettingsPage()),
      GoRoute(
        path: '/notifications',
        builder: (_, state) => NotificationsPage(
          module: switch (state.uri.queryParameters['module']) {
            null => null,
            final slug => ModuleEnum.fromJson(slug),
          },
        ),
      ),
      // Journaling's four tabs; everything else opens full screen above them.
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) =>
            AppShell(shell: shell, hobby: hobbies[ModuleEnumValue.journaling]!),
        branches: [
          for (final (path, tab) in const [
            (Routes.feed, FeedTab()),
            (Routes.inventory, InventoryTab()),
            (Routes.live, LiveTab()),
            (Routes.me, MeTab()),
          ])
            StatefulShellBranch(
              routes: [GoRoute(path: path, builder: (_, _) => tab)],
            ),
        ],
      ),
      GoRoute(path: Routes.profile, builder: (_, _) => const HomePage()),
      GoRoute(path: Routes.editProfile, builder: (_, _) => const ProfileEditPage()),
      GoRoute(
        path: '/feed/items/:id',
        builder: (_, state) => FeedItemPage(itemId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/live/sessions/:id',
        builder: (_, state) => LiveSessionPage(sessionId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/authors/:handle',
        builder: (_, state) => AuthorPage(handle: state.pathParameters['handle']!),
      ),
      // `new/…` before `:id`, so "new" isn't taken for an id.
      GoRoute(
        path: '/items/new/:kind',
        redirect: (_, state) =>
            KindLabels.fromSlug(state.pathParameters['kind']!) == null ? Routes.home : null,
        builder: (_, state) => ItemFormPage.create(
          kind: KindLabels.fromSlug(state.pathParameters['kind']!)!,
          module: ModuleEnum.fromJson(state.uri.queryParameters['module'] ?? 'journaling'),
          wishlist: state.uri.queryParameters['wishlist'] == '1',
        ),
      ),
      GoRoute(
        path: '/items/:id',
        builder: (_, state) => ItemDetailPage(itemId: state.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => ItemFormPage.edit(itemId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'history',
            builder: (_, state) => HistoryPage(itemId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'use',
            builder: (_, state) => UseMaterialPage(creationId: state.pathParameters['id']!),
          ),
        ],
      ),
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
