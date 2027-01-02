import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/author_page.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/features/notifications/presentation/notification_settings_page.dart';
import 'package:snailog_core/src/features/notifications/presentation/notifications_page.dart';
import 'package:snailog_core/src/features/notifications/presentation/ring_switch.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_api/api_v1.dart';

import 'support/fake_feed.dart';
import 'support/shots.dart';

class MockNotificationsClient extends Mock implements NotificationsClient {}

Map<String, Object?> notificationJson({
  String id = '01900000-0000-7000-8000-0000000000e1',
  String type = 'liked',
  String? module = 'journaling',
  String text = 'Budi liked “Tuesday page”',
  String? itemId = '01900000-0000-7000-8000-0000000000b1',
  bool itemMine = true,
  bool read = false,
  bool itemPage = false,
  String? actor = 'Budi',
  String? month,
  String? tag,
  Duration ago = const Duration(minutes: 3),
}) => {
  'id': id,
  'type': type,
  'module': module,
  'text': text,
  'actor_name': actor,
  'actor_handle': 'budi',
  'actor_avatar': null,
  'item_id': itemId,
  'item_name': 'Tuesday page',
  'item_mine': itemMine,
  'item_page': itemPage,
  'item_thumbnail': null,
  'live_session_id': null,
  'comment_id': null,
  'month': month,
  'tag': tag,
  'read': read,
  'created_at': DateTime.now().subtract(ago).toIso8601String(),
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
      pageSize: any(named: 'pageSize'),
      about: any(named: 'about'),
      unread: any(named: 'unread'),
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

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  setUpAll(() async {
    registerFallbackValue(const MarkReadRequest());
    final bytes = File('assets/fonts/PlusJakartaSans.ttf').readAsBytesSync();
    await (FontLoader(
      'packages/snailog_core/PlusJakartaSans',
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  testWidgets("the bell counts this app's inbox and opens it", (tester) async {
    final api = fakeNotifications();
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(api),
    ], const Scaffold(body: NotificationsBell()));
    expect(find.text('5'), findsOneWidget);

    await tester.tap(find.byTooltip('Notifications, 5 unread'));
    await tester.pumpAndSettle();
    expect(find.text('inbox all'), findsOneWidget);
  });

  testWidgets('tapping a notification marks it read and opens it', (tester) async {
    final api = fakeNotifications(items: [notificationJson()]);
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(api),
    ], const NotificationsPage());
    expect(find.text('Budi liked “Tuesday page”'), findsOneWidget);

    await tester.tap(find.text('Budi liked “Tuesday page”'));
    await tester.pumpAndSettle();
    expect(find.text('my item 01900000-0000-7000-8000-0000000000b1'), findsOneWidget);
    final body =
        verify(() => api.notificationsReadCreate(body: captureAny(named: 'body'))).captured.single
            as MarkReadRequest;
    expect(body.ids, ['01900000-0000-7000-8000-0000000000e1']);
  });

  testWidgets('they are on a sheet for each time', (tester) async {
    final shot = GlobalKey();
    final rows = [
      notificationJson(id: '1'),
      notificationJson(id: '2', type: 'followed', text: 'Budi started following you', itemId: null),
      notificationJson(
        id: '3',
        type: 'stickered',
        text: 'Budi stuck “So neat” on “A long evening with tea and washi”',
        read: true,
        ago: const Duration(days: 1),
      ),
      notificationJson(
        id: '4',
        type: 'taken_down',
        actor: null,
        text: '“Tuesday page” was removed from public view by a moderator',
        read: true,
        ago: const Duration(days: 40),
      ),
      notificationJson(
        id: '5',
        type: 'following_went_live',
        text: 'Budi is live: “Tuesday page”',
        read: true,
        ago: const Duration(days: 41),
      ),
    ];
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(fakeNotifications(items: rows)),
    ], RepaintBoundary(key: shot, child: const NotificationsPage()));
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Last 7 days'), findsNothing);
    expect(find.text('Earlier'), findsOneWidget);
    expect(
      find.byWidgetPredicate((one) => one is Semantics && one.properties.label == 'Unread'),
      findsNWidgets(2),
    );
    await tester.runAsync(() async {
      if (_shots.isEmpty) return;
      final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await page.toImage(pixelRatio: 1.5))
          .toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/n1.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });

  testWidgets('an inbox with hundreds: only some of it, a part at a time', (tester) async {
    final api = MockNotificationsClient();
    final asked = <(NotificationsListAbout?, bool?, String?)>[];
    when(
      () => api.notificationsList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        about: any(named: 'about'),
        unread: any(named: 'unread'),
        module: any(named: 'module'),
      ),
    ).thenAnswer((call) async {
      final names = call.namedArguments;
      final cursor = names[#cursor] as String?;
      asked.add((names[#about] as NotificationsListAbout?, names[#unread] as bool?, cursor));
      // None about followers.
      final from = names[#about] == NotificationsListAbout.followers
          ? 300
          : int.parse(cursor ?? '0');
      final size = names[#pageSize]! as int;
      return PaginatedNotificationList(
        next: from + size < 300 ? '${from + size}' : null,
        previous: null,
        results: [
          for (var n = from; n < 300 && n < from + size; n++)
            Notification.fromJson(notificationJson(id: '$n', text: 'Budi liked “Page $n”')),
        ],
      );
    });
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(api),
    ], const NotificationsPage());
    expect(find.text('Budi liked “Page 0”'), findsOneWidget);
    expect(asked, [(null, null, null)]); // not all 300 of them

    final rows = find.byType(Scrollable).last;
    await tester.fling(rows, const Offset(0, -3000), 6000);
    await tester.pumpAndSettle();
    expect(asked.last.$3, isNotNull); // the next ones, on the way down
    await tester.fling(rows, const Offset(0, 9000), 9000);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Unread'));
    await tester.pumpAndSettle();
    expect(asked.last, (null, true, null));
    await tester.ensureVisible(find.text('Comments'));
    await tester.tap(find.text('Comments'));
    await tester.pumpAndSettle();
    expect(asked.last, (NotificationsListAbout.comments, null, null));
    await tester.ensureVisible(find.text('New followers'));
    await tester.tap(find.text('New followers'));
    await tester.pumpAndSettle();
    expect(asked.last, (NotificationsListAbout.followers, null, null));
    expect(find.text('Nothing new'), findsOneWidget);
    expect(find.text('New followers'), findsOneWidget); // and there's a way back
  });

  testWidgets("a hobby's inbox marks only its own read", (tester) async {
    final api = fakeNotifications();
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(api),
    ], const NotificationsPage(module: ModuleEnum.fishing));
    await tester.tap(find.byTooltip('Mark all read'));
    await tester.pumpAndSettle();
    final body =
        verify(() => api.notificationsReadCreate(body: captureAny(named: 'body'))).captured.single
            as MarkReadRequest;
    expect((body.ids, body.module), (null, ModuleEnum.fishing));
  });

  test('each kind of notification opens the right page', () {
    String? route(String type, {bool mine = false, bool page = false, String? comment}) =>
        notificationRoute(
          itemPage: page,
          type: NotificationTypeEnum.fromJson(type),
          itemId: 'i',
          itemMine: mine,
          commentId: comment,
          liveSessionId: 's',
          actorHandle: 'budi',
          month: '2026-11',
          tag: 'colourweek',
        );
    expect(route('liked', mine: true), Routes.item('i'));
    // A page of a digital journal has no form: it opens as others see it.
    expect(route('liked', mine: true, page: true), Routes.feedItem('i'));
    expect(route('taken_down', mine: true), Routes.item('i'));
    expect(route('following_published'), Routes.feedItem('i'));
    expect(route('following_went_live'), Routes.liveSession('s'));
    expect(route('followed'), Routes.author('budi'));
    expect(route('reminded_live'), Routes.liveSession('s'));
    expect(route('discovered_live'), Routes.liveSession('s'));
    expect(route('following_planned_live'), Routes.liveComing);
    expect(route('planned_live_soon'), Routes.liveComing);
    expect(route('month_book'), '/stats/book?month=2026-11');
    expect(route('this_week'), Routes.tag('colourweek'));
    // What's for me and not for everyone, and who'd like to see something of mine.
    expect(route('invited_live'), Routes.liveSession('s'));
    expect(route('invited'), Routes.feedItem('i'));
    expect(route('asked_in', mine: true), Routes.guests('i'));
    expect(route('someday_new'), Routes.feedItem('i'));
    // What somebody said: that, among the others.
    for (final type in ['commented', 'replied', 'mentioned', 'comment_liked']) {
      expect(route(type, mine: true, comment: 'c'), Routes.comment('i', 'c'), reason: type);
    }
    expect(route('commented', mine: true), Routes.comments('i'));
    // One of mine that a moderator removed: about what it was said to.
    expect(route('taken_down', comment: 'c'), Routes.feedItem('i'));
  });

  testWidgets('each kind of news can be kept from ringing', (tester) async {
    registerFallbackValue(const PatchedNotificationSettingsRequest());
    final api = fakeNotifications();
    const all = NotificationSettings(
      live: true,
      discover: true,
      published: true,
      comments: true,
      reactions: true,
      followers: true,
      reminders: true,
    );
    when(api.notificationsSettingsRetrieve).thenAnswer((_) async => all);
    var works = true;
    when(() => api.notificationsSettingsPartialUpdate(body: any(named: 'body')))
        .thenAnswer((_) async => works ? all : throw Exception('no'));
    await pumpRouted(tester, [
      notificationsApiProvider.overrideWithValue(api),
    ], const NotificationSettingsPage());
    bool on(String key) => tester.widget<RingSwitch>(find.byKey(Key('ring-$key'))).value;

    await tester.tap(find.text('Live from someone new'));
    await tester.pumpAndSettle();
    expect((on('discover'), on('live')), (false, true));
    final body =
        verify(() => api.notificationsSettingsPartialUpdate(body: captureAny(named: 'body')))
                .captured
                .single
            as PatchedNotificationSettingsRequest;
    expect((body.discover, body.live), (false, null));

    await tester.ensureVisible(find.byKey(const Key('ring-comments')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comments'));
    await tester.pumpAndSettle();
    expect((on('comments'), on('reactions')), (false, true));
    final next =
        verify(() => api.notificationsSettingsPartialUpdate(body: captureAny(named: 'body')))
                .captured
                .single
            as PatchedNotificationSettingsRequest;
    expect((next.comments, next.reactions), (false, null));

    await tester.ensureVisible(find.text('Reminders'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reminders'));
    await tester.pumpAndSettle();
    expect((on('reminders'), on('followers')), (false, true));

    works = false;
    await tester.tap(find.text('New followers'));
    await tester.pumpAndSettle();
    expect(on('followers'), isTrue); // back, as the server has it
  });

  testWidgets('a profile can be followed and unfollowed', (tester) async {
    final api = fakeFeed();
    var following = false;
    when(() => api.feedAuthorsRetrieve(handle: 'ana')).thenAnswer(
      (_) async => AuthorProfile.fromJson({
        'pages': 0,
        'drawer': 0,
        'made': 0,
        'drawer_tags': <Object>[],
        'favorites': <Object>[],
        'web_url': null,
        'handle': 'ana',
        'name': 'Ana',
        'avatar': null,
        'bio': '',
        'creations': 2,
        'follower_count': following ? 1 : 0,
        'following_count': 0,
        'is_following': following,
        'live_bell': false,
      }),
    );
    when(() => api.feedAuthorsFollowCreate(handle: 'ana')).thenAnswer((_) async {
      following = true;
      return AuthorProfile.fromJson({
        'pages': 0,
        'drawer': 0,
        'made': 0,
        'drawer_tags': <Object>[],
        'favorites': <Object>[],
        'web_url': null,
        'handle': 'ana',
        'name': 'Ana',
        'avatar': null,
        'bio': '',
        'creations': 2,
        'follower_count': 1,
        'following_count': 0,
        'is_following': true,
        'live_bell': false,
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

  testWidgets('who doesn’t follow can still be told of a live', (tester) async {
    final api = fakeFeed();
    var (bell, following, works) = (false, false, true);
    AuthorProfile ana() => AuthorProfile.fromJson({
      'pages': 0,
      'drawer': 0,
      'made': 0,
      'drawer_tags': <Object>[],
      'favorites': <Object>[],
      'web_url': null,
      'handle': 'ana',
      'name': 'Ana',
      'avatar': null,
      'bio': 'Paper and tea.',
      'creations': 2,
      'follower_count': 12,
      'following_count': 0,
      'is_following': following,
      'live_bell': bell,
    });
    when(() => api.feedAuthorsRetrieve(handle: 'ana')).thenAnswer((_) async => ana());
    when(() => api.feedAuthorsBellCreate(handle: 'ana')).thenAnswer((_) async {
      if (!works) throw Exception('no');
      bell = true;
      return ana();
    });
    when(() => api.feedAuthorsBellDestroy(handle: 'ana')).thenAnswer((_) async => bell = false);
    when(() => api.feedAuthorsFollowCreate(handle: 'ana')).thenAnswer((_) async {
      (bell, following) = (false, true);
      return ana();
    });
    await pumpRouted(tester, [
      feedApiProvider.overrideWithValue(api),
      myProfileProvider.overrideWith((ref) async => profile(handle: 'budi', name: 'Budi')),
    ], const AuthorPage(handle: 'ana'));
    await shot(tester, 'bell');

    works = false;
    await tester.tap(find.text('Remind me when they go live'));
    await tester.pumpAndSettle();
    expect(find.text('Remind me when they go live'), findsOneWidget); // it didn't
    works = true;
    await tester.tap(find.text('Remind me when they go live'));
    await tester.pumpAndSettle();
    await shot(tester, 'bell_on');
    await tester.tap(find.text('You’ll hear when they go live'));
    await tester.pumpAndSettle();
    expect(find.text('Remind me when they go live'), findsOneWidget);
    // Followers hear of it anyway.
    await tester.tap(find.widgetWithText(FilledButton, 'Follow'));
    await tester.pumpAndSettle();
    expect(find.textContaining('go live'), findsNothing);
  });
}
