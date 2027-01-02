import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/challenge.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_card.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_tab.dart';
import 'package:snailog_core/src/features/feed/presentation/search_page.dart';
import 'package:snailog_core/src/features/feed/presentation/tags.dart';
import 'package:snailog_core/src/features/people/people_providers.dart' show peopleApiProvider;
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';
import 'support/fake_people.dart';
import 'support/fake_server.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  setUpAll(() async {
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late MockFeedClient api;
  late Set<String> followed;
  late bool joined;
  final shot = GlobalKey();

  FeedTag tag(String name, int people, int posts) => FeedTag(
    name: name,
    people: people,
    posts: posts,
    followers: followed.contains(name) ? 8 : 7,
    following: followed.contains(name),
  );

  Future<void> open(WidgetTester tester, String at) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    followed = {'手帳'};
    joined = false;
    api = fakeFeed(items: [feedItemJson(challenge: 'Hari hujan')]);
    when(() => api.feedChallengeRetrieve()).thenAnswer(
      (_) async => Challenge(
        tag: 'rainyday',
        title: 'Hari hujan',
        text: 'Halaman tentang hujan: suaranya, baunya, dan yang kamu lakukan di dalam.',
        endsAt: DateTime.now().add(const Duration(days: 3, hours: 2)),
        joined: joined,
        people: 14,
        posts: 20,
      ),
    );
    when(
      () => api.feedTagsList(
        mine: true,
        q: any(named: 'q'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
      ),
    ).thenAnswer((asked) async => askedPart([for (final name in followed) tag(name, 0, 0)], asked));
    when(() => api.feedTagsList(q: any(named: 'q'))).thenAnswer(
      (call) async => [
        for (final one in [tag('kucing', 12, 30), tag('hujan', 4, 5), tag('kopi', 1, 1)])
          if (one.name.startsWith(call.namedArguments[#q] as String? ?? '')) one,
      ],
    );
    when(() => api.feedTagsRetrieve(name: any(named: 'name')))
        .thenAnswer((call) async => tag(call.namedArguments[#name] as String, 12, 30));
    when(() => api.feedTagsFollowCreate(name: any(named: 'name'))).thenAnswer((call) async {
      followed.add(call.namedArguments[#name] as String);
      return tag(call.namedArguments[#name] as String, 12, 30);
    });
    when(() => api.feedTagsFollowDestroy(name: any(named: 'name'))).thenAnswer((call) async {
      followed.remove(call.namedArguments[#name]);
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            feedApiProvider.overrideWithValue(api),
            peopleApiProvider.overrideWithValue(PeopleThere(FakeServer()).client),
            activityApiProvider.overrideWithValue(
              fakeActivity(
                activities: [activityJson(creation: feedItemJson(challenge: 'Hari hujan'))],
              ),
            ),
            myProfileProvider.overrideWith((ref) async => profile()),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: GoRouter(
              initialLocation: at,
              routes: [
                GoRoute(path: '/feed', builder: (_, _) => const FeedTab()),
                GoRoute(path: '/feed/search', builder: (_, _) => const SearchPage()),
                GoRoute(path: '/feed/tags', builder: (_, _) => const SearchPage(tags: true)),
                GoRoute(
                  path: '/feed/tags/:name',
                  builder: (_, state) => TagPage(state.pathParameters['name']!),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester, String name) => tester.runAsync(() async {
    if (_shots.isEmpty) return;
    final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await (await page.toImage(pixelRatio: 2))
        .toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });

  testWidgets('a hashtag on a card opens all that has it, and is followed there', (tester) async {
    await open(tester, '/feed');
    await tester.ensureVisible(find.text('#kucing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#kucing'));
    await tester.pumpAndSettle();
    expect(find.byType(TagPage), findsOneWidget);
    expect(find.text('7 followers  ·  30 posts'), findsOneWidget);
    expect(find.byType(FeedCard), findsOneWidget);
    await save(tester, 't1');
    await tester.tap(find.text('Follow'));
    await tester.pumpAndSettle();
    expect(followed, contains('kucing'));
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    expect(followed, isNot(contains('kucing')));
    expect(find.text('Follow'), findsOneWidget);
  });

  testWidgets('hashtags are found: followed, busy, and by how they begin', (tester) async {
    await open(tester, '/feed');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hashtags'));
    await tester.pumpAndSettle();
    expect(find.text('#手帳'), findsOneWidget);
    expect(find.text('Busy this week'), findsOneWidget);
    expect(find.text('1 person  ·  1 post'), findsOneWidget);
    await save(tester, 't2');
    await tester.enterText(find.byKey(const Key('search')), '#KU');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('#kucing'), findsOneWidget);
    expect(find.text('#hujan'), findsNothing);
    // What was typed can be opened as well.
    await tester.tap(find.text('#ku'));
    await tester.pumpAndSettle();
    expect(tester.widget<TagPage>(find.byType(TagPage)).name, 'ku');
  });

  testWidgets('the feed of what I follow', (tester) async {
    await open(tester, '/feed');
    await tester.tap(find.byKey(const Key('feed-show')));
    await tester.pumpAndSettle();
    await save(tester, 't3');
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    verify(() => api.feedList(pageSize: 12, following: true, module: any(named: 'module')))
        .called(1);
    // What I collected isn't about following.
    await tester.tap(find.text('Collected'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-show')));
    await tester.pumpAndSettle();
    expect(find.text('Following'), findsNothing);
  });

  testWidgets('the challenge of the week, and what took part', (tester) async {
    await open(tester, '/feed');
    await save(tester, 't4');
    expect(find.widgetWithText(ChallengeMark, 'Hari hujan'), findsOneWidget);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hashtags'));
    await tester.pumpAndSettle();
    expect(find.text('3 days left'), findsOneWidget);
    expect(find.text('14 people take part'), findsOneWidget);
    await save(tester, 't5');
    await tester.tap(find.text('#rainyday'));
    await tester.pumpAndSettle();
    expect(find.byType(TagPage), findsOneWidget);
    expect(find.text('To take part, put #rainyday on what you share this week.'), findsOneWidget);
    await save(tester, 't6');
  });

  testWidgets('this week’s hashtag is one tap away', (tester) async {
    await open(tester, '/feed');
    var tags = <String>['hujan'];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [feedApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) =>
                  JoinChallenge(tags: tags, onChanged: (now) => setState(() => tags = now)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('This week: Hari hujan'));
    await tester.pumpAndSettle();
    expect(tags, ['hujan', 'rainyday']);
    expect(find.byType(ActionChip), findsNothing);
  });
}
