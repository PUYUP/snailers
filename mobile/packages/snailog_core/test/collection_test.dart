import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/features/collection/presentation/item_detail_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_form_page.dart';
import 'package:snailog_core/src/features/collection/presentation/labels.dart';
import 'package:snailog_core/src/features/collection/presentation/tabs.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/snail.dart';
import 'package:snailog_api/api_v1.dart';

import 'support/fake_collection.dart';

const sheetId = '01900000-0000-7000-8000-000000000001';
const journalId = '01900000-0000-7000-8000-000000000002';

final sheet = itemJson(
  id: sheetId,
  name: 'Cats & Friends',
  unit: 'sheet',
  parts: [
    partJson(id: '01900000-0000-7000-8000-0000000000c1', name: 'Cat', quantity: 5),
    partJson(id: '01900000-0000-7000-8000-0000000000d1', name: 'Dog', perUnit: 2, quantity: 10),
  ],
);

Map<String, Object?> usageJson({String? reversedAt}) => {
  'id': '01900000-0000-7000-8000-0000000000e1',
  'creation': {'id': journalId, 'name': 'Tuesday night', 'kind': 'creation'},
  'material': {'id': sheetId, 'name': 'Cats & Friends', 'kind': 'consumable'},
  'part_id': '01900000-0000-7000-8000-0000000000c1',
  'part_name': 'Cat',
  'quantity': 2,
  'lots': <Object>[],
  'note': '',
  'occurred_at': '2026-11-19T20:00:00Z',
  'recorded_at': '2026-11-19T20:00:00Z',
  'reversed_at': reversedAt,
  'reversal_note': reversedAt == null ? null : 'peeled off',
};

Map<String, Object?> lotJson() => {
  'id': '01900000-0000-7000-8000-0000000000f1',
  'units': 3,
  'acquired_on': '2026-11-12',
  'unit_price': '15000.00',
  'currency': 'IDR',
  'place': 'Toko A',
  'place_url': '',
  'reason': 'cute, for my cat journal',
  'notes': '',
  'created_at': '2026-11-12T10:00:00Z',
};

Future<void> pump(WidgetTester tester, MockCollectionClient api, Widget page) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [collectionApiProvider.overrideWithValue(api)],
      child: MaterialApp(theme: AppTheme.light(), home: page),
    ),
  );
  await tester.pumpAndSettle();
}

/// Picks "Owned", "Wishlist" or "Used up" from the menu beside the kinds.
Future<void> chooseSegment(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('segment-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(PopupMenuItem<int>, label));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    registerFallbackValue(const UsageReverseRequest());
    registerFallbackValue(const ItemCreateRequest(kind: KindEnum.consumable, name: ''));
    registerFallbackValue(const LotCreateRequest(units: 1));
  });

  group('collection grid', () {
    testWidgets('shows what is left of each item', (tester) async {
      final api = emptyCollection(
        items: [
          sheet,
          itemJson(
            id: '01900000-0000-7000-8000-000000000003',
            kind: 'durable',
            name: 'Black pen',
            status: 'used_up',
          ),
          itemJson(id: journalId, kind: 'creation', name: 'Tuesday night'),
        ],
      );
      await pump(tester, api, const InventoryTab());

      expect(find.text('Cat 5 · Dog 10'), findsOneWidget);
      Finder onCard(String text) =>
          find.descendant(of: find.byType(ItemCard), matching: find.text(text));
      expect(onCard('Used up'), findsOneWidget);
      expect(onCard('Creation'), findsOneWidget);
    });

    testWidgets('an empty tab says what belongs in it', (tester) async {
      await pump(tester, emptyCollection(), const InventoryTab());
      expect(find.text('Nothing here yet'), findsOneWidget);
      await chooseSegment(tester, 'Used up');
      await tester.pumpAndSettle();
      expect(find.text('Nothing used up'), findsOneWidget);
    });

    testWidgets('how many items each tab holds shows on the tab, not in the header', (
      tester,
    ) async {
      await pump(
        tester,
        emptyCollection(
          items: [
            itemJson(),
            itemJson(id: 'x2'),
          ],
        ),
        const InventoryTab(),
      );
      for (final label in ['All', 'Materials', 'Tools']) {
        expect(
          find.descendant(of: find.widgetWithText(TextButton, label), matching: find.text('2')),
          findsOneWidget,
        );
      }
      expect(find.textContaining('and counting'), findsNothing);
    });

    testWidgets('inventory holds materials and tools; a kind narrows it', (tester) async {
      final api = emptyCollection();
      await pump(tester, api, const InventoryTab());
      await chooseSegment(tester, 'Wishlist');
      await tester.pumpAndSettle();

      verify(
        () => api.collectionItemsList(
          cursor: any(named: 'cursor'),
          pageSize: any(named: 'pageSize'),
          kind: null,
          inventory: true,
          status: CollectionItemsListStatus.wanted,
          retired: any(named: 'retired'),
          archived: any(named: 'archived'),
          tag: any(named: 'tag'),
          q: any(named: 'q'),
        ),
      ).called(1);
      expect(find.text('Your wishlist is empty'), findsOneWidget);

      await tester.ensureVisible(find.widgetWithText(TextButton, 'Tools'));
      await tester.tap(find.widgetWithText(TextButton, 'Tools'));
      await tester.pumpAndSettle();
      verify(
        () => api.collectionItemsList(
          cursor: any(named: 'cursor'),
          pageSize: any(named: 'pageSize'),
          kind: CollectionItemsListKind.durable,
          inventory: true,
          status: CollectionItemsListStatus.wanted,
          retired: any(named: 'retired'),
          archived: any(named: 'archived'),
          tag: any(named: 'tag'),
          q: any(named: 'q'),
        ),
      ).called(1);
    });

    testWidgets('a hashtag typed in search filters by tag', (tester) async {
      final api = emptyCollection();
      await pump(tester, api, const InventoryTab());
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('tab-search')), '#washi');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      verify(
        () => api.collectionItemsList(
          cursor: any(named: 'cursor'),
          pageSize: any(named: 'pageSize'),
          kind: null,
          inventory: true,
          status: CollectionItemsListStatus.active,
          retired: any(named: 'retired'),
          archived: any(named: 'archived'),
          tag: 'washi',
          q: null,
        ),
      ).called(1);
    });
  });

  group('item detail', () {
    testWidgets('a sticker sheet shows stock per design and its purchases', (tester) async {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: sheetId)).thenAnswer(
        (_) async => ItemDetail.fromJson(
          detailJson(
            sheet,
            lots: [
              {
                'id': '01900000-0000-7000-8000-0000000000f1',
                'units': 3,
                'acquired_on': '2026-11-12',
                'unit_price': '15000.00',
                'currency': 'IDR',
                'place': 'Toko A',
                'place_url': '',
                'reason': 'cute, for my cat journal',
                'notes': '',
                'created_at': '2026-11-12T10:00:00Z',
              },
            ],
          ),
        ),
      );
      when(
        () => api.collectionItemsUsedInList(
          id: sheetId,
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer(
        (_) async =>
            PaginatedUsageList(next: null, previous: null, results: [Usage.fromJson(usageJson())]),
      );

      await pump(tester, api, const ItemDetailPage(itemId: sheetId));

      expect(find.text('Cats & Friends'), findsOneWidget);
      expect(find.text('Cat'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      // Used in: the creation and how much went into it.
      await tester.scrollUntilVisible(find.text('Tuesday night'), 200);
      expect(find.textContaining('2 × Cat'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('3 sheets · IDR 15,000 each · Toko A'), 200);
      expect(find.text('3 sheets · IDR 15,000 each · Toko A'), findsOneWidget);
      expect(find.textContaining('“cute, for my cat journal”'), findsOneWidget);
    });

    testWidgets('a used material can be taken back', (tester) async {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: journalId)).thenAnswer(
        (_) async => ItemDetail.fromJson(
          detailJson(itemJson(id: journalId, kind: 'creation', name: 'Tuesday night')),
        ),
      );
      when(
        () => api.collectionItemsMaterialsList(
          id: journalId,
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer(
        (_) async =>
            PaginatedUsageList(next: null, previous: null, results: [Usage.fromJson(usageJson())]),
      );
      when(
        () => api.collectionItemsUsedInList(
          id: journalId,
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer((_) async => const PaginatedUsageList(next: null, previous: null, results: []));
      when(
        () => api.collectionUsagesReverseCreate(
          id: any(named: 'id'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => Usage.fromJson(usageJson(reversedAt: '2026-11-19T21:00:00Z')));

      await pump(tester, api, const ItemDetailPage(itemId: journalId));
      expect(find.text('Cats & Friends'), findsOneWidget);

      await tester.tap(find.byTooltip('Take back'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'peeled off');
      await tester.tap(find.widgetWithText(TextButton, 'Take back'));
      await tester.pumpAndSettle();

      final captured = verify(
        () => api.collectionUsagesReverseCreate(
          id: '01900000-0000-7000-8000-0000000000e1',
          body: captureAny(named: 'body'),
        ),
      ).captured;
      expect((captured.single as UsageReverseRequest).note, 'peeled off');
    });
  });

  group('sharing and editing', () {
    Future<GoRouter> pumpNewMaterial(WidgetTester tester, MockCollectionClient api) async {
      when(() => api.collectionItemsCreate(body: any(named: 'body')))
          .thenAnswer((_) async => ItemDetail.fromJson(detailJson(itemJson(id: sheetId))));
      when(
        () => api.collectionItemsLotsCreate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => Lot.fromJson(lotJson()));
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const ItemFormPage.create(kind: KindEnum.consumable),
          ),
          GoRoute(path: '/items/:id', builder: (_, _) => const Text('detail')),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [collectionApiProvider.overrideWithValue(api)],
          child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    Future<void> press(WidgetTester tester, String label) async {
      await tester.tap(find.widgetWithText(TextButton, label).hitTestable().first);
      await tester.pumpAndSettle();
    }

    Future<void> next(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Next'));
      await tester.pumpAndSettle();
    }

    testWidgets('a new material goes step by step; its purchase can be skipped', (tester) async {
      final api = emptyCollection();
      await pumpNewMaterial(tester, api);
      expect(find.text('What is it?'), findsOneWidget);

      await next(tester); // a name is required
      expect(find.text('Give it a name'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
      await next(tester);
      expect(find.text('Where is it from?'), findsOneWidget);

      await press(tester, 'Skip');
      expect(find.text('Add photos'), findsOneWidget);
      await press(tester, 'Back'); // back to the purchase, then forward again
      expect(find.text('Where is it from?'), findsOneWidget);
      await press(tester, 'Skip');
      await next(tester);
      expect(find.text('Who can see it?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      final body =
          verify(() => api.collectionItemsCreate(body: captureAny(named: 'body'))).captured.single
              as ItemCreateRequest;
      expect(body.name, 'Cats & Friends');
      verifyNever(
        () => api.collectionItemsLotsCreate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      );
      expect(find.text('detail'), findsOneWidget);
    });

    testWidgets('a new material records its purchase when one is filled in', (tester) async {
      final api = emptyCollection();
      await pumpNewMaterial(tester, api);
      await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
      await next(tester);
      await tester.enterText(find.byKey(const Key('purchase-units')), '3');
      await tester.enterText(find.byKey(const Key('purchase-price')), '15.000');
      await next(tester);
      await next(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      final lot =
          verify(
                () => api.collectionItemsLotsCreate(
                  id: sheetId,
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as LotCreateRequest;
      expect(lot.units, 3);
      expect(lot.unitPrice, '15000');
    });

    testWidgets('a new tool goes step by step, can be shared, and its purchase stays private', (
      tester,
    ) async {
      final api = emptyCollection();
      when(() => api.collectionItemsCreate(body: any(named: 'body')))
          .thenAnswer((_) async => ItemDetail.fromJson(detailJson(itemJson(id: sheetId))));
      when(
        () => api.collectionItemsLotsCreate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((invocation) async => Lot.fromJson(lotJson()));
      tester.view
        ..physicalSize = const Size(1206, 2622)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const ItemFormPage.create(kind: KindEnum.durable),
          ),
          GoRoute(path: '/items/:id', builder: (_, _) => const Text('detail')),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [collectionApiProvider.overrideWithValue(api)],
          child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // A new tool goes step by step too: basics, purchase, photos, sharing.
      expect(find.text('New tool'), findsOneWidget);
      expect(find.text('What is it?'), findsOneWidget);
      expect(find.text('Designs'), findsNothing); // a tool is one thing
      await tester.enterText(find.byKey(const Key('name')), 'Black pen');
      await next(tester);
      expect(find.text('Where is it from?'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('purchase-price')), '15.000');
      expect(find.text('Purchase details others may see'), findsNothing);
      await next(tester);
      expect(find.text('Add photos'), findsOneWidget);
      await next(tester);
      expect(find.text('Who can see it?'), findsOneWidget);
      await tester.tap(find.text('Public'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      final body =
          verify(() => api.collectionItemsCreate(body: captureAny(named: 'body'))).captured.single
              as ItemCreateRequest;
      expect(body.visibility, VisibilityEnum.public);
      expect(body.sharedAcquisitionFields, isNull);
      final lot =
          verify(
                () => api.collectionItemsLotsCreate(
                  id: sheetId,
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as LotCreateRequest;
      expect(lot.unitPrice, '15000'); // "15.000" rupiah, not fifteen
      expect(find.text('detail'), findsOneWidget);
    });

    testWidgets('a shared item offers its link; purchases open for editing', (tester) async {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: sheetId)).thenAnswer(
        (_) async => ItemDetail.fromJson(
          detailJson(
            {...sheet, 'visibility': 'unlisted', 'share_url': 'https://snail.example/s/1/'},
            lots: [lotJson()],
          ),
        ),
      );
      when(
        () => api.collectionItemsUsedInList(
          id: sheetId,
          cursor: any(named: 'cursor'),
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer((_) async => const PaginatedUsageList(next: null, previous: null, results: []));

      await pump(tester, api, const ItemDetailPage(itemId: sheetId));
      expect(find.text('Link only'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Copy link'), findsOneWidget);

      final purchase = find.text('3 sheets · IDR 15,000 each · Toko A');
      await tester.scrollUntilVisible(purchase, 200);
      await tester.ensureVisible(purchase);
      await tester.pumpAndSettle();
      await tester.tap(purchase);
      await tester.pumpAndSettle();
      expect(find.text('Edit purchase'), findsOneWidget);
      expect(find.byKey(const Key('purchase-units')), findsNothing); // units are fixed
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('purchase-price')),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        '15,000',
      );
    });
  });

  group('adding by kind', () {
    Future<GoRouter> pumpRouter(WidgetTester tester, MockCollectionClient api, Widget home) async {
      tester.view
        ..physicalSize = const Size(1206, 2622)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => home),
          GoRoute(path: '/items/new/:kind', builder: (_, state) => Text(state.uri.toString())),
          GoRoute(path: '/items/:id', builder: (_, _) => const Text('detail')),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [collectionApiProvider.overrideWithValue(api)],
          child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('a kind filter adds that kind; the wishlist adds wanted items', (tester) async {
      await pumpRouter(tester, emptyCollection(), const InventoryTab());
      await chooseSegment(tester, 'Wishlist');
      await tester.tap(find.widgetWithText(TextButton, 'Materials'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add to inventory'));
      await tester.pumpAndSettle();
      expect(find.text('/items/new/material?wishlist=1'), findsOneWidget);
    });

    testWidgets('adding under "All" asks material or tool first', (tester) async {
      await pumpRouter(tester, emptyCollection(), const InventoryTab());
      await tester.tap(find.byTooltip('Add to inventory'));
      await tester.pumpAndSettle();
      expect(find.text(KindEnum.consumable.explanation), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Tool'));
      await tester.pumpAndSettle();
      expect(find.text('/items/new/tool'), findsOneWidget);
    });

    testWidgets('a wishlist item offers to record its purchase', (tester) async {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: sheetId))
          .thenAnswer((_) async => ItemDetail.fromJson(detailJson({...sheet, 'status': 'wanted'})));
      await pump(tester, api, const ItemDetailPage(itemId: sheetId));
      expect(find.text('Material · Wishlist'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'I bought it'));
      await tester.pumpAndSettle();
      expect(find.text('Add purchase'), findsOneWidget);
      expect(find.byType(StockMeter), findsNothing);
    });

    testWidgets('a creation is saved with the materials and tools it used', (tester) async {
      final pen = itemJson(
        id: '01900000-0000-7000-8000-000000000003',
        kind: 'durable',
        name: 'Black pen',
      );
      final api = emptyCollection(items: [sheet, pen]);
      when(() => api.collectionItemsCreate(body: any(named: 'body'))).thenAnswer(
        (_) async => ItemDetail.fromJson(detailJson(itemJson(id: journalId, kind: 'creation'))),
      );
      await pumpRouter(tester, api, const ItemFormPage.create(kind: KindEnum.creation));
      expect(find.text('New creation'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('name')), 'Tuesday night');

      final form = find.byType(Scrollable).first;
      Future<void> addMaterial(String name) async {
        final add = find.widgetWithText(TextButton, '+ Add');
        await tester.scrollUntilVisible(add, 200, scrollable: form);
        await tester.tap(add);
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }

      await addMaterial('Cats & Friends');
      expect(find.text('Choose a design'), findsOneWidget);
      await tester.tap(find.text('Cat · 5'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('3 left afterwards'), findsOneWidget);

      await addMaterial('Black pen');
      await addMaterial('Black pen'); // a tool is listed once
      expect(find.text('Black pen is already in the list.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // let the snackbar go
      await tester.pumpAndSettle();

      final save = find.widgetWithText(FilledButton, 'Add');
      await tester.scrollUntilVisible(save, 200, scrollable: form);
      await tester.ensureVisible(save); // built at the edge isn't on screen yet
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      final body =
          verify(() => api.collectionItemsCreate(body: captureAny(named: 'body'))).captured.single
              as ItemCreateRequest;
      expect(body.kind, KindEnum.creation);
      expect(
        [for (final m in body.materials!) (m.material, m.part, m.quantity)],
        [
          (sheetId, '01900000-0000-7000-8000-0000000000c1', 2),
          ('01900000-0000-7000-8000-000000000003', null, null),
        ],
      );
      expect(find.text('detail'), findsOneWidget);
    });
  });

  group('wording', () {
    test('prices are read the way people type them', () {
      expect(parsePrice('15.000', 'IDR'), '15000');
      expect(parsePrice('Rp 1.250.000', 'idr'), '1250000');
      expect(parsePrice('15,000', 'IDR'), '15000');
      expect(parsePrice('4,50', 'EUR'), '4.50');
      expect(parsePrice('4.5', 'USD'), '4.50');
      expect(parsePrice('1,234.99', 'USD'), '1234.99');
      expect(parsePrice('1.234', 'EUR'), '1234');
      expect(parsePrice('free', 'IDR'), isNull);
    });

    test('prices are grouped, cents only when present', () {
      expect(formatPrice('15000.00', 'IDR'), 'IDR 15,000');
      expect(formatPrice('1234567.5', 'USD'), 'USD 1,234,567.50');
      expect(formatPrice(null, 'IDR'), '');
    });

    test('hashtags are parsed loosely', () {
      expect(parseTags('#Washi, cat  #CAT ##'), ['washi', 'cat']);
    });

    test('history entries read as sentences', () {
      ItemEvent event(String type, Map<String, Object?> payload) => ItemEvent.fromJson({
        'id': '01900000-0000-7000-8000-000000000099',
        'type': type,
        'payload': payload,
        'occurred_at': '2026-11-19T20:00:00Z',
        'recorded_at': '2026-11-19T20:00:00Z',
      });

      expect(
        describeEvent(
          event('updated', {
            'changes': {
              'name': {'old': 'Cats', 'new': 'Cats vol.1'},
              'status': {'old': 'active', 'new': 'used_up'},
            },
          }),
        ),
        'Renamed from “Cats” to “Cats vol.1”\nMarked as used up',
      );
      Map<String, Object?> automatic(String old, String now) => {
        'automatic': true,
        'changes': {
          'status': {'old': old, 'new': now},
        },
      };
      expect(describeEvent(event('updated', automatic('active', 'used_up'))), 'All used up');
      expect(describeEvent(event('updated', automatic('used_up', 'active'))), 'Back in stock');
      expect(
        describeEvent(
          event('used', {
            'part': 'Cat',
            'quantity': 2,
            'creation': {'id': journalId, 'name': 'Tuesday night'},
          }),
        ),
        'Used 2 × Cat in “Tuesday night”',
      );
      expect(
        describeEvent(
          event('acquired', {
            'units': 3,
            'place': 'Toko A',
            'unit_price': '15000.00',
            'currency': 'IDR',
          }),
        ),
        'Bought 3 at Toko A for IDR 15,000 each',
      );
      // A type this build doesn't know yet still reads as something.
      expect(describeEvent(event('gifted_away', {})), 'gifted away');
    });

    test('stock summary', () {
      expect(stockSummary(Item.fromJson(sheet)), 'Cat 5 · Dog 10');
      expect(
        stockSummary(Item.fromJson(itemJson(unit: 'roll', parts: [partJson(quantity: 1)]))),
        '1 roll',
      );
      expect(
        stockSummary(Item.fromJson(itemJson(unit: 'sheet', parts: [partJson(quantity: 4)]))),
        '4 sheets',
      );
    });
  });
}
