import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_errors.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/network/once_more.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/collection/application/collection_providers.dart';
import 'package:snailog_core/src/features/collection/presentation/labels.dart';
import 'package:snailog_core/src/features/kept/kept_collection.dart';
import 'package:snailog_core/src/features/stats/recaps.dart';
import 'package:snailog_core/src/features/stats/stats_providers.dart';
import 'package:snailog_core/src/features/kept/kept_pictures.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart' show Json;
import 'package:snailog_core/src/features/kept/kept_store.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart' show hobbyProvider;

import 'support/fake_server.dart';
import 'support/hobbies.dart';

class _Tokens extends Mock implements TokenStorage {}

class _Uploader extends Mock implements PhotoUploader {}

/// A phone that has no room left now and then.
class _Full extends MemoryKept {
  bool full = false;

  @override
  Future<void> keep(KeptAct act, {List<PhotoBytes> photos = const []}) => full
      ? throw const FileSystemException('No space left on device')
      : super.keep(act, photos: photos);
}

class _Phone extends Phone {
  bool metered = true;

  @override
  Future<bool> isMetered() async => metered;
}

const _fresh = '01900000-0000-7000-8000-00000000c0de';

/// The collection when the connection comes and goes. The server is a pretend one that keeps
/// to the same rules; what lies between it and the pages is the real thing.
void main() {
  late FakeServer server;
  late MemoryKept store;
  late _Uploader uploader;
  late _Phone phone;
  late ProviderContainer app;

  /// Pictures that were got from the net, by their name.
  late List<String> got;

  setUpAll(
    () => registerFallbackValue(PreparedPhoto(photo: Uint8List(0), thumbnail: Uint8List(0))),
  );

  /// An app that was just opened, with what the phone kept.
  ProviderContainer opened({String account = '7'}) {
    final claims = base64Url.encode(utf8.encode(jsonEncode({'sub': account})));
    final tokens = _Tokens();
    when(tokens.read).thenAnswer((_) async => AuthTokens(access: 'a.$claims.c', refresh: 'r'));
    final app = ProviderContainer(
      retry: neverByItself,
      overrides: [
        hobbyProvider.overrideWithValue(journalApp),
        apiDioProvider.overrideWithValue(server.dio),
        tokenStorageProvider.overrideWithValue(tokens),
        photoUploaderProvider.overrideWithValue(uploader),
        openKeptProvider.overrideWithValue((_) async => store),
        phoneProvider.overrideWithValue(phone),
        pictureFromNetProvider.overrideWithValue((url) async {
          if (server.unreachable) {
            throw DioException.connectionError(requestOptions: RequestOptions(), reason: '');
          }
          got.add(url.split('#').last);
          return utf8.encode(url.split('#').last);
        }),
      ],
    );
    addTearDown(app.dispose);
    return app;
  }

  setUp(() {
    server = FakeServer();
    store = MemoryKept();
    uploader = _Uploader();
    phone = _Phone();
    got = [];
    when(() => uploader.send(any())).thenAnswer((_) async {
      if (!server.unreachable) return 'sent';
      throw DioException.connectionError(requestOptions: RequestOptions(), reason: '');
    });
    app = opened();
  });

  KeptCollection kept() => app.read(keptProvider.notifier);
  KeptNow now() => app.read(keptProvider);
  CollectionClient api() => app.read(collectionApiProvider);

  /// Signed in, and the copy is there.
  Future<void> ready() async {
    await kept().start();
    await kept().now();
    server.forgetAsked();
  }

  Future<String> washi({String name = 'Sakura', int units = 3}) async {
    final item = await api().collectionItemsCreate(
      body: ItemCreateRequest(
        kind: KindEnum.consumable,
        name: name,
        purchase: LotCreateRequest(units: units),
      ),
    );
    return item.id;
  }

  Future<List<String>> names() async => [
    for (final item in (await api().collectionItemsList()).results) item.name,
  ];

  Future<int> left(String id) async =>
      (await api().collectionItemsRetrieve(id: id)).parts.single.quantity;

  List<String> written() => [
    for (final what in server.asked)
      if (!what.startsWith('GET')) what,
  ];

  test('with a connection the server answers, and the copy follows', () async {
    server.does('POST', 'items/', {'kind': 'durable', 'name': 'Scissors'});
    await kept().start();
    // Nothing is kept yet.
    expect(now().whole, isFalse);
    expect(await names(), ['Scissors']);
    await kept().now();
    expect(now().whole, isTrue);
    expect(now().isQuiet, isTrue);
    server.forgetAsked();

    final id = await washi();
    expect(await names(), ['Sakura', 'Scissors']);
    expect(written(), ['POST items/']);
    await kept().now();
    // Only what's new.
    expect(server.asked.last, 'GET copy/');
    expect((await store.rows()).items.keys, contains(id));
    expect(await store.acts(), isEmpty);
    expect(now().acts, isEmpty);
  });

  test('a month can be looked back on with what the phone has', () async {
    server.does('POST', 'items/', {'kind': 'creation', 'name': 'Rain'});
    server.does('POST', 'items/', {'kind': 'durable', 'name': 'Scissors'});
    await kept().start();
    await kept().now();
    server.unreachable = true;
    final now = DateTime.now(), range = monthRange(now.year, now.month);
    final seen = app.listen(recapProvider(range), (_, _) {});
    final recap = await app.read(recapProvider(range).future);
    expect(recap.stats.creations, 1);
    expect(recap.days, {DateTime(now.year, now.month, now.day)});
    // The server not being there takes nothing away.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(app.read(recapProvider(range)).value!.stats.creations, 1);
    expect(app.read(recapProvider(range)).hasError, isFalse);
    seen.close();
    // A month with nothing here, and nobody to ask.
    final other = monthRange(2025, 1), none = app.listen(recapProvider(other), (_, _) {});
    await expectLater(app.read(recapProvider(other).future), throwsA(isA<Object>()));
    none.close();
  });

  test('who leaves before the server fails hears nothing of it', () async {
    final late = Completer<int>();
    Stream<int> waiting() async* {
      yield 1;
      yield await late.future;
    }

    final heard = <int>[], sub = whileWatched(waiting()).listen(heard.add);
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    late.completeError(StateError('too late'));
    await Future<void>.delayed(Duration.zero);
    expect(heard, [1]); // and nothing uncaught: that would fail this
  });

  test('my stats are there without a connection', () async {
    final glue = {'kind': 'consumable', 'name': 'Glue'};
    final bought = {'units': 2, 'unit_price': '7500', 'currency': 'IDR', 'place': 'Daiso'};
    server
      ..does('POST', 'items/', {'kind': 'creation', 'name': 'Rain', 'minutes_spent': 90})
      ..does('POST', 'items/', {...glue, 'purchase': bought});
    await kept().start();
    await kept().now();
    server.unreachable = true;
    final seen = app.listen(myStatsProvider(allTime), (_, _) {});
    var stats = await app.read(myStatsProvider(allTime).future);
    expect((stats.creations, stats.minutes, stats.spent), (1, 90, '15000.00'));
    expect((stats.shops.single.place, stats.waiting.single.name), ('Daiso', 'Glue'));
    expect(stats.likes, lessThan(0)); // nobody knows
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(app.read(myStatsProvider(allTime)).hasError, isFalse);
    // What's done here since counts at once.
    await api().collectionItemsCreate(
      body: const ItemCreateRequest(kind: KindEnum.creation, name: 'Snow', minutesSpent: 30),
    );
    app.invalidate(statsHereProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    stats = app.read(myStatsProvider(allTime)).value!;
    expect((stats.creations, stats.minutes), (2, 120));
    seen.close();
  });

  test('a copy comes in parts, and goes on where it was', () async {
    server.atOnce = 2;
    for (var n = 1; n <= 5; n++) {
      server.does('POST', 'items/', {'kind': 'durable', 'name': 'Item $n'});
    }
    server.says = (_, path, _) =>
        path.endsWith('/copy/') && server.asked.length > 2 ? (503, null) : null;
    await kept().start();
    await kept().now();
    expect(now().whole, isFalse);
    expect((await store.coming())!.after, 'items.4');
    // The app is closed, and opened again.
    kept().pause();
    app = opened();
    server.says = null;
    server.forgetAsked();
    await ready();
    expect(now().whole, isTrue);
    server.unreachable = true;
    expect(await names(), hasLength(5));
  });

  test('without a connection it all goes on, and is told in order later', () async {
    await ready();
    final id = await washi();
    await kept().now();
    server.unreachable = true;
    server.forgetAsked();

    expect(await names(), ['Sakura']);
    expect(now().offline, isTrue);
    final page = await api().collectionItemsCreate(
      body: ItemCreateRequest(
        kind: KindEnum.creation,
        name: 'December',
        materials: [MaterialInputRequest(material: id, quantity: 2)],
      ),
    );
    expect(await left(id), 1);
    await api().collectionItemsPartialUpdate(
      id: id,
      body: PatchedItemUpdateRequest(name: 'Plum'),
    );
    expect(await names(), ['December', 'Plum']);
    expect(
      (await api().collectionItemsMaterialsList(id: page.id)).results.single.material.name,
      'Plum',
    );
    expect(now().waiting, 2);
    expect((now().waitsFor(id), now().waitsFor(page.id)), (true, true));
    expect(now().acts.last.items, {id: 'Plum'});
    // The server heard nothing.
    expect(server.asked, isEmpty);
    expect(server.rules.items, hasLength(1));

    server.unreachable = false;
    await kept().now();
    expect(now().isQuiet, isTrue);
    expect(written(), ['POST items/', 'PATCH items/$id/']);
    expect(server.bodies.first['late'], isTrue);
    expect(server.bodies.first['occurred_at'], isNotNull);
    expect(server.item(id)['name'], 'Plum');
    expect(server.item(page.id)['name'], 'December');
    // From here on the server answers again.
    server.forgetAsked();
    expect(await names(), ['December', 'Plum']);
    expect(await left(id), 1);
    expect(server.asked, ['GET items/', 'GET items/$id/']);
  });

  test('what waits outlives the app', () async {
    await ready();
    final id = await washi();
    await kept().now();
    server.unreachable = true;
    await api().collectionItemsAdjustmentsCreate(id: id, body: const AdjustmentRequest(delta: -1));
    kept().pause();

    app = opened();
    await kept().start();
    expect(now().waiting, 1);
    expect(await left(id), 2);
    server.unreachable = false;
    await kept().now();
    expect(now().isQuiet, isTrue);
    expect(await left(id), 2);
    expect(await store.acts(), isEmpty);
  });

  test('only the answer got lost: it isn’t done twice', () async {
    await ready();
    final id = await washi();
    await kept().now();
    server.losesAnswers = true;
    await api().collectionItemsAdjustmentsCreate(id: id, body: const AdjustmentRequest(delta: -1));
    expect(server.rules.item(id)!['parts'], [containsPair('quantity', 2)]);
    expect(now().waiting, 1);
    expect(await left(id), 2);
    server.losesAnswers = false;
    await kept().now();
    expect(now().isQuiet, isTrue);
    expect(await left(id), 2);
    // Told under the same name each time.
    expect(written().where((what) => what == 'POST items/$id/adjustments/').length, greaterThan(1));
  });

  test('something it already has counts as told', () async {
    await ready();
    server.unreachable = true;
    final id = await washi();
    server.unreachable = false;
    server.says = (method, _, _) => method == 'POST' ? (409, {'detail': 'There’s one.'}) : null;
    await kept().now();
    expect(now().acts, isEmpty);
    expect(now().waitsFor(id), isFalse);
  });

  test('what the server doesn’t take is set aside, with what hangs on it', () async {
    await ready();
    server.unreachable = true;
    final id = await washi(name: 'Wrong');
    await api().collectionItemsAdjustmentsCreate(id: id, body: const AdjustmentRequest(delta: -1));
    final other = await washi(name: 'Right');
    server
      ..unreachable = false
      ..says = (method, _, body) => method == 'POST' && body['name'] == 'Wrong'
          ? (
              400,
              {
                'name': ['That name won’t do.'],
              },
            )
          : null;
    await kept().now();
    expect(now().waiting, 0);
    expect(
      [for (final act in now().refused) act.refused],
      ['That name won’t do.', 'It belongs to something that couldn’t be saved.'],
    );
    // The others went on, and what wasn't taken isn't shown as if it were there.
    expect(server.item(other)['name'], 'Right');
    expect(await names(), ['Right']);
    // It stays until somebody decides about it, also after the app was closed.
    kept().pause();
    app = opened();
    await ready();
    expect(now().refused, hasLength(2));
    expect(await names(), ['Right']);

    // Again, now that the server takes it.
    server.says = null;
    await kept().tryAgain(now().refused.first);
    expect(now().acts, isEmpty);
    expect(await left(id), 2);
  });

  test('or it’s let go: then it didn’t happen', () async {
    await ready();
    server.unreachable = true;
    await washi(name: 'Wrong');
    server
      ..unreachable = false
      ..says = (method, _, _) => method == 'POST' ? (400, ['No.']) : null;
    await kept().now();
    await kept().letGo(now().refused.single);
    expect(now().isQuiet, isTrue);
    expect(await store.acts(), isEmpty);
    expect(await names(), isEmpty);
  });

  test('a server that falls over something doesn’t hold up the rest for ever', () async {
    await ready();
    server.unreachable = true;
    await washi(name: 'Heavy');
    final other = await washi(name: 'Light');
    server
      ..unreachable = false
      ..says = (method, _, body) => body['name'] == 'Heavy' ? (500, 'Oops') : null;
    for (var n = 1; n < 5; n++) {
      await kept().now();
      expect(now().waiting, 2, reason: 'try $n');
      // It answers, so it's not the connection.
      expect(await names(), ['Light', 'Heavy']);
    }
    await kept().now();
    expect(now().waiting, 0);
    expect(now().refused, hasLength(1));
    expect(server.item(other)['name'], 'Light');
  });

  test('a refusal without a connection is what the server would have said', () async {
    await ready();
    final id = await washi(units: 1);
    await kept().now();
    server.unreachable = true;
    await expectLater(
      api().collectionItemsAdjustmentsCreate(id: id, body: const AdjustmentRequest(delta: -5)),
      throwsA(
        isA<DioException>()
            .having((e) => e.response?.statusCode, 'status', 400)
            .having((e) => '${e.response?.data}', 'data', contains('Only 1 left of Sakura')),
      ),
    );
    expect(now().waiting, 0);
    expect(await left(id), 1);
    // What the phone has never heard of.
    await expectLater(
      api().collectionItemsRetrieve(id: 'nobody'),
      throwsA(isA<DioException>().having((e) => e.response, 'response', isNull)),
    );
  });

  test('without a copy yet, a lost connection is what it was before', () async {
    server.unreachable = true;
    await kept().start();
    await expectLater(names(), throwsA(isA<DioException>()));
    await expectLater(washi(), throwsA(isA<DioException>()));
    expect(now().acts, isEmpty);
  });

  test('the connection goes right after something was added', () async {
    await ready();
    final id = await washi();
    // The copy hasn't heard of it yet.
    expect((await store.rows()).items, isEmpty);
    server.unreachable = true;
    final photo = await kept().addPhoto(
      id,
      PreparedPhoto(
        photo: Uint8List.fromList([1]),
        thumbnail: Uint8List.fromList([2]),
        aspectRatio: .5,
      ),
    );
    expect(photo.statusCode, 201);
    expect(await names(), ['Sakura']);
    expect(now().waiting, 1);
    server.unreachable = false;
    await kept().now();
    expect(now().isQuiet, isTrue);
    expect(server.item(id)['photos'], hasLength(1));
    expect(await store.acts(), isEmpty);
  });

  test('something the phone hasn’t heard of yet: only the server knows it', () async {
    final glue = await washi(name: 'Glue');
    await ready();
    // Going live made this one, and the copy wasn't told yet.
    server.does('POST', 'items/', {'id': _fresh, 'kind': 'creation', 'name': 'December'});
    final use = UsageCreateRequest(creation: _fresh, material: glue, quantity: 1);
    server.unreachable = true;
    // It's no use saying that it doesn't exist.
    await expectLater(
      api().collectionUsagesCreate(body: use),
      throwsA(isA<DioException>().having(mayPass, 'may pass', isTrue)),
    );
    expect(now().acts, isEmpty);
    expect(now().offline, isTrue);
    await expectLater(
      api().collectionUsagesCreate(body: use),
      throwsA(isA<DioException>().having(mayPass, 'may pass', isTrue)),
    );

    // There's a connection again, and something else still waits when it's asked.
    await api().collectionItemsAdjustmentsCreate(id: glue, body: const AdjustmentRequest(delta: 4));
    server
      ..unreachable = false
      ..says = (_, path, _) => path.endsWith('/adjustments/') ? (500, null) : null;
    await kept().now();
    expect(now().waiting, 1);
    expect(now().offline, isFalse);
    server.forgetAsked();
    await api().collectionUsagesCreate(body: use);
    expect(written(), ['POST usages/']);

    server.says = null;
    await kept().now();
    expect(now().isQuiet, isTrue);
    expect(await left(glue), 6);
    final made = await api().collectionItemsRetrieve(id: _fresh);
    expect(made.name, 'December');
  });

  test('two things at the moment the connection goes: both are kept', () async {
    final id = await washi();
    await ready();
    server.unreachable = true;
    await Future.wait([
      api().collectionItemsPartialUpdate(
        id: id,
        body: const PatchedItemUpdateRequest(description: 'pink'),
      ),
      api().collectionItemsPartialUpdate(
        id: id,
        body: const PatchedItemUpdateRequest(name: 'Peony'),
      ),
      api().collectionItemsLotsCreate(id: id, body: const LotCreateRequest(units: 2)),
    ]);
    expect(now().waiting, 3);
    expect(await names(), ['Peony']);
    expect(await left(id), 5);
    server.unreachable = false;
    await kept().now();
    expect(server.item(id)['name'], 'Peony');
    expect(server.item(id)['description'], 'pink');
    expect(now().isQuiet, isTrue);
  });

  test('what others see of it is told after what was done here', () async {
    await ready();
    server.unreachable = true;
    final id = await washi();
    server
      ..unreachable = false
      ..says = (_, path, _) => path.endsWith('/items/drawer/') ? (204, null) : null;
    await api().collectionItemsDrawerCreate(body: DrawerRequest(add: [id]));
    expect(now().acts.last.errand?.about, isNotEmpty);
    await kept().now();
    expect(written(), ['POST items/', 'POST items/drawer/']);
    expect(now().acts, isEmpty);
  });

  test('a live session ends after what was used in it was told', () async {
    final glue = await washi(name: 'Glue');
    server.does('POST', 'items/', {'id': _fresh, 'kind': 'creation', 'name': 'December'});
    await ready();
    server.unreachable = true;
    await api().collectionUsagesCreate(
      body: UsageCreateRequest(creation: _fresh, material: glue, quantity: 1),
    );
    server
      ..unreachable = false
      ..says = (_, path, _) => path.contains('/live/') ? (400, {'detail': 'Not today.'}) : null;
    await expectLater(app.read(liveActionsProvider).finish('s1'), throwsA(isA<DioException>()));
    expect(written().take(2), ['POST usages/', contains('/live/')]);
  });

  test('two that want it at once wait for the same answer', () async {
    final id = await washi();
    await ready();
    server.unreachable = true;
    await api().collectionItemsLotsCreate(id: id, body: const LotCreateRequest(units: 2));
    server
      ..unreachable = false
      ..forgetAsked();
    await Future.wait([kept().now(), kept().now(), kept().told()]);
    expect(now().isQuiet, isTrue);
    expect(written(), ['POST items/$id/lots/']);
  });

  test('a phone without room: it’s said, and it didn’t happen', () async {
    store = _Full();
    app.dispose();
    app = opened();
    final id = await washi();
    await ready();
    server.unreachable = true;
    (store as _Full).full = true;
    Object? error;
    try {
      await api().collectionItemsLotsCreate(id: id, body: const LotCreateRequest(units: 2));
    } on Object catch (it) {
      error = it;
    }
    expect(describeApiError(error!), 'This couldn’t be saved. Is your phone full?');
    expect(now().acts, isEmpty);
    expect(await left(id), 3);
    // Some photos were thrown away.
    (store as _Full).full = false;
    await api().collectionItemsLotsCreate(id: id, body: const LotCreateRequest(units: 2));
    expect(await left(id), 5);
  });

  test('a photo waits on the phone, and is there to look at', () async {
    await ready();
    final id = await washi();
    await kept().now();
    server.unreachable = true;
    final photo = Photo.fromJson(
      (await kept().addPhoto(
            id,
            PreparedPhoto(
              photo: Uint8List.fromList([1, 2]),
              thumbnail: Uint8List.fromList([3]),
              aspectRatio: .5,
            ),
            caption: 'Front',
          )).data
          as Json,
    );
    expect(photo.image, 'https://phone/${photo.id}#${photo.id}');
    expect(photo.aspectRatio, .5);
    expect(await kept().photoOf(photo.id, small: false), [1, 2]);
    expect(await kept().photoOf(photo.id, small: true), [3]);
    expect((await api().collectionItemsRetrieve(id: id)).coverPhoto, photo.thumbnail);
    // Changed before it was ever sent.
    await api().collectionPhotosPartialUpdate(
      id: photo.id,
      body: const PatchedPhotoUpdateRequest(caption: 'Back'),
    );

    kept().pause();
    app = opened();
    server.unreachable = false;
    await kept().start();
    await kept().now();
    expect(now().isQuiet, isTrue);
    final sent = verify(() => uploader.send(captureAny())).captured.last as PreparedPhoto;
    expect(
      [sent.photo, sent.thumbnail],
      [
        [1, 2],
        [3],
      ],
    );
    final its = (await api().collectionItemsRetrieve(id: id)).photos.single;
    expect((its.id, its.caption), (photo.id, 'Back'));
    expect(its.image, startsWith('https://server/'));
    expect(await kept().photoOf(photo.id, small: false), isNull);
  });

  test('a photo that was taken away elsewhere needs no telling', () async {
    await ready();
    server.unreachable = true;
    final id = await washi();
    final photo = await kept().addPhoto(
      id,
      PreparedPhoto(photo: Uint8List(1), thumbnail: Uint8List(1)),
    );
    server.unreachable = false;
    await kept().now();
    server.unreachable = true;
    final its = '${(photo.data as Json)['id']}';
    await api().collectionPhotosDestroy(id: its);
    server
      ..unreachable = false
      ..does('DELETE', 'photos/$its/');
    await kept().now();
    expect(now().isQuiet, isTrue);
  });

  test('a place the server doesn’t know any more: a whole new copy', () async {
    await ready();
    await washi();
    await kept().now();
    server.says = (_, path, _) =>
        path.endsWith('/copy/') && server.asked.length == 1 ? (400, ['?']) : null;
    server.forgetAsked();
    await kept().now();
    server.says = null;
    expect(now().whole, isTrue);
    expect((await store.mark())!.after, startsWith('since.'));
    server.unreachable = true;
    expect(await names(), ['Sakura']);
  });

  test('what changed on another phone is here too', () async {
    await ready();
    final id = await washi();
    await kept().now();
    server.does('PATCH', 'items/$id/', {'name': 'From elsewhere'});
    await kept().now();
    server.unreachable = true;
    expect(await names(), ['From elsewhere']);
    // It changes there while this phone has something of its own to tell.
    await api().collectionItemsAdjustmentsCreate(id: id, body: const AdjustmentRequest(delta: -1));
    server
      ..unreachable = false
      ..does('PATCH', 'items/$id/', {'name': 'Once more'});
    await kept().now();
    expect(await names(), ['Once more']);
    expect(await left(id), 2);
  });

  test('signed out: nothing stays, unless it still has to be told', () async {
    await ready();
    await washi();
    await kept().now();
    await kept().signedOut();
    expect(now().whole, isFalse);
    expect(await store.mark(), isNull);
    expect((await store.rows()).items, isEmpty);

    app = opened();
    await ready();
    server.unreachable = true;
    await washi(name: 'Told later');
    await kept().signedOut();
    expect(now().acts, isEmpty);
    expect(await store.acts(), hasLength(1));
    // Back again.
    app = opened();
    await kept().start();
    expect(now().waiting, 1);
    await kept().signedOut(forGood: true);
    expect(await store.acts(), isEmpty);
  });

  test('signed out while the copy was on its way', () async {
    server.atOnce = 1;
    for (var n = 1; n <= 3; n++) {
      server.does('POST', 'items/', {'kind': 'durable', 'name': 'Item $n'});
    }
    await kept().start();
    final run = kept().now();
    await kept().signedOut();
    await run;
    expect(now().whole, isFalse);
    expect(await store.mark(), isNull);
  });

  test('an answer that takes too long is no answer', () async {
    final patience = KeptCollection.patience;
    addTearDown(() => KeptCollection.patience = patience);
    await ready();
    await washi();
    await kept().now();
    var delay = const Duration(milliseconds: 600);
    final slow = Dio(BaseOptions(baseUrl: 'https://server'))
      ..httpClientAdapter = server
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            await Future<void>.delayed(delay);
            handler.next(options);
          },
        ),
      );
    kept().pause();
    final app2 = ProviderContainer(
      retry: neverByItself,
      overrides: [
        apiDioProvider.overrideWithValue(slow),
        tokenStorageProvider.overrideWithValue(app.read(tokenStorageProvider)),
        photoUploaderProvider.overrideWithValue(uploader),
        phoneProvider.overrideWithValue(phone),
        openKeptProvider.overrideWithValue((_) async => store),
      ],
    );
    addTearDown(app2.dispose);
    final itsKept = app2.read(keptProvider.notifier), its = app2.read(collectionApiProvider);
    await itsKept.start();
    itsKept.pause();
    KeptCollection.patience = const Duration(milliseconds: 100);
    final clock = Stopwatch()..start();
    expect((await its.collectionItemsList()).results.single.name, 'Sakura');
    expect(clock.elapsed, lessThan(delay));
    expect(app2.read(keptProvider).offline, isTrue);

    // Slow as it is, everything is told and heard. The pages don't wait for it.
    server.does('POST', 'items/', {'kind': 'durable', 'name': 'From elsewhere'});
    await its.collectionItemsCreate(
      body: const ItemCreateRequest(kind: KindEnum.durable, name: 'From here'),
    );
    await itsKept.now();
    expect(server.rules.items, hasLength(3));
    expect(app2.read(keptProvider).acts, isEmpty);
    expect(app2.read(keptProvider).offline, isTrue);
    server.forgetAsked();
    expect([
      for (final item in (await its.collectionItemsList()).results) item.name,
    ], unorderedEquals(['Sakura', 'From elsewhere', 'From here']));
    expect(server.asked, isEmpty);

    // As quick as it should be again.
    KeptCollection.patience = patience;
    delay = Duration.zero;
    await itsKept.now();
    expect(app2.read(keptProvider).offline, isFalse);
    await its.collectionItemsList();
    expect(server.asked, contains('GET items/'));
  });

  test('sent under the name it had when it was tried first', () async {
    await ready();
    server.losesAnswers = true;
    final names = <Object?>[];
    server.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'POST') names.add(options.headers[OnceMore.name]);
          handler.next(options);
        },
      ),
    );
    await washi();
    server.losesAnswers = false;
    await kept().now();
    expect(names, hasLength(2));
    expect(names.first, isNotNull);
    expect(names.toSet(), hasLength(1));
    expect(server.rules.items, hasLength(1));
  });

  /// Something with this many photos, from another phone.
  List<String> photos(String name, int count) {
    final item = server.does('POST', 'items/', {'kind': 'durable', 'name': name}).body! as Json;
    return [
      for (var n = 0; n < count; n++)
        '${(server.does('POST', 'items/${item['id']}/photos/').body! as Json)['id']}',
    ];
  }

  /// Until no pictures come in any more.
  Future<void> settle() async {
    do {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    } while (now().fetching);
  }

  test('small pictures come in by themselves, the covers first', () async {
    phone.metered = false;
    final pens = photos('Pens', 3), glue = photos('Glue', 1);
    await ready();
    await settle();
    expect(
      got.take(2),
      unorderedEquals([
        for (final id in [pens.first, ...glue]) 'its${id}_thumb',
      ]),
    );
    expect(got, hasLength(4));
    expect((await store.mark())!.pictures, isTrue);
    expect((now().stock!.pictures, now().stock!.here), (4, 4));
    // Nothing more to get, until there's another one.
    got.clear();
    await kept().now();
    await settle();
    expect(got, isEmpty);
    final [more] = photos('Tape', 1);
    await kept().now();
    await settle();
    expect(got, ['its${more}_thumb']);

    // The phone needed room, and took them away while the app was closed.
    got.clear();
    store.pictures.all.clear();
    app.dispose();
    app = opened();
    await ready();
    await settle();
    expect(got, hasLength(5));
  });

  test('not at the cost of mobile data, unless somebody wants it', () async {
    photos('Pens', 2);
    await ready();
    await settle();
    expect(got, isEmpty);
    await kept().count();
    expect((now().stock!.items, now().stock!.pictures, now().stock!.here), (1, 2, 0));
    await kept().getPictures(asked: true);
    expect(got, hasLength(2));
    expect((now().stock!.here, now().fetching), (2, false));
  });

  test('what was added without a connection counts as well', () async {
    photos('Pens', 1);
    await ready();
    await kept().getPictures(asked: true);
    expect((now().stock!.items, now().stock!.pictures, now().stock!.here), (1, 1, 1));
    server.unreachable = true;
    final id = await washi(name: 'Stamps from Japan');
    await kept().addPhoto(
      id,
      PreparedPhoto(photo: utf8.encode('big'), thumbnail: utf8.encode('s')),
    );
    await kept().count();
    expect((now().stock!.items, now().stock!.pictures, now().stock!.here), (2, 2, 2));
    server.unreachable = false;
    await kept().now();
    await kept().count();
    expect(now().acts, isEmpty);
    expect((now().stock!.items, now().stock!.pictures), (2, 2));
  });

  test('no more of them than there’s room for', () async {
    phone.metered = false;
    photos('Pens', 2);
    store.pictures.isFull = true;
    await ready();
    await settle();
    expect(got, isEmpty);
    await kept().getPictures(asked: true);
    expect(got, isEmpty);
    await kept().count();
    expect((now().stock!.pictures, now().stock!.here, now().stock!.full), (2, 0, true));
  });

  test('more of them than the server gives addresses of at once', () async {
    phone.metered = false;
    photos('Pens', 120);
    await ready();
    await settle();
    expect(got, hasLength(120));
    expect(got.toSet(), hasLength(120));
    expect(server.asked.where((what) => what == 'GET photos/'), hasLength(3));
  });

  test('the connection goes while they come in: the rest comes later', () async {
    phone.metered = false;
    photos('Pens', 60);
    await kept().start();
    server.says = (_, path, _) {
      if (path.endsWith('/photos/') && got.length >= 50) server.unreachable = true;
      return null;
    };
    await kept().now();
    await settle();
    expect(got, hasLength(50));
    expect((await store.mark())!.pictures, isFalse);
    expect(now().fetching, isFalse);
    server
      ..says = null
      ..unreachable = false;
    await kept().now();
    await settle();
    expect(got, hasLength(60));
    expect((await store.mark())!.pictures, isTrue);
  });

  test('a picture is read from the phone, and got only once', () async {
    phone.metered = false;
    final [id] = photos('Pens', 1);
    await ready();
    await settle();
    got.clear();
    final find = kept().picture;
    Future<(String, bool)> read(String url) async {
      final (bytes, itself) = await find(url)!.read();
      return (utf8.decode(bytes), itself);
    }

    expect(await read('https://server/later#its${id}_thumb'), ('its${id}_thumb', true));
    expect(got, isEmpty);
    // The big one comes from the net once somebody looks at it. Until then the small one does.
    server.unreachable = true;
    expect(await read('https://server/x#its$id'), ('its${id}_thumb', false));
    server.unreachable = false;
    expect(await read('https://server/x#its$id'), ('its$id', true));
    server.unreachable = true;
    expect(await read('https://server/y#its$id'), ('its$id', true));
    expect(got, ['its$id']);
    // Another address, the same picture.
    expect(find('https://server/a#its$id'), find('https://server/b#its$id'));
    expect(find('https://server/a#its$id'), isNot(find('https://server/a#its${id}_thumb')));
    // Of others there's no lasting name.
    expect(find('https://server/a'), isNull);
    expect(find('https://server/a#../../x'), isNull);
  });

  test('a photo that was sent from here needn’t come back', () async {
    phone.metered = false;
    await ready();
    final id = await washi();
    server.unreachable = true;
    final photo = await kept().addPhoto(
      id,
      PreparedPhoto(photo: utf8.encode('big'), thumbnail: utf8.encode('small')),
    );
    final its = '${(photo.data as Json)['id']}';
    expect(utf8.decode((await kept().picture('https://phone/$its#$its')!.read()).$1), 'big');
    expect(
      utf8.decode((await kept().picture('https://phone/$its#${its}_thumb')!.read()).$1),
      'small',
    );
    server.unreachable = false;
    await kept().now();
    await settle();
    expect(got, isEmpty);
    expect((await store.mark())!.pictures, isTrue);
    expect(store.pictures.all.keys, unorderedEquals(['its$its', 'its${its}_thumb']));
  });

  test(
    'a picture from the feed comes from the net once, whatever its address is by then',
    () async {
      await ready();
      got.clear();
      String at(int hour, [String size = '_thumb']) => 'https://r2.test/ab.jpg?sig=$hour#+ab$size';
      final both = await Future.wait([
        kept().picture(at(1))!.read(),
        kept().picture(at(1))!.read(),
      ]);
      expect(both.map((one) => one.$2), everyElement(isTrue));
      expect(got, ['+ab_thumb'], reason: 'asked for twice at the same time');
      await settle();
      server.unreachable = true;
      await kept().picture(at(7))!.read();
      expect(got, hasLength(1));
      // The sharp one isn't here: the small one until it can be had.
      expect((await kept().picture(at(7, ''))!.read()).$2, isFalse);
      // Not among those of the collection, and the same picture as one's own of that name.
      expect(await store.pictures.names(), isNot(contains('ab_thumb')));
      expect(kept().picture(at(7)), kept().picture('https://api.test/x#ab_thumb'));
      expect(kept().picture('https://r2.test/ab.jpg?sig=1'), isNull);
    },
  );

  test('it says what each change was, and leaves out what changed nothing', () async {
    await ready();
    final id = await washi();
    await kept().now();
    server.unreachable = true;
    await names();
    await api().collectionItemsPartialUpdate(
      id: id,
      body: PatchedItemUpdateRequest(name: 'Sakura'),
    );
    expect(now().acts, isEmpty);
    await api().collectionItemsLotsCreate(
      id: id,
      body: const LotCreateRequest(units: 2, place: 'Toko A'),
    );
    await api().collectionItemsAdjustmentsCreate(id: id, body: const AdjustmentRequest(delta: -5));
    expect(
      [for (final act in now().acts) describeEvent(ItemEvent.fromJson(act.event!))],
      ['Bought 2 at Toko A', 'Stock corrected -5'],
    );
  });

  test('home without a connection: as it was, with what’s there now', () async {
    await ready();
    await kept().remember('home', {'stats': 1});
    expect(await kept().look('/api/v1/collection/items/count/', const {}), {'count': 0});
    server.unreachable = true;
    await washi();
    expect(await kept().look('/api/v1/collection/items/count/', const {}), {'count': 1});
    expect(await kept().look('/api/v1/collection/items/nobody/', const {}), isNull);
    kept().pause();
    app = opened();
    unawaited(kept().start());
    expect(await kept().remembered('home'), {'stats': 1});
  });

  test('what’s added, used or changed here is counted as not sent yet, by its kind', () async {
    final glue = await washi(name: 'Glue');
    final box = await washi(name: 'Box');
    await ready();
    server.unreachable = true;
    await washi(name: 'Bought offline');
    await api().collectionItemsPartialUpdate(
      id: glue,
      body: const PatchedItemUpdateRequest(name: 'Glue stick'),
    );
    await api().collectionItemsLotsCreate(id: glue, body: const LotCreateRequest(units: 2));
    await api().collectionItemsPartialUpdate(
      id: box,
      body: const PatchedItemUpdateRequest(archived: true),
    );
    await kept().count();
    expect(now().stock!.kinds, {'consumable': 2, 'archived': 1});
    // The glue counts once, whatever was done with it.
    expect(now().stock!.waiting, {'consumable': 2, 'archived': 1});
    server.unreachable = false;
    await kept().now();
    await kept().count();
    expect(now().stock!.kinds, {'consumable': 2, 'archived': 1});
    expect(now().stock!.waiting, isEmpty);
  });

  test('things are counted where they’re found in the app', () {
    String of(Json item) => KeptStock.kindOf({
      'kind': 'consumable',
      'status': 'active',
      'archived': false,
      'published_at': null,
      ...item,
    });
    expect(of({}), 'consumable');
    expect(of({'kind': 'durable'}), 'durable');
    expect(of({'kind': 'creation'}), 'draft');
    expect(of({'kind': 'creation', 'published_at': '2026-12-01T10:00:00Z'}), 'creation');
    expect(of({'status': 'wanted'}), 'wanted');
    expect(of({'status': 'used_up'}), 'used_up');
    expect(of({'status': 'used_up', 'archived': true}), 'archived');
  });
}
