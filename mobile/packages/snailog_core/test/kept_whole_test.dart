import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/app.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/auth/data/auth_repository.dart';
import 'package:snailog_core/src/features/kept/kept_collection.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart' show Json;
import 'package:snailog_core/src/features/kept/kept_store.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/item_photos.dart';

import 'support/fake_server.dart';
import 'support/hobbies.dart';
import 'support/pictures.dart';
import 'support/shots.dart';

class _Tokens extends Mock implements TokenStorage {}

class _Session extends Mock implements AuthRepository {}

class _Uploader implements PhotoUploader {
  _Uploader(this.server);

  final FakeServer server;

  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async =>
      PreparedPhoto(photo: file, thumbnail: file);

  @override
  Future<String> send(PreparedPhoto photo, {void Function(double)? onProgress}) async =>
      server.unreachable ? throw FakeServer.noConnection() : 'sent';
}

class _Phone extends Phone {
  @override
  Future<bool> isMetered() async => false;
}

/// The app as it is, on a phone whose connection comes and goes. Only the server is a
/// pretend one: it knows the collection and home, and nothing else.
void main() {
  late FakeServer server;
  late MemoryKept store;
  late SharedPreferences preferences;

  setUpAll(loadLetters);

  setUp(() async {
    server = FakeServer();
    store = MemoryKept();
    SharedPreferences.setMockInitialValues({'currency': 'IDR'});
    preferences = await SharedPreferences.getInstance();
  });

  Json part(int count) => {'count': count, 'photos': const <String>[]};

  Future<void> settle(WidgetTester tester, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> open(
    WidgetTester tester, {
    Size size = const Size(1080, 2400),
    double density = 2.625,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = density;
    addTearDown(tester.view.reset);
    server.says = (method, path, _) => path != '/api/v1/home/'
        ? null
        : (
            200,
            {
              'materials': part(server.rules.items.where((i) => i['kind'] == 'consumable').length),
              'tools': part(0),
              'creations': part(server.rules.items.where((i) => i['kind'] == 'creation').length),
              'feed_photos': const <String>[],
              'live': 0,
              'live_now': const <Object>[],
              'replay': const <Object>[],
              'been_live': true,
              'stats': {
                'minutes': 90,
                'spent': '45000.00',
                'currency': 'IDR',
                'creations': 1,
                'favourites': const <Object>[],
              },
            },
          );
    final claims = base64Url.encode(utf8.encode(jsonEncode({'sub': '7'})));
    final tokens = _Tokens(), session = _Session();
    when(tokens.read).thenAnswer((_) async => AuthTokens(access: 'a.$claims.c', refresh: 'r'));
    when(session.hasSession).thenAnswer((_) async => true);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverByItself,
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          preferencesProvider.overrideWithValue(preferences),
          tokenStorageProvider.overrideWithValue(tokens),
          authRepositoryProvider.overrideWithValue(session),
          apiDioProvider.overrideWithValue(server.dio),
          photoUploaderProvider.overrideWithValue(_Uploader(server)),
          photoPickerProvider.overrideWithValue((_) async => XFile.fromData(onePoint)),
          phoneProvider.overrideWithValue(_Phone()),
          openKeptProvider.overrideWithValue((_) async => store),
          pictureFromNetProvider.overrideWithValue(
            (_) async => server.unreachable ? throw FakeServer.noConnection() : onePoint,
          ),
        ],
        child: const SnailogApp(),
      ),
    );
    await settle(tester);
    // The copy comes a moment after the first page.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    return ProviderScope.containerOf(tester.element(find.byType(SnailogApp)));
  }

  /// Timers that wait for a connection end with the app.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await settle(tester, 4);
    await tester.tap(what);
    await settle(tester);
  }

  /// Down the page, as far as needed.
  Future<void> downTo(WidgetTester tester, Finder what) async {
    await tester.scrollUntilVisible(what, 200, scrollable: find.byType(Scrollable).last);
    await settle(tester, 4);
  }

  int left(Json item) => ((item['parts']! as List).single as Json)['quantity']! as int;

  testWidgets('in a shop without a signal: looked up, added and used, and sent afterwards', (
    tester,
  ) async {
    server
      ..does('POST', 'items/', {
        'kind': 'consumable',
        'name': 'Sakura washi',
        'purchase': {'units': 3, 'place': 'Toko A'},
      })
      ..does('POST', 'items/', {'kind': 'creation', 'name': 'December'});
    final app = await open(tester);
    expect(app.read(keptProvider).whole, isTrue);
    server.unreachable = true;

    unawaitedGo(app, Routes.materials);
    await settle(tester);
    expect(find.text('Sakura washi'), findsOneWidget);
    expect(find.text('No connection: this is what your phone keeps'), findsOneWidget);
    await shot(tester, 'whole-materials');

    // Another one, bought here and now, with a photo of it.
    await tap(tester, find.byTooltip('Add to materials'));
    await tester.enterText(find.byKey(const Key('name')), 'Peony washi');
    await tap(tester, find.widgetWithText(FilledButton, 'Next'));
    await tester.enterText(find.byKey(const Key('purchase-units')), '2');
    await tap(tester, find.widgetWithText(FilledButton, 'Next'));
    await tap(tester, find.text('Add photo'));
    await tap(tester, find.widgetWithText(FilledButton, 'Next'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    expect(find.text('No connection · 2 kept, sent later'), findsOneWidget);
    expect(find.text('2 of 2 left'), findsOneWidget);
    await shot(tester, 'whole-added');

    await tap(tester, find.byTooltip('History'));
    expect(find.text('Added to the collection'), findsOneWidget);
    await shot(tester, 'whole-history');
    await tester.binding.handlePopRoute();
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    // It's on the page like the others, with a mark that it's only here so far.
    expect(find.text('Peony washi'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_upload_outlined), findsOneWidget);
    await shot(tester, 'whole-list');

    // Used in what's being made, from that one's page.
    unawaitedGo(app, Routes.me);
    await settle(tester);
    await tap(tester, find.text('December'));
    await tap(tester, find.byTooltip('Materials'));
    await tap(tester, find.text('Add material or tool'));
    await tap(tester, find.text('Peony washi'));
    await tap(tester, find.byType(FilledButton));
    expect(find.text('Used once'), findsOneWidget);
    await tap(tester, find.byTooltip('Basics'));
    await tester.enterText(find.widgetWithText(TextField, 'December').first, 'December journal');
    await settle(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('No connection · 4 kept, sent later'), findsOneWidget);
    expect(find.text('December journal'), findsWidgets);
    await shot(tester, 'whole-creation');

    // What waits, one by one.
    await tap(tester, find.text('No connection · 4 kept, sent later'));
    expect(find.text('No connection right now'), findsOneWidget);
    await downTo(tester, find.text('Used 1 in “December”'));
    await downTo(tester, find.text('Renamed from “December” to “December journal”'));
    expect(app.read(keptProvider).stock!.waiting, {'consumable': 1, 'creation': 1});
    await shot(tester, 'whole-kept');
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 2000));
    await settle(tester);
    await tap(tester, find.text('Try now'));
    expect(find.text('No connection right now'), findsOneWidget);

    // Outside again: told in the order it was done in, each once.
    server
      ..unreachable = false
      ..forgetAsked();
    await tap(tester, find.text('Try now'));
    expect(find.text('Everything has been sent'), findsOneWidget);
    expect(find.text('Waiting to be sent'), findsNothing);
    expect(app.read(keptProvider).stock!.items, 3);
    expect(
      [
        for (final what in server.asked)
          if (!what.startsWith('GET')) what.split('/').first,
      ],
      ['POST items', 'POST items', 'POST usages', 'PATCH items'],
    );
    final its = {for (final item in server.rules.items) '${item['name']}': item};
    expect(its.keys, unorderedEquals(['Sakura washi', 'December journal', 'Peony washi']));
    expect(left(its['Peony washi']!), 1);
    expect(its['Peony washi']!['photos'], hasLength(1));
    expect(server.rules.usages.single['quantity'], 1);

    // And nothing is left to say about it.
    app.read(routerProvider).go(Routes.materials);
    await settle(tester);
    expect(find.byIcon(Icons.cloud_upload_outlined), findsNothing);
    expect(find.textContaining('No connection'), findsNothing);
    expect(find.text('1 left'), findsOneWidget);
    await close(tester);
  });

  testWidgets('opened on a plane: home as it was, and all of the collection', (tester) async {
    for (var n = 0; n < 130; n++) {
      server.does('POST', 'items/', {
        'kind': 'consumable',
        'name': 'Sticker $n',
        'tags': [if (n.isEven) 'cats'],
        'purchase': {'units': 1},
      });
    }
    server.does('POST', 'items/', {'kind': 'creation', 'name': 'December'});
    await open(tester);
    await close(tester);

    server.unreachable = true;
    preferences = await SharedPreferences.getInstance();
    final app = await open(tester);
    expect(find.text('130'), findsOneWidget);
    expect(find.text('No connection: this is what your phone keeps'), findsOneWidget);
    await shot(tester, 'whole-home');
    unawaitedGo(app, Routes.materials);
    await settle(tester);
    expect(find.text('130'), findsOneWidget);
    expect(find.text('Sticker 129'), findsOneWidget);

    // Down to the first one, over all the pages of the list.
    await tester.scrollUntilVisible(
      find.text('Sticker 0'),
      1200,
      maxScrolls: 60,
      scrollable: find.byType(Scrollable).first,
    );
    Future<void> search(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);
    }

    await tap(tester, find.byIcon(Icons.search));
    await search('sticker 11');
    expect(find.text('Sticker 119'), findsOneWidget);
    expect(find.text('Sticker 129'), findsNothing);
    await search('sticker 7');
    expect(find.text('Sticker 79'), findsOneWidget);
    await search('#cats');
    expect(find.text('Sticker 128'), findsOneWidget);
    expect(find.text('Sticker 129'), findsNothing);
    await search('nothing like that');
    expect(find.text('Nothing matches'), findsOneWidget);
    expect(find.textContaining('No connection'), findsOneWidget);

    // Landed: home is read anew by itself.
    app.read(routerProvider).go(Routes.home);
    await settle(tester);
    server
      ..unreachable = false
      ..does('POST', 'items/', {'kind': 'consumable', 'name': 'From the other phone'})
      ..forgetAsked();
    await tester.pump(const Duration(seconds: 61));
    await settle(tester);
    expect(server.asked, contains('GET /api/v1/home/'));
    expect(find.text('131'), findsOneWidget);
    expect(find.textContaining('No connection'), findsNothing);
    await close(tester);
  });

  testWidgets('one bar of signal: nobody looks at an empty page for long', (tester) async {
    for (var n = 1; n <= 37; n++) {
      server.does('POST', 'items/', {'kind': 'consumable', 'name': 'Sticker $n'});
    }
    await open(tester);
    await close(tester);

    final signal = Completer<void>();
    server.wait = signal.future;
    final app = await open(tester);
    // As it was the last time, at once, while the server is still being asked.
    expect(find.text('37'), findsOneWidget);
    expect(find.textContaining('No connection'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('No connection: this is what your phone keeps'), findsOneWidget);
    expect(find.text('37'), findsOneWidget);
    unawaitedGo(app, Routes.materials);
    await settle(tester);
    expect(find.text('Sticker 37'), findsOneWidget);

    // It comes through after all.
    server.does('POST', 'items/', {'kind': 'consumable', 'name': 'From the other phone'});
    signal.complete();
    await settle(tester);
    expect(find.text('From the other phone'), findsOneWidget);
    expect(find.textContaining('No connection'), findsNothing);
    await close(tester);
  });

  testWidgets('home says when something couldn’t be saved', (tester) async {
    final washi = server.does('POST', 'items/', {'kind': 'durable', 'name': 'Scissors'}).body!;
    final app = await open(tester);
    server.unreachable = true;
    final done = app
        .read(collectionActionsProvider)
        .updateItem('${(washi as Json)['id']}', const PatchedItemUpdateRequest(name: 'Knife'));
    await settle(tester);
    await done;
    final before = server.says!;
    server
      ..unreachable = false
      ..says = (method, path, body) => method == 'PATCH'
          ? (
              400,
              {
                'name': ['Knives aren’t allowed.'],
              },
            )
          : before(method, path, body);
    // Pulled down to see whether there's a connection again.
    await tester.pump(const Duration(seconds: 6));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await settle(tester, 20);
    expect(find.text('1 change couldn’t be saved'), findsOneWidget);
    await tap(tester, find.text('1 change couldn’t be saved'));
    await downTo(tester, find.text('Knives aren’t allowed.'));
    await tap(tester, find.text('Let it go'));
    await tap(tester, find.text('Let it go').last);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('1 change couldn’t be saved'), findsNothing);
    await close(tester);
  });

  for (final language in [AppLanguage.german, AppLanguage.indonesian]) {
    testWidgets('fits a small phone with large letters in ${language.name}', (tester) async {
      await preferences.setString('language', language.code);
      await preferences.setString('theme_mode', 'dark');
      addTearDown(() => appLanguage = AppLanguage.english);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final id =
          server.does('POST', 'items/', {
                'kind': 'consumable',
                'name': 'Sakura washi',
                'purchase': {'units': 3, 'place': 'Toko A'},
              }).body!
              as Json;
      final app = await open(tester, size: const Size(720, 1280), density: 2);
      expect(appLanguage, language);
      server.unreachable = true;
      final actions = app.read(collectionActionsProvider);
      final done = [
        actions.updateItem('${id['id']}', const PatchedItemUpdateRequest(name: 'Peony')),
        actions.addLot('${id['id']}', const LotCreateRequest(units: 2)),
      ];
      await settle(tester);
      expect(app.read(keptProvider).waiting, done.length);
      for (final page in [Routes.home, Routes.materials, Routes.item('${id['id']}'), Routes.kept]) {
        app.read(routerProvider).go(page);
        await settle(tester);
        await shot(tester, 'whole-${language.code}-${page.split('/').elementAt(1)}');
      }
      for (var i = 0; i < 12 && find.text('Peony').evaluate().isEmpty; i++) {
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -300));
        await settle(tester, 4);
      }
      expect(find.text('Peony'), findsWidgets);
      await shot(tester, 'whole-${language.code}-waits');
      await close(tester);
    });
  }
}

void unawaitedGo(ProviderContainer app, String to) => app.read(routerProvider).push(to);
