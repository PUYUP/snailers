import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';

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
import 'package:snailog_core/src/features/home/live_paper.dart' show ReplayPaper;
import 'package:snailog_core/src/features/live/application/watched.dart';
import 'package:snailog_core/src/features/home/app_home_page.dart';
import 'package:snailog_core/src/config/app_config.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart'
    show PlannerToday, plannerTodayProvider;
import 'package:snailog_core/src/features/canvas/journal_paper.dart';
import 'package:snailog_core/src/features/canvas/planner.dart' show PlanEntry;
import 'package:snailog_core/src/features/canvas/shelf.dart' show Book, BookSize, Cover;
import 'package:snailog_core/src/features/home/home_order.dart';
import 'package:snailog_core/src/features/home/home_providers.dart';
import 'package:snailog_core/src/features/live/presentation/live_card.dart';
import 'package:snailog_core/src/features/modules/presentation/module_scope.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/features/stats/recaps.dart' show todayProvider;
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';

import 'package:snailog_core/src/features/video/video_store.dart' show videoStoreProvider;

import 'package:snailog_core/src/core/network/api_providers.dart' show tokenStorageProvider;

import 'support/fake_videos.dart';
import 'support/fake_collection.dart';
import 'support/hobbies.dart';

/// A look at planners that have nothing in them.
class _Planners extends Fake implements PlannerToday {
  _Planners([this.names = const []]);

  final List<String> names;

  @override
  DateTime get day => DateTime(2027, 1, 6);
  @override
  List<Book> get planners => [
    for (final name in names)
      Book(
        id: name,
        name: name,
        size: BookSize.a5,
        cover: const Cover(color: Color(0xFF84492A)),
        pages: const [],
      ),
  ];
  @override
  List<PlanEntry> get tasks => const [];
  @override
  PlanEntry? get next => null;
  @override
  List<(Book, List<PlanEntry>)> get left => const [];
}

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
  SharedPreferences? preferences,
  bool digital = AppConfig.journalCanvas,
  PlannerToday? planners,
  DateTime? today,
  Home? before,
}) async {
  // Tall enough to hold every paper: those out of sight aren't built.
  tester.view
    ..physicalSize = const Size(1206, 5700)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        hobbyProvider.overrideWithValue(hobby),
        hasDigitalProvider.overrideWithValue(digital),
        todayProvider.overrideWithValue(today ?? DateTime(2027, 1, 20)),
        videoStoreProvider.overrideWith((_) async => NoVideos()),
        tokenStorageProvider.overrideWithValue(NoTokens()),
        if (digital) ...[
          journalPeekProvider.overrideWith((_) async => const []),
          plannerTodayProvider.overrideWith((_) async => planners ?? _Planners()),
        ],
        if (preferences != null) preferencesProvider.overrideWithValue(preferences),
        notificationsApiProvider.overrideWithValue(unread(unreadCount)),
        homeProvider.overrideWith((ref) async => await peek?.call() ?? homePeek(creations: 1)),
        homeBeforeProvider.overrideWith((ref) async => before),
        myProfileProvider.overrideWith(
          (ref) async => const Profile(
            handle: 'ana',
            name: 'Ana',
            bio: '',
            avatar: null,
            whoComments: WhoCommentsEnum.everyone,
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
              Routes.canvas,
              Routes.planners(),
            ])
              GoRoute(path: path, builder: (_, _) => Text('page $path')),
            GoRoute(
              path: '/items/new/:kind',
              builder: (_, state) => Text('new ${state.pathParameters['kind']}'),
            ),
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
    var private = false;
    LiveSession live(String id, String name, {bool mine = false}) => LiveSession.fromJson({
      'id': id,
      'author': {'handle': 'nala', 'name': 'Nala', 'avatar': null},
      'creation_id': 'c',
      'module': 'journaling',
      'name': name,
      'sensitive': false,
      'visibility': mine && private ? 'private' : 'public',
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

    // A private one is mine alone: it's the way back to it, and says so.
    await tester.pumpWidget(const SizedBox());
    private = true;
    await pumpHome(
      tester,
      journalApp,
      peek: () => homePeek(creations: 1, live: 1, liveNow: [live('a', 'My page', mine: true)]),
    );
    expect(find.text('You’re live, private'), findsOneWidget);
    await tester.tap(find.text('Continue').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('session a'), findsOneWidget);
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

  testWidgets('what was watched wasn’t missed: another one, or none', (tester) async {
    Replay ended(String id, String name) => Replay(
      id: id,
      creationId: 'c$id',
      name: name,
      pack: '',
      author: const Author(handle: 'raka', name: 'Raka', avatar: null),
      minutes: 48,
      photos: const ['https://x.test/1.jpg'],
    );
    await pumpHome(
      tester,
      journalApp,
      peek: () => homePeek(creations: 1, replay: [ended('a', 'First'), ended('b', 'Second')]),
    );
    final app = ProviderScope.containerOf(tester.element(find.byType(ReplayPaper)));
    expect(find.text('First by Raka, 48 m'), findsOneWidget);
    app.read(watchedLivesProvider.notifier).saw('a');
    await tester.pump();
    expect(find.text('Second by Raka, 48 m'), findsOneWidget);
    app.read(watchedLivesProvider.notifier).saw('b');
    await tester.pump();
    expect(find.byType(ReplayPaper), findsNothing);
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
    for (final text in ['31', '11', '24 creations', '2', '@ana']) {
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
    expect(find.text('3'), findsNWidgets(2));
    expect(find.text('3 creations'), findsOneWidget);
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
    Future<void> scrollTo(String label) =>
        tester.scrollUntilVisible(find.text(label), 150, scrollable: find.byType(Scrollable).first);
    await scrollTo('Materials');
    expect(find.text('0'), findsNothing); // not known isn't none
    await scrollTo('Account');
    expect(tester.takeException(), isNull);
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

  testWidgets('the journal book is one of the things of a paper journal', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpHome(tester, journalApp);
    expect(find.bySemanticsLabel('Journal'), findsOneWidget);
    await tester.tap(find.text('Journal'));
    await tester.pumpAndSettle();
    expect(find.text('page ${Routes.book}'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a creation is logged right from home', (tester) async {
    await pumpHome(tester, journalApp);
    await tester.tap(find.text('Log a creation'));
    await tester.pumpAndSettle();
    expect(find.text('new creation'), findsOneWidget);
  });

  testWidgets('home sums up the stats, and opens them', (tester) async {
    await pumpHome(tester, journalApp);
    expect(find.text('9 h 40 m'), findsOneWidget);
    expect(find.text('IDR 2,670,500'), findsOneWidget);
    await tester.tap(find.text('My stats'));
    await tester.pumpAndSettle();
    expect(find.text('page ${Routes.stats}'), findsOneWidget);
  });

  testWidgets('who is new is asked where to start, and paper leads to the first steps', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await pumpHome(
      tester,
      journalApp,
      digital: true,
      preferences: preferences,
      peek: () => homePeek(beenLive: false),
    );
    expect(find.text('Where do you want to start?'), findsOneWidget);
    expect(find.text('Three stamps to start'), findsNothing);
    expect(find.text('My stats'), findsNothing);
    final ways = [
      for (final way in [
        'Paper journal, What you make on paper',
        'Digital journal, Decorate a page by hand',
      ])
        tester.getSize(find.bySemanticsLabel(way)),
    ];
    expect(ways.first, ways.last);
    await tester.tap(find.text('Paper journal').first);
    await tester.pumpAndSettle();
    expect(find.text('Where do you want to start?'), findsNothing);
    expect(find.text('Three stamps to start'), findsOneWidget);
  });

  testWidgets('starting digital opens a page, and its card is the first from then on', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await pumpHome(
      tester,
      journalApp,
      digital: true,
      preferences: preferences,
      peek: () => homePeek(beenLive: false),
    );
    await tester.tap(find.text('Digital journal').first);
    await tester.pumpAndSettle();
    expect(find.text('page /canvas'), findsOneWidget);
    tester.element(find.text('page /canvas')).pop();
    await tester.pumpAndSettle();
    expect(find.text('Where do you want to start?'), findsNothing);
    expect(find.text('Three stamps to start'), findsNothing);
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('Digital journal'), lessThan(top('Paper journal')));
  });

  testWidgets('it’s there at once as it was the last time, until the server has said', (
    tester,
  ) async {
    final said = Completer<Home>();
    await pumpHome(
      tester,
      journalApp,
      digital: false,
      before: homePeek(creations: 12, materials: 34),
      peek: () => said.future,
    );
    expect(find.text('My stats'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Paper journal.*12')), findsOneWidget);
    said.complete(homePeek(creations: 13, materials: 34));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Paper journal.*13')), findsOneWidget);
  });

  testWidgets('who has something already is not asked', (tester) async {
    await pumpHome(
      tester,
      journalApp,
      digital: true,
      peek: () => homePeek(materials: 1, beenLive: false),
    );
    expect(find.text('Where do you want to start?'), findsNothing);
    expect(find.text('Three stamps to start'), findsOneWidget);
  });

  testWidgets('a new member is led by three stamps, one after the other', (tester) async {
    var home = homePeek(beenLive: false);
    await pumpHome(tester, journalApp, digital: false, peek: () => home);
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
    await pumpHome(tester, journalApp, digital: false, peek: () => homePeek(beenLive: false));
    tester.view.physicalSize = const Size(320 * 3, 568 * 3);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Three stamps to start'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('My stats'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets('a paper is held and dragged to another place, and stays there', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    await pumpHome(tester, journalApp, preferences: preferences);
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('Paper journal'), lessThan(top('Feed')));
    expect(top('Feed'), lessThan(top('My stats')));

    final hold = await tester.startGesture(tester.getCenter(find.text('Feed')));
    await tester.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 12; i++) {
      await hold.moveBy(const Offset(0, -50));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await hold.up();
    await tester.pumpAndSettle();
    expect(find.text('page /feed'), findsNothing);
    expect(top('Feed'), lessThan(top('Paper journal')));
    // A tap is still a tap, and the order is there the next time.
    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.text('page /tools'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pumpHome(tester, journalApp, preferences: preferences);
    expect(top('Feed'), lessThan(top('Paper journal')));
  });

  test('cards out of sight keep their place, new ones get theirs', () async {
    SharedPreferences.setMockInitialValues({
      'home_order': ['stats', 'gone', 'feed', 'paper', 'rest'],
    });
    final container = ProviderContainer(
      overrides: [preferencesProvider.overrideWithValue(await SharedPreferences.getInstance())],
    );
    addTearDown(container.dispose);
    const digital = HomeCard.digital, planner = HomeCard.planner;
    expect(container.read(homeOrderProvider), [
      HomeCard.stats, HomeCard.feed, HomeCard.paper, digital, planner, HomeCard.rest, //
    ]);
    container
        .read(homeOrderProvider.notifier)
        .move([HomeCard.stats, HomeCard.feed, HomeCard.paper, HomeCard.rest], 0, 3);
    expect(container.read(homeOrderProvider), [
      HomeCard.feed, HomeCard.paper, HomeCard.rest, digital, planner, HomeCard.stats, //
    ]);
  });

  testWidgets('a planner has a card: small at first, on top once there is one', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    Future<void> home([List<String> names = const []]) => pumpHome(
      tester,
      journalApp,
      digital: true,
      preferences: preferences,
      planners: _Planners(names),
    );
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    await home();
    expect(top('Planner'), greaterThan(top('Digital journal')));
    expect(top('Planner'), lessThan(top('Feed')));
    await tester.tap(find.text('Planner'));
    await tester.pumpAndSettle();
    expect(find.text('page /canvas/planners'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await home(['My days', 'Work']);
    expect(
      find.text('Wednesday, January 6${DateTime.now().year == 2027 ? '' : ', 2027'}'),
      findsOneWidget,
    );
    expect(find.text('No tasks for today yet'), findsOneWidget);
    expect(top('Planner'), lessThan(top('Paper journal')));
    // Two of them: which one is asked there.
    await tester.tap(find.text('Planner'));
    await tester.pumpAndSettle();
    expect(find.text('page /canvas/planners'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    // Put elsewhere it stays there.
    final container = ProviderContainer(
      overrides: [preferencesProvider.overrideWithValue(preferences)],
    );
    addTearDown(container.dispose);
    final order = container.read(homeOrderProvider);
    expect(order.first, HomeCard.planner);
    container.read(homeOrderProvider.notifier).move(order, 0, 2);
    await home(['My days', 'Work']);
    expect(top('Planner'), greaterThan(top('Digital journal')));
  });

  testWidgets('how it looks', (tester) async {
    const shots = String.fromEnvironment('SHOTS');
    await tester.runAsync(() async {
      for (final file in ['Caveat', 'PlusJakartaSans']) {
        final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
        await (FontLoader(
          'packages/snailog_core/$file',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
    await pumpHome(
      tester,
      journalApp,
      digital: true,
      peek: () => const bool.fromEnvironment('ASKED')
          ? homePeek(beenLive: false)
          : homePeek(materials: 23, tools: 8, creations: 49),
    );
    tester.view
      ..physicalSize = const Size(720, 2100)
      ..devicePixelRatio = 2;
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.ancestor(of: find.byType(AppHomePage), matching: find.byType(RepaintBoundary)).first,
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/home.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: const String.fromEnvironment('SHOTS') == '');
}
