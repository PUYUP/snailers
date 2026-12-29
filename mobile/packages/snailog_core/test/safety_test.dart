import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/safety/report_sheet.dart';
import 'package:snailog_core/src/features/safety/safety_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_feed.dart';

SentReport report(String subject, String about, String reason, String state) =>
    SentReport.fromJson({
      'id': subject.hashCode,
      'about': about,
      'subject': subject,
      'handle': 'budi',
      'reason': reason,
      'note': '',
      'created_at': DateTime.now().subtract(const Duration(hours: 2)).toIso8601String(),
      'state': state,
    });

Future<void> pump(WidgetTester tester, FeedClient api, Widget page) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [feedApiProvider.overrideWithValue(api)],
      child: MaterialApp(theme: AppTheme.light(), home: page),
    ),
  );
  await tester.pumpAndSettle();
}

When<Future<List<Author>>> blocking(MockFeedClient api) => when(
  () => api.feedAuthorsBlockedList(
    q: any(named: 'q'),
    limit: any(named: 'limit'),
    offset: any(named: 'offset'),
  ),
);

void main() {
  setUpAll(() => registerFallbackValue(const ReportRequest(reason: ReportReasonEnum.spam)));

  testWidgets('blocked people are listed, and unblocked with one tap', (tester) async {
    final api = fakeFeed();
    var blocked = [const Author(handle: 'budi', name: 'Budi', avatar: null)];
    blocking(api).thenAnswer((_) async => blocked);
    when(() => api.feedAuthorsBlockDestroy(handle: 'budi')).thenAnswer((_) async => blocked = []);
    await pump(tester, api, const SafetyPage());
    expect(find.text('@budi'), findsOneWidget);

    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    expect(find.text('Nobody blocked'), findsOneWidget);
    expect(find.text('@budi is unblocked'), findsOneWidget);
  });

  testWidgets('what I reported shows what came of it', (tester) async {
    final api = fakeFeed();
    blocking(api).thenAnswer((_) async => []);
    when(
      () => api.feedReportsList(
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
      ),
    ).thenAnswer(
      (_) async => PaginatedSentReportList(
        next: null,
        previous: null,
        results: [
          report('Budi', 'person', 'impersonation', 'open'),
          report('Cat page', 'creation', 'stolen', 'removed'),
          report('Pen', 'tool', 'spam', 'kept'),
        ],
      ),
    );
    await pump(tester, api, const SafetyPage());
    await tester.tap(find.text('Reported'));
    await tester.pumpAndSettle();

    for (final words in ['In review', 'Removed', 'Within the rules']) {
      expect(find.text(words), findsOneWidget);
    }
    expect(find.textContaining('Paper journal by @budi · 2h\nSomeone else’s work'), findsOneWidget);
    expect(find.textContaining('@budi · 2h\nPretends to be someone else'), findsOneWidget);
  });

  testWidgets('a person can be reported, and blocking them asks first', (tester) async {
    final api = fakeFeed();
    when(
      () => api.feedAuthorsReportCreate(
        handle: 'budi',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {});
    when(() => api.feedAuthorsBlockCreate(handle: 'budi')).thenAnswer((_) async {});
    var gone = 0;
    await pump(
      tester,
      api,
      Scaffold(
        body: Consumer(
          builder: (_, ref, _) => SafetyMenu(
            handle: 'budi',
            person: true,
            report: (reason, note) =>
                ref.read(feedActionsProvider).reportAuthor('budi', reason, note),
            onGone: () => gone++,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report…'));
    await tester.pumpAndSettle();
    expect(find.text('Someone else’s work'), findsNothing);
    await tester.tap(find.text('Pretends to be someone else'));
    await tester.pump();
    await tester.ensureVisible(find.text('Send report'));
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    verify(
      () => api.feedAuthorsReportCreate(
        handle: 'budi',
        body: any(named: 'body'),
      ),
    ).called(1);
    expect(gone, 0); // their page stays open

    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block @budi'));
    await tester.pumpAndSettle();
    verifyNever(() => api.feedAuthorsBlockCreate(handle: 'budi'));
    await tester.tap(find.widgetWithText(TextButton, 'Block'));
    await tester.pumpAndSettle();
    expect(gone, 1);
  });
}
