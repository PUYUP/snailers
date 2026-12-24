import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:mocktail/mocktail.dart';
import 'package:snailog/src/features/feed/application/feed_providers.dart';
import 'package:snailog/src/features/feed/presentation/author_page.dart';
import 'package:snailog/src/features/modules/hobbies.dart';
import 'package:snailog/src/features/modules/presentation/module_scope.dart';
import 'package:snailog/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog/src/features/notifications/presentation/notifications_page.dart';
import 'package:snailog/src/routing/router.dart';
import 'package:snailog/src/theme/app_theme.dart';
import 'package:snailog_api/api_v1.dart';

import 'support/fake_feed.dart';

class MockNotificationsClient extends Mock implements NotificationsClient {}

Map<String, Object?> notificationJson({
  String id = '01900000-0000-7000-8000-0000000000e1',
  String type = 'liked',
  String? module = 'journaling',
  String text = 'Budi liked “Tuesday page”',
  String? itemId = '01900000-0000-7000-8000-0000000000b1',
  bool itemMine = true,
  bool read = false,
}) => {
  'id': id,
  'type': type,
  'module': module,
  'text': text,
  'actor_name': 'Budi',
  'actor_handle': 'budi',
  'actor_avatar': null,
  'item_id': itemId,
  'item_name': 'Tuesday page',
  'item_mine': itemMine,
  'live_session_id': null,
  'read': read,
  'created_at': DateTime.now().subtract(const Duration(minutes: 3)).toIso8601String(),
};

MockNotificationsClient fakeNotifications({List<Map<String, Object?>> items = const []}) {
  final api = MockNotificationsClient();
  when(api.notificationsUnreadCountRetrieve).thenAnswer(
    (_) async => UnreadCount.fromJson({
      'count': 5,
      'modules': [
        {'module': 'journaling', 'count': 2},
        {'module': 'fishing', 'count': 1},
      ],
    }),
  );
  when(
    () => api.notificationsList(
      cursor: any(named: 'cursor'),
      module: any(named: 'module'),
    ),
  ).thenAnswer(
    (_) async => PaginatedNotificationList(
      next: null,
      previous: null,
      results: [for (final json in items) Notification.fromJson(json)],
    ),
  );
  when(() => api.notificationsReadCreate(body: any(named: 'body'))).thenAnswer((_) async {});
  return api;
}

Future<void> pumpRouted(
  WidgetTester tester,
  List<Override> overrides,
  Widget home, {
  String initial = '/',
}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: GoRouter(
          initialLocation: initial,
          routes: [
            GoRoute(path: '/', builder: (_, _) => home),
            GoRoute(
              path: '/notifications',
              builder: (_, state) => Text('inbox ${state.uri.queryParameters['module'] ?? 'all'}'),
            ),
            GoRoute(
              path: '/items/:id',
              builder: (_, state) => Text('my item ${state.pathParameters['id']}'),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => registerFallbackValue(const MarkReadRequest()));

  testWidgets("home's bell counts everything; a hobby's bell only its own", (tester) async {
    final api = fakeNotifications();
    await pumpRouted(
      tester,
      [notificationsApiProvider.overrideWithValue(api)],
      Scaffold(
        body: Row(
          children: [
            const NotificationsBell(home: true),
            ModuleScope(hobby: hobbies[ModuleEnumValue.fishing]!, child: const NotificationsBell()),
          ],
        ),
      ),
    );
    expect(find.text('5'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byTooltip('Notifications, 1 unread'));
    await tester.pumpAndSettle();
    expect(find.text('inbox fishing'), findsOneWidget);
  });

  testWidgets('tapping a notification marks it read and opens it', (tester) async {
    final api = fakeNotifications(items: [notificationJson()]);
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(api),
    ], const NotificationsPage());
    expect(find.text('Budi liked “Tuesday page”'), findsOneWidget);
    expect(find.textContaining('Journaling'), findsOneWidget); // home labels the hobby

    await tester.tap(find.text('Budi liked “Tuesday page”'));
    await tester.pumpAndSettle();
    expect(find.text('my item 01900000-0000-7000-8000-0000000000b1'), findsOneWidget);
    final body =
        verify(() => api.notificationsReadCreate(body: captureAny(named: 'body'))).captured.single
            as MarkReadRequest;
    expect(body.ids, ['01900000-0000-7000-8000-0000000000e1']);
  });

  testWidgets("a hobby's inbox marks only its own read", (tester) async {
    final api = fakeNotifications();
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(api),
    ], const NotificationsPage(module: ModuleEnum.fishing));
    expect(find.text('Fishing notifications'), findsOneWidget);
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    final body =
        verify(() => api.notificationsReadCreate(body: captureAny(named: 'body'))).captured.single
            as MarkReadRequest;
    expect((body.ids, body.module), (null, ModuleEnum.fishing));
  });

  test('each kind of notification opens the right page', () {
    String? route(String type, {bool mine = false}) => notificationRoute(
      type: NotificationTypeEnum.fromJson(type),
      itemId: 'i',
      itemMine: mine,
      liveSessionId: 's',
      actorHandle: 'budi',
    );
    expect(route('liked', mine: true), Routes.item('i'));
    expect(route('taken_down', mine: true), Routes.item('i'));
    expect(route('following_published'), Routes.feedItem('i'));
    expect(route('following_went_live'), Routes.liveSession('s'));
    expect(route('followed'), Routes.author('budi'));
    expect(route('someday_new'), Routes.feedItem('i'));
  });

  testWidgets('a profile can be followed and unfollowed', (tester) async {
    final api = fakeFeed();
    var following = false;
    when(() => api.feedAuthorsRetrieve(handle: 'ana')).thenAnswer(
      (_) async => AuthorProfile.fromJson({
        'handle': 'ana',
        'name': 'Ana',
        'avatar': null,
        'bio': '',
        'creations': 2,
        'follower_count': following ? 1 : 0,
        'following_count': 0,
        'is_following': following,
      }),
    );
    when(() => api.feedAuthorsFollowCreate(handle: 'ana')).thenAnswer((_) async {
      following = true;
      return AuthorProfile.fromJson({
        'handle': 'ana',
        'name': 'Ana',
        'avatar': null,
        'bio': '',
        'creations': 2,
        'follower_count': 1,
        'following_count': 0,
        'is_following': true,
      });
    });
    when(() => api.feedAuthorsFollowDestroy(handle: 'ana')).thenAnswer((_) async {
      following = false;
    });
    await pumpRouted(tester, [
      feedApiProvider.overrideWithValue(api),
      myProfileProvider.overrideWith((ref) async => profile(handle: 'budi', name: 'Budi')),
    ], const AuthorPage(handle: 'ana'));
    expect(find.textContaining('0 followers'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Follow'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 follower'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Following'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Follow'), findsOneWidget);
  });
}
