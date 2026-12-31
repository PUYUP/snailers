import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/collection/presentation/item_photos.dart'
    show photosPickerProvider;
import 'package:snailog_core/src/features/comments/application/conversation.dart';
import 'package:snailog_core/src/features/comments/presentation/comment_photos.dart';
import 'package:snailog_core/src/features/comments/presentation/comment_tile.dart';
import 'package:snailog_core/src/features/comments/presentation/comments_page.dart';
import 'package:snailog_core/src/features/comments/presentation/hidden_page.dart';
import 'package:snailog_core/src/features/comments/presentation/root_tile.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_card.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_comments.dart';
import 'support/fake_feed.dart';
import 'support/journal_server.dart';
import 'support/pictures.dart';
import 'support/shots.dart';

const _comments = '/feed/items/${PretendTalk.item}/comments';

/// What the creation looks like when it's asked for.
Json aCreation(PretendTalk talk, {String who = 'everyone', bool can = true, int photos = 0}) => {
  ...feedItemJson(
    whoComments: who,
    canComment: can,
    commentCount: talk.said.values.where((one) => one.parentId == null).length,
    likeCount: 12,
    photos: [
      for (var n = 0; n < photos; n++)
        {
          'id': 'p$n',
          'image': 'https://pictures.test/item$n.jpg',
          'thumbnail': 'https://pictures.test/item$n-small.jpg',
          'aspect_ratio': 0.8,
          'caption': '',
        },
    ],
  ),
  'mine': talk.me == talk.maker,
  if (talk.me == talk.maker) 'author': {'handle': talk.me, 'name': 'Budi', 'avatar': null},
};

/// Shows a page of [talk]; the feed's API, to ask it things.
Future<MockFeedClient> open(
  WidgetTester tester,
  PretendTalk talk, {
  String at = _comments,
  Json Function()? creation,
  Size size = const Size(1080, 2340),
  Brightness brightness = Brightness.light,
  double letters = 1,
  PretendUploader? uploader,
  bool settles = true,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final feed = fakeFeed();
  when(() => feed.feedRetrieve(id: any(named: 'id')))
      .thenAnswer((_) async => FeedItem.fromJson((creation ?? () => aCreation(talk))()));
  Widget page(String text) => Scaffold(appBar: AppBar(), body: Text(text));
  // As it was when the feed was loaded.
  final inFeed = FeedItem.fromJson(aCreation(talk));
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      retry: neverByItself,
      overrides: [
        feedApiProvider.overrideWithValue(feed),
        snailogApiProvider.overrideWithValue(SnailogApiV1(PretendServer().dio)),
        commentsApiProvider.overrideWithValue(talk.api),
        preferencesProvider.overrideWithValue(preferences),
        photoUploaderProvider.overrideWithValue(uploader ?? PretendUploader()),
        photosPickerProvider.overrideWithValue(
          (_, most) async => [
            for (var n = 0; n < most; n++) XFile.fromData(onePoint, name: 'photo$n.png'),
          ],
        ),
        myProfileProvider.overrideWith(
          (ref) async => profile(handle: talk.me, name: PretendTalk.person(talk.me).name),
        ),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: brightness == Brightness.light ? AppTheme.light() : AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(letters)),
          child: child!,
        ),
        routerConfig: GoRouter(
          initialLocation: at,
          routes: [
            GoRoute(
              path: '/start',
              builder: (context, _) => Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      TextButton(
                        onPressed: () => unawaited(context.push(_comments)),
                        child: const Text('to the comments'),
                      ),
                      FeedCard(item: inFeed),
                    ],
                  ),
                ),
              ),
            ),
            GoRoute(path: '/feed/items/:id', builder: (_, _) => page('the creation')),
            GoRoute(
              path: '/feed/items/:id/comments',
              builder: (_, state) => CommentsPage(
                itemId: state.pathParameters['id']!,
                writes: state.uri.queryParameters['write'] != null,
              ),
            ),
            GoRoute(
              path: '/feed/items/:id/comments/hidden',
              builder: (_, state) => HiddenCommentsPage(itemId: state.pathParameters['id']!),
            ),
            GoRoute(
              path: '/feed/items/:id/comments/:comment',
              builder: (_, state) => CommentsPage(
                key: ValueKey(state.pathParameters['comment']),
                itemId: state.pathParameters['id']!,
                commentId: state.pathParameters['comment'],
              ),
            ),
            GoRoute(
              path: '/authors/:handle',
              builder: (_, state) => page('about ${state.pathParameters['handle']}'),
            ),
            GoRoute(
              path: '/feed/tags/:name',
              builder: (_, state) => page('all of ${state.pathParameters['name']}'),
            ),
          ],
        ),
      ),
    ),
  );
  if (settles) await tester.pumpAndSettle();
  return feed;
}

final _field = find.byKey(const Key('comment-words'));
final _post = find.byKey(const Key('post-comment'));

/// Into the bar, and off it goes.
Future<void> write(WidgetTester tester, String text) async {
  await tester.enterText(_field, text);
  await tester.pumpAndSettle();
  await tester.tap(_post);
  await tester.pumpAndSettle();
}

/// Scrolls the page until [what] is there.
Future<void> downTo(WidgetTester tester, Finder what, double by, {int maxScrolls = 50}) async {
  await tester.scrollUntilVisible(
    what,
    by,
    maxScrolls: maxScrolls,
    scrollable: find
        .descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable))
        .first,
  );
  await tester.pumpAndSettle();
}

/// The one that says [text].
Finder tile(String text) => find.byWidgetPredicate(
  (widget) => widget is CommentTile && widget.comment.text == text,
  description: 'the comment "$text"',
);

Finder inTile(String text, Finder what) => find.descendant(of: tile(text), matching: what);

/// What holding a comment, or its dots, brings up.
Future<void> menu(WidgetTester tester, String text, String choice) async {
  await tester.tap(inTile(text, find.byTooltip('More options')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(choice));
  await tester.pumpAndSettle();
}

/// How many it says under the creation.
String bubble(WidgetTester tester) => tester
    .widgetList<Text>(find.descendant(of: find.byType(RootTile), matching: find.byType(Text)))
    .map((text) => text.data ?? '')
    .where((text) => int.tryParse(text) != null && text != '12')
    .join();

/// A conversation with a bit of everything.
PretendTalk aTalk({String me = 'ana', String maker = 'budi'}) {
  final talk = PretendTalk(me: me, maker: maker);
  final first = talk.say(
    'citra',
    'Suka sekali warna washi-nya! Ini pakai merk apa ya? Aku cari di toko online belum ketemu 😭',
    likes: 9,
  );
  final answer = talk.say(maker, 'Makasih! Ini mt masking tape, seri musim gugur 🍂', under: first);
  talk
    ..say(
      'dewi',
      'Aku juga mau tahu, kemarin lihat di @budi tapi sudah habis',
      under: first,
      mentions: ['budi'],
    )
    ..say('eka', 'Di Gramedia ada kok', under: first)
    ..say('citra', 'Wah makasih infonya!', under: answer)
    ..say(
      'eka',
      'Tata letaknya rapi banget. Boleh ditiru buat #junkjournal punyaku?',
      likes: 3,
      photos: 1,
    );
  final third = talk.say(
    'ana',
    'Halaman ini bikin pengen nulis lagi.\n\nTerima kasih ya sudah berbagi 🐌',
    photos: 3,
  );
  talk
    ..say('fajar', 'Setuju!', under: third)
    ..say('gita', 'Kucingnya lucuuu', likes: 1);
  return talk;
}

void main() {
  setUpAll(() async {
    await loadLetters();
    registerCommentFallbacks();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('how it looks', (tester) async {
    await withPictures(() async {
      final talk = aTalk();
      await open(tester, talk, creation: () => aCreation(talk, photos: 3));
      await shot(tester, 'talk_top');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await shot(tester, 'talk_down');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pumpAndSettle();
      await shot(tester, 'talk_end');
      await open(tester, talk, at: '/feed/items/${PretendTalk.item}/comments/c2');
      await shot(tester, 'talk_one');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await tester.pumpAndSettle();
      await shot(tester, 'talk_one_above');
      await open(tester, PretendTalk());
      await shot(tester, 'talk_none');
      final mine = aTalk(me: 'ana', maker: 'ana');
      await open(tester, mine, brightness: Brightness.dark);
      await shot(tester, 'talk_mine_dark');
    });
  }, skip: shots.isEmpty);

  testWidgets('how writing looks', (tester) async {
    await withPictures(() async {
      final talk = aTalk();
      await open(tester, talk);
      await tester.tap(find.byKey(const Key('comment-words')));
      await tester.enterText(
        find.byKey(const Key('comment-words')),
        'Halo @budi, ini dipakai buat #junkjournal ya? Aku suka sekali warnanya, boleh ',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      await tester.pumpAndSettle();
      await shot(tester, 'write_bar');
      await tester.enterText(find.byKey(const Key('comment-words')), 'Halo @');
      await tester.pumpAndSettle();
      await shot(tester, 'write_bar_people');
      await tester.enterText(find.byKey(const Key('comment-words')), 'Halo semuanya, apa kabar?');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open up'));
      await tester.pumpAndSettle();
      await shot(tester, 'write_full');
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      talk.offline = true;
      await tester.tap(find.byKey(const Key('post-comment')));
      await tester.pumpAndSettle();
      await shot(tester, 'write_failed');
      talk.offline = false;
      await tester.tap(find.byKey(const Key('comment-reply')).first);
      await tester.pumpAndSettle();
      await shot(tester, 'write_reply');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
      await tester.pumpAndSettle();
      await tester.longPress(find.textContaining('Suka sekali'));
      await tester.pumpAndSettle();
      await shot(tester, 'talk_menu');

      final closed = aTalk();
      await open(
        tester,
        closed,
        creation: () => aCreation(closed, who: 'followers', can: false),
        size: const Size(960, 1920),
      );
      await shot(tester, 'talk_closed_small');

      final mine = aTalk(me: 'budi');
      for (final id in ['c1', 'c6']) {
        mine.said[id] = mine.said[id]!.but(hidden: true);
      }
      await open(tester, mine);
      await shot(tester, 'talk_mine_hidden');
      await tester.tap(find.text('2 hidden'));
      await tester.pumpAndSettle();
      await shot(tester, 'talk_hidden_page');
    });
  }, skip: shots.isEmpty);

  group('reading', () {
    testWidgets('the creation first, then what’s said about it with the first replies', (
      tester,
    ) async {
      await open(tester, aTalk());
      expect(find.byType(RootTile), findsOneWidget);
      expect(find.text('Tuesday night'), findsOneWidget);
      expect(tile('Makasih! Ini mt masking tape, seri musim gugur 🍂'), findsOneWidget);
      expect(find.textContaining('· Maker'), findsOneWidget);
      // The third reply is one tap away, and stays in its place.
      expect(tile('Di Gramedia ada kok'), findsNothing);
      await downTo(tester, find.text('View 1 more reply'), 200);
      await tester.tap(find.text('View 1 more reply'));
      await tester.pumpAndSettle();
      expect(tile('Di Gramedia ada kok'), findsOneWidget);
      expect(find.text('View 1 more reply'), findsNothing);
    });

    testWidgets('a tap opens one of them: what it answers is above, for who scrolls up', (
      tester,
    ) async {
      final talk = aTalk();
      await open(tester, talk);
      const answer = 'Makasih! Ini mt masking tape, seri musim gugur 🍂';
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
      // On its own page: it, and the replies to it.
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(tile('Wah makasih infonya!'), findsOneWidget);
      expect(find.text('Reply to budi…'), findsOneWidget);
      expect(tester.getTopLeft(tile(answer)).dy, lessThan(80));
      expect(find.byType(RootTile).hitTestable(), findsNothing);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.byType(RootTile).hitTestable(), findsOneWidget);
      expect(find.textContaining('Suka sekali').hitTestable(), findsOneWidget);
      // From there to all of them.
      await tester.tap(find.text('Tuesday night'));
      await tester.pumpAndSettle();
      expect(find.text('Top'), findsOneWidget);
    });

    testWidgets('replies to a reply are on its page', (tester) async {
      await open(tester, aTalk());
      await downTo(tester, find.text('View 1 reply'), 200);
      await tester.tap(find.text('View 1 reply'));
      await tester.pumpAndSettle();
      expect(tile('Wah makasih infonya!'), findsOneWidget);
      expect(tile('Kucingnya lucuuu'), findsNothing);
    });

    testWidgets('people, hashtags and names lead somewhere', (tester) async {
      await open(tester, aTalk());
      await downTo(tester, tile('Aku juga mau tahu, kemarin lihat di @budi tapi sudah habis'), 100);
      await tester.tapOnText(find.textRange.ofSubstring('@budi'));
      await tester.pumpAndSettle();
      expect(find.text('about budi'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring('dewi  1d'));
      await tester.pumpAndSettle();
      expect(find.text('about dewi'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await downTo(tester, find.textContaining('#junkjournal'), 200);
      await tester.tapOnText(find.textRange.ofSubstring('#junkjournal'));
      await tester.pumpAndSettle();
      expect(find.text('all of junkjournal'), findsOneWidget);
    });

    testWidgets('the newest first, for who wants that', (tester) async {
      await open(tester, aTalk());
      expect(find.text('Top'), findsOneWidget);
      await tester.tap(find.byKey(const Key('order')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recent').last);
      await tester.pump();
      expect(find.byKey(const Key('order')), findsOneWidget, reason: 'it stays while they come');
      await tester.pumpAndSettle();
      final first = tester.widget<CommentTile>(find.byType(CommentTile).first);
      expect(first.comment.text, 'Kucingnya lucuuu');
    });

    testWidgets('hundreds of them: only those in sight are there, the others as one scrolls', (
      tester,
    ) async {
      final talk = PretendTalk();
      for (var n = 1; n <= 260; n++) {
        talk.say('citra', 'number $n');
      }
      final busy = talk.say('dewi', 'the busy one', likes: 900);
      for (var n = 1; n <= 150; n++) {
        talk.say('eka', 'answer $n', under: busy);
      }
      await open(tester, talk);
      expect(find.byType(CommentTile).evaluate().length, lessThan(14));
      expect(talk.asked.where((one) => one.startsWith('list')), ['list all 0']);

      await downTo(tester, find.text('View 148 more replies'), 200);
      await tester.tap(find.text('View 148 more replies'));
      await tester.pumpAndSettle();
      expect(talk.asked.last, 'list c261 0');
      await downTo(tester, find.text('View 130 more replies'), 600);
      expect(find.text('answer 20', skipOffstage: false), findsOneWidget);
      await tester.tap(find.text('View 130 more replies'));
      await tester.pumpAndSettle();
      expect(talk.asked.last, 'list c261 20');

      // Down to the very last.
      await downTo(tester, tile('number 1'), 2400, maxScrolls: 300);
      expect(find.byType(CommentTile).evaluate().length, lessThan(14));
      expect(talk.asked.where((one) => one.startsWith('list all')), hasLength(14));
      expect(tester.takeException(), isNull);
    });

    testWidgets('nothing said yet; and nobody to say it, where that’s closed', (tester) async {
      await open(tester, PretendTalk());
      expect(find.text('No comments yet'), findsOneWidget);
      expect(find.byKey(const Key('order')), findsNothing);
      await tester.tap(find.text('Be the first to say something.'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field).focusNode!.hasFocus, isTrue);

      final talk = PretendTalk();
      await open(tester, talk, creation: () => aCreation(talk, who: 'nobody', can: false));
      expect(find.text('No comments yet'), findsOneWidget);
      expect(find.text('Be the first to say something.'), findsNothing);
      expect(find.text('Comments are closed here.'), findsOneWidget);
      expect(_field, findsNothing);
    });

    testWidgets('without a connection it says so, and tries again', (tester) async {
      final talk = aTalk()..offline = true;
      await open(tester, talk);
      expect(find.text('Try again'), findsOneWidget);
      talk.offline = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Suka sekali'), findsOneWidget);
    });

    testWidgets('one that is gone, and a creation that is', (tester) async {
      final talk = aTalk();
      await open(tester, talk, at: '$_comments/c99');
      expect(find.text('This comment isn’t there any more'), findsOneWidget);
      expect(_field, findsNothing);
      await tester.tap(find.text('See all comments'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Suka sekali'), findsOneWidget);

      await open(tester, talk, creation: () => throw PretendTalk.error(404, {'detail': 'gone'}));
      expect(find.byType(RootTile), findsNothing);
      expect(_field, findsNothing);
    });

    testWidgets('one that was deleted keeps its place for the replies', (tester) async {
      final talk = aTalk();
      talk.said['c1'] = talk.said['c1']!.but(deleted: true, text: '');
      await open(tester, talk);
      expect(find.text('This comment was deleted.'), findsOneWidget);
      expect(tile('Makasih! Ini mt masking tape, seri musim gugur 🍂'), findsOneWidget);
      await open(tester, talk, at: '$_comments/c1');
      expect(find.text('This comment was deleted.'), findsOneWidget);
      expect(_field, findsNothing);
    });

    testWidgets('a photo opens over the whole screen, and goes when it’s pulled away', (
      tester,
    ) async {
      await withPictures(() async {
        await open(tester, aTalk());
        await downTo(tester, tile('Kucingnya lucuuu'), 300);
        await tester.tap(
          inTile(
            'Halaman ini bikin pengen nulis lagi.\n\nTerima kasih ya sudah berbagi 🐌',
            find.bySemanticsLabel('Photo'),
          ).first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(PhotoLook), findsOneWidget);
        expect(find.text('1 / 3'), findsOneWidget);
        await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
        await tester.pumpAndSettle();
        expect(find.text('2 / 3'), findsOneWidget);
        await tester.fling(find.byType(PageView), const Offset(0, 600), 1800);
        await tester.pumpAndSettle();
        expect(find.byType(PhotoLook), findsNothing);
      });
    });
  });

  testWidgets('the bubble under a creation leads there, and counts along', (tester) async {
    final talk = PretendTalk();
    await open(tester, talk, at: '/start');
    final bubble = find.descendant(
      of: find.byType(ReactionBar),
      matching: find.bySemanticsLabel(RegExp('^Comments')),
    );
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    // Nobody said anything yet: then one is there to do that.
    expect(tester.widget<TextField>(_field).focusNode!.hasFocus, isTrue);
    await write(tester, 'first!');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(FeedCard), matching: find.text('1')), findsOneWidget);
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(tile('first!'), findsOneWidget);
    expect(tester.widget<TextField>(_field).focusNode!.hasFocus, isFalse);
    // Taken back, it's no longer counted either.
    await menu(tester, 'first!', 'Delete');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(FeedCard), matching: find.text('1')), findsNothing);
  });

  group('writing', () {
    testWidgets('from the bar: it’s there at once, on top, and counted', (tester) async {
      final talk = aTalk();
      await open(tester, talk);
      expect(find.text('Reply to budi…'), findsOneWidget);
      expect(bubble(tester), '4');
      talk.slow = Completer();
      await tester.enterText(_field, 'Keren!');
      await tester.pumpAndSettle();
      await tester.tap(_post);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tile('Keren!'), findsOneWidget);
      expect(find.text('Posting…'), findsOneWidget);
      expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
      talk.slow!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Posting…'), findsNothing);
      expect(bubble(tester), '5');
      expect(inTile('Keren!', find.byKey(const Key('comment-like'))), findsOneWidget);
      final first = tester.widget<CommentTile>(find.byType(CommentTile).first);
      expect(first.comment.text, 'Keren!');
    });

    testWidgets('far down one is brought to where it is', (tester) async {
      final talk = PretendTalk();
      for (var n = 1; n <= 60; n++) {
        talk.say('citra', 'number $n');
      }
      await open(tester, talk);
      await downTo(tester, tile('number 20'), 1200, maxScrolls: 60);
      await write(tester, 'down here');
      expect(tile('down here').hitTestable(), findsOneWidget);
    });

    testWidgets('to somebody: with what they said above it, and then under it', (tester) async {
      final talk = aTalk();
      await open(tester, talk);
      final first = find.textContaining('Suka sekali');
      await tester.ensureVisible(first);
      await tester.tap(find.byKey(const Key('comment-reply')).first);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Reply'), findsOneWidget);
      expect(find.text('Reply to citra…'), findsOneWidget);
      expect(first, findsOneWidget);
      await write(tester, 'di @dewi juga ada');
      expect(find.widgetWithText(AppBar, 'Comments'), findsOneWidget);
      await downTo(tester, tile('di @dewi juga ada'), 100);
      expect(tester.widget<CommentTile>(tile('di @dewi juga ada')).depth, 1);
      // It's right there: nothing more has to be said about it.
      expect(find.text('Posted'), findsNothing);
      expect(talk.said.values.last.parentId, 'c1');
      expect(bubble(tester), isNot('5'));
    });

    testWidgets('further in it says how it went, with the way to it', (tester) async {
      final talk = aTalk();
      await open(tester, talk);
      const answer = 'Makasih! Ini mt masking tape, seri musim gugur 🍂';
      await downTo(tester, tile(answer), 100);
      await tester.tap(inTile(answer, find.byKey(const Key('comment-reply'))));
      await tester.pumpAndSettle();
      await write(tester, 'mantap');
      expect(find.text('Posted'), findsOneWidget);
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(tile('mantap'), findsOneWidget);
      expect(tile('Wah makasih infonya!'), findsOneWidget);
    });

    testWidgets('somebody or a hashtag, found while it’s typed', (tester) async {
      final talk = aTalk();
      final feed = await open(tester, talk);
      when(() => feed.feedTagsList(q: any(named: 'q'))).thenAnswer(
        (_) async => [
          const FeedTag(name: 'junkjournal', people: 3, posts: 7, followers: 2, following: false),
        ],
      );
      await tester.tap(_field);
      await tester.enterText(_field, 'Hai @ci');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('suggestions')), findsOneWidget);
      expect(find.text('Dewi'), findsNothing);
      await tester.tap(find.text('Citra'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field).controller!.text, 'Hai @citra ');
      expect(find.byKey(const Key('suggestions')), findsNothing);
      // Or with the sign under the field.
      await tester.tap(find.byTooltip('Mention someone'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field).controller!.text, 'Hai @citra @');
      expect(find.text('Dewi'), findsOneWidget);
    });

    testWidgets('photos: four at most, each can be left out again', (tester) async {
      final talk = aTalk();
      final uploader = PretendUploader();
      await open(tester, talk, uploader: uploader);
      await tester.tap(find.byTooltip('Add photos'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove photo'), findsWidgets);
      expect(
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.image_outlined)).onPressed,
        isNull,
        reason: 'four are all that fit',
      );
      await tester.tap(find.byTooltip('Remove photo').first);
      await tester.pumpAndSettle();
      // Without a word it can be sent as well.
      await tester.tap(_post);
      await tester.pumpAndSettle();
      expect(uploader.sent, 3);
      expect(talk.photosOf.values.single, ['photo-1', 'photo-2', 'photo-3']);
      expect(find.byTooltip('Remove photo'), findsNothing);
    });

    testWidgets('too long can’t be sent, and one sees it coming', (tester) async {
      await open(tester, aTalk());
      await tester.enterText(_field, 'a' * 460);
      await tester.pumpAndSettle();
      expect(find.text('40'), findsOneWidget);
      expect(tester.widget<FilledButton>(_post).onPressed, isNotNull);
      // A smiley is one of them, as for the server.
      await tester.enterText(_field, '${'a' * 460}${'🐌' * 41}');
      await tester.pumpAndSettle();
      expect(find.text('-1'), findsOneWidget);
      expect(tester.widget<FilledButton>(_post).onPressed, isNull);
      await tester.enterText(_field, '   ');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(_post).onPressed, isNull);
    });

    testWidgets('the bar opens up to the whole screen, with what’s in it', (tester) async {
      await open(tester, aTalk());
      await tester.tap(_field);
      await tester.enterText(_field, 'a long story');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open up'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Comment'), findsOneWidget);
      expect(find.text('a long story'), findsOneWidget);
      await tester.enterText(_field, 'a longer story');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // Nothing is lost, and nothing was said.
      expect(find.text('a longer story'), findsOneWidget);
      expect(tile('a longer story'), findsNothing);
      await tester.tap(find.byTooltip('Open up'));
      await tester.pumpAndSettle();
      await tester.tap(_post);
      await tester.pumpAndSettle();
      expect(tile('a longer story'), findsOneWidget);
    });

    testWidgets('what I began is still there when I come back, also after the app closed', (
      tester,
    ) async {
      final talk = aTalk();
      await open(tester, talk, at: '/start');
      await tester.tap(find.text('to the comments'));
      await tester.pumpAndSettle();
      await tester.enterText(_field, 'half a thou');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('to the comments'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field).controller!.text, 'half a thou');
      // The phone closes the app while it's away.
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await open(tester, talk);
      expect(tester.widget<TextField>(_field).controller!.text, 'half a thou');
      await write(tester, 'a whole thought');
      await open(tester, talk);
      expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
    });

    testWidgets('one that didn’t get there says why; again, or not at all', (tester) async {
      final talk = aTalk();
      await open(tester, talk);
      talk.refuses = PretendTalk.error(400, {'detail': 'Not now, says the server.'});
      await write(tester, 'try me');
      expect(find.textContaining('Not posted.'), findsOneWidget);
      expect(find.textContaining('Not now, says the server.'), findsOneWidget);
      expect(inTile('try me', find.byTooltip('More options')), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not posted.'), findsNothing);
      expect(talk.said.values.last.text, 'try me');

      talk.offline = true;
      await write(tester, 'never mind');
      await tester.tap(inTile('never mind', find.text('Delete')));
      await tester.pumpAndSettle();
      expect(tile('never mind'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(tile('never mind'), findsNothing);
    });

    testWidgets('where only followers can: following opens it', (tester) async {
      final talk = aTalk();
      var follows = false;
      final feed = await open(
        tester,
        talk,
        creation: () => aCreation(talk, who: 'followers', can: follows),
      );
      expect(find.text('Only their followers can comment here.'), findsOneWidget);
      expect(find.byKey(const Key('comment-reply')), findsWidgets);
      expect(
        tester.widget<TalkAct>(find.byKey(const Key('comment-reply')).first).onPressed,
        isNull,
      );
      when(() => feed.feedAuthorsFollowCreate(handle: 'budi')).thenAnswer((_) async {
        follows = true;
        return AuthorProfile.fromJson(const {
          'handle': 'budi',
          'name': 'Budi',
          'avatar': null,
          'bio': '',
          'web_url': null,
          'creations': 1,
          'pages': 0,
          'drawer': 0,
          'made': 0,
          'drawer_tags': <Object>[],
          'favorites': <Object>[],
          'follower_count': 1,
          'following_count': 1,
          'is_following': true,
          'live_bell': false,
          'mine': false,
        });
      });
      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();
      expect(find.text('Reply to budi…'), findsOneWidget);
    });
  });

  group('with one of them', () {
    testWidgets('hearts: from the heart, or with two taps', (tester) async {
      final talk = aTalk();
      await open(tester, talk);
      const last = 'Kucingnya lucuuu';
      await downTo(tester, tile(last), 300);
      await tester.pumpAndSettle();
      await tester.tap(inTile(last, find.byKey(const Key('comment-like'))));
      await tester.pumpAndSettle();
      expect(talk.said['c9']!.likeCount, 2);
      expect(inTile(last, find.byIcon(Icons.favorite_rounded)), findsOneWidget);
      await tester.tap(inTile(last, find.byKey(const Key('comment-like'))));
      await tester.pumpAndSettle();
      expect(talk.said['c9']!.likeCount, 1);
      // Two taps are never a way to take it back.
      for (var twice = 0; twice < 2; twice++) {
        await tester.tap(find.text(last));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(find.text(last));
        await tester.pumpAndSettle();
      }
      expect(talk.said['c9']!.likeCount, 2);
      expect(find.widgetWithText(AppBar, 'Comments'), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing, reason: 'it didn’t open');
    });

    testWidgets('mine: changed for a while, and deleted', (tester) async {
      final talk = aTalk();
      await open(tester, talk);
      const mine = 'Halaman ini bikin pengen nulis lagi.\n\nTerima kasih ya sudah berbagi 🐌';
      await downTo(tester, tile(mine), 300);
      await tester.pumpAndSettle();
      await menu(tester, mine, 'Edit');
      expect(find.widgetWithText(AppBar, 'Edit'), findsOneWidget);
      await tester.enterText(_field, 'Halaman ini bikin pengen nulis.');
      await tester.pumpAndSettle();
      // Not lost by accident.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(tile('Halaman ini bikin pengen nulis.'), findsOneWidget);
      expect(find.textContaining('· Edited'), findsOneWidget);

      await menu(tester, 'Halaman ini bikin pengen nulis.', 'Delete');
      expect(find.text('It can’t be brought back. The replies to it stay.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('This comment was deleted.'), findsOneWidget);
      expect(tile('Setuju!'), findsOneWidget);
    });

    testWidgets('after a quarter of an hour it can’t be changed any more', (tester) async {
      final talk = PretendTalk()..say('ana', 'long ago');
      talk.said['c1'] = Comment.fromJson({
        ...talk.said['c1']!.toJson(),
        'editable_until': DateTime.now()
            .toUtc()
            .subtract(const Duration(minutes: 1))
            .toIso8601String(),
      });
      await open(tester, talk);
      await tester.longPress(find.text('long ago'));
      await tester.pumpAndSettle();
      expect(find.text('Copy text'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Report…'), findsNothing);
    });

    testWidgets('somebody else’s: copied, reported, or blocked', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      final talk = aTalk();
      final feed = await open(tester, talk);
      when(() => feed.feedAuthorsBlockCreate(handle: 'eka')).thenAnswer((_) async {});
      const theirs = 'Tata letaknya rapi banget. Boleh ditiru buat #junkjournal punyaku?';
      await downTo(tester, tile('Setuju!'), 300);
      await tester.ensureVisible(inTile('Setuju!', find.byTooltip('More options')));
      await tester.pumpAndSettle();
      await menu(tester, 'Setuju!', 'Copy text');
      expect(copied, 'Setuju!');
      await menu(tester, 'Setuju!', 'Report…');
      // What a comment can't be isn't asked.
      expect(find.text('Someone else’s work'), findsNothing);
      expect(find.text('Nudity, violence or something shocking'), findsOneWidget);
      await tester.tap(find.text('Harassment or hate'));
      await tester.pump();
      await tester.ensureVisible(find.text('Send report'));
      await tester.tap(find.text('Send report'));
      await tester.pumpAndSettle();
      expect(tile('Setuju!'), findsNothing);
      expect(talk.asked.last, 'report c8');

      await downTo(tester, tile(theirs), -200);
      await tester.ensureVisible(inTile(theirs, find.byTooltip('More options')));
      await tester.pumpAndSettle();
      await menu(tester, theirs, 'Block @eka');
      await tester.tap(find.widgetWithText(TextButton, 'Block'));
      await tester.pumpAndSettle();
      expect(tile(theirs), findsNothing);
      verify(() => feed.feedAuthorsBlockCreate(handle: 'eka')).called(1);
    });

    testWidgets('what the maker can: pin one, hide one, and bring it back', (tester) async {
      final talk = aTalk(me: 'budi');
      await open(tester, talk);
      expect(find.text('Add a comment…'), findsOneWidget);
      const last = 'Kucingnya lucuuu';
      await downTo(tester, tile(last), 300);
      await tester.pumpAndSettle();
      await menu(tester, last, 'Pin on top');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(tester.widget<CommentTile>(find.byType(CommentTile).first).comment.text, last);
      expect(inTile(last, find.text('Pinned')), findsOneWidget);
      await menu(tester, last, 'Unpin');
      expect(find.text('Pinned'), findsNothing);

      await menu(tester, last, 'Hide for everyone');
      expect(tile(last), findsNothing);
      expect(find.text('1 hidden'), findsOneWidget);
      expect(bubble(tester), '3');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('1 hidden'), findsNothing);
      await downTo(tester, tile(last), 300);

      // To look at again, among the others that are hidden.
      await tester.pumpAndSettle();
      await menu(tester, last, 'Hide for everyone');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 hidden'));
      await tester.pumpAndSettle();
      expect(find.text('Hidden comments'), findsOneWidget);
      expect(tile(last), findsOneWidget);
      await tester.tap(find.text('Show again'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing hidden'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('1 hidden'), findsNothing);
    });

    testWidgets('the maker chooses who can comment on this one', (tester) async {
      final talk = aTalk(me: 'budi');
      var who = 'everyone';
      await open(tester, talk, creation: () => aCreation(talk, who: who));
      await tester.tap(
        find.descendant(of: find.byType(RootTile), matching: find.byTooltip('More options')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Anyone'), findsOneWidget);
      await tester.tap(find.text('Who can comment'));
      await tester.pumpAndSettle();
      who = 'followers';
      await tester.tap(find.text('People who follow you'));
      await tester.pumpAndSettle();
      expect(talk.asked.last, 'who followers');
      await tester.tap(
        find.descendant(of: find.byType(RootTile), matching: find.byTooltip('More options')),
      );
      await tester.pumpAndSettle();
      expect(find.text('People who follow you'), findsOneWidget);
    });
  });

  group('for everyone', () {
    testWidgets('a small phone with large letters', (tester) async {
      final talk = aTalk(me: 'budi');
      for (final letters in [1.3, 2.0]) {
        await open(tester, talk, size: const Size(960, 1700), letters: letters);
        await tester.tap(_field);
        await tester.enterText(_field, 'Halo @citra, ini yang kemarin aku ceritakan itu lho');
        tester.view.viewInsets = const FakeViewPadding(bottom: 780);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Mention someone'));
        await tester.pumpAndSettle();
        await shot(tester, 'small_$letters');
        await tester.ensureVisible(find.byTooltip('Open up'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Open up'));
        await tester.pumpAndSettle();
        await shot(tester, 'small_full_$letters');
        await tester.tap(find.text('Cancel'));
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        await downTo(tester, find.text('Setuju!'), 200);
        await tester.longPress(find.text('Setuju!'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at $letters');
      }
    });

    testWidgets('it can be read out: who, what, and what one can do', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, aTalk());
      final like = find.bySemanticsLabel('Like, 9');
      await downTo(tester, like, 100);
      expect(like, findsOneWidget);
      expect(find.bySemanticsLabel('Reply, 3'), findsOneWidget);
      handle.dispose();
    });
  });
}
