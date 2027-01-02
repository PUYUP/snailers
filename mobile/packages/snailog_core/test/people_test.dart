import 'package:camera/camera.dart' show CameraDescription;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/search_page.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/presentation/live_session_page.dart';
import 'package:snailog_core/src/features/live/presentation/live_tab.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart';
import 'package:snailog_core/src/features/people/choose_people.dart';
import 'package:snailog_core/src/features/people/door.dart';
import 'package:snailog_core/src/features/people/guests.dart';
import 'package:snailog_core/src/features/people/people_providers.dart';
import 'package:snailog_core/src/features/people/person_tile.dart';
import 'package:snailog_core/src/features/shared_links/shared_page.dart';
import 'package:snailog_core/src/features/video/stage_camera.dart' show camerasProvider;
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'live_test.dart'
    show MockLiveClient, creationId, fakeLive, noteEntry, sessionId, sessionJson;
import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/fake_people.dart';
import 'support/fake_server.dart';
import 'support/hobbies.dart';
import 'support/shots.dart';

class _FakeAuthor extends Fake implements AuthorProfile {}

class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

DioException _missing() {
  final options = RequestOptions();
  return DioException.badResponse(
    statusCode: 404,
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: 404),
  );
}

Profile _me({String? handle = 'ana'}) => profile(handle: handle);

void main() {
  late PeopleThere there;
  late MockFeedClient feed;
  late MockLiveClient live;

  setUpAll(() async {
    await loadLetters(always: true);
    registerFallbackValue(
      const StartRequest(name: '', visibility: VisibilityEnum.public, sensitive: false),
    );
    registerFallbackValue(const FinishRequest());
  });

  setUp(() {
    there = PeopleThere(FakeServer());
    feed = fakeFeed();
    live = fakeLive();
    // Following is all it takes for what's for followers.
    when(() => feed.feedAuthorsFollowCreate(handle: any(named: 'handle'))).thenAnswer((_) async {
      if (there.door case final door? when door['visibility'] == 'followers') {
        door['state'] = 'open';
      }
      return _FakeAuthor();
    });
    when(() => feed.feedAuthorsFollowDestroy(handle: any(named: 'handle')))
        .thenAnswer((_) async {});
  });

  tearDown(() => appLanguage = AppLanguage.english);

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(402, 874),
    double text = 1,
    Profile? me,
    bool settles = true,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          peopleApiProvider.overrideWithValue(there.client),
          feedApiProvider.overrideWithValue(feed),
          liveApiProvider.overrideWithValue(live),
          collectionApiProvider.overrideWithValue(emptyCollection()),
          tokenStorageProvider.overrideWithValue(_NoTokens()),
          camerasProvider.overrideWithValue(() async => <CameraDescription>[]),
          myProfileProvider.overrideWith((ref) async => me ?? _me()),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => home),
              GoRoute(
                path: '/live/sessions/:id',
                builder: (_, state) => Text('session ${state.pathParameters['id']}'),
              ),
              GoRoute(
                path: '/authors/:handle',
                builder: (_, state) => Text('page of ${state.pathParameters['handle']}'),
              ),
              GoRoute(path: '/profile/edit', builder: (_, _) => const Text('my profile')),
            ],
          ),
        ),
      ),
    );
    if (settles) await tester.pumpAndSettle();
  }

  /// A spinner that waits for somebody never settles.
  Future<void> some(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> look(WidgetTester tester, String words) async {
    await tester.enterText(find.byKey(const Key('find-people')), words);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  Widget opens(void Function(BuildContext) what) => Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(onPressed: () => what(context), child: const Text('go')),
      ),
    ),
  );

  Widget door({String id = 'l1', void Function(Door door)? onOpen}) => DoorPage(
    id: id,
    gone: const Scaffold(body: Text('gone')),
    onOpen: onOpen ?? (_) {},
  );

  group('the door', () {
    testWidgets('who asks to come in is let in, and it opens by itself', (tester) async {
      there.door = there.shut();
      final opened = <Door>[];
      await pump(tester, door(onOpen: opened.add));
      expect(find.text('Sari Dewi is live for chosen people'), findsOneWidget);
      expect(find.text('@sari'), findsOneWidget);
      await shot(tester, 'door-shut');

      await tester.tap(find.text('Ask to come in'));
      await some(tester);
      expect(find.text('Sari Dewi knows you’re here'), findsOneWidget);
      await shot(tester, 'door-asking');
      await tester.pump(const Duration(seconds: 5));
      await some(tester);
      expect(opened, isEmpty);

      there.door!['state'] = 'open';
      await tester.pump(const Duration(seconds: 5));
      await some(tester);
      expect(opened.single.liveSessionId, 'l1');
      // Once, and nobody asks any more.
      there.server.forgetAsked();
      await tester.pump(const Duration(seconds: 15));
      expect(there.server.asked, isEmpty);
      expect(opened, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('asking is taken back', (tester) async {
      there.door = there.shut(state: 'asking');
      await pump(tester, door(), settles: false);
      await some(tester);
      await tester.tap(find.text('Don’t ask any more'));
      await some(tester);
      expect(there.door!['state'], 'shut');
      expect(find.text('Ask to come in'), findsOneWidget);
      there.server.forgetAsked();
      await tester.pump(const Duration(seconds: 15));
      expect(there.server.asked, isEmpty);
    });

    testWidgets('made private while they wait: it isn’t there', (tester) async {
      there.door = there.shut(state: 'asking');
      await pump(tester, door(), settles: false);
      await some(tester);
      there.door = null;
      await tester.pump(const Duration(seconds: 5));
      await some(tester);
      expect(find.text('gone'), findsOneWidget);
    });

    testWidgets('no connection while they wait: they go on waiting', (tester) async {
      there.door = there.shut(state: 'asking');
      await pump(tester, door(), settles: false);
      await some(tester);
      there.server.unreachable = true;
      await tester.pump(const Duration(seconds: 5));
      await some(tester);
      expect(find.text('Sari Dewi knows you’re here'), findsOneWidget);
      there.server.unreachable = false;
      there.door!['state'] = 'refused';
      await tester.pump(const Duration(seconds: 5));
      await some(tester);
      expect(find.text('This one isn’t open for you'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      await shot(tester, 'door-refused');
    });

    testWidgets('what’s for followers opens by following', (tester) async {
      there.door = there.shut(visibility: 'followers', live: null);
      final opened = <Door>[];
      await pump(tester, door(onOpen: opened.add));
      expect(find.text('Sari Dewi shares this with their followers'), findsOneWidget);
      await shot(tester, 'door-followers');
      await tester.tap(find.text('Follow Sari Dewi'));
      await some(tester);
      verify(() => feed.feedAuthorsFollowCreate(handle: 'sari')).called(1);
      expect(opened, hasLength(1));
    });

    testWidgets('who has no @handle picks one first', (tester) async {
      there.door = there.shut();
      await pump(tester, door(), me: _me(handle: null));
      expect(find.text('Ask to come in'), findsNothing);
      await tap(tester, find.text('Pick a handle'));
      expect(find.text('my profile'), findsOneWidget);
    });

    testWidgets('no door, or no connection', (tester) async {
      await pump(tester, door());
      expect(find.text('gone'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      there.server.unreachable = true;
      await pump(tester, door());
      expect(find.text('gone'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
      there
        ..server.unreachable = false
        ..door = there.shut();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Ask to come in'), findsOneWidget);
    });

    testWidgets('a link to it leads there, and a live behind its own address too', (tester) async {
      when(() => feed.feedRetrieve(id: any(named: 'id'))).thenAnswer((_) async => throw _missing());
      when(() => feed.feedDrawerRetrieve(id: any(named: 'id')))
          .thenAnswer((_) async => throw _missing());
      when(() => live.liveRetrieve(id: any(named: 'id'))).thenAnswer((_) async => throw _missing());
      there.door = there.shut();
      await pump(tester, const SharedPage(itemId: 'c1'));
      expect(find.text('Sari Dewi is live for chosen people'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await pump(tester, const LiveSessionPage(sessionId: sessionId));
      expect(find.text('Ask to come in'), findsOneWidget);
      // Let in while they look: the live is there.
      when(() => live.liveRetrieve(id: any(named: 'id'))).thenAnswer(
        (_) async => LiveSessionDetail.fromJson(
          sessionJson(timeline: [noteEntry('hello there')])..['visibility'] = 'selected',
        ),
      );
      await tester.tap(find.text('Ask to come in'));
      await some(tester);
      there.door!['state'] = 'open';
      await tester.pump(const Duration(seconds: 5));
      await some(tester, 12);
      expect(find.text('hello there'), findsWidgets);
      expect(find.byType(DoorPage), findsNothing);
      // Who watches sees that it's for chosen people, and nothing of who else asks.
      expect(find.bySemanticsLabel('Chosen people, 3 watching'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('a live', () {
    testWidgets('starts for chosen people', (tester) async {
      when(() => live.liveCreate(body: any(named: 'body')))
          .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
      await pump(tester, const LiveTab());
      await tap(tester, find.text('Start'));
      await tester.enterText(find.byKey(const Key('live-name')), 'Our evening');
      await tester.pump();
      for (final who in ['Private', 'Chosen people', 'Followers', 'Link only', 'Public']) {
        expect(find.text(who), findsOneWidget, reason: who);
      }
      await shot(tester, 'start-private');
      await tap(tester, find.text('Followers'));
      expect(find.textContaining('Anyone can follow you without asking.'), findsOneWidget);
      await shot(tester, 'start-followers');
      await tap(tester, find.text('Chosen people'));
      await shot(tester, 'start-chosen');
      await tap(tester, find.byKey(const Key('chosen-people')));
      expect(find.text('Nobody chosen yet'), findsOneWidget);
      expect(find.text('You follow each other  ·  ', findRichText: true), findsNothing);
      await shot(tester, 'choose-nobody');
      await tap(tester, find.byKey(const ValueKey('choose-sari')));
      await look(tester, '@tom');
      await shot(tester, 'choose-found');
      await tap(tester, find.byKey(const ValueKey('choose-tomo')));
      await look(tester, '');
      await shot(tester, 'choose-two');
      await tap(tester, find.text('Done: 2 people'));
      expect(find.text('2 people'), findsOneWidget);
      await shot(tester, 'start-two');
      await tap(tester, find.widgetWithText(FilledButton, 'Start'));
      final body =
          verify(() => live.liveCreate(body: captureAny(named: 'body'))).captured.single
              as StartRequest;
      expect(body.visibility, VisibilityEnum.selected);
      expect(body.guests, ['tomo', 'sari']);
      expect(find.text('session $sessionId'), findsOneWidget);
    });

    testWidgets('chosen and then for everyone after all: nobody is named', (tester) async {
      when(() => live.liveCreate(body: any(named: 'body')))
          .thenAnswer((_) async => LiveSessionDetail.fromJson(sessionJson(mine: true)));
      await pump(tester, const LiveTab());
      await tap(tester, find.text('Start'));
      await tester.enterText(find.byKey(const Key('live-name')), 'Our evening');
      await tap(tester, find.text('Chosen people'));
      await tap(tester, find.byKey(const Key('chosen-people')));
      await tap(tester, find.byKey(const ValueKey('choose-sari')));
      // Closed without the button, they stay chosen.
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(find.text('1 person'), findsOneWidget);
      await tap(tester, find.text('Public'));
      await tap(tester, find.widgetWithText(FilledButton, 'Start'));
      final body =
          verify(() => live.liveCreate(body: captureAny(named: 'body'))).captured.single
              as StartRequest;
      expect((body.visibility, body.guests), (VisibilityEnum.public, null));
    });

    Map<String, Object?> session({int asking = 0, bool live = true}) =>
        sessionJson(mine: true, live: live, timeline: [noteEntry('first page')])..addAll({
          'visibility': 'selected',
          'asking': asking,
          'share_url': 'https://snail.example/s/1/',
        });

    testWidgets('who asks is counted in the bar, and let in or not from there', (tester) async {
      there.asking.addAll(['tomo', 'klara', 'budi', 'mei']);
      there.letIn.add('sari');
      when(
        () => live.liveRetrieve(id: sessionId),
      ).thenAnswer((_) async => LiveSessionDetail.fromJson(session(asking: there.asking.length)));
      await pump(tester, const LiveSessionPage(sessionId: sessionId));
      final pill = find.byKey(const Key('who-watches'));
      expect(
        find.bySemanticsLabel('Chosen people, 3 watching, Would like to come in: 4'),
        findsOneWidget,
      );
      expect(tester.getSize(pill).height, greaterThanOrEqualTo(40));
      await shot(tester, 'stage-asking');
      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(find.text('Would like to come in: 4'), findsOneWidget);
      expect(find.text('Chosen: 1'), findsOneWidget);
      expect(find.text('Copy link'), findsOneWidget);
      await shot(tester, 'guests');

      await tap(tester, find.byKey(const ValueKey('yes-tomo')));
      expect(there.letIn, ['tomo', 'sari']);
      await tap(tester, find.byKey(const ValueKey('no-klara')));
      expect(there.out, ['klara']);
      expect(find.text('Klara isn’t let in. You can still add them yourself.'), findsOneWidget);
      await tap(tester, find.text('Let everyone in'));
      expect(there.letIn, ['mei', 'budi', 'tomo', 'sari']);
      expect(find.textContaining('Would like to come in'), findsNothing);

      // Off again is asked first: they may be watching.
      await tap(tester, find.byKey(const ValueKey('off-tomo')));
      expect(find.text('Take Tomo off?'), findsOneWidget);
      await shot(tester, 'guests-off');
      await tap(tester, find.text('Cancel'));
      expect(there.letIn, contains('tomo'));
      await tap(tester, find.byKey(const ValueKey('off-tomo')));
      await tap(tester, find.widgetWithText(FilledButton, 'Take off'));
      expect(there.letIn, ['mei', 'budi', 'sari']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('what’s made is for the same people', (tester) async {
      there.letIn.addAll(['sari', 'budi']);
      var goesOn = true;
      when(() => live.liveRetrieve(id: sessionId))
          .thenAnswer((_) async => LiveSessionDetail.fromJson(session(live: goesOn)));
      when(
        () => live.liveFinishCreate(
          id: sessionId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async {
        goesOn = false;
        return LiveSessionDetail.fromJson(session(live: false));
      });
      await pump(tester, const LiveSessionPage(sessionId: sessionId));
      await tap(tester, find.widgetWithText(FilledButton, 'Finish'));
      expect(find.text('2 people'), findsOneWidget);
      await shot(tester, 'end-chosen');
      await tester.tap(find.widgetWithText(FilledButton, 'Finish').last);
      await some(tester, 12);
      final told = verify(
        () => live.liveFinishCreate(
          id: sessionId,
          body: captureAny(named: 'body'),
        ),
      ).captured.single;
      expect(told, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('groups', () {
    testWidgets('saved of who was chosen, and added at once the next time', (tester) async {
      var chosen = <Author>[];
      await pump(
        tester,
        opens((context) async => chosen = await ChooseSheet.open(context, chosen) ?? chosen),
      );
      await tap(tester, find.text('go'));
      for (final handle in ['sari', 'budi']) {
        await tap(tester, find.byKey(ValueKey('choose-$handle')));
      }
      await tap(tester, find.text('Save as a group'));
      await shot(tester, 'group-new');
      await tester.enterText(find.byKey(const Key('group-name')), 'Saturday journal club');
      await tester.pump();
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(there.circles.single['name'], 'Saturday journal club');
      expect(there.circles.single['count'], 2);
      expect(find.text('All in'), findsOneWidget);
      await shot(tester, 'choose-group');
      await tap(tester, find.textContaining('Done'));
      expect(handlesOf(chosen), ['budi', 'sari']);

      chosen = [];
      await tap(tester, find.text('go'));
      await tap(tester, find.text('Add all'));
      await tap(tester, find.textContaining('Done'));
      expect(handlesOf(chosen), unorderedEquals(['sari', 'budi']));
    });

    testWidgets('a large one is added whole, also who isn’t shown', (tester) async {
      final many = [for (var n = 0; n < 220; n++) someone('reader$n', following: true)];
      there.people.addAll(many);
      there.circles.addAll([
        there.circle('g1', 'Everyone', [for (final one in many) '${one['handle']}']),
        for (var n = 2; n < 30; n++) there.circle('g$n', 'Group $n', ['sari']),
      ]);
      var chosen = <Author>[];
      await pump(
        tester,
        opens((context) async => chosen = await ChooseSheet.open(context, chosen) ?? chosen),
      );
      await tap(tester, find.text('go'));
      expect(find.text('See all (29)'), findsOneWidget);
      expect(find.text('Group 20'), findsNothing);
      await shot(tester, 'choose-many');
      await tap(tester, find.text('Add all').first);
      await shot(tester, 'choose-many-in');
      await tap(tester, find.text('Done: 220 people'));
      expect(chosen, hasLength(220));
      expect(tester.takeException(), isNull);
    });

    testWidgets('no more than the server takes, and it says so', (tester) async {
      final many = [for (var n = 0; n < 600; n++) someone('reader$n', following: true)];
      there.people.addAll(many);
      there.circles.addAll([
        for (var n = 0; n < 3; n++)
          there.circle('g$n', 'Group $n', [
            for (final one in many.skip(n * 200).take(200)) '${one['handle']}',
          ]),
      ]);
      var chosen = [Author.fromJson(someone('reader0'))];
      await pump(
        tester,
        opens((context) async => chosen = await ChooseSheet.open(context, chosen) ?? chosen),
      );
      await tap(tester, find.text('go'));
      for (var n = 0; n < 3; n++) {
        await tap(
          tester,
          find.descendant(of: find.byKey(ValueKey('group g$n')), matching: find.text('Add all')),
        );
      }
      expect(find.text('You can choose 500 people.'), findsOneWidget);
      await tap(tester, find.text('Done: 500 people'));
      expect({for (final one in chosen) one.handle}, hasLength(500));
      // Who was there stays.
      expect({for (final one in chosen) one.handle}, containsAll(['reader0', 'reader399']));
    });

    testWidgets('changed, and deleted after asking', (tester) async {
      there.circles.add(there.circle('g1', 'Club', ['sari', 'budi']));
      await pump(tester, opens((context) => ChooseSheet.open(context, const [])));
      await tap(tester, find.text('go'));
      await tap(tester, find.text('Club'));
      await tester.enterText(find.byKey(const Key('group-name')), 'Our club');
      await tap(tester, find.byKey(const ValueKey('off-budi')));
      await tap(tester, find.byKey(const ValueKey('choose-klara')).last);
      await shot(tester, 'group-change');
      // Nothing of it counts before it's saved.
      expect(there.server.asked.where((what) => !what.startsWith('GET')), isEmpty);
      await tap(tester, find.widgetWithText(FilledButton, 'Save').last);
      expect(there.server.bodies.where((body) => body.isNotEmpty).single, {
        'name': 'Our club',
        'add': ['klara'],
        'take_off': ['budi'],
      });
      expect(find.text('Our club'), findsOneWidget);

      await tap(tester, find.text('Our club'));
      await tap(tester, find.byTooltip('Delete group'));
      expect(find.text('Delete “Our club”?'), findsOneWidget);
      await shot(tester, 'group-delete');
      await tap(tester, find.widgetWithText(FilledButton, 'Delete group'));
      expect(there.circles, isEmpty);
      expect(find.text('Our club'), findsNothing);
    });
  });

  testWidgets('people are found by their name or @username, and followed', (tester) async {
    await pump(tester, const SearchPage());
    expect(find.text('People you know'), findsOneWidget);
    expect(find.byType(PersonTile), findsNWidgets(3));
    await shot(tester, 'search-people');
    await tester.enterText(find.byKey(const Key('search')), 'tomo');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('person tomo'));
    expect(find.byType(PersonTile), findsOneWidget);
    await tap(tester, find.descendant(of: row, matching: find.text('Follow')));
    expect(find.descendant(of: row, matching: find.text('Following')), findsOneWidget);
    verify(() => feed.feedAuthorsFollowCreate(handle: 'tomo')).called(1);
    await shot(tester, 'search-found');
    await tap(tester, find.descendant(of: row, matching: find.text('Following')));
    verify(() => feed.feedAuthorsFollowDestroy(handle: 'tomo')).called(1);
    await tester.enterText(find.byKey(const Key('search')), 'nobody');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    expect(find.textContaining('their whole @username'), findsOneWidget);
    await shot(tester, 'search-nobody');
    await tester.enterText(find.byKey(const Key('search')), 'sari');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Sari Dewi'));
    expect(find.text('page of sari'), findsOneWidget);
  });

  testWidgets('hundreds of them come a part at a time', (tester) async {
    there.people.addAll([for (var n = 0; n < 300; n++) someone('reader$n', name: 'Reader $n')]);
    await pump(tester, const SearchPage());
    there.server.forgetAsked();
    await tester.enterText(find.byKey(const Key('search')), 'reader');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(there.server.asked, hasLength(1));
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await tester.pumpAndSettle();
    }
    expect(there.server.asked.length, inInclusiveRange(3, 8));
    expect(tester.takeException(), isNull);
  });

  for (final language in AppLanguage.values) {
    testWidgets('everything fits a small phone with large letters: ${language.name}', (
      tester,
    ) async {
      const small = Size(320, 568);
      appLanguage = language;
      Future<void> fits(String what, Widget page, {Future<void> Function()? then}) async {
        await pump(tester, page, size: small, text: 1.5);
        await then?.call();
        await shot(tester, 'small-$what-${language.name}');
        expect(tester.takeException(), isNull, reason: what);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }

      there.circles.add(there.circle('g1', 'The journal club of every Saturday', ['sari', 'budi']));
      there.asking.addAll(['tomo', 'klara']);
      there.letIn.addAll(['sari', 'budi']);
      there.door = there.shut();
      await fits('door', door());
      there.door = there.shut(visibility: 'followers');
      await fits('door-followers', door());
      await fits('guests', const GuestsPage(item: creationId));
      await fits(
        'group',
        opens((context) => CircleSheet.save(context, const [])),
        then: () => tap(tester, find.text('go')),
      );
      await fits('search', const SearchPage());
      await fits(
        'start',
        const LiveTab(),
        then: () async {
          await tap(tester, find.text(tr('Start')));
          await tap(tester, find.text(tr('Chosen people')));
        },
      );
    });
  }
}
