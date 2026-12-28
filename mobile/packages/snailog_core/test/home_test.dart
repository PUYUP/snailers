import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/tabs.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart'
    show myProfileProvider;
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/features/home/home_providers.dart';
import 'package:snailog_core/src/features/live/presentation/live_card.dart';
import 'package:snailog_core/src/features/modules/presentation/module_scope.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_collection.dart';
import 'support/hobbies.dart';

class MockHomeClient extends Mock implements HomeClient {}

class MockNotificationsClient extends Mock implements NotificationsClient {}

MockNotificationsClient unread(int count) {
  final api = MockNotificationsClient();
  when(api.notificationsUnreadCountRetrieve)
      .thenAnswer((_) async => UnreadCount.fromJson({'count': count, 'modules': <Object>[]}));
  return api;
}

Home homePeek({
  int materials = 0,
  int tools = 0,
  int creations = 0,
  int live = 0,
  bool beenLive = true,
  List<String> photos = const [],
  List<LiveSession> liveNow = const [],
  List<Replay> replay = const [],
}) => Home(
  materials: HomePart(count: materials, photos: photos),
  tools: HomePart(count: tools, photos: photos),
  creations: HomePart(count: creations, photos: photos),
  feedPhotos: photos,
  live: live,
  liveNow: liveNow,
  replay: replay,
  beenLive: beenLive,
  stats: const StatsSummary(
    minutes: 580,
    spent: '2670500.00',
    currency: 'IDR',
    creations: 49,
    favourites: [],
  ),
);

Future<void> pumpHome(
  WidgetTester tester,
  Hobby hobby, {
  int unreadCount = 0,
  FutureOr<Home> Function()? peek,
}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        hobbyProvider.overrideWithValue(hobby),
        notificationsApiProvider.overrideWithValue(unread(unreadCount)),
        homeProvider.overrideWith((ref) async => await peek?.call() ?? homePeek(creations: 1)),
        myProfileProvider.overrideWith(
          (ref) async => const Profile(
            handle: 'ana',
            name: 'Ana',
            bio: '',
            avatar: null,
            webPage: false,
            webUrl: null,
          ),
        ),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light(),
        routerConfig: GoRouter(
          routes: [
            GoRoute(path: Routes.home, builder: (_, _) => const AppHomePage()),
            for (final path in [
              Routes.feed,
              Routes.materials,
              Routes.tools,
              Routes.live,
              Routes.me,
              Routes.stats,
              Routes.book,
            ])
              GoRoute(path: path, builder: (_, _) => Text('page $path')),
            GoRoute(path: '/notifications', builder: (_, _) => const Text('inbox')),
            GoRoute(
              path: '/live/sessions/:id',
              builder: (_, state) => Text('session ${state.pathParameters['id']}'),
            ),
            GoRoute(path: Routes.profile, builder: (_, _) => const Text('account')),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets("home is a grid of the app's parts, named for its hobby, no tab bar", (tester) async {
    await pumpHome(tester, journalApp);
    expect(find.bySemanticsLabel('snailog journal'), findsOneWidget);
    for (final label in [
      'Feed',
      'Materials',
      'Tools',
      'Live',
      'Paper journal',
      'Notifications',
      'Account',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.text('page /tools'), findsOneWidget);
  });

  testWidgets('someone live comes first, each on a page of their own', (tester) async {
    LiveSession live(String id, String name, {bool mine = false}) => LiveSession.fromJson({
      'id': id,
      'author': {'handle': 'nala', 'name': 'Nala', 'avatar': null},
      'creation_id': 'c',
      'module': 'journaling',
      'name': name,
      'sensitive': false,
      'pack': '',
      'status': 'cutting leaves',
      'started_at': DateTime.now().subtract(const Duration(minutes: 24)).toIso8601String(),
      'ended_at': null,
      'finished': false,
      'is_live': true,
      'watching': 12,
      'mine': mine,
      'cover': null,
      'photos': mine ? <String>[] : ['https://x.test/1.jpg', 'https://x.test/2.jpg'],
      'materials_used': 0,
      'material_photos': <String>[],
    });
    await pumpHome(
      tester,
      journalApp,
      peek: () => homePeek(
        creations: 1,
        live: 2,
        liveNow: [live('a', 'My page', mine: true), live('b', 'Garden letters')],
      ),
    );
    expect(find.text('You’re live, 12 watching'), findsOneWidget);
    expect(find.text('“cutting leaves”'), findsOneWidget); // no photo yet
    await tester.drag(find.text('My page'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Nala, 12 watching'), findsOneWidget);
    await tester.tap(find.text('Watch').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('session b'), findsOneWidget);
  });

  testWidgets('with nobody live a finished one plays fast', (tester) async {
    await pumpHome(
      tester,
      journalApp,
      peek: () => homePeek(
        creations: 1,
        replay: const [
          Replay(
            id: 'r',
            creationId: 'c',
            name: 'Night pages',
            pack: '',
            author: Author(handle: 'raka', name: 'Raka', avatar: null),
            minutes: 48,
            photos: ['https://x.test/1.jpg', 'https://x.test/2.jpg', 'https://x.test/3.jpg'],
          ),
        ],
      ),
    );
    int shown() => tester.widget<LiveSlides>(find.byType(LiveSlides)).current;
    expect(find.text('Night pages by Raka, 48 m'), findsOneWidget);
    final seen = <int>{};
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 900));
      seen.add(shown());
    }
    expect(seen, {0, 1, 2});
    await tester.tap(find.text('Watch how it came together'));
    await tester.pumpAndSettle();
    expect(find.text('session r'), findsOneWidget);
  });

  testWidgets('each app names its parts in its own words', (tester) async {
    await pumpHome(tester, catchApp);
    expect(find.bySemanticsLabel('snailog catch'), findsOneWidget);
    expect(find.text('Tackle'), findsOneWidget);
    expect(find.text('Bait'), findsOneWidget);
    expect(find.text('Tools'), findsNothing);
  });

  testWidgets('the Notifications box shows how many are unread', (tester) async {
    await pumpHome(tester, journalApp, unreadCount: 3);
    expect(find.text('3'), findsOneWidget);
    expect(find.bySemanticsLabel('Notifications, 3 unread'), findsOneWidget);
    await tester.ensureVisible(find.text('Notifications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('inbox'), findsOneWidget);
  });

  testWidgets('home peeks into each part, afresh after a visit', (tester) async {
    var materials = 31;
    await pumpHome(
      tester,
      journalApp,
      peek: () => homePeek(materials: materials, tools: 11, creations: 24, live: 2),
    );
    for (final text in ['31', '11', '24', '2 live now', '@ana']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.bySemanticsLabel('Materials, 31'), findsOneWidget);
    expect(find.bySemanticsLabel('Live, 2 now'), findsOneWidget);

    await tester.tap(find.text('Materials'));
    await tester.pumpAndSettle();
    materials = 32; // one was added there
    tester.element(find.text('page /materials')).pop();
    await tester.pumpAndSettle();
    expect(find.text('32'), findsOneWidget);
  });

  testWidgets('nothing on home moves when its photos come in', (tester) async {
    final read = Completer<Home>();
    await pumpHome(tester, journalApp, peek: () => read.future);
    final before = tester.getRect(find.text('Account'));
    const photos = ['https://x.test/1.jpg', 'https://x.test/2.jpg', 'https://x.test/3.jpg'];
    read.complete(homePeek(materials: 3, tools: 3, creations: 3, photos: photos));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsNWidgets(3));
    expect(tester.getRect(find.text('Account')), before);
  });

  testWidgets('home fits a small phone with large text, and works when nothing loads', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpHome(tester, journalApp, peek: () => throw Exception('offline'));
    tester.view.physicalSize = const Size(320 * 3, 568 * 3);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Materials'), findsOneWidget);
    expect(find.text('0'), findsNothing); // not known isn't none
  });

  testWidgets("home asks once, for the app's hobby", (tester) async {
    final api = MockHomeClient();
    when(() => api.homeRetrieve(module: any(named: 'module')))
        .thenAnswer((_) async => homePeek(creations: 1));
    final container = ProviderContainer(
      overrides: [
        hobbyProvider.overrideWithValue(catchApp),
        homeApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);
    container.listen(homeProvider, (_, _) {});
    await container.read(homeProvider.future);
    verify(() => api.homeRetrieve(module: HomeRetrieveModule.fishing)).called(1);
  });

  testWidgets("a section shows only the app's hobby, in its words", (tester) async {
    final api = emptyCollection();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [collectionApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ModuleScope(
            hobby: catchApp,
            child: GearTab(kind: KindEnum.durable),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tackle'), findsOneWidget);
    expect(find.byTooltip('Home'), findsOneWidget);
    final modules = verify(
      () => api.collectionItemsList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        module: captureAny(named: 'module'),
        kind: any(named: 'kind'),
        inventory: any(named: 'inventory'),
        status: any(named: 'status'),
        retired: any(named: 'retired'),
        archived: any(named: 'archived'),
        draft: any(named: 'draft'),
        tag: any(named: 'tag'),
        q: any(named: 'q'),
      ),
    ).captured;
    expect(modules, isNotEmpty);
    expect(modules.every((m) => m == CollectionItemsListModule.fishing), isTrue);
  });

  testWidgets('the journal book opens from the paper of the stats', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpHome(tester, journalApp);
    expect(find.bySemanticsLabel('Journal book'), findsOneWidget);
    await tester.tap(find.text('Journal book'));
    await tester.pumpAndSettle();
    expect(find.text('page ${Routes.book}'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('home sums up the stats, and opens them', (tester) async {
    await pumpHome(tester, journalApp);
    expect(find.text('9 h 40 m'), findsOneWidget);
    expect(find.text('IDR 2,670,500'), findsOneWidget);
    await tester.tap(find.text('My stats'));
    await tester.pumpAndSettle();
    expect(find.text('page ${Routes.stats}'), findsOneWidget);
  });

  testWidgets('a new member is led by three stamps, one after the other', (tester) async {
    var home = homePeek(beenLive: false);
    await pumpHome(tester, journalApp, peek: () => home);
    expect(find.text('Three stamps to start'), findsOneWidget);
    expect(find.text('My stats'), findsNothing); // all zeros
    expect(find.bySemanticsLabel('Stocked, next'), findsOneWidget);

    Future<void> again() async {
      ProviderScope.containerOf(tester.element(find.text('Feed'))).invalidate(homeProvider);
      await tester.pumpAndSettle();
    }

    home = homePeek(materials: 1, beenLive: false);
    await again();
    expect(find.bySemanticsLabel('Stocked, done'), findsOneWidget);
    expect(find.text('Add a paper journal'), findsOneWidget);

    home = homePeek(materials: 1, creations: 1, beenLive: false);
    await again();
    expect(find.text('My stats'), findsOneWidget);
    await tester.tap(find.text('Try going live'));
    await tester.pumpAndSettle();
    expect(find.text('page /live'), findsOneWidget);
    home = homePeek(materials: 1, creations: 1);
    tester.element(find.text('page /live')).pop();
    await tester.pumpAndSettle();
    expect(find.text('All three stamps!'), findsOneWidget);
    await tester.tap(find.text('Let’s go'));
    await tester.pumpAndSettle();
    expect(find.text('All three stamps!'), findsNothing);
  });

  testWidgets('the first steps fit a small phone with large text, and can be skipped', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpHome(tester, journalApp, peek: () => homePeek(beenLive: false));
    tester.view.physicalSize = const Size(320 * 3, 568 * 3);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Three stamps to start'), findsNothing);
    expect(find.text('My stats'), findsOneWidget);
  });
}
