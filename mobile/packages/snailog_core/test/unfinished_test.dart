import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart' show Options;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/snailog_core.dart' show hobbyProvider;
import 'package:snailog_core/src/app.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/auth/data/auth_repository.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/collection_widgets.dart';
import 'package:snailog_core/src/features/collection/presentation/item_detail_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_form_page.dart';
import 'package:snailog_core/src/features/collection/presentation/item_photos.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/snail_trail.dart';
import 'package:snailog_core/src/ui/unfinished.dart';

import 'support/fake_collection.dart';
import 'support/fake_feed.dart';
import 'support/hobbies.dart';
import 'support/pictures.dart';

const itemId = '01900000-0000-7000-8000-000000000001';
const newMaterial = ItemFormPage.create(kind: KindEnum.consumable);
const newCreation = ItemFormPage.create(kind: KindEnum.creation);

class _MockAuthRepository extends Mock implements AuthRepository {}

class _Uploader implements PhotoUploader {
  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async =>
      PreparedPhoto(photo: file, thumbnail: file);

  @override
  Future<String> send(PreparedPhoto photo) async => 'token';
}

Finder onStep(String name) => find.byWidgetPredicate(
  (widget) => widget is SnailTrail && widget.steps[widget.current].name == name,
);

/// Phones that need room close an app nobody looks at. It gets no say in it, and starts anew.
void main() {
  late SharedPreferences phone;
  late Directory folder;

  setUpAll(() {
    registerFallbackValue(const ItemCreateRequest(name: '', kind: KindEnum.consumable));
    registerFallbackValue(const PatchedItemUpdateRequest());
    registerFallbackValue(const PhotoCreateRequest(photo: ''));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'currency': 'IDR'});
    phone = await SharedPreferences.getInstance();
    folder = Directory.systemTemp.createTempSync('unfinished');
    addTearDown(() => folder.deleteSync(recursive: true));
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    MockCollectionClient? api,
    Future<XFile?> Function(BuildContext context)? picks,
  }) async {
    tester.view
      ..physicalSize = const Size(1206, 2622)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          collectionApiProvider.overrideWithValue(api ?? emptyCollection()),
          preferencesProvider.overrideWithValue(phone),
          photoUploaderProvider.overrideWithValue(_Uploader()),
          if (picks != null) photoPickerProvider.overrideWithValue(picks),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, _) => page),
              GoRoute(path: '/items/:id', builder: (_, _) => const Text('detail')),
              GoRoute(path: '/items/:id/manage', builder: (_, _) => const Text('manage')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void away(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void back(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  /// Another app comes to the front, and the phone closes this one behind it.
  Future<void> closed(WidgetTester tester) async {
    away(tester);
    final left = {for (final key in phone.getKeys()) key: phone.get(key)!};
    await tester.pumpWidget(const SizedBox());
    back(tester);
    SharedPreferences.setMockInitialValues(left);
    phone = await SharedPreferences.getInstance();
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
  }

  XFile photo(String name) =>
      XFile((File('${folder.path}/$name')..writeAsBytesSync(onePoint)).path);

  const stillHere = 'What you filled in is still here.';

  testWidgets('a new material is as it was: words, purchase, photos and step', (tester) async {
    final photos = [photo('one.png'), photo('two.png')];
    var asked = 0;
    await open(tester, newMaterial, picks: (_) async => photos[asked++]);
    await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
    await tester.enterText(find.byKey(const Key('notes')), 'From the shop at the corner');
    await tester.ensureVisible(find.text('Add design'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add design'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('part-0')), 'Cat');
    await next(tester);
    await tester.enterText(find.byKey(const Key('purchase-units')), '3');
    await tester.enterText(find.byKey(const Key('purchase-price')), '15.000');
    await next(tester);
    for (final _ in photos) {
      await tester.runAsync(() async {
        await tester.tap(
          find.bySemanticsLabel(RegExp('^Add (a|another) photo')).hitTestable().first,
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
    }
    expect(find.bySemanticsLabel('Photo 2 of 2'), findsOneWidget);
    // One of them the phone has cleared away by then.
    await closed(tester);
    File(photos.last.path).deleteSync();

    final api = emptyCollection();
    when(
      () => api.collectionItemsCreate(
        body: any(named: 'body'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async => ItemDetail.fromJson(detailJson(itemJson())));
    await open(tester, newMaterial, api: api);
    expect(find.text(stillHere), findsOneWidget);
    expect(onStep('Photos'), findsOneWidget);
    expect(find.bySemanticsLabel('Photo 1 of 1'), findsOneWidget);
    expect(find.text('3 × IDR 15,000'), findsOneWidget);
    await next(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    final body =
        verify(
              () => api.collectionItemsCreate(
                body: captureAny(named: 'body'),
                options: any(named: 'options'),
              ),
            ).captured.single
            as ItemCreateRequest;
    expect(body.name, 'Cats & Friends');
    expect(body.description, 'From the shop at the corner');
    expect(body.parts?.single.name, 'Cat');
    expect((body.purchase?.units, body.purchase?.unitPrice), (3, '15000'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('it’s told once, to the same form only, and not after a week', (tester) async {
    await open(tester, newMaterial);
    await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
    await closed(tester);
    await open(tester, newCreation);
    expect(find.text('Cats & Friends'), findsNothing);
    expect(find.text(stillHere), findsNothing);
    await open(tester, newMaterial);
    expect(find.text('Cats & Friends'), findsWidgets);
    // Whatever closed the app: the third time it's an empty form.
    await open(tester, newMaterial);
    expect(find.text('Cats & Friends'), findsNothing);

    await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
    await closed(tester);
    final all = jsonDecode(phone.getString('unfinished')!) as Map<String, Object?>;
    final (way, kept) = (all.keys.single, all.values.single! as Map<String, Object?>);
    kept['at'] = DateTime.now().subtract(const Duration(days: 8)).toIso8601String();
    await phone.setString('unfinished', jsonEncode({way: kept}));
    await open(tester, newMaterial);
    expect(find.text('Cats & Friends'), findsNothing);
  });

  testWidgets('what was left on purpose, or emptied, doesn’t come back', (tester) async {
    await open(tester, newMaterial);
    await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
    away(tester);
    expect(phone.getString('unfinished'), contains('Cats & Friends'));
    back(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('name')), '');
    away(tester);
    expect(phone.getString('unfinished'), isNull);
    back(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('name')), 'Dogs');
    away(tester);
    back(tester);
    await tester.pumpWidget(const SizedBox()); // the form is gone, the app isn't
    expect(phone.getString('unfinished'), isNull);
  });

  testWidgets('a creation keeps its materials, and is made only once', (tester) async {
    final sheet = itemJson(
      name: 'Cat sheet',
      parts: [partJson(id: 'cat', name: 'Cat', quantity: 5)],
    );
    Unfinished(phone).keep(Routes.newItem(KindEnum.creation, module: ModuleEnum.journaling), {
      'step': 1,
      'name': 'Tuesday',
      'notes': '',
      'tags': ['cats'],
      'visibility': 'public',
      'sensitive': false,
      'minutes': 45,
      'pack': '',
      'designs': <Object>[],
      'purchase': null,
      'materials': [
        {'item': sheet, 'part': 'cat', 'quantity': 2},
      ],
      'photos': <Object>[],
      'asking': false,
      'made': null,
    });
    final answer = Completer<ItemDetail>();
    final api = emptyCollection();
    when(
      () => api.collectionItemsCreate(
        body: any(named: 'body'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) => answer.future);
    await open(tester, newCreation, api: api);
    expect(onStep('Materials'), findsOneWidget);
    expect(find.text('Cat sheet'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await next(tester);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    // The phone closes the app before the server has answered.
    await closed(tester);
    ({String? name, ItemCreateRequest what}) asked(MockCollectionClient api) {
      final [what, options] = verify(
        () => api.collectionItemsCreate(
          body: captureAny(named: 'body'),
          options: captureAny(named: 'options'),
        ),
      ).captured;
      return (
        name: (options as Options).headers?['Idempotency-Key'] as String?,
        what: what as ItemCreateRequest,
      );
    }

    final first = asked(api);
    expect(first.name, hasLength(36));
    expect(first.what.materials?.single.quantity, 2);
    expect(first.what.minutesSpent, 45);
    expect(first.what.tags, ['cats']);
    expect(first.what.visibility, VisibilityEnum.public);

    // Sent again it goes under the same name; changed, it's another one.
    Future<String?> sentAgain({String? as}) async {
      final again = emptyCollection();
      when(
        () => again.collectionItemsCreate(
          body: any(named: 'body'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) => Completer<ItemDetail>().future);
      await open(tester, newCreation, api: again);
      if (as != null) {
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.widgetWithText(TextButton, 'Back'));
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byKey(const Key('name')), as);
        await tester.pumpAndSettle();
        for (var i = 0; i < 4; i++) {
          await next(tester);
        }
      }
      expect(onStep('Sharing'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pump();
      await closed(tester);
      return asked(again).name;
    }

    expect(await sentAgain(), first.name);
    expect(await sentAgain(as: 'Wednesday'), isNot(first.name));
  });

  testWidgets('made already: only its photos are still to be sent', (tester) async {
    final two = [photo('one.png'), photo('two.png')];
    Unfinished(phone).keep(Routes.newItem(KindEnum.creation, module: ModuleEnum.journaling), {
      'step': 4,
      'name': 'Tuesday',
      'notes': '',
      'tags': <Object>[],
      'visibility': 'private',
      'sensitive': false,
      'minutes': 0,
      'pack': '',
      'designs': <Object>[],
      'purchase': null,
      'materials': <Object>[],
      'photos': [
        {'path': two.first.path, 'sent': true},
        {'path': two.last.path, 'sent': false},
      ],
      'asking': false,
      'made': itemId,
    });
    final api = emptyCollection();
    when(
      () => api.collectionItemsPhotosCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => Photo.fromJson({
        'id': 'photo',
        'image': 'https://snail.example/1.jpg',
        'thumbnail': 'https://snail.example/1-t.jpg',
        'aspect_ratio': 1,
        'caption': '',
        'position': 1,
        'created_at': '2026-11-19T10:00:00Z',
      }),
    );
    await open(tester, newCreation, api: api);
    expect(find.textContaining('not all of its photos are there yet'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    verify(
      () => api.collectionItemsPhotosCreate(
        id: itemId,
        body: any(named: 'body'),
      ),
    ).called(1);
    verifyNever(
      () => api.collectionItemsCreate(
        body: any(named: 'body'),
        options: any(named: 'options'),
      ),
    );
    expect(find.text('detail'), findsOneWidget);
    expect(phone.getString('unfinished'), isNull);
  });

  testWidgets('done behind another app, there’s nothing to come back to', (tester) async {
    final answer = Completer<ItemDetail>();
    final api = emptyCollection();
    when(
      () => api.collectionItemsCreate(
        body: any(named: 'body'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) => answer.future);
    await open(tester, newMaterial, api: api);
    await tester.enterText(find.byKey(const Key('name')), 'Cats & Friends');
    await next(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Skip'));
    await tester.pumpAndSettle();
    await next(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    away(tester);
    expect(phone.getString('unfinished'), contains('Cats & Friends'));
    answer.complete(ItemDetail.fromJson(detailJson(itemJson())));
    await tester.idle();
    expect(phone.getString('unfinished'), isNull);
    back(tester);
    await tester.pumpAndSettle();
    expect(find.text('detail'), findsOneWidget);
    expect(phone.getString('unfinished'), isNull);
  });

  group('the photo that was being taken', () {
    const camera = MethodChannel('plugins.flutter.io/image_picker');
    void phoneHas(WidgetTester tester, XFile? late) {
      var left = late;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(camera, (call) async {
        if (call.method != 'retrieve' || left == null) return null;
        final path = left!.path;
        left = null; // it's handed over once
        return {'type': 'image', 'path': path};
      });
      addTearDown(() {
        latePhotoUsed();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(camera, null);
      });
    }

    testWidgets('is in the form, even in one where nothing was filled in yet', (tester) async {
      final late = photo('late.png');
      phoneHas(tester, null);
      await open(tester, newMaterial, picks: (_) => Completer<XFile?>().future);
      await tester.tap(find.bySemanticsLabel('Add a photo').hitTestable().first);
      await tester.pump();
      await closed(tester);
      phoneHas(tester, late);
      await tester.runAsync(() async {
        await open(tester, newMaterial);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Add another photo'), findsOneWidget);
      expect(await latePhoto(), isNull);
    });

    testWidgets('is offered where a photo is asked for next, until there is one', (tester) async {
      final late = photo('late.png');
      phoneHas(tester, late);
      XFile? got;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => got = await pickItemPhoto(context),
                child: const Text('Photo'),
              ),
            ),
          ),
        ),
      );
      Future<void> ask() async {
        await tester.tap(find.text('Photo'));
        await tester.pumpAndSettle();
      }

      await ask();
      expect(find.text('The photo you just took'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20)); // not now
      await tester.pumpAndSettle();
      expect(got, isNull);
      await ask();
      await tester.tap(find.text('The photo you just took'));
      await tester.pumpAndSettle();
      expect(got?.path, late.path);
      await ask();
      expect(find.text('Take a photo'), findsOneWidget);
      expect(find.text('The photo you just took'), findsNothing);
    });
  });

  testWidgets('changes to something in the collection are still there to be saved', (tester) async {
    MockCollectionClient creation() {
      final api = emptyCollection();
      when(() => api.collectionItemsRetrieve(id: itemId)).thenAnswer(
        (_) async => ItemDetail.fromJson(
          detailJson(itemJson(kind: 'creation', name: 'Tuesday', extra: {'description': 'Rain'})),
        ),
      );
      return api;
    }

    await open(tester, const ItemDetailPage(itemId: itemId), api: creation());
    await tester.enterText(find.byKey(const Key('notes')), 'Rain, and then sun');
    await tester.pumpAndSettle();
    await closed(tester);
    expect(phone.getString('unfinished'), isNot(contains('Tuesday')));

    final api = creation();
    when(
      () => api.collectionItemsPartialUpdate(
        id: itemId,
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => ItemDetail.fromJson(detailJson(itemJson(kind: 'creation'))));
    await open(tester, const ItemDetailPage(itemId: itemId), api: api);
    expect(find.text('Rain, and then sun'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump(const Duration(milliseconds: 50));
    final body =
        verify(
              () => api.collectionItemsPartialUpdate(
                id: itemId,
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as PatchedItemUpdateRequest;
    expect((body.description, body.name), ('Rain, and then sun', null));
    await tester.pumpAndSettle();
  });

  group('as the app opens', () {
    final way = Routes.newItem(KindEnum.consumable, module: ModuleEnum.journaling);

    test('the last form they were in the middle of, once', () async {
      final kept = Unfinished(phone)
        ..keep(way, {'name': 'One'})
        ..keep('/items/$itemId/edit', {'name': 'Two'})
        ..keep('note $itemId', {'note': 'Three'}); // no page of its own
      expect(kept.goOnWith(), '/items/$itemId/edit');
      expect(kept.goOnWith(), isNull);
      // Opened again, it isn't asked about a second time; it's in its form all the same.
      final again = Unfinished(phone);
      expect(again.goOnWith(), way);
      expect(Unfinished(phone).goOnWith(), isNull);
      expect(again.take('/items/$itemId/edit'), {'name': 'Two'});
      expect(again.take('/items/$itemId/edit'), isNull);
      again.forgetAll();
      expect(phone.getString('unfinished'), isNull);
    });

    test('what can’t be read is nothing', () async {
      await phone.setString('unfinished', '{"$way": {"at": "yes');
      expect(Unfinished(phone).goOnWith(), isNull);
      expect(Unfinished(phone).take(way), isNull);
      Unfinished(phone).keep(way, {'name': 'One'});
      expect(Unfinished(phone).take(way), {'name': 'One'});
    });

    for (final signedIn in [true, false]) {
      testWidgets(signedIn ? 'home opens it' : 'not for the next one who signs in', (tester) async {
        tester.view
          ..physicalSize = const Size(1206, 2622)
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await phone.setBool('welcomed', true);
        Unfinished(phone).keep(way, {
          'step': 0,
          'name': 'Cats & Friends',
          'notes': '',
          'tags': <Object>[],
          'visibility': 'private',
          'sensitive': false,
          'minutes': 0,
          'pack': '',
          'designs': <Object>[],
          'purchase': null,
          'materials': <Object>[],
          'photos': <Object>[],
          'asking': false,
          'made': null,
        });
        final repository = _MockAuthRepository();
        when(repository.hasSession).thenAnswer((_) async => signedIn);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(repository),
              hobbyProvider.overrideWithValue(journalApp),
              preferencesProvider.overrideWithValue(phone),
              collectionApiProvider.overrideWithValue(emptyCollection()),
              feedApiProvider.overrideWithValue(fakeFeed()),
              myProfileProvider.overrideWith((ref) async => profile()),
            ],
            child: const SnailogApp(),
          ),
        );
        await tester.pumpAndSettle();
        if (!signedIn) {
          expect(phone.getString('unfinished'), isNull);
          return;
        }
        expect(find.text('New material'), findsOneWidget);
        expect(find.text('Cats & Friends'), findsWidgets);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Leave'));
        await tester.pumpAndSettle();
        expect(find.text('New material'), findsNothing);
        expect(phone.getString('unfinished'), isNull);
      });
    }
  });
}
