import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/feed/presentation/activity_list.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_card.dart';
import 'package:snailog_core/src/features/feed/presentation/feed_tab.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_api/api_v1.dart';

import 'support/fake_feed.dart';

Future<void> pump(
  WidgetTester tester,
  MockFeedClient api,
  Widget child, {
  Profile? me,
  MockActivityClient? activity,
}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        feedApiProvider.overrideWithValue(api),
        activityApiProvider.overrideWithValue(activity ?? fakeActivity()),
        myProfileProvider.overrideWith((ref) async => me ?? profile()),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: child is FeedTab ? child : Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    registerFallbackValue(const ReportRequest(reason: ReportReasonEnum.spam));
  });

  testWidgets('a card shows the maker, photos beside what it was made with', (tester) async {
    final item = FeedItem.fromJson(
      feedItemJson(
        materials: [
          {
            'name': 'Gold washi',
            'kind': 'consumable',
            'part_name': null,
            'quantity': 2,
            'thumbnail': null,
            'share_url': null,
          },
          {
            'name': 'Gel pen',
            'kind': 'durable',
            'part_name': null,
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
    expect(find.text('made with'), findsOneWidget);
    expect(find.text('Gold washi'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Tool'), findsOneWidget);
    expect(find.text('+1 private'), findsOneWidget);
    expect(find.text('Tuesday night'), findsOneWidget);

    // Photos take 70% of the width beside the materials.
    final photos = tester.getSize(find.byKey(const Key('feed-photos')));
    final width = tester.getSize(find.byType(FeedCard)).width - 56; // margin + padding
    expect(photos.width, closeTo((width - 14) * 0.7, 1));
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
      (_) async => const Reactions(likeCount: 5, collectCount: 0, liked: true, collected: false),
    );
    await pump(tester, api, FeedCard(item: item));
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pumpAndSettle();
    expect(find.text('5'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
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

    await tester.tap(find.byTooltip('More'));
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
    expect(find.byTooltip('More'), findsNothing);
  });

  testWidgets('Latest is the activity stream; Collected asks for my collection', (tester) async {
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
      ),
    ).called(1);
  });

  testWidgets('people without a handle are asked to pick one', (tester) async {
    await pump(tester, fakeFeed(), const FeedTab(), me: profile(handle: null));
    expect(find.textContaining('Pick your @handle'), findsOneWidget);
  });
}
