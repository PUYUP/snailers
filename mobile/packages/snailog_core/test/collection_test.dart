import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/application/currency.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/features/collection/presentation/history_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_detail_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_form_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_photos.dart';
import 'package:snailog_core/src/features/collection/presentation/item_steps.dart';
import 'package:snailog_core/src/features/modules/presentation/module_scope.dart';
import 'package:snailog_core/src/ui/snail_trail.dart';
import 'package:snailog_core/src/features/collection/presentation/labels.dart';
import 'package:snailog_core/src/features/collection/presentation/paper_fields.dart';
import 'package:snailog_core/src/features/collection/presentation/tabs.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/snail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';

import 'support/fake_collection.dart';
import 'support/hobbies.dart';
import 'support/shots.dart';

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
  'creation': {
    'id': journalId,
    'name': 'Tuesday night',
    'kind': 'creation',
    'unit': '',
    'thumbnail': null,
  },
  'material': {
    'id': sheetId,
    'name': 'Cats & Friends',
    'kind': 'consumable',
    'unit': 'sheet',
    'thumbnail': null,
  },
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

Future<void> pump(
  WidgetTester tester,
  MockCollectionClient api,
  Widget page, {
  XFile? picked,
}) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        collectionApiProvider.overrideWithValue(api),
        photoPickerProvider.overrideWithValue((_) async => picked),
        photoUploaderProvider.overrideWithValue(_FakeUploader()),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: page),
    ),
  );
  await tester.pumpAndSettle();
}

const materials = GearTab(kind: KindEnum.consumable);
const tools = GearTab(kind: KindEnum.durable);

/// Picks "Owned", "Wishlist" or "Used up".
Future<void> chooseSegment(WidgetTester tester, String label) async {
  final pill = find.widgetWithText(TextButton, label);
  await tester.ensureVisible(pill);
  await tester.pumpAndSettle();
  await tester.tap(pill);
  await tester.pumpAndSettle();
}

/// The snail is at the stop called [name].
Finder onStep(String name) => find.byWidgetPredicate(
  (widget) => widget is SnailTrail && widget.steps[widget.current].name == name,
);

class _FakeUploader implements PhotoUploader {
  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async =>
      PreparedPhoto(photo: file, thumbnail: file);

  @override
  Future<String> send(PreparedPhoto photo, {void Function(double)? onProgress}) async => 'token';
}

void main() {
  setUpAll(loadLetters);

  setUpAll(() {
    registerFallbackValue(const UsageReverseRequest());
    registerFallbackValue(const PhotoCreateRequest(photo: ''));
    registerFallbackValue(const PatchedItemUpdateRequest());
    registerFallbackValue(const PatchedPhotoUpdateRequest());
    registerFallbackValue(const ItemCreateRequest(kind: KindEnum.consumable, name: ''));
    registerFallbackValue(const LotCreateRequest(units: 1));
    registerFallbackValue(const AdjustmentRequest(delta: 1));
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
            extra: {'times_used': 13},
          ),
          itemJson(id: journalId, kind: 'creation', name: 'Tuesday night'),
          itemJson(
            id: 'x8',
            kind: 'creation',
            name: 'Night sky',
            extra: {'live_session_id': '01900000-0000-7000-8000-0000000000d9'},
          ),
          itemJson(id: 'x9', name: 'Fountain ink', status: 'wanted'),
        ],
      );
      await pump(tester, api, materials);

      expect(find.text('Cat 5 · Dog 10'), findsOneWidget);
      Finder onCard(String text) =>
          find.descendant(of: find.byType(ItemCard), matching: find.text(text));
      expect(onCard('Used up'), findsOneWidget);
      expect(onCard('Paper journal'), findsNWidgets(2));
      expect(onCard('Made live'), findsOneWidget);
      // How often in all; not on a creation, nor on what's only wished for.
      expect(onCard('Used 13×'), findsOneWidget);
      expect(onCard('Not used yet'), findsOneWidget);
    });

    testWidgets('without any, Materials and Tools say what they are and how they are used', (
      tester,
    ) async {
      Future<void> open(KindEnum kind) async {
        await pump(
          tester,
          emptyCollection(),
          ModuleScope(
            hobby: journalApp,
            child: GearTab(kind: kind),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open(KindEnum.consumable);
      expect(find.text('They run out as you use them'), findsOneWidget);
      expect(find.text('washi tape'), findsOneWidget);
      expect(find.text('17 of 20 left'), findsOneWidget);
      expect(find.text('See Tools'), findsOneWidget);
      await open(KindEnum.durable);
      expect(find.text('You keep using them'), findsOneWidget);
      expect(find.text('scissors'), findsOneWidget);
      expect(find.text('See Materials'), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(320 * 3, 568 * 3);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty tab says what belongs in it', (tester) async {
      await pump(tester, emptyCollection(), materials);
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
        materials,
      );
      for (final label in ['Owned', 'Wishlist', 'Used up']) {
        expect(
          find.descendant(of: find.widgetWithText(TextButton, label), matching: find.text('2')),
          findsOneWidget,
        );
      }
      expect(find.textContaining('and counting'), findsNothing);
    });

    testWidgets('materials and tools each have their own page', (tester) async {
      for (final (page, kind, title) in [
        (materials, CollectionItemsListKind.consumable, 'Materials'),
        (tools, CollectionItemsListKind.durable, 'Tools'),
      ]) {
        final api = emptyCollection();
        await tester.pumpWidget(const SizedBox());
        await pump(tester, api, page);
        expect(find.text(title), findsOneWidget);
        await chooseSegment(tester, 'Wishlist');

        verify(
          () => api.collectionItemsList(
            cursor: any(named: 'cursor'),
            pageSize: any(named: 'pageSize'),
            kind: kind,
            inventory: null,
            status: null,
            wishlist: true,
            retired: any(named: 'retired'),
            archived: any(named: 'archived'),
            tag: any(named: 'tag'),
            q: any(named: 'q'),
          ),
        ).called(1);
        expect(find.text('Your wishlist is empty'), findsOneWidget);
      }
    });

    testWidgets('a hashtag typed in search filters by tag', (tester) async {
      final api = emptyCollection();
      await pump(tester, api, materials);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('tab-search')), '#washi');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      verify(
        () => api.collectionItemsList(
          cursor: any(named: 'cursor'),
          pageSize: any(named: 'pageSize'),
          kind: CollectionItemsListKind.consumable,
          inventory: null,
          status: CollectionItemsListStatus.active,
          retired: any(named: 'retired'),
          archived: any(named: 'archived'),
          tag: 'washi',
          q: null,
        ),
      ).called(1);
    });
  });

  Future<void> open(WidgetTester tester, String step) async {
    await tester.ensureVisible(find.byTooltip(step));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(step));
    await tester.pumpAndSettle();
  }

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
      await open(tester, 'Used in');
      expect(find.text('Tuesday night'), findsOneWidget);
      expect(find.textContaining('2 × Cat'), findsOneWidget);
      await open(tester, 'Purchase');
      expect(find.text('Toko A'), findsOneWidget);
      expect(find.text('IDR 45,000'), findsOneWidget);
      expect(find.text('cute, for my cat journal'), findsOneWidget);
    });

    /// A creation of mine, made with [usages].
    MockCollectionClient creationApi(
      Map<String, Object?> Function() item, {
      List<Map<String, Object?>> usages = const [],
    }) {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: journalId))
          .thenAnswer((_) async => ItemDetail.fromJson(item()));
      when(
        () => api.collectionItemsMaterialsList(
          id: journalId,
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer(
        (_) async => PaginatedUsageList(
          next: null,
          previous: null,
          results: [for (final usage in usages) Usage.fromJson(usage)],
        ),
      );
      when(
        () => api.collectionItemsUsedInList(
          id: journalId,
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer((_) async => const PaginatedUsageList(next: null, previous: null, results: []));
      return api;
    }

    Map<String, Object?> tuesday([Map<String, Object?> extra = const {}]) => {
      ...detailJson(itemJson(id: journalId, kind: 'creation', name: 'Tuesday night')),
      ...extra,
    };

    testWidgets('a material used twice is one card; one use can be taken back', (tester) async {
      final api = creationApi(
        tuesday,
        usages: [
          usageJson(),
          {...usageJson(), 'id': '01900000-0000-7000-8000-0000000000e2', 'quantity': 3},
          {
            ...usageJson(reversedAt: '2026-11-19T21:00:00Z'),
            'id': '01900000-0000-7000-8000-0000000000e3',
          },
        ],
      );
      when(
        () => api.collectionUsagesReverseCreate(
          id: any(named: 'id'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => Usage.fromJson(usageJson(reversedAt: '2026-11-19T21:00:00Z')));

      await pump(tester, api, const ItemDetailPage(itemId: journalId));
      expect(find.text('Edit paper journal'), findsOneWidget);
      await open(tester, 'Materials');
      expect(find.text('Cats & Friends'), findsOneWidget);
      expect(find.text('×5'), findsOneWidget);
      expect(find.text('5 × Cat'), findsOneWidget);
      expect(find.text('1 material'), findsOneWidget); // on the label

      await tester.ensureVisible(find.text('Cats & Friends'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cats & Friends'));
      await tester.pumpAndSettle();
      expect(find.text('Taken back'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Take back').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Peeled off'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Take it back'));
      await tester.pumpAndSettle();

      final captured = verify(
        () => api.collectionUsagesReverseCreate(
          id: '01900000-0000-7000-8000-0000000000e1',
          body: captureAny(named: 'body'),
        ),
      ).captured;
      expect((captured.single as UsageReverseRequest).note, 'Peeled off');
    });

    testWidgets('a creation is edited in place; Save sends only what changed', (tester) async {
      var saved = tuesday({
        'tags': ['cat'],
      });
      final api = creationApi(() => saved);
      when(
        () => api.collectionItemsPartialUpdate(
          id: journalId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((call) async {
        final body = call.namedArguments[#body] as PatchedItemUpdateRequest;
        saved = {...saved, ...body.toJson()};
        return ItemDetail.fromJson(saved);
      });
      await pump(tester, api, const ItemDetailPage(itemId: journalId));
      final save = find.widgetWithText(FilledButton, 'Save').hitTestable();
      expect(save, findsNothing);

      await tester.enterText(find.byKey(const Key('name')), 'Wednesday');
      await tester.pumpAndSettle();
      expect(find.text('1 change'), findsOneWidget);
      await tester.ensureVisible(find.text('Hashtag'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hashtag'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('new-tag')), '#Moon');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('#moon'), findsOneWidget);
      await open(tester, 'Sharing');
      await tester.ensureVisible(find.text('Public'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Public'));
      await tester.pumpAndSettle();
      expect(find.text('3 changes'), findsOneWidget);

      await tester.tap(save);
      await tester.pumpAndSettle();
      // Everyone will see it: that's asked, and nothing is sent before the answer.
      expect(find.text('Show it to everyone?'), findsOneWidget);
      verifyNever(
        () => api.collectionItemsPartialUpdate(
          id: any(named: 'id'),
          body: any(named: 'body'),
        ),
      );
      await tester.tap(find.text('Make it public'));
      await tester.pumpAndSettle();
      final body =
          verify(
                () => api.collectionItemsPartialUpdate(
                  id: journalId,
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as PatchedItemUpdateRequest;
      expect(body.toJson(), {
        'name': 'Wednesday',
        'tags': ['cat', 'moon'],
        'visibility': 'public',
      });
      expect(save, findsNothing);
    });

    testWidgets('the time written down replaces what was measured live', (tester) async {
      final api = creationApi(() => tuesday({'live_minutes': 81, 'minutes_spent': 0}));
      when(
        () => api.collectionItemsPartialUpdate(
          id: journalId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => ItemDetail.fromJson(tuesday()));
      await pump(tester, api, const ItemDetailPage(itemId: journalId));
      expect(find.textContaining('1 h 21 m measured while you were live'), findsOneWidget);
      await tester.ensureVisible(find.text('+1 h'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+1 h'));
      await tester.pumpAndSettle();
      expect(find.text('Counts instead of the 1 h 21 m measured live.'), findsOneWidget);
      expect(find.text('1 change'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('1 change'), findsNothing);

      await tester.tap(find.text('+1 h'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save').hitTestable());
      await tester.pumpAndSettle();
      final body =
          verify(
                () => api.collectionItemsPartialUpdate(
                  id: journalId,
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as PatchedItemUpdateRequest;
      expect(body.toJson(), {'minutes_spent': 60});
    });

    testWidgets('leaving with changes asks first', (tester) async {
      final api = creationApi(tuesday);
      await pump(
        tester,
        api,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ItemDetailPage(itemId: journalId)),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('notes')), 'It rained.');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('It rained.'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('a photo is captioned, made the cover, or dragged to another place', (
      tester,
    ) async {
      final captions = ['First light', '', ''];
      Map<String, Object?> photo(int n) => {
        'id': 'photo-$n',
        'image': 'https://snail.example/$n.jpg',
        'thumbnail': 'https://snail.example/$n-t.jpg',
        'aspect_ratio': 1,
        'caption': captions[n],
        'position': n,
        'created_at': '2026-11-19T10:00:00Z',
      };
      final api = creationApi(
        () => tuesday({
          'photos': [photo(0), photo(1), photo(2)],
        }),
      );
      when(
        () => api.collectionPhotosPartialUpdate(
          id: any(named: 'id'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((call) async {
        final body = call.namedArguments[#body] as PatchedPhotoUpdateRequest;
        if (body.caption case final caption?) captions[1] = caption;
        return Photo.fromJson(photo(1));
      });
      PatchedPhotoUpdateRequest sent(String id) =>
          verify(
                () => api.collectionPhotosPartialUpdate(
                  id: id,
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as PatchedPhotoUpdateRequest;

      await pump(tester, api, const ItemDetailPage(itemId: journalId));
      await open(tester, 'Photos');
      expect(find.text('First light'), findsOneWidget);
      expect(find.text('Cover'), findsOneWidget);
      // The small ones and "Add photo" come first, next to each other; then the big one, 4:3.
      final big = tester.getRect(find.bySemanticsLabel('Photo 1 of 3'));
      final last = tester.getRect(find.bySemanticsLabel('Show photo 3'));
      final add = tester.getRect(find.byKey(const Key('add-photo')));
      expect(add.bottom, lessThan(big.top));
      expect(add.left - last.right, inInclusiveRange(0, 24));
      expect(big.width / big.height, closeTo(4 / 3, 0.1));

      await tester.ensureVisible(find.bySemanticsLabel('Show photo 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Show photo 2'));
      await tester.pumpAndSettle();
      expect(find.text('Cover'), findsNothing);
      final hint = find.text('Add caption (tap here)');
      expect(hint, findsOneWidget);

      // A caption waits for Save, and stays with its photo.
      final field = find.byKey(const Key('caption'));
      await tester.enterText(field, 'Dry fit');
      await tester.pumpAndSettle();
      expect(find.text('1 change'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Show photo 1, the cover'));
      await tester.pumpAndSettle();
      expect(find.text('First light'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Show photo 2'));
      await tester.pumpAndSettle();
      expect(find.text('Dry fit'), findsNothing);
      await tester.enterText(field, 'Dry fit');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(sent('photo-1').caption, 'Dry fit');
      verifyNever(
        () => api.collectionItemsPartialUpdate(
          id: any(named: 'id'),
          body: any(named: 'body'),
        ),
      );
      expect(find.text('Saved'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Edit photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make it the cover'));
      await tester.pumpAndSettle();
      expect(sent('photo-1').position, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      final drag = await tester.startGesture(
        tester.getCenter(find.bySemanticsLabel('Show photo 1, the cover')),
      );
      await tester.pump(const Duration(milliseconds: 700));
      for (var i = 0; i < 9; i++) {
        await drag.moveBy(const Offset(20, 0));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(sent('photo-0').position, 2);
    });

    Map<String, Object?> photoJson(int n, {String caption = ''}) => {
      'id': 'photo-$n',
      'image': 'https://snail.example/$n.jpg',
      'thumbnail': 'https://snail.example/$n-t.jpg',
      'aspect_ratio': 1,
      'caption': caption,
      'position': n,
      'created_at': '2026-11-19T10:00:00Z',
    };

    for (final fails in [false, true]) {
      testWidgets(
        fails
            ? 'a photo that fails to upload goes away again'
            : 'a new photo is shown and picked while it uploads',
        (tester) async {
          var photos = [photoJson(0, caption: 'First light'), photoJson(1), photoJson(2)];
          final api = creationApi(() => tuesday({'photos': photos}));
          final sent = Completer<Photo>();
          when(
            () => api.collectionItemsPhotosCreate(
              id: journalId,
              body: any(named: 'body'),
            ),
          ).thenAnswer((_) => sent.future);
          await pump(
            tester,
            api,
            const ItemDetailPage(itemId: journalId),
            picked: XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'new.jpg'),
          );
          final semantics = tester.ensureSemantics();
          Matcher picked() => isSemantics(isSelected: true);

          await open(tester, 'Photos');
          await tester.ensureVisible(find.text('Add photo'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add photo'));
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(find.text('Uploading…'), findsWidgets);
          expect(find.bySemanticsLabel('Photo 4 of 4'), findsOneWidget);
          expect(tester.getSemantics(find.bySemanticsLabel('Show photo 4')), picked());
          await tester.enterText(find.byKey(const Key('caption')), 'Just now');
          await tester.pump();

          if (fails) {
            sent.completeError(Exception('offline'));
          } else {
            photos = [...photos, photoJson(3)];
            sent.complete(Photo.fromJson(photoJson(3)));
          }
          await tester.pumpAndSettle();
          expect(find.text('Uploading…'), findsNothing);
          if (fails) {
            expect(find.text('First light'), findsOneWidget);
            expect(find.bySemanticsLabel('Show photo 4'), findsNothing);
          } else {
            // Still the one showing, with what was written meanwhile, now to be saved.
            expect(find.bySemanticsLabel('Photo 4 of 4'), findsOneWidget);
            expect(tester.getSemantics(find.bySemanticsLabel('Show photo 4')), picked());
            expect(find.text('Just now'), findsOneWidget);
            expect(find.text('1 change'), findsOneWidget);
            expect(find.byTooltip('Edit photo'), findsOneWidget);
          }
          semantics.dispose();
        },
      );
    }

    testWidgets("a material's photos are captioned the same way", (tester) async {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: sheetId)).thenAnswer(
        (_) async => ItemDetail.fromJson({
          ...detailJson(sheet),
          'photos': [photoJson(0)],
        }),
      );
      when(
        () => api.collectionItemsUsedInList(
          id: sheetId,
          pageSize: any(named: 'pageSize'),
        ),
      ).thenAnswer((_) async => const PaginatedUsageList(next: null, previous: null, results: []));
      when(
        () => api.collectionPhotosPartialUpdate(
          id: 'photo-0',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => Photo.fromJson(photoJson(0, caption: 'Shiny')));

      await pump(tester, api, const ItemDetailPage(itemId: sheetId));
      await open(tester, 'Photos');
      expect(find.text('Add caption (tap here)'), findsOneWidget);
      expect(find.byTooltip('Edit photo'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('caption')), 'Shiny');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      final body = verify(
        () => api.collectionPhotosPartialUpdate(
          id: 'photo-0',
          body: captureAny(named: 'body'),
        ),
      ).captured.single;
      expect((body as PatchedPhotoUpdateRequest).caption, 'Shiny');
    });
  });

  group('sharing and editing', () {
    late SharedPreferences preferences;
    Future<GoRouter> pumpNewMaterial(WidgetTester tester, MockCollectionClient api) async {
      when(
        () => api.collectionItemsCreate(
          body: any(named: 'body'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => ItemDetail.fromJson(detailJson(itemJson(id: sheetId))));
      when(
        () => api.collectionItemsLotsCreate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => Lot.fromJson(lotJson()));
      SharedPreferences.setMockInitialValues({'currency': 'IDR'}); // paid with last
      preferences = await SharedPreferences.getInstance();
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
          overrides: [
            collectionApiProvider.overrideWithValue(api),
            preferencesProvider.overrideWithValue(preferences),
          ],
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

    testWidgets('photos of a new material: small ones and Add on top, the new one picked', (
      tester,
    ) async {
      await pump(
        tester,
        emptyCollection(),
        const ItemFormPage.create(kind: KindEnum.consumable),
        picked: XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'new.jpg'),
      );
      await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
      await next(tester);
      await press(tester, 'Skip');
      await tester.ensureVisible(find.text('Add photo'));
      await tester.tap(find.text('Add photo'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Photo 1 of 1'), findsOneWidget);
      expect(find.text('Cover'), findsOneWidget);
      await tester.tap(find.byKey(const Key('add-photo')));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Photo 2 of 2'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byKey(const Key('add-photo'))).dy,
        lessThan(tester.getTopLeft(find.bySemanticsLabel('Photo 2 of 2')).dy),
      );

      await tester.ensureVisible(find.byTooltip('Edit photo'));
      await tester.tap(find.byTooltip('Edit photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make it the cover'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Photo 1 of 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove photo'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Photo 1 of 1'), findsOneWidget);
    });

    testWidgets('a new material goes step by step; its purchase can be skipped', (tester) async {
      final api = emptyCollection();
      await pumpNewMaterial(tester, api);
      expect(onStep('Basics'), findsOneWidget);

      await tester.fling(find.byType(HangingLabel), const Offset(-200, 0), 800);
      await tester.pumpAndSettle(); // a name is required, swiping too
      expect(find.text('Give it a name'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
      await next(tester);
      expect(onStep('Purchase'), findsOneWidget);

      await press(tester, 'Skip');
      expect(onStep('Photos'), findsOneWidget);
      await tester.fling(find.byType(HangingLabel), const Offset(200, 0), 800); // swiped back
      await tester.pumpAndSettle();
      expect(onStep('Purchase'), findsOneWidget);
      await press(tester, 'Skip');
      await press(tester, 'Back'); // back to the purchase, then forward again
      expect(onStep('Purchase'), findsOneWidget);
      await press(tester, 'Skip');
      await next(tester);
      expect(onStep('Sharing'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      final body =
          verify(
                () => api.collectionItemsCreate(
                  body: captureAny(named: 'body'),
                  options: any(named: 'options'),
                ),
              ).captured.single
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
      await tester.pumpAndSettle();
      expect(find.text('IDR 45,000'), findsOneWidget); // the receipt adds it up
      expect(find.text('3 × IDR 15,000'), findsOneWidget); // and the label shows it
      await next(tester);
      await next(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      // With it, so that one can't arrive without the other.
      final body =
          verify(
                () => api.collectionItemsCreate(
                  body: captureAny(named: 'body'),
                  options: any(named: 'options'),
                ),
              ).captured.single
              as ItemCreateRequest;
      expect((body.purchase?.units, body.purchase?.unitPrice), (3, '15000'));
      verifyNever(
        () => api.collectionItemsLotsCreate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      );
    });

    testWidgets('the label of the currency stays on one line', (tester) async {
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(() => appLanguage = AppLanguage.english);
      await pumpNewMaterial(tester, emptyCollection());
      await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
      await next(tester);
      double height(String label) => tester.getSize(find.text(label)).height;
      for (final (language, currency, place) in [
        (AppLanguage.indonesian, 'Mata uang', 'Tempat'),
        (AppLanguage.malay, 'Mata wang', 'Di mana'),
      ]) {
        appLanguage = language;
        for (final scale in [1.0, 1.3]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.enterText(find.byKey(const Key('purchase-price')), '$scale');
          await tester.pumpAndSettle();
          expect(height(currency), height(place), reason: '$language $scale');
          if (scale == 1) await shot(tester, 'currency-${language.code}');
        }
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the money they paid with is there next time', (tester) async {
      final api = emptyCollection();
      await pumpNewMaterial(tester, api);
      await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
      await next(tester);
      await tester.enterText(find.widgetWithText(TextField, 'IDR'), 'eur');
      await tester.enterText(find.byKey(const Key('purchase-price')), '4,50');
      await tester.pumpAndSettle();
      expect(find.text('EUR 4.50'), findsOneWidget);
      await next(tester);
      await next(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      final body =
          verify(
                () => api.collectionItemsCreate(
                  body: captureAny(named: 'body'),
                  options: any(named: 'options'),
                ),
              ).captured.single
              as ItemCreateRequest;
      expect((body.purchase?.currency, body.purchase?.unitPrice), ('EUR', '4.50'));
      expect(preferences.getString('currency'), 'EUR');
    });

    test('until then it is the money of where the phone is from', () {
      addTearDown(() => appLanguage = AppLanguage.english);
      expect([currencyOf('ID'), currencyOf('DE'), currencyOf(null)], ['IDR', 'EUR', 'USD']);
      appLanguage = AppLanguage.japanese;
      expect([currencyOf('US'), currencyOf(null)], ['USD', 'JPY']);
      // Many who speak Indonesian have a phone in American English.
      appLanguage = AppLanguage.indonesian;
      expect(currencyOf('US'), 'IDR');
    });

    testWidgets('a new tool goes step by step, can be shared, and its purchase stays private', (
      tester,
    ) async {
      final api = emptyCollection();
      when(
        () => api.collectionItemsCreate(
          body: any(named: 'body'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => ItemDetail.fromJson(detailJson(itemJson(id: sheetId))));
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
      expect(onStep('Basics'), findsOneWidget);
      expect(find.text('Designs'), findsNothing); // a tool is one thing
      await tester.enterText(find.byKey(const Key('name')), 'Black pen');
      await next(tester);
      expect(onStep('Purchase'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('purchase-price')), '15.000');
      expect(find.text('Purchase details others may see'), findsNothing);
      await next(tester);
      expect(onStep('Photos'), findsOneWidget);
      await next(tester);
      expect(onStep('Sharing'), findsOneWidget);
      await tester.tap(find.text('Public'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      final body =
          verify(
                () => api.collectionItemsCreate(
                  body: captureAny(named: 'body'),
                  options: any(named: 'options'),
                ),
              ).captured.single
              as ItemCreateRequest;
      expect(body.visibility, VisibilityEnum.public);
      expect(body.sharedAcquisitionFields, isNull);
      expect(body.purchase?.unitPrice, '15000'); // "15.000" rupiah, not fifteen
      expect(find.text('detail'), findsOneWidget);
    });

    testWidgets('leaving a half-filled new material asks first', (tester) async {
      await pumpNewMaterial(tester, emptyCollection());
      await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
      await tester.pumpAndSettle();
      expect(find.text('Cats & Friends'), findsNWidgets(2)); // the field and the label
      await next(tester);
      await tester.binding.handlePopRoute(); // a step back, not out
      await tester.pumpAndSettle();
      expect(onStep('Basics'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('a material is edited in the steps it was added in; Save sends only what changed', (
      tester,
    ) async {
      final api = emptyCollection();
      final detail = ItemDetail.fromJson(detailJson(sheet, lots: [lotJson()]));
      when(() => api.collectionItemsRetrieve(id: sheetId)).thenAnswer((_) async => detail);
      when(
        () => api.collectionItemsPartialUpdate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => detail);
      await pump(tester, api, const ItemFormPage.edit(itemId: sheetId));
      expect(find.text('Edit material'), findsOneWidget);
      // The steps it was added in, in any order; its purchase is a receipt.
      await tester.tap(find.byTooltip('Purchase'));
      await tester.pumpAndSettle();
      expect(find.text('Toko A'), findsOneWidget);
      expect(find.text('IDR 45,000'), findsOneWidget);
      await tester.tap(find.text('Toko A'));
      await tester.pumpAndSettle();
      expect(find.text('Edit purchase'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE'), findsOneWidget); // stamped on every step
      expect(find.text('swipe'), findsOneWidget);
      await tester.fling(find.byType(HangingLabel), const Offset(-200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.text('Add photo'), findsOneWidget);
      await tester.timedDrag(
        find.byType(HangingLabel),
        const Offset(120, 0),
        const Duration(seconds: 2), // slowly
      );
      await tester.pumpAndSettle();
      expect(onStep('Purchase'), findsOneWidget);
      await tester.tap(find.byTooltip('Basics'));
      await tester.pumpAndSettle();

      final page = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Broken'), 200, scrollable: page);
      await tester.ensureVisible(find.text('Broken'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Broken'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      final body =
          verify(
                () => api.collectionItemsPartialUpdate(
                  id: sheetId,
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as PatchedItemUpdateRequest;
      expect(body.status, StatusEnum.broken);
      expect(body.name, isNull);
      expect(body.unit, isNull);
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

      await open(tester, 'Purchase');
      final purchase = find.text('Toko A');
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
          GoRoute(path: '/items/:id/manage', builder: (_, _) => const Text('detail')),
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

    testWidgets('+ adds the kind of the page; under Wishlist a wanted one', (tester) async {
      await pumpRouter(tester, emptyCollection(), materials);
      await chooseSegment(tester, 'Wishlist');
      await tester.tap(find.byTooltip('Add to materials'));
      await tester.pumpAndSettle();
      expect(find.text('/items/new/material?wishlist=1'), findsOneWidget);
    });

    testWidgets('Paper journal is only that: no profile or settings', (tester) async {
      await pumpRouter(tester, emptyCollection(), const MeTab());
      expect(find.text('Paper journal'), findsOneWidget);
      expect(find.text('Finished'), findsOneWidget);
      expect(find.text('Edit profile'), findsNothing);
      expect(find.byTooltip('Settings'), findsNothing);
    });

    testWidgets('+ on Tools adds a tool', (tester) async {
      await pumpRouter(tester, emptyCollection(), tools);
      await tester.tap(find.byTooltip('Add to tools'));
      await tester.pumpAndSettle();
      expect(find.text('/items/new/tool'), findsOneWidget);
    });

    testWidgets('a count that is off is corrected, design by design', (tester) async {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: sheetId))
          .thenAnswer((_) async => ItemDetail.fromJson(detailJson(sheet)));
      when(
        () => api.collectionItemsAdjustmentsCreate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => ItemPart.fromJson(partJson(name: 'Dog', quantity: 12)));
      await pump(tester, api, const ItemDetailPage(itemId: sheetId));

      Future<AdjustmentRequest> corrected(Future<void> Function() change) async {
        await tester.ensureVisible(find.text('Correct'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Correct'));
        await tester.pumpAndSettle();
        expect(find.text('Correct stock'), findsOneWidget);
        await change();
        await tester.pumpAndSettle();
        // The page behind it has one as well.
        await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
        await tester.pumpAndSettle();
        expect(find.text('Correct stock'), findsNothing);
        return verify(
              () => api.collectionItemsAdjustmentsCreate(
                id: sheetId,
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as AdjustmentRequest;
      }

      final lost = await corrected(() async {
        expect(find.text('Now 5, after 4'), findsOneWidget);
        await tester.tap(find.byTooltip('Less'));
      });
      expect(lost.delta, -2);
      expect(lost.reason, AdjustmentReasonEnum.lost);

      final found = await corrected(() async {
        await tester.tap(find.widgetWithText(ChoiceChip, 'Dog'));
        await tester.pumpAndSettle();
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.byTooltip('More'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Now 10, after 12'), findsOneWidget);
        expect(find.text('Lost or damaged'), findsNothing);
      });
      expect(found.delta, 2); // never none: from -1 straight to +1
      expect(found.reason, AdjustmentReasonEnum.adjusted);
      expect(found.part, '01900000-0000-7000-8000-0000000000d1');
    });

    testWidgets('a wishlist item offers to record its purchase', (tester) async {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: sheetId))
          .thenAnswer((_) async => ItemDetail.fromJson(detailJson({...sheet, 'status': 'wanted'})));
      await pump(tester, api, const ItemDetailPage(itemId: sheetId));
      expect(find.text('On the wishlist'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'I bought it'));
      await tester.pumpAndSettle();
      expect(find.text('Add purchase'), findsOneWidget);
      expect(find.byType(StockMeter), findsNothing);
    });

    testWidgets('what runs low says for how long, and goes on the wishlist', (tester) async {
      final low = itemJson(
        id: sheetId,
        name: 'Gold washi',
        parts: [partJson(quantity: 5)],
        extra: {'days_left': 20},
      );
      final api = emptyCollection(
        items: [
          low,
          itemJson(id: 'x2', name: 'Paper'),
        ],
      );
      when(
        () => api.collectionItemsPartialUpdate(
          id: sheetId,
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => ItemDetail.fromJson(detailJson(low)));
      await pump(tester, api, materials);
      await tester.pumpAndSettle();
      expect(find.text('Running low'), findsOneWidget);
      expect(find.text('Lasts about 3 weeks'), findsOneWidget);
      expect(find.text('5 left · about 3 weeks'), findsOneWidget);
      await tester.tap(find.byTooltip('Add to wishlist'));
      await tester.pumpAndSettle();
      final change =
          verify(
                () => api.collectionItemsPartialUpdate(
                  id: sheetId,
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as PatchedItemUpdateRequest;
      expect(change.toJson(), {'buy_again': true});

      when(() => api.collectionItemsRetrieve(id: sheetId))
          .thenAnswer((_) async => ItemDetail.fromJson(detailJson({...low, 'buy_again': true})));
      await tester.pumpWidget(const SizedBox());
      await pump(tester, api, const ItemDetailPage(itemId: sheetId));
      await tester.pumpAndSettle();
      expect(find.text('Lasts about 3 weeks at the pace you use it.'), findsOneWidget);
      expect(find.text('Take off the wishlist'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'I bought it'));
      await tester.pumpAndSettle();
      expect(find.text('Add purchase'), findsOneWidget);
    });

    testWidgets('another kind starts its own form', (tester) async {
      final api = emptyCollection();
      Future<void> show(KindEnum kind) async {
        await pump(tester, api, ItemFormPage.create(kind: kind));
        await tester.pumpAndSettle();
      }

      await show(KindEnum.consumable);
      expect(find.text('Purchase'), findsOneWidget);
      await show(KindEnum.creation);
      expect(find.text('Purchase'), findsNothing);
      expect(find.text('Materials'), findsOneWidget);
    });

    testWidgets('a creation is saved with the materials and tools it used', (tester) async {
      final pen = itemJson(
        id: '01900000-0000-7000-8000-000000000003',
        kind: 'durable',
        name: 'Black pen',
      );
      final api = emptyCollection(items: [sheet, pen]);
      when(
        () => api.collectionItemsCreate(
          body: any(named: 'body'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => ItemDetail.fromJson(detailJson(itemJson(id: journalId, kind: 'creation'))),
      );
      await pumpRouter(tester, api, const ItemFormPage.create(kind: KindEnum.creation));
      expect(find.text('New paper journal'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('name')), 'Tuesday night');
      await tester.enterText(find.byKey(const Key('time-m')), '90');
      await tester.ensureVisible(find.text('+15 m'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+15 m'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '45'), findsOneWidget); // 1 h 45 m

      Future<void> next() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Next'));
        await tester.pumpAndSettle();
      }

      await next();
      expect(onStep('Materials'), findsOneWidget);
      Future<void> addMaterial(String name) async {
        final add = find.text('Add material or tool');
        await tester.ensureVisible(add);
        await tester.pumpAndSettle();
        await tester.tap(add);
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }

      await addMaterial('Cats & Friends');
      verify(
        () => api.collectionItemsList(
          cursor: any(named: 'cursor'),
          pageSize: any(named: 'pageSize'),
          module: any(named: 'module'),
          kind: any(named: 'kind'),
          inventory: true, // no creations to pick from
          status: any(named: 'status'),
          retired: any(named: 'retired'),
          archived: any(named: 'archived'),
          draft: any(named: 'draft'),
          usable: any(named: 'usable'),
          tag: any(named: 'tag'),
          q: any(named: 'q'),
        ),
      );
      expect(find.text('Choose a design'), findsOneWidget);
      await next(); // not before a design is chosen
      expect(onStep('Materials'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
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

      expect(find.text('1 material, 1 tool'), findsOneWidget); // on the label
      await next();
      expect(onStep('Photos'), findsOneWidget);
      await next();
      expect(onStep('Dress it up'), findsOneWidget);
      expect(find.text('Tuesday night'), findsOneWidget); // on the paper it will have
      await tester.ensureVisible(find.byKey(const Key('pack-cafe')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pack-cafe')));
      await tester.pumpAndSettle();
      await next();
      expect(find.text('Sensitive content'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();

      final body =
          verify(
                () => api.collectionItemsCreate(
                  body: captureAny(named: 'body'),
                  options: any(named: 'options'),
                ),
              ).captured.single
              as ItemCreateRequest;
      expect(body.kind, KindEnum.creation);
      expect(body.minutesSpent, 105);
      expect(body.pack, 'cafe');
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

  testWidgets('an item shows how often it is used, month by month', (tester) async {
    final api = emptyCollection();
    when(() => api.collectionItemsRetrieve(id: sheetId))
        .thenAnswer((_) async => ItemDetail.fromJson(detailJson(sheet, timesUsed: 5)));
    when(
      () => api.collectionItemsUseList(
        id: sheetId,
        utcOffset: any(named: 'utcOffset'),
      ),
    ).thenAnswer(
      (_) async => [
        for (final (month, times) in [
          ('07', 0),
          ('08', 0),
          ('09', 0),
          ('10', 4),
          ('11', 0),
          ('12', 2),
        ])
          MonthOfUse(month: '2026-$month-01', times: times),
      ],
    );
    await pump(tester, api, const ItemDetailPage(itemId: sheetId));
    expect(find.text('Used 4 times'), findsOneWidget);
    expect(find.text('Oct 2026'), findsOneWidget);
    expect(find.text('about 2 times a month'), findsOneWidget); // since October
    await tester.ensureVisible(find.text('Nov'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.text('Nov')));
    await tester.pumpAndSettle();
    expect(find.text('Not used'), findsOneWidget);
    expect(find.text('Nov 2026'), findsOneWidget);
  });

  var made = 0;
  Map<String, Object?> historyEvent(String type, Map<String, Object?> payload, String at) => {
    'id': '01900000-0000-7000-8000-${(++made).toString().padLeft(12, '0')}',
    'type': type,
    'payload': payload,
    'thumbnail': null,
    'occurred_at': at,
    'recorded_at': at,
  };
  Map<String, Object?> usedOn(String id, String name, String at) => historyEvent('used', {
    'part': 'Cat',
    'quantity': 2,
    'usage': 'use-$name',
    'creation': {'id': id, 'name': name},
  }, at);

  Future<GoRouter> openHistory(WidgetTester tester, List<Map<String, Object?>> events) async {
    final api = emptyCollection();
    when(() => api.collectionItemsRetrieve(id: sheetId)).thenAnswer(
      (_) async => ItemDetail.fromJson({
        ...sheet,
        'lots': <Object>[],
        'photos': <Object>[],
        'times_used': 3,
        'minutes_spent': 0,
        'live_minutes': 0,
        'live_session_id': null,
      }),
    );
    when(
      () => api.collectionItemsHistoryList(
        id: sheetId,
        cursor: any(named: 'cursor'),
        pageSize: any(named: 'pageSize'),
      ),
    ).thenAnswer(
      (_) async => PaginatedItemEventList(
        next: null,
        previous: null,
        results: events.map(ItemEvent.fromJson).toList(),
      ),
    );
    tester.view
      ..physicalSize = const Size(1206, 2622)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const HistoryPage(itemId: sheetId),
        ),
        GoRoute(path: '/items/:id', builder: (_, state) => Text('at ${state.uri}')),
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

  group('history', () {
    List<Map<String, Object?>> story() => [
      usedOn(journalId, 'Tuesday night', '2024-11-20T08:00:00Z'),
      usedOn('01900000-0000-7000-8000-000000000003', 'Birthday card', '2024-11-20T07:00:00Z'),
      historyEvent('updated', {
        'changes': {
          'name': {'old': 'Cats', 'new': 'Cats & Friends'},
        },
      }, '2024-11-18T07:00:00Z'),
      historyEvent('acquired', {
        'units': 3,
        'place': 'Toko A',
        'unit_price': 15000,
        'currency': 'IDR',
        'reason': 'cute',
        'added': [
          {'part': 'Cat', 'quantity': 3},
        ],
      }, '2024-11-16T07:00:00Z'),
      historyEvent('created', {'name': 'Cats'}, '2024-11-16T06:00:00Z'),
    ];

    testWidgets('uses of one day unfold, and each opens where it was used', (tester) async {
      await openHistory(tester, story());
      expect(find.text('Used in 2 creations'), findsOneWidget);
      expect(find.text('Birthday card'), findsNothing);
      await tester.tap(find.text('Used in 2 creations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Birthday card'));
      await tester.pumpAndSettle();
      expect(
        find.text('at /items/01900000-0000-7000-8000-000000000003?usage=use-Birthday+card'),
        findsOneWidget,
      );
    });

    testWidgets('a sticker leaves only its kind, and where it began', (tester) async {
      await openHistory(tester, story());
      await tester.tap(find.text('Bought'));
      await tester.pumpAndSettle();
      expect(find.text('Used in 2 creations'), findsNothing);
      expect(find.text('Added to the collection'), findsOneWidget);
      expect(find.text('IDR 45,000'), findsOneWidget);
      expect(find.text('cute'), findsNothing);
      await tester.tap(find.text('Toko A'));
      await tester.pumpAndSettle();
      expect(find.text('cute'), findsOneWidget);

      await tester.tap(find.text('Bought'));
      await tester.pumpAndSettle();
      expect(find.text('Used in 2 creations'), findsOneWidget);
    });

    testWidgets('dragging the snail goes back in time', (tester) async {
      await openHistory(tester, [
        for (var day = 28; day > 0; day--)
          usedOn(journalId, 'Page $day', '2024-10-${day.toString().padLeft(2, '0')}T07:00:00Z'),
        historyEvent('created', {'name': 'Cats'}, '2024-09-16T06:00:00Z'),
      ]);
      final snail = find.byKey(const ValueKey('trail-snail'));
      final start = tester.getTopLeft(snail).dy;
      final drag = await tester.startGesture(tester.getCenter(snail));
      await drag.moveBy(const Offset(0, 30));
      await drag.moveBy(const Offset(0, 200));
      await tester.pump();
      // The day it's passing is on the tape and next to the snail.
      final names = [
        for (final text in tester.widgetList<Text>(find.textContaining('Oct '))) text.data,
      ];
      expect(names.toSet().length, names.length - 1);
      // It stays under the finger.
      expect(tester.getTopLeft(snail).dy - start, closeTo(215, 35));

      await drag.moveBy(const Offset(0, 900));
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('where it all began').hitTestable(), findsOneWidget);
    });
  });

  testWidgets('years of history: what’s far away takes its room, and nothing more', (tester) async {
    await openHistory(tester, [
      for (var day = 300; day > 0; day--)
        usedOn(journalId, 'Page $day', DateTime.utc(2024, 1, day).toIso8601String()),
      historyEvent('created', {'name': 'Cats'}, '2023-09-16T06:00:00Z'),
    ]);
    int drawn() => find.textContaining('Page ', skipOffstage: false).evaluate().length;
    final trail = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    // It has seen all of them once; now only those around the screen are there.
    expect(drawn(), inInclusiveRange(5, 90));
    final long = trail.maxScrollExtent;
    expect(find.text('Page 300').hitTestable(), findsOneWidget);
    for (final part in [0.3, 0.6, 1.0]) {
      trail.jumpTo(long * part);
      await tester.pumpAndSettle();
      expect(trail.maxScrollExtent, closeTo(long, 1), reason: 'it doesn’t jump');
      expect(drawn(), inInclusiveRange(3, 90));
      expect(find.textContaining('Page ').hitTestable(), findsWidgets);
    }
    expect(find.text('where it all began').hitTestable(), findsOneWidget);
    trail.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('Page 300').hitTestable(), findsOneWidget);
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
        'thumbnail': null,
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
