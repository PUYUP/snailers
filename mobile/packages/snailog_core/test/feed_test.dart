import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/canvas/recording.dart';
import 'package:snailog_core/src/features/canvas/recording_player.dart';
import 'package:snailog_core/src/features/canvas/things.dart' show Frame, Pose;
import 'package:snailog_core/src/features/canvas/used_view.dart';
import 'package:snailog_core/src/features/collection/presentation/item_steps.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/activity_list.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_card.dart';
import 'package:snailog_core/src/features/live/presentation/creation_page.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_tab.dart';
import 'package:snailog_core/src/features/feed/presentation/page_detail.dart';
import 'package:snailog_core/src/features/feed/presentation/page_viewer.dart';
import 'package:snailog_core/src/features/profile/presentation/home_page.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/book_turn.dart';
import 'package:snailog_core/src/ui/stickers.dart';
import 'package:snailog_core/src/ui/tab_header.dart';
import 'package:snailog_api/api_v1.dart' hide Recording;

import 'support/fake_feed.dart';
import 'support/journal_server.dart';
import 'support/shots.dart';

class _Actions extends Mock implements FeedActions {}

Future<void> pump(
  WidgetTester tester,
  MockFeedClient api,
  Widget child, {
  Profile? me,
  MockActivityClient? activity,
  bool hasPassword = true,
  List<ShownPage> shown = const [],
  List<Override> overrides = const [],
}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        feedApiProvider.overrideWithValue(api),
        snailogApiProvider.overrideWithValue(SnailogApiV1(PretendServer().dio)),
        shownPagesProvider.overrideWith((ref, id) async => shown),
        activityApiProvider.overrideWithValue(activity ?? fakeActivity()),
        myProfileProvider.overrideWith((ref) async => me ?? profile()),
        meProvider.overrideWith(
          (ref) async => User(
            id: 'u1',
            name: 'Ana',
            email: 'ana@example.com',
            dateJoined: DateTime(2026, 12),
            hasPassword: hasPassword,
          ),
        ),
        ...overrides,
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: child is FeedTab || child is CreationPage || child is HomePage
            ? child
            : Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await loadLetters(always: true); // it matters how wide words are
    registerFallbackValue(const ReportRequest(reason: ReportReasonEnum.spam));
    registerFallbackValue(const PatchedProfileRequest());
  });

  testWidgets('a card shows the maker, photos beside what it was made with', (tester) async {
    final item = FeedItem.fromJson(
      feedItemJson(
        materials: [
          // Used twice: one print, counted together.
          for (final _ in [1, 2])
            {
              'name': 'Gold washi',
              'kind': 'consumable',
              'part_name': null,
              'usage_id': 'use',
              'item_id': null,
              'quantity': 1,
              'thumbnail': null,
              'share_url': null,
            },
          {
            'name': 'Gel pen',
            'kind': 'durable',
            'part_name': null,
            'usage_id': 'use',
            'item_id': null,
            'quantity': null,
            'thumbnail': null,
            'share_url': null,
          },
        ],
        hiddenMaterials: 1,
      ),
    );
    await pump(tester, fakeFeed(), FeedCard(item: item));

    expect(find.textContaining('@budi'), findsOneWidget);
    expect(find.text('made with'), findsNothing);
    expect(tester.widget<Text>(find.text('Gold washi')).maxLines, 2);
    // How many were used, at the right of the name.
    final name = tester.getRect(find.text('Gold washi'));
    final count = tester.getRect(find.text('2'));
    expect(count.left, greaterThan(name.right));
    expect(count.top, name.top);
    expect(find.text('Gel pen'), findsOneWidget);
    expect(find.text('+1 private'), findsOneWidget);
    expect(find.text('Tuesday night'), findsOneWidget);

    // Photos take 70% of the width beside the materials.
    final photos = tester.getSize(find.byKey(const Key('feed-photos')));
    final width = tester.getSize(find.byType(FeedCard)).width - 72; // margin + padding
    expect(photos.width, closeTo((width - 14) * 0.7, 1));
  });

  testWidgets('a badge says what it is', (tester) async {
    for (final (kind, session, says) in [
      ('creation', null, 'Paper journal'),
      ('creation', 's1', 'Live'),
      ('page', null, 'Digital journal'),
    ]) {
      final item = FeedItem.fromJson(feedItemJson(kind: kind, liveSessionId: session));
      await pump(tester, fakeFeed(), FeedCard(key: UniqueKey(), item: item));
      expect(
        find.descendant(of: find.byType(FeedBadge), matching: find.text(says)),
        findsOneWidget,
      );
    }
  });

  testWidgets('a page of a digital journal is only that page, with all reactions', (tester) async {
    final json = feedItemJson(
      kind: 'page',
      name: 'Cats everywhere',
      photos: [
        {
          'id': 'p',
          'image': 'https://x.test/1.jpg',
          'thumbnail': 'https://x.test/1s.jpg',
          'aspect_ratio': 0.7,
          'caption': '',
        },
      ],
    );
    final item = FeedItem.fromJson(json);
    await pump(tester, fakeFeed(), FeedCard(item: item));
    expect(find.text('No materials listed'), findsNothing);
    expect(find.text('Cats everywhere'), findsOneWidget, reason: 'not as a name as well');
    final width = tester.getSize(find.byType(FeedCard)).width - 72;
    final photo = tester.getSize(find.byKey(const Key('feed-photos')));
    expect(photo.width, closeTo(width, 1));
    expect(photo.width / photo.height, closeTo(0.7, 0.01));

    final api = fakeFeed();
    when(() => api.feedRetrieve(id: item.id)).thenAnswer((_) async => FeedItem.fromJson(json));
    await tester.pumpWidget(const SizedBox());
    await pump(tester, api, CreationPage(creationId: item.id));
    expect(find.byType(PageDetail), findsOneWidget);
    expect(find.text('Digital journal'), findsOneWidget);
    expect(find.text('Cats everywhere'), findsOneWidget);
    expect(find.text('#kucing'), findsOneWidget);
    expect(find.byType(ReactionBar), findsOneWidget);
    expect(find.textContaining('aterials'), findsNothing);
    await tester.tap(find.byTooltip('Enlarge'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('pages of one post: from the feed right up close, turned, and played', (
    tester,
  ) async {
    Map<String, Object?> photo(int number) => {
      'id': 'p$number',
      'image': 'https://x.test/$number.jpg',
      'thumbnail': 'https://x.test/${number}s.jpg',
      'aspect_ratio': 0.7,
      'caption': '',
    };
    final item = FeedItem.fromJson(
      feedItemJson(kind: 'page', photos: [photo(1), photo(2), photo(3)]),
    );
    const shown = [
      ShownPage(recorded: true, minutes: 0, making: null, layout: {}, used: [], swatches: null),
      ShownPage(recorded: false, minutes: 0, making: null, layout: {}, used: [], swatches: null),
    ];
    await pump(tester, fakeFeed(), FeedCard(item: item), shown: shown);
    await tester.tap(find.widgetWithText(FilledButton, 'Enlarge'));
    await tester.pumpAndSettle();
    expect(find.byType(PageViewer), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    // Its recording can't be had here: it says so, and it's the page again.
    await tester.tap(find.text('See it being made').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(find.byType(RecordingPlayer), findsNothing);
    expect(find.textContaining('Try again later'), findsOneWidget);

    final book = find.byType(BookTurn);
    await tester.drag(book, const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('See it being made').hitTestable(), findsNothing);
    await tester.drag(book, const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.drag(book, const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget, reason: 'nothing before the first');

    // Up close a finger moves the page, and doesn't turn it.
    Future<void> twice() async {
      await tester.tap(book);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(book);
      await tester.pumpAndSettle();
    }

    await twice();
    await tester.drag(book, const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    await twice();
    await tester.drag(book, const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('the page stays where it is when its buttons come', (tester) async {
    final item = FeedItem.fromJson(
      feedItemJson(
        kind: 'page',
        photos: [
          {
            'id': 'p',
            'image': 'https://x.test/1.jpg',
            'thumbnail': 'https://x.test/1s.jpg',
            'aspect_ratio': 0.7,
            'caption': '',
          },
        ],
      ),
    );
    for (final about in [
      const ShownPage(
        recorded: true,
        minutes: 0,
        making: null,
        layout: {},
        used: [],
        swatches: null,
      ),
      const ShownPage(
        recorded: false,
        minutes: 0,
        making: null,
        layout: {},
        used: [],
        swatches: null,
      ),
    ]) {
      final answer = Completer<List<ShownPage>>();
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [shownPagesProvider.overrideWith((ref, id) => answer.future)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: PageViewer(item: item),
          ),
        ),
      );
      await tester.pump();
      final before = tester.getRect(find.byType(PagePicture));
      expect(find.text('See it being made').hitTestable(), findsNothing);
      answer.complete([about]);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.getRect(find.byType(PagePicture)), before);
      }
      final button = find.text('See it being made').hitTestable();
      expect(button, about.recorded ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('others see what a page was made with', (tester) async {
    final photo = {
      'id': 'p',
      'image': 'https://x.test/1.jpg',
      'thumbnail': 'https://x.test/1s.jpg',
      'aspect_ratio': 0.7,
      'caption': '',
    };
    const page = ShownPage(
      recorded: false,
      minutes: 75,
      making: null,
      layout: {},
      swatches: 'https://x.test/u.png',
      used: [
        Used(kind: 'washi', id: '/2', amount: 124),
        Used(kind: 'hologram', id: 'x', amount: 2), // from a newer app
        Used(kind: 'sticker', id: 'theirs', amount: 2),
        Used(kind: 'pen', id: 'brush', amount: null),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shownPagesProvider.overrideWith((ref, id) async => [page]),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: PageViewer(
            item: FeedItem.fromJson(feedItemJson(kind: 'page', photos: [photo])),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('See it being made').hitTestable(), findsNothing);
    expect(find.text('Took 1 h 15 m').hitTestable(), findsOneWidget);
    await tester.tap(find.text('What was used').hitTestable());
    await tester.pumpAndSettle();
    for (final text in ['12.4 cm', '2×', 'Handmade', 'Brush']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Each still has its own place in the picture.
    expect(
      [for (final one in tester.widgetList<Swatch>(find.byType(Swatch))) one.index],
      [0, 2, 3],
    );
  });

  testWidgets('how a page was made: stopped, moved and at another speed', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const _Making()));
    await tester.pump();
    await tester.pump();
    final time = tester.state<_MakingState>(find.byType(_Making)).time;
    expect(tester.getSize(find.byType(MakingControls)).height, lessThan(80));
    expect(tester.getSize(find.byType(RecordingPlayer)).height, greaterThan(400));
    await tester.pump(const Duration(seconds: 3));
    expect(time.value, closeTo(0.5, 0.02));
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump(const Duration(seconds: 3));
    expect(time.value, closeTo(0.5, 0.02));
    await tester.tap(find.byTooltip('Speed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2×'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(time.value, closeTo(0.75, 0.02));
    // Very slowly, to see each movement.
    Future<void> at(String speed) async {
      await tester.tap(find.byTooltip('Speed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(speed).last);
      await tester.pumpAndSettle();
    }

    await tester.pumpAndSettle();
    await at('0.25×');
    await at('0.1×');
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(time.value, closeTo(0.05, 0.01));
    await tester.tap(find.byTooltip('Pause'));
    await at('2×');
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(Slider)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(time.value, closeTo(0.5, 0.05));
    expect(time.isAnimating, isFalse, reason: 'it stays where it was put');
    await tester.tap(find.byTooltip('Play'));
    await tester.pumpAndSettle();
    expect(time.isCompleted, isTrue);
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(time.value, closeTo(0.1, 0.02), reason: 'from the beginning again');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordingPlayer), findsNothing);
  });

  testWidgets('only one kind of the feed', (tester) async {
    final api = fakeFeed();
    final activity = fakeActivity(activities: [activityJson()]);
    await pump(tester, api, const FeedTab(), activity: activity);
    await tester.tap(find.byKey(const Key('feed-show')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Digital journal'));
    await tester.pumpAndSettle();
    verify(
      () => activity.activityList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        author: any(named: 'author'),
        module: any(named: 'module'),
        show2: ActivityListShow.page,
        sort: ActivityListSort.forYou,
      ),
    ).called(1);
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Collected'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Collected'));
    await tester.pumpAndSettle();
    verify(
      () => api.feedCollectedList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        show2: FeedCollectedListShow.page,
      ),
    ).called(1);
    expect(find.text('None of these yet'), findsOneWidget);
  });

  testWidgets('what’s near me first, or from all countries the newest first', (tester) async {
    final activity = fakeActivity(activities: [activityJson()]);
    void asked(ActivityListSort? sort) => verify(
      () => activity.activityList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        author: any(named: 'author'),
        module: any(named: 'module'),
        show2: any(named: 'show2', that: isNull),
        sort: any(named: 'sort', that: equals(sort)),
      ),
    ).called(1);
    await pump(tester, fakeFeed(), const FeedTab(), activity: activity);
    asked(ActivityListSort.forYou);

    await tester.tap(find.byKey(const Key('feed-show')));
    await tester.pumpAndSettle();
    expect(find.text('Your country first'), findsOneWidget);
    expect(find.text('Newest first'), findsNWidgets(2));
    await tester.tap(find.text('All countries'));
    await tester.pumpAndSettle();
    asked(null);

    // Of what I collected that says nothing.
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Collected'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Collected'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('feed-show')));
    await tester.pumpAndSettle();
    expect(find.text('All countries'), findsNothing);
    expect(find.text('Newest first'), findsNothing);
  });

  testWidgets('the choices of the feed on a narrow phone, in long words too', (tester) async {
    addTearDown(() => appLanguage = AppLanguage.english);
    for (final language in AppLanguage.values) {
      appLanguage = language;
      final activity = fakeActivity(activities: [activityJson()]);
      await pump(tester, fakeFeed(), FeedTab(key: UniqueKey()), activity: activity);
      tester.view.physicalSize = const Size(1080, 2400);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('feed-show')));
      await tester.pumpAndSettle();
      await shot(tester, 'feed-show-${language.name}');
      await tester.tap(find.text(tr('All countries')));
      await tester.pumpAndSettle();
      await shot(tester, 'feed-all-${language.name}');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a creation not made live shows its photos, then what went into it', (tester) async {
    final api = fakeFeed();
    Map<String, Object?> material(String name, String kind, {int? quantity, String? part}) => {
      'name': name,
      'kind': kind,
      'part_name': part,
      'usage_id': 'use',
      'item_id': null,
      'quantity': quantity,
      'thumbnail': null,
      'share_url': null,
    };
    final item = FeedItem.fromJson({
      ...feedItemJson(
        materials: [
          material('Gold washi', 'consumable', quantity: 2, part: 'Stars'),
          material('Gold washi', 'consumable', quantity: 1, part: 'Moons'),
          material('Gel pen', 'durable'),
          material('Scissors', 'durable'),
        ],
        hiddenMaterials: 1,
      ),
      'photo_count': 2,
      'photos': [
        {
          'image': 'https://x.test/1.jpg',
          'thumbnail': 'https://x.test/1.t',
          'aspect_ratio': 1,
          'caption': 'Finished at last',
        },
        {
          'image': 'https://x.test/2.jpg',
          'thumbnail': 'https://x.test/2.t',
          'aspect_ratio': 1,
          'caption': 'The back',
        },
      ],
    });
    when(() => api.feedRetrieve(id: item.id)).thenAnswer((_) async => item);
    await pump(tester, api, CreationPage(creationId: item.id));

    expect(find.text('Finished at last'), findsOneWidget);
    // The small prints come first: how many there are is clear at once.
    final small = find.bySemanticsLabel('Show photo 2');
    expect(
      tester.getBottomLeft(small).dy,
      lessThan(tester.getTopLeft(find.bySemanticsLabel('Photo 1 of 2')).dy),
    );
    await tester.tap(small);
    await tester.pumpAndSettle();
    expect(find.text('The back'), findsOneWidget);
    expect(find.text('Timeline'), findsNothing); // it wasn't made live
    expect(find.byTooltip('Edit'), findsNothing); // not mine
    expect(find.text('by Budi'), findsOneWidget);
    expect(find.text('PUBLIC'), findsNothing);
    expect(find.byTooltip('More options'), findsOneWidget);
    expect(find.byTooltip('Like'), findsNothing); // an icon with a label, not a tooltip
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);

    await tester.tap(find.byTooltip('Materials'));
    await tester.pumpAndSettle();
    expect(find.text('Gold washi'), findsOneWidget); // used twice, one card
    expect(find.text('2 × Stars, 1 × Moons'), findsOneWidget);
    expect(find.text('×3'), findsOneWidget);
    expect(find.text('Gel pen'), findsOneWidget);
    expect(find.text('One more is kept private by the maker.'), findsOneWidget);

    await tester.fling(find.byType(HangingLabel), const Offset(-200, 0), 800);
    await tester.pumpAndSettle();
    expect(find.text('Cats everywhere'), findsOneWidget);
    expect(find.textContaining('@budi · '), findsOneWidget); // and when it was shared
    expect(find.byIcon(Icons.favorite_border), findsOneWidget); // on every step
  });

  testWidgets('a sensitive creation is blurred on its own page too', (tester) async {
    final api = fakeFeed();
    final item = FeedItem.fromJson({
      ...feedItemJson(sensitive: true),
      'photo_count': 1,
      'photos': [
        {
          'image': 'https://x.test/1.jpg',
          'thumbnail': 'https://x.test/1.t',
          'aspect_ratio': 1,
          'caption': 'Finished at last',
        },
      ],
    });
    when(() => api.feedRetrieve(id: item.id)).thenAnswer((_) async => item);
    await pump(tester, api, CreationPage(creationId: item.id));
    expect(find.text('Finished at last'), findsNothing);
    await tester.tap(find.text('Sensitive · Tap to view'));
    await tester.pumpAndSettle();
    expect(find.text('Finished at last'), findsOneWidget);
  });

  testWidgets('the account page shows the profile and the way to edit it', (tester) async {
    await pump(tester, fakeFeed(), const HomePage());
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('@ana'), findsOneWidget);
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Share my profile'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Delete account'), 200);
    expect(find.text('Delete account'), findsOneWidget);
  });

  testWidgets('who can comment is chosen there for everything one shares', (tester) async {
    final actions = _Actions();
    when(() => actions.updateProfile(any())).thenAnswer((_) async {});
    await pump(
      tester,
      fakeFeed(),
      const HomePage(),
      overrides: [feedActionsProvider.overrideWithValue(actions)],
    );
    await tester.scrollUntilVisible(find.text('Who can comment'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Who can comment'));
    await tester.pumpAndSettle();
    ListTile row(String label) => tester.widget(find.widgetWithText(ListTile, label));
    expect(row('Anyone').selected, isTrue);
    // The one it is already changes nothing.
    await tester.tap(find.text('Anyone'));
    await tester.pumpAndSettle();
    verifyNever(() => actions.updateProfile(any()));
    await tester.tap(find.text('Who can comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('People you follow'));
    await tester.pumpAndSettle();
    final sent =
        verify(() => actions.updateProfile(captureAny())).captured.single as PatchedProfileRequest;
    expect(sent.whoComments, WhoCommentsEnum.following);
  });

  testWidgets('deleting asks for the password, or the address without one', (tester) async {
    Future<void> open({required bool hasPassword}) async {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, fakeFeed(), const HomePage(), hasPassword: hasPassword);
      await tester.scrollUntilVisible(find.text('Delete account'), 200);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
    }

    await open(hasPassword: true);
    expect(find.byKey(const Key('delete-password')), findsOneWidget);
    await open(hasPassword: false);
    expect(find.byKey(const Key('delete-password')), findsNothing);
    expect(find.byKey(const Key('delete-email')), findsOneWidget);
  });

  /// With this many of its 24 photos.
  FeedItem manyPhotos(int here) => FeedItem.fromJson({
    ...feedItemJson(),
    'photo_count': 24,
    'photos': [
      for (var i = 0; i < here; i++)
        {
          'image': 'https://x.test/$i.jpg',
          'thumbnail': 'https://x.test/$i.t',
          'aspect_ratio': 1,
          'caption': '',
        },
    ],
  });

  testWidgets('photos are counted, and swiped or dragged with a mouse', (tester) async {
    await pump(tester, fakeFeed(), FeedCard(item: manyPhotos(24)));
    expect(find.text('1 / 24'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-300, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('2 / 24'), findsOneWidget);
  });

  testWidgets('a card comes with the first photos; the others once it is gone through', (
    tester,
  ) async {
    final api = fakeFeed();
    final item = manyPhotos(12);
    when(() => api.feedRetrieve(id: item.id)).thenAnswer((_) async => manyPhotos(24));
    await pump(tester, api, FeedCard(item: item));
    expect(find.text('1 / 24'), findsOneWidget);
    verifyNever(() => api.feedRetrieve(id: any(named: 'id')));
    for (var n = 2; n <= 14; n++) {
      await tester.fling(find.byType(PageView), const Offset(-200, 0), 900);
      await tester.pumpAndSettle();
      expect(find.text('$n / 24'), findsOneWidget);
    }
    verify(() => api.feedRetrieve(id: item.id)).called(1);
  });

  testWidgets('sensitive creations stay blurred until tapped', (tester) async {
    final item = FeedItem.fromJson(feedItemJson(sensitive: true));
    await pump(tester, fakeFeed(), FeedCard(item: item));
    expect(find.text('Sensitive · Tap to view'), findsOneWidget);
    await tester.tap(find.text('Sensitive · Tap to view'));
    await tester.pump();
    expect(find.text('Sensitive · Tap to view'), findsNothing);
  });

  testWidgets('liking updates the count from the server', (tester) async {
    final api = fakeFeed();
    final item = FeedItem.fromJson(feedItemJson(likeCount: 4));
    when(() => api.feedLikeCreate(id: item.id)).thenAnswer(
      (_) async => const Reactions(
        likeCount: 5,
        collectCount: 0,
        liked: true,
        collected: false,
        stickers: [],
      ),
    );
    await pump(tester, api, FeedCard(item: item));
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pumpAndSettle();
    expect(find.text('5'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });

  testWidgets('no tap is lost, and every place that shows it says the same', (tester) async {
    final api = fakeFeed();
    final item = FeedItem.fromJson(feedItemJson(likeCount: 4));
    final same = FeedItem.fromJson(feedItemJson(likeCount: 4));
    final liked = Completer<Reactions>();
    const after = Reactions(
      likeCount: 5,
      collectCount: 1,
      liked: true,
      collected: true,
      stickers: [],
    );
    when(() => api.feedLikeCreate(id: item.id)).thenAnswer((_) => liked.future);
    when(() => api.feedCollectCreate(id: item.id)).thenAnswer((_) async => after);
    await pump(
      tester,
      api,
      Column(
        children: [
          FeedCard(item: item),
          ReactionBar(item: same),
        ],
      ),
    );
    await tester.tap(find.byIcon(Icons.favorite_border).first);
    await tester.pump();
    expect(find.byIcon(Icons.favorite), findsNWidgets(2), reason: 'before the server answered');
    await tester.tap(find.byIcon(Icons.bookmark_border).first);
    await tester.pump();
    expect(find.text('5'), findsNWidgets(2));
    expect(find.text('1'), findsNWidgets(2));
    verifyNever(() => api.feedCollectCreate(id: item.id));
    liked.complete(
      const Reactions(likeCount: 5, collectCount: 0, liked: true, collected: false, stickers: []),
    );
    await tester.pumpAndSettle();
    verify(() => api.feedCollectCreate(id: item.id)).called(1);
    expect(find.text('5'), findsNWidgets(2));
    expect(find.text('1'), findsNWidgets(2));
  });

  testWidgets('a like that didn’t arrive is taken back', (tester) async {
    final api = fakeFeed();
    final item = FeedItem.fromJson(feedItemJson(likeCount: 4));
    when(() => api.feedLikeCreate(id: item.id)).thenAnswer((_) async => throw Exception('away'));
    await pump(tester, api, FeedCard(item: item));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pumpAndSettle();
    expect(find.text('4'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a sticker is stuck on, and peeled off again', (tester) async {
    final api = fakeFeed();
    Map<String, Object?> stuck(String kind, int count, {bool mine = false}) => {
      'sticker': kind,
      'count': count,
      'mine': mine,
    };
    final json = feedItemJson(stickers: [stuck('so_neat', 2)]);
    final item = FeedItem.fromJson(json);
    when(() => api.feedStickersCreate(id: item.id, sticker: FeedStickersCreateSticker.soCozy))
        .thenAnswer(
          (_) async => Reactions(
            likeCount: 0,
            collectCount: 0,
            liked: false,
            collected: false,
            stickers: [
              Sticker.fromJson(stuck('so_neat', 2)),
              Sticker.fromJson(stuck('so_cozy', 1, mine: true)),
              Sticker.fromJson(stuck('from_the_future', 9)), // an older app leaves it out
            ],
          ),
        );
    when(() => api.feedStickersDestroy(id: item.id, sticker: FeedStickersDestroySticker.soCozy))
        .thenAnswer((_) async {});
    when(() => api.feedRetrieve(id: item.id)).thenAnswer((_) async => FeedItem.fromJson(json));
    await pump(tester, api, FeedCard(item: item));
    expect(find.byType(MiniSticker), findsOneWidget);

    await tester.tap(find.byTooltip('Stickers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('So cozy!'));
    await tester.pumpAndSettle();
    expect(find.byType(MiniSticker), findsNWidgets(2));
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.byTooltip('Stickers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('So cozy!'));
    await tester.pumpAndSettle();
    expect(find.byType(MiniSticker), findsOneWidget);
  });

  testWidgets('a creation can be reported with a reason', (tester) async {
    final api = fakeFeed();
    final item = FeedItem.fromJson(feedItemJson());
    when(
      () => api.feedReportCreate(
        id: item.id,
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, api, FeedCard(item: item));

    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spam or advertising'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send report'));
    await tester.pumpAndSettle();

    final body =
        verify(
              () => api.feedReportCreate(
                id: item.id,
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as ReportRequest;
    expect(body.reason, ReportReasonEnum.spam);
  });

  testWidgets('my own creations have no report menu', (tester) async {
    final item = FeedItem.fromJson(
      feedItemJson(author: {'handle': 'ana', 'name': 'Ana', 'avatar': null}),
    );
    await pump(tester, fakeFeed(), FeedCard(item: item, myHandle: 'ana'));
    expect(find.byTooltip('More options'), findsNothing);
  });

  testWidgets('For you is the activity stream; Collected asks for my collection', (tester) async {
    final api = fakeFeed(items: [feedItemJson()]);
    final activity = fakeActivity(
      activities: [
        activityJson(
          id: '01900000-0000-7000-8000-0000000000c2',
          type: 'went_live',
          creation: feedItemJson(id: '01900000-0000-7000-8000-0000000000b2', name: 'Wednesday'),
          liveSessionId: '01900000-0000-7000-8000-0000000000d1',
          isLive: true,
          liveStatus: 'gluing washi',
        ),
        activityJson(),
        activityJson(id: '01900000-0000-7000-8000-0000000000c3', type: 'someday_new'),
      ],
    );
    await pump(tester, api, const FeedTab(), activity: activity);
    expect(find.byType(LiveActivityCard), findsOneWidget);
    expect(find.text('Budi is live'), findsOneWidget);
    expect(find.textContaining('gluing washi'), findsOneWidget);
    expect(find.byType(FeedCard), findsOneWidget); // the unknown kind is left out

    await tester.tap(find.widgetWithText(TextButton, 'Collected'));
    await tester.pumpAndSettle();
    verify(
      () => api.feedCollectedList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
        show2: any(named: 'show2'),
      ),
    ).called(1);
  });

  testWidgets('made live says how long it took; the search is as slim as the buttons', (
    tester,
  ) async {
    final activity = fakeActivity(
      activities: [activityJson(type: 'finished_live', liveSeconds: 80 * 60 + 12)],
    );
    await pump(tester, fakeFeed(), const FeedTab(), activity: activity);
    final label = tester.getRect(find.text('Made live'));
    final took = tester.getRect(find.text('1 h 20 m'));
    expect(took.left, greaterThan(label.left + 150));
    expect(took.center.dy, closeTo(label.center.dy, 1));
  });

  testWidgets('the header stays on top, slimmer while the feed is scrolled', (tester) async {
    final activity = fakeActivity(
      activities: [
        for (var i = 1; i <= 6; i++) activityJson(id: '01900000-0000-7000-8000-0000000000c$i'),
      ],
    );
    await pump(tester, fakeFeed(), const FeedTab(), activity: activity);
    final home = find.byTooltip('Home');
    final header = find.byType(TabHeader);
    expect(tester.getSize(header).height, TabHeader.fullHeight);
    expect(
      tester.getRect(find.widgetWithText(TextButton, 'For you')).top,
      greaterThanOrEqualTo(tester.getRect(header).bottom),
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pump(); // the animation starts
    await tester.pump(const Duration(milliseconds: 60));
    expect(
      tester.getSize(header).height, // on its way
      allOf(lessThan(TabHeader.fullHeight), greaterThan(TabHeader.slimHeight)),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(header).top, 0);
    expect(tester.getSize(header).height, TabHeader.slimHeight);
    final button = tester.getRect(
      find.descendant(
        of: find.ancestor(of: find.byIcon(Icons.apps_rounded), matching: find.byType(IconButton)),
        matching: find.byType(Material),
      ),
    );
    expect(button.height, 36); // smaller too, so there's room around it
    expect(button.top, 10);
    expect(home.hitTestable(), findsOneWidget);
    expect(find.text('For you').hitTestable(), findsNothing); // the pills scroll along

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(tester.getSize(header).height, TabHeader.fullHeight);
  });

  testWidgets('people without a handle are asked to pick one', (tester) async {
    await pump(tester, fakeFeed(), const FeedTab(), me: profile(handle: null));
    expect(find.textContaining('Pick your @handle'), findsOneWidget);
  });
}

/// A page of 24 things, from before anything was recorded: that takes six seconds.
Playable _playable() => Playable(
  Recording.of([
    gzip.encode(
      utf8.encode(
        jsonEncode({
          'began': 1000,
          'size': [148, 210],
          'events': [
            {
              't': 0,
              'all': true,
              's': [
                for (var i = 0; i < 24; i++)
                  Frame(
                    id: 'f$i',
                    pose: Pose(Offset(20.0 + i, 40)),
                    size: const Size(20, 20),
                  ).toJson(),
              ],
            },
          ],
        }),
      ),
    ),
  ])!,
  {},
);

class _Making extends StatefulWidget {
  const _Making();

  @override
  State<_Making> createState() => _MakingState();
}

class _MakingState extends State<_Making> with SingleTickerProviderStateMixin, PlaysMaking {
  @override
  void initState() {
    super.initState();
    playing = true;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // As in the full-screen viewer.
    bottomNavigationBar: playing ? MakingControls(this) : null,
    body: playing
        ? SizedBox.expand(
            child: RecordingPlayer(
              load: () async => _playable(),
              time: time,
              onReady: begins,
              onNothing: cantPlay,
            ),
          )
        : null,
  );
}
