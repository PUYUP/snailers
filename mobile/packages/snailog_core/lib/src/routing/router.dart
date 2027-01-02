import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show FeedItem, KindEnum, ModuleEnum;

import '../config/app_config.dart';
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
import '../features/comments/presentation/comments_page.dart';
import '../features/comments/presentation/hidden_page.dart';
import '../features/drawer/drawer_item_page.dart';
import '../features/drawer/drawer_pick_page.dart';
import '../features/export/export_page.dart';
import '../features/feed/presentation/author_page.dart';
import '../features/home/app_home_page.dart';
import '../features/kept/kept_page.dart';
import '../features/live/presentation/creation_page.dart';
import '../features/feed/presentation/feed_tab.dart';
import '../features/feed/presentation/search_page.dart';
import '../features/feed/presentation/tags.dart';
import '../features/people/guests.dart' show GuestsPage;
import '../features/live/presentation/live_session_page.dart';
import '../features/live/presentation/live_tab.dart';
import '../features/live/presentation/live_video_page.dart';
import '../features/profile/presentation/colors_page.dart';
import '../features/profile/presentation/home_page.dart';
import '../features/profile/presentation/mix_colors_page.dart';
import '../features/profile/presentation/profile_edit_page.dart';
import '../features/notifications/presentation/notification_settings_page.dart';
import '../features/notifications/presentation/notifications_page.dart';
import '../features/pro/pro_page.dart';
import '../features/book/book_page.dart';
import '../features/canvas/canvas_page.dart';
import '../features/canvas/shelf.dart' show PageLabel;
import '../features/stats/stats_page.dart';
import '../features/stats/month_page.dart';
import '../features/stats/recaps_page.dart';
import '../features/stats/year_page.dart';
import '../features/packs/pack_page.dart';
import '../features/safety/safety_page.dart';
import '../features/shared_links/shared_links.dart';
import '../features/shared_links/shared_page.dart';
import '../features/sound/sounds_page.dart';
import '../features/video/videos_page.dart';
import '../features/welcome/welcome_page.dart';
import '../features/welcome/welcomed.dart';
import '../ui/snail.dart';

abstract final class Routes {
  static const splash = '/splash';

  /// For who is new on this device.
  static const welcome = '/welcome';

  /// The app's home: a grid of its parts. Each part opens full screen above it.
  static const home = '/';
  static const feed = '/feed';
  static const materials = '/materials';
  static const tools = '/tools';
  static const live = '/live';

  /// Live, at the ones planned.
  static const liveComing = '/live?show=coming';
  static const me = '/me';
  static const stats = '/stats';

  /// A month or a year as a book to print.
  static const book = '/stats/book';

  /// That of one month, like 2026-11.
  static String bookOf(String? month) => '$book${month == null ? '' : '?month=$month'}';

  /// A year looked back on.
  static String year(int year) => '/stats/year/$year';

  /// A month looked back on.
  static String month(int year, int month) => '/stats/month/$year/$month';

  /// All the months and years to look back on.
  static const recaps = '/stats/back';

  /// Journals to decorate with a finger. Only there with [AppConfig.journalCanvas].
  static const canvas = '/canvas';

  /// A new page in the journal called [book]; without it that's asked there.
  static String canvasNew([String? book]) =>
      '/canvas?new=1${book == null ? '' : '&book=${Uri.encodeQueryComponent(book)}'}';

  /// Stickers, stamps, washi and paper of one's own; with [make] a new one right away.
  static String canvasThings([OwnKind kind = OwnKind.stickers, bool make = false]) =>
      '/canvas/things?kind=${kind.name}${make ? '&make=1' : ''}';

  /// The planners; with [make] to a new one right away.
  static String planners({bool make = false}) => '/canvas/planners${make ? '?make=1' : ''}';

  /// A page that comes back today, by the id of its `Recall`.
  static String comesBack(String recall) => '/canvas/back/${Uri.encodeComponent(recall)}';

  /// Every page that will.
  static const comingBack = '/canvas/back';

  /// [page] and what was written in answer to it, beside each other.
  static String thenAndNow(String page) => '/canvas/then/${Uri.encodeComponent(page)}';

  /// A planner at a day of it.
  static String planner(String book, DateTime day) =>
      '/canvas/planner/${Uri.encodeComponent(book)}/${PageLabel.dayKey(day)}';
  static const signIn = '/sign-in';
  static const signUp = '/sign-up';
  static const verifyEmail = '/verify-email';
  static const resetPassword = '/reset-password';
  static const profile = '/profile';
  static const editProfile = '/profile/edit';
  static const colors = '/profile/colors';
  static const mixColors = '/profile/colors/mix';
  static const washi = '/profile/washi';

  /// What snailog PRO adds and buying it; for a member, how it's doing.
  static const pro = '/pro';
  static const proSound = '/pro?sound';

  /// This app's inbox (its hobby's notifications and general ones), or one hobby's.
  static String notifications([ModuleEnum? module]) =>
      module == null ? '/notifications' : '/notifications?module=${module.toJson()}';

  /// What makes the phone ring.
  static const notificationSettings = '/notifications/settings';

  /// Who I blocked and what I reported.
  static const safety = '/profile/safety';

  /// Everything of mine in one file.
  static const export = '/profile/export';

  /// The collection on this phone, for when there's no connection.
  static const kept = '/profile/kept';

  /// Everything recorded while journaling.
  static const sounds = '/profile/sounds';
  static const videos = '/profile/videos';

  /// What a shared link is about: a creation, a material or a tool.
  static String shared(String id) => '/shared/$id';
  static String feedItem(String id) => '/feed/items/$id';

  /// What's said about it. With [write] the keyboard is up already.
  static String comments(String id, {bool write = false}) =>
      '/feed/items/$id/comments${write ? '?write=1' : ''}';

  /// Of mine: what I hid there.
  static String hiddenComments(String id) => '/feed/items/$id/comments/hidden';

  /// One comment, with what it's a reply to and the replies to it.
  static String comment(String id, String comment) => '/feed/items/$id/comments/$comment';

  /// Finding people and hashtags.
  static const search = '/feed/search';

  /// Finding hashtags, and all that has one of them.
  static const tags = '/feed/tags';
  static String tag(String name) => '/feed/tags/${Uri.encodeComponent(name)}';

  /// A maker's page; [drawer]: at the materials and tools they show.
  static String author(String handle, {bool drawer = false}) =>
      '/authors/$handle${drawer ? '?show=drawer' : ''}';

  /// One of those, as everyone sees it.
  static String drawerItem(String id) => '/drawer/items/$id';

  /// Which of mine are in my drawer.
  static const drawerPick = '/drawer/pick';

  /// The short video of a finished one.
  static String liveVideo(String id) => '/live/sessions/$id/video';

  /// A live session, opened at one [moment] of it (default: the newest).
  static String liveSession(String id, {String? moment}) =>
      '/live/sessions/$id${moment == null ? '' : '?moment=$moment'}';

  /// [answers]: the journal on paper that came back and that it's an answer to.
  static String newItem(
    KindEnum kind, {
    ModuleEnum? module,
    bool wishlist = false,
    String? answers,
  }) {
    final query = {
      if (module != null) 'module': module.toJson(),
      if (wishlist) 'wishlist': '1',
      'answers': ?answers,
    };
    final path = '/items/new/${kind.slug}';
    return query.isEmpty ? path : Uri(path: path, queryParameters: query).toString();
  }

  /// [usage]: a use of a material or tool in this creation, to open it at.
  static String item(String id, {String? usage}) =>
      '/items/$id${usage == null ? '' : '?usage=${Uri.encodeQueryComponent(usage)}'}';

  /// Photos, materials, sharing and history of an item of mine.
  static String manageItem(String id) => '/items/$id/manage';
  static String editItem(String id) => '/items/$id/edit';
  static String itemHistory(String id) => '/items/$id/history';

  /// Who something of mine is for, and who asks to come in.
  static String guests(String id) => '/items/$id/guests';

  /// [material]: the one to use, already chosen.
  static String useMaterial(String id, {String? material}) =>
      '/items/$id/use${material == null ? '' : '?material=$material'}';
}

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AsyncValue<AuthStatus>>(const AsyncLoading());
  ref
    ..listen(authControllerProvider, (_, next) => auth.value = next, fireImmediately: true)
    ..onDispose(auth.dispose);

  final router = GoRouter(
    initialLocation: Routes.home,
    // A shared link the app was opened with goes on top of home (SharedLinks).
    overridePlatformDefaultLocation: ref.read(sharedLinksProvider).startedApp,
    refreshListenable: auth,
    redirect: (context, state) =>
        _redirect(auth.value, state.matchedLocation, welcomed: ref.read(welcomedProvider)),
    routes: [
      GoRoute(path: Routes.splash, builder: (_, _) => const _SplashPage()),
      GoRoute(path: Routes.welcome, builder: (_, _) => const WelcomePage()),
      GoRoute(path: Routes.home, builder: (_, _) => const AppHomePage()),
      GoRoute(path: Routes.feed, builder: (_, _) => const FeedTab()),
      GoRoute(
        path: Routes.materials,
        builder: (_, _) => const GearTab(kind: KindEnum.consumable),
      ),
      GoRoute(
        path: Routes.tools,
        builder: (_, _) => const GearTab(kind: KindEnum.durable),
      ),
      // Before materials and tools were parts of their own.
      GoRoute(path: '/inventory', redirect: (_, _) => Routes.materials),
      GoRoute(
        path: Routes.live,
        builder: (_, state) => LiveTab(coming: state.uri.queryParameters['show'] == 'coming'),
      ),
      GoRoute(path: Routes.me, builder: (_, _) => const MeTab()),
      GoRoute(path: Routes.stats, builder: (_, _) => const StatsPage()),
      GoRoute(
        path: Routes.book,
        builder: (_, state) => BookPage(month: state.uri.queryParameters['month']),
      ),
      if (AppConfig.journalCanvas)
        GoRoute(
          path: Routes.canvas,
          builder: (_, state) => JournalsPage(
            newPage: state.uri.queryParameters['new'] != null,
            book: state.uri.queryParameters['book'],
          ),
          routes: [
            GoRoute(
              path: 'planners',
              builder: (_, state) => PlannersPage(make: state.uri.queryParameters['make'] != null),
            ),
            GoRoute(
              path: 'back',
              builder: (_, _) => const ComingBackPage(),
              routes: [
                GoRoute(
                  path: ':recall',
                  builder: (_, state) => BackPage(state.pathParameters['recall']!),
                ),
              ],
            ),
            GoRoute(
              path: 'then/:page',
              builder: (_, state) => ThenAndNowPage(state.pathParameters['page']!),
            ),
            GoRoute(
              path: 'planner/:book/:day',
              builder: (_, state) => PlannerPage(
                state.pathParameters['book']!,
                day: DateTime.tryParse(state.pathParameters['day']!),
              ),
            ),
            GoRoute(
              path: 'things',
              builder: (_, state) => CollectionThingsPage(
                kind: OwnKind.values.asNameMap()[state.uri.queryParameters['kind']],
                make: state.uri.queryParameters['make'] != null,
              ),
            ),
          ],
        ),
      GoRoute(
        path: '/stats/year/:year',
        redirect: (_, state) =>
            int.tryParse(state.pathParameters['year']!) == null ? Routes.stats : null,
        builder: (_, state) => YearPage(year: int.parse(state.pathParameters['year']!)),
      ),
      GoRoute(
        path: '/stats/month/:year/:month',
        redirect: (_, state) {
          final month = int.tryParse(state.pathParameters['month']!) ?? 0;
          return int.tryParse(state.pathParameters['year']!) == null || month < 1 || month > 12
              ? Routes.stats
              : null;
        },
        builder: (_, state) => MonthPage(
          year: int.parse(state.pathParameters['year']!),
          month: int.parse(state.pathParameters['month']!),
        ),
      ),
      GoRoute(path: Routes.recaps, builder: (_, _) => const RecapsPage()),
      GoRoute(
        path: '/notifications',
        builder: (_, state) => NotificationsPage(
          module: switch (state.uri.queryParameters['module']) {
            null => null,
            final slug => ModuleEnum.fromJson(slug),
          },
        ),
      ),
      GoRoute(
        path: Routes.notificationSettings,
        builder: (_, _) => const NotificationSettingsPage(),
      ),
      GoRoute(path: Routes.profile, builder: (_, _) => const HomePage()),
      GoRoute(path: Routes.safety, builder: (_, _) => const SafetyPage()),
      GoRoute(path: Routes.export, builder: (_, _) => const ExportPage()),
      GoRoute(path: Routes.kept, builder: (_, _) => const KeptPage()),
      GoRoute(path: Routes.sounds, builder: (_, _) => const SoundsPage()),
      GoRoute(path: Routes.videos, builder: (_, _) => const VideosPage()),
      GoRoute(path: Routes.colors, builder: (_, _) => const ColorsPage()),
      GoRoute(path: Routes.mixColors, builder: (_, _) => const MixColorsPage()),
      GoRoute(path: Routes.washi, builder: (_, _) => const PackPage()),
      GoRoute(
        path: Routes.pro,
        builder: (_, state) => ProPage(sound: state.uri.queryParameters.containsKey('sound')),
      ),
      GoRoute(path: Routes.editProfile, builder: (_, _) => const ProfileEditPage()),
      GoRoute(path: Routes.search, builder: (_, _) => const SearchPage()),
      GoRoute(path: Routes.tags, builder: (_, _) => const SearchPage(tags: true)),
      GoRoute(
        path: '/feed/tags/:name',
        builder: (_, state) => TagPage(state.pathParameters['name']!),
      ),
      GoRoute(
        path: '/feed/items/:id',
        builder: (_, state) => CreationPage(creationId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/feed/items/:id/comments',
        builder: (_, state) => CommentsPage(
          itemId: state.pathParameters['id']!,
          known: _known(state.extra),
          writes: state.uri.queryParameters['write'] != null,
        ),
      ),
      // Before `:comment`, so "hidden" isn't taken for one.
      GoRoute(
        path: '/feed/items/:id/comments/hidden',
        builder: (_, state) =>
            HiddenCommentsPage(itemId: state.pathParameters['id']!, known: _known(state.extra)),
      ),
      GoRoute(
        path: '/feed/items/:id/comments/:comment',
        builder: (_, state) => CommentsPage(
          key: ValueKey(state.pathParameters['comment']),
          itemId: state.pathParameters['id']!,
          commentId: state.pathParameters['comment'],
          known: _known(state.extra),
        ),
      ),
      GoRoute(
        path: '/shared/:id',
        builder: (_, state) => SharedPage(itemId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/live/sessions/:id/video',
        builder: (_, state) => LiveVideoPage(sessionId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/live/sessions/:id',
        builder: (_, state) => LiveSessionPage(
          sessionId: state.pathParameters['id']!,
          momentId: state.uri.queryParameters['moment'],
        ),
      ),
      GoRoute(
        path: '/authors/:handle',
        builder: (_, state) => AuthorPage(
          handle: state.pathParameters['handle']!,
          drawer: state.uri.queryParameters['show'] == 'drawer',
        ),
      ),
      GoRoute(path: Routes.drawerPick, builder: (_, _) => const DrawerPickPage()),
      GoRoute(
        path: '/drawer/items/:id',
        builder: (_, state) => DrawerItemPage(itemId: state.pathParameters['id']!),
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
          answers: state.uri.queryParameters['answers'],
        ),
      ),
      GoRoute(
        path: '/items/:id',
        builder: (_, state) => ItemPage(
          itemId: state.pathParameters['id']!,
          usageId: state.uri.queryParameters['usage'],
        ),
        routes: [
          GoRoute(
            path: 'manage',
            builder: (_, state) => ItemDetailPage(itemId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'edit',
            builder: (_, state) => ItemFormPage.edit(itemId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'guests',
            builder: (_, state) => GuestsPage(item: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'history',
            builder: (_, state) => HistoryPage(itemId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'use',
            builder: (_, state) => UseMaterialPage(
              creationId: state.pathParameters['id']!,
              materialId: state.uri.queryParameters['material'],
            ),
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

/// The creation itself, when the page it's opened from has it: it's there at once then.
FeedItem? _known(Object? extra) => extra is FeedItem ? extra : null;

String? _redirect(AsyncValue<AuthStatus> auth, String location, {required bool welcomed}) {
  final status = auth.value;
  if (status == null) return location == Routes.splash ? null : Routes.splash;

  const guestOnly = {Routes.welcome, Routes.signIn, Routes.signUp, Routes.resetPassword};
  return switch (status) {
    AuthStatus.signedIn =>
      guestOnly.contains(location) || location == Routes.verifyEmail || location == Routes.splash
          ? Routes.home
          : null,
    AuthStatus.verifyingEmail => location == Routes.verifyEmail ? null : Routes.verifyEmail,
    AuthStatus.signedOut =>
      guestOnly.contains(location)
          ? null
          : welcomed
          ? Routes.signIn
          : Routes.welcome,
  };
}

/// Only for a moment, while it's read who is signed in.
class _SplashPage extends StatelessWidget {
  const _SplashPage();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Snail(width: 116)));
}
