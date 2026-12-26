import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/edit_creation_materials.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/live/presentation/creation_detail.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/spotlight.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/hobbies.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget page, {CollectionClient? collection}) async {
    tester.view
      ..physicalSize = const Size(402, 874)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          feedApiProvider.overrideWithValue(fakeFeed()),
          collectionApiProvider.overrideWithValue(collection ?? emptyCollection()),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  final lit = find.byWidgetPredicate((widget) => widget is Spotlight && widget.on);

  group('a creation opened from the history of what went into it', () {
    final item = FeedItem.fromJson({
      ...feedItemJson(),
      'materials': [
        for (var n = 1; n <= 14; n++) feedMaterialJson('Sticker $n'),
        feedMaterialJson('Gel pen', kind: 'durable'),
      ],
    });

    testWidgets('shows that one, without looking for it', (tester) async {
      await pump(tester, CreationDetail(item: item, usageId: 'use-Gel pen'));
      expect(find.text('Gel pen').hitTestable(), findsOneWidget);
      expect(find.descendant(of: lit, matching: find.text('Gel pen')), findsOneWidget);

      // Gone on to something else and back: nothing jumps any more.
      await tester.drag(find.byType(CreationDetail), const Offset(-200, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CreationDetail), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(find.text('Sticker 1'), findsOneWidget);
      expect(lit, findsNothing);
    });

    testWidgets('starts as always when it is no longer in there', (tester) async {
      await pump(tester, CreationDetail(item: item, usageId: 'use-Glue'));
      expect(find.text('Gel pen'), findsNothing);
      expect(lit, findsNothing);
    });
  });

  testWidgets('a draft points at a tool in its list too', (tester) async {
    final api = emptyCollection();
    Usage usage(String name) => Usage.fromJson({
      'id': 'use-$name',
      'creation': {'id': 'c', 'name': 'Page', 'kind': 'creation', 'unit': '', 'thumbnail': null},
      'material': {'id': name, 'name': name, 'kind': 'durable', 'unit': '', 'thumbnail': null},
      'part_id': null,
      'part_name': null,
      'quantity': null,
      'lots': <Object>[],
      'note': '',
      'occurred_at': '2026-11-19T20:00:00Z',
      'recorded_at': '2026-11-19T20:00:00Z',
      'reversed_at': null,
      'reversal_note': null,
    });
    when(
      () => api.collectionItemsMaterialsList(
        id: any(named: 'id'),
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
      ),
    ).thenAnswer(
      (_) async => PaginatedUsageList(
        next: null,
        previous: null,
        results: [for (var n = 1; n <= 20; n++) usage('Pen $n')],
      ),
    );
    await pump(
      tester,
      const Scaffold(
        body: SingleChildScrollView(
          child: MadeWith(creationId: 'c', usageId: 'use-Pen 18'),
        ),
      ),
      collection: api,
    );
    expect(find.text('Pen 18').hitTestable(), findsOneWidget);
    expect(find.descendant(of: lit, matching: find.text('Pen 18')), findsOneWidget);
  });
}
