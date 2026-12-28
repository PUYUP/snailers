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
import 'package:snailog_core/src/features/feed/presentation/feed_card.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_tab.dart';
import 'package:snailog_core/src/features/feed/presentation/tags.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';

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
  final shot = GlobalKey();

  FeedTag tag(String name, int people, int posts) =>
      FeedTag(name: name, people: people, posts: posts, following: followed.contains(name));

  Future<void> open(WidgetTester tester, String at) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    followed = {'手帳'};
    api = fakeFeed(items: [feedItemJson()]);
    when(() => api.feedTagsList(mine: true))
        .thenAnswer((_) async => [for (final name in followed) tag(name, 0, 0)]);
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
            activityApiProvider.overrideWithValue(fakeActivity(activities: [activityJson()])),
            myProfileProvider.overrideWith((ref) async => profile()),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: GoRouter(
              initialLocation: at,
              routes: [
                GoRoute(path: '/feed', builder: (_, _) => const FeedTab()),
                GoRoute(path: '/feed/tags', builder: (_, _) => const TagsPage()),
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
    expect(find.text('12 people  ·  30 posts'), findsOneWidget);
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
    await tester.tap(find.byTooltip('Search hashtags'));
    await tester.pumpAndSettle();
    expect(find.text('#手帳'), findsOneWidget);
    expect(find.text('Busy this week'), findsOneWidget);
    expect(find.text('1 person  ·  1 post'), findsOneWidget);
    await save(tester, 't2');
    await tester.enterText(find.byKey(const Key('tag-search')), '#KU');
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
}
