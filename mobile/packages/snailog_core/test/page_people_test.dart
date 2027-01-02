import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/showing.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/people/people_providers.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';
import 'support/fake_people.dart';
import 'support/fake_server.dart';
import 'support/journal_server.dart';
import 'support/shots.dart';

/// Who a page of a digital journal is for: the same five choices as for what's made on paper.
void main() {
  late Directory folder;
  late Shelf shelf;
  late FakeServer server;
  late PeopleThere there;

  setUpAll(() => loadLetters(always: true));
  setUp(() {
    folder = Directory.systemTemp.createTempSync('page_people');
    server = FakeServer();
    there = PeopleThere(server);
  });
  tearDown(() async {
    appLanguage = AppLanguage.english;
    // A page that was just left can still be on its way to its file.
    for (var i = 0; folder.existsSync(); i++) {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Future<void> settle(WidgetTester tester, [int times = 10]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 300 && !done(); i++) {
      await settle(tester, 1);
    }
    expect(done(), isTrue);
  }

  Future<void> open(
    WidgetTester tester, {
    Post? post,
    Size size = const Size(402, 874),
    double text = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      final page = shelf.current.pages.first;
      await shelf.write(
        page,
        const Leaf(
          things: [
            Words(
              id: 'w',
              text: 'The sea',
              style: WordStyle(),
              pose: Pose(Offset(70, 90)),
              size: Size(60, 20),
            ),
          ],
        ),
      );
      if (post != null) await shelf.post(page, post);
    });
    final feed = fakeFeed();
    when(() => feed.feedRetrieve(id: any(named: 'id')))
        .thenAnswer((_) async => FeedItem.fromJson(feedItemJson()));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          hasEverythingProvider.overrideWithValue(true),
          snailogApiProvider.overrideWithValue(SnailogApiV1(PretendServer().dio)),
          peopleApiProvider.overrideWithValue(there.client),
          feedApiProvider.overrideWithValue(feed),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          routerConfig: GoRouter(
            routes: [GoRoute(path: '/', builder: (_, _) => JournalPagesPage(shelf.book))],
          ),
        ),
      ),
    );
    await until(tester, () => find.text(tr('New page')).evaluate().isNotEmpty);
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await settle(tester, 4);
    await tester.tap(what);
    await settle(tester);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 4);
  }

  final sheet = find.byTooltip('What to do with this page');
  final sight = find.byKey(const Key('page-sight'));
  final chosen = find.byKey(const Key('chosen-people'));

  testWidgets('a new page for chosen people', (tester) async {
    await open(tester);
    await tap(tester, find.text('New page'));
    for (final who in ['Private', 'Chosen people', 'Followers', 'Link only', 'Public']) {
      expect(find.text(who), findsWidgets, reason: who);
    }
    await tap(tester, find.text('Chosen people'));
    await tap(tester, chosen);
    await tap(tester, find.byKey(const ValueKey('choose-sari')));
    await tap(tester, find.byKey(const ValueKey('choose-budi')));
    await tap(tester, find.text('Done: 2 people'));
    await shot(tester, 'page-new-chosen');
    await tap(tester, find.text('Begin'));
    await until(tester, () => find.text('Pens').evaluate().isNotEmpty);
    await settle(tester);
    final page = shelf.page;
    expect(shelf.sightOf(page), VisibilityEnum.selected);
    expect([for (final one in shelf.posts[page]!.people) one.handle], ['budi', 'sari']);
    await shot(tester, 'page-canvas-chosen');
    // ignore: avoid_dynamic_calls
    ((tester.state(find.byType(CanvasPage)) as dynamic).editorForTest as CanvasEditor).addSticker(
      allStickers[7],
      1,
    );
    await tester.pump();

    await tester.tap(find.byTooltip('Back'));
    await until(tester, () => find.text('Show this page?').evaluate().isNotEmpty);
    await settle(tester);
    // A challenge is for everyone.
    expect(find.textContaining('hallenge'), findsNothing);
    await shot(tester, 'page-say-chosen');
    await tester.tap(find.text('Show it now'));
    await until(tester, () => find.text('It’s on its way to who it’s for.').evaluate().isNotEmpty);
    await until(tester, () => shelf.posts[page]?.photo != null);
    expect(shelf.posts[page]!.isShown, isTrue);
    // An app from before this takes it for private.
    final sent = shelf.posts[page]!.toJson();
    expect(sent['sight'], 'selected');
    expect(sent['public'], isNot(true));
    expect(Post.fromJson(sent).toJson(), sent);
    await shot(tester, 'page-list-chosen');
    await leave(tester);
  });

  testWidgets('chosen and then private after all: nobody is named', (tester) async {
    await open(tester);
    await tap(tester, find.text('New page'));
    await tap(tester, find.text('Chosen people'));
    await tap(tester, chosen);
    await tap(tester, find.byKey(const ValueKey('choose-sari')));
    await tap(tester, find.textContaining('Done: '));
    await tap(tester, find.text('Private').last);
    await tap(tester, find.text('Begin'));
    await until(tester, () => find.text('Pens').evaluate().isNotEmpty);
    expect(shelf.posts[shelf.page]?.people ?? const <Author>[], isEmpty);
    await leave(tester);
  });

  testWidgets('who asks for a page is let in from there', (tester) async {
    there.letIn.add('sari');
    there.asking.addAll(['tomo', 'klara']);
    await open(
      tester,
      post: Post(
        sight: VisibilityEnum.selected,
        creation: '01900000-0000-7000-8000-0000000000c1',
        people: [Author.fromJson(someone('sari'))],
        words: 'Sunday at the sea',
      ),
    );
    final one = shelf.current.pages.first;
    await tap(tester, sheet.first);
    expect(find.text('Would like to come in: 2'), findsOneWidget);
    expect(find.text('See it as others do'), findsOneWidget);
    await shot(tester, 'page-sheet-asking');
    await tap(tester, sight);
    expect(find.text('Copy link'), findsOneWidget);
    await shot(tester, 'page-sight-asking');
    await tap(tester, chosen);
    await tap(tester, find.byKey(const ValueKey('yes-tomo')));
    expect(there.letIn, ['tomo', 'sari']);
    await shot(tester, 'page-guests');
    await tester.binding.handlePopRoute();
    await settle(tester);

    // For everyone who follows: what that means is said first.
    await tap(tester, find.text('Followers'));
    expect(find.text('Copy link'), findsNothing);
    await tap(tester, find.text('Save'));
    expect(find.text('Show it to your followers?'), findsOneWidget);
    expect(find.text('Anyone can follow you without asking.'), findsOneWidget);
    await shot(tester, 'page-sure-followers');
    await tap(tester, find.text('Only my followers'));
    expect(shelf.sightOf(one), VisibilityEnum.followers);
    expect(shelf.posts[one]!.words, 'Sunday at the sea');

    // With the link: its own words under it, and the link once it's that.
    await tap(tester, sheet.first);
    await tap(tester, sight);
    await tap(tester, find.text('Link only'));
    expect(find.textContaining('Anyone with the link can see it.'), findsOneWidget);
    await tap(tester, find.text('Save'));
    expect(shelf.sightOf(one), VisibilityEnum.unlisted);
    await tap(tester, sheet.first);
    await tap(tester, sight);
    expect(find.text('Copy link'), findsOneWidget);
    await shot(tester, 'page-sight-link');
    await leave(tester);
  });

  testWidgets('without a connection it’s who I chose myself', (tester) async {
    server.unreachable = true;
    await open(
      tester,
      post: Post(
        sight: VisibilityEnum.selected,
        creation: '01900000-0000-7000-8000-0000000000c1',
        people: [Author.fromJson(someone('sari', name: 'Sari Dewi'))],
      ),
    );
    final one = shelf.current.pages.first;
    await tap(tester, sheet.first);
    await tap(tester, sight);
    expect(find.text('1 person'), findsOneWidget);
    await tap(tester, chosen);
    await tap(tester, find.byKey(const ValueKey('off-sari')));
    await tap(tester, find.textContaining('Done'));
    await tap(tester, find.text('Save'));
    expect(shelf.posts[one]!.people, isEmpty);
    expect(shelf.sightOf(one), VisibilityEnum.selected);
    await leave(tester);
  });

  test('a page of before is for who it was', () {
    expect(Post.fromJson(const {'public': true}).sight, VisibilityEnum.public);
    expect(Post.fromJson(const {}).sight, VisibilityEnum.private);
    expect(Post.fromJson(const {'sight': 'neighbours'}).sight, VisibilityEnum.private);
    expect(Post.fromJson(const {'sight': 'followers'}).sight, VisibilityEnum.followers);
    expect(const Post(sight: VisibilityEnum.public).toJson()['public'], isTrue);
  });

  for (final language in AppLanguage.values) {
    testWidgets('fits a small phone with large letters: ${language.name}', (tester) async {
      appLanguage = language;
      there.asking.addAll(['tomo', 'klara']);
      await open(
        tester,
        size: const Size(320, 568),
        text: 1.5,
        post: Post(
          sight: VisibilityEnum.selected,
          creation: '01900000-0000-7000-8000-0000000000c1',
          people: [Author.fromJson(someone('sari'))],
        ),
      );
      await tap(tester, find.byTooltip(tr('What to do with this page')).first);
      await shot(tester, 'small-page-sheet-${language.name}');
      expect(tester.takeException(), isNull);
      await tap(tester, sight);
      await shot(tester, 'small-page-sight-${language.name}');
      expect(tester.takeException(), isNull);
      await leave(tester);
    });
  }
}
