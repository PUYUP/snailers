import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/sound/cloud/cloud.dart';
import 'package:snailog_core/src/features/sound/cloud/where_it_is.dart';
import 'package:snailog_core/src/features/sound/share/share_wish.dart';
import 'package:snailog_core/src/features/sound/share/sharing.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_source.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/features/sound/two/arrivals.dart' show soundFilesProvider;

import 'support/fake_shares.dart';

class _In extends AuthController {
  @override
  Future<AuthStatus> build() async => AuthStatus.signedIn;
}

class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

/// With files, as on a phone.
class _Store extends FileSoundStore {
  _Store(this.folder) : super(() async => folder);

  final Directory folder;

  Future<void> record(String id, SoundAbout about, {int began = 0, int minutes = 1}) async {
    final from = File('${folder.path}/$id.from')..createSync(recursive: true);
    from.writeAsBytesSync(utf8.encode('the sound of $id'));
    await take(
      SoundPiece(
        id: id,
        about: about,
        title: 'Tuesday',
        began: began,
        ms: minutes * 60000,
        bytes: from.lengthSync(),
        levels: Uint8List.fromList(List.filled(minutes * 120, 9)),
      ),
      from,
    );
    from.deleteSync();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late ShareServer server;
  final containers = <ProviderContainer>[];

  setUp(() {
    folder = Directory.systemTemp.createTempSync('cloud');
    server = ShareServer();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
  });
  tearDown(() {
    for (final one in containers) {
      one.dispose();
    }
    containers.clear();
    folder.deleteSync(recursive: true);
  });

  Future<(ProviderContainer, _Store)> phone(String name, {bool sound = true}) async {
    final store = _Store(Directory('${folder.path}/$name')..createSync());
    SharedPreferences.setMockInitialValues({
      'pro': jsonEncode({
        'on_sale': true,
        'member': sound,
        'customer': 'c',
        'until': null,
        'renews': sound,
        'trial': false,
        'plan': '',
        'store': '',
        'sound': sound,
        'sound_on_sale': true,
      }),
    });
    SharedPreferences.resetStatic();
    final preferences = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(_In.new),
        tokenStorageProvider.overrideWithValue(_NoTokens()),
        preferencesProvider.overrideWithValue(preferences),
        soundStoreProvider.overrideWith((ref) async => store),
        snailogApiProvider.overrideWithValue(server.api),
        soundFilesProvider.overrideWithValue(server.net),
      ],
    );
    containers.add(container);
    container
      ..listen(cloudProvider, (_, _) {})
      ..listen(sharingProvider, (_, _) {});
    return (container, store);
  }

  /// Recorded with the app open.
  Future<void> record(
    (ProviderContainer, _Store) phone,
    String id,
    SoundAbout about, {
    int began = 0,
    int minutes = 1,
  }) async {
    await phone.$2.record(id, about, began: began, minutes: minutes);
    phone.$1.invalidate(soundsProvider);
  }

  Future<SoundOf?> of(ProviderContainer on, SoundAbout about) =>
      on.read(soundsProvider.notifier).of(about);

  Future<void> until(bool Function() there) async {
    for (var i = 0; i < 200 && !there(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(there(), isTrue);
  }

  final evening = aboutLive('s1'), page = aboutPage('p1');

  test('all of them go to the cloud, and are there on another phone', () async {
    final (one, store) = await phone('one');
    await store.record('a', evening);
    await store.record('b', evening, began: 90000, minutes: 2);
    await store.record('c', aboutLive('s2'), began: 200000);
    await one.read(cloudProvider.notifier).go();
    expect(server.cloud.keys, {'a', 'b', 'c'});
    expect(one.read(cloudProvider).usedMs, 4 * 60000);
    expect((await of(one, evening))!.inCloud, isTrue);
    expect(one.read(cloudUnsentProvider), 0);

    final (two, other) = await phone('two', sound: false);
    await two.read(cloudProvider.notifier).go();
    final there = (await of(two, evening))!;
    expect((there.pieces.length, there.isHere, there.inCloud), (2, false, true));
    expect((there.title, there.ms), ('Tuesday', 3 * 60000));
    expect(there.pieces.first.levels, hasLength(120));
    // Heard from there; and fetched, to have it without a connection.
    final address = await two.read(soundAddressProvider)(there.pieces.first);
    expect('$address', 'http://x/files/whole-a');
    await two.read(cloudProvider.notifier).bring(evening);
    expect((await of(two, evening))!.isHere, isTrue);
    expect(await (await other.file('b'))!.readAsString(), 'the sound of b');
    expect((await two.read(soundAddressProvider)(there.pieces.first))!.scheme, 'file');
  });

  test('off the phone it stays in the cloud; out of the cloud it stays on the phone', () async {
    final (one, store) = await phone('one');
    await store.record('a', evening);
    await store.record('c', page);
    final cloud = one.read(cloudProvider.notifier);
    await cloud.go();
    await cloud.letGo(evening);
    expect(await store.file('a'), isNull);
    expect((await of(one, evening))!.isHere, isFalse);
    expect((await store.load()).length, 2);

    server.offline = true;
    await cloud.takeOut(page);
    await cloud.go();
    expect((one.read(cloudProvider).stop, one.read(cloudUnsentProvider)), (CloudStop.stuck, 1));
    expect(await store.file('c'), isNotNull);
    server.offline = false;
    await cloud.go();
    expect(server.cloud.keys, ['a']);
    // Not by itself again, though all of them go.
    await cloud.go();
    expect(server.cloud.keys, ['a']);
    await cloud.want(page);
    await until(() => server.cloud.length == 2);

    // Thrown out on another phone: there's nothing left of what was only there.
    server.cloud.clear();
    await until(() => one.read(cloudProvider).sending == null);
    await cloud.go();
    expect(await of(one, evening), isNull);
    expect((await of(one, page))!.pieces.single.cloud, CloudPlace.never);
  });

  test('one stretch is thrown away, also without a connection', () async {
    final (one, store) = await phone('one');
    await store.record('a', evening);
    await store.record('b', evening, began: 90000);
    final cloud = one.read(cloudProvider.notifier);
    await cloud.go();
    server.offline = true;
    await cloud.throwAway((await of(one, evening))!.pieces.first);
    await cloud.go();
    expect((await of(one, evening))!.pieces.single.id, 'b');
    expect((server.cloud.length, one.read(cloudUnsentProvider)), (2, 1));

    // The app was closed in between; it doesn't come back from the cloud.
    one.invalidate(cloudProvider);
    server.offline = false;
    await one.read(cloudProvider.notifier).go();
    expect(server.cloud.keys, ['b']);
    expect(one.read(cloudUnsentProvider), 0);
    expect((await of(one, evening))!.pieces.single.id, 'b');
    expect((await store.load()).single.id, 'b');
  });

  test('only those that are picked, when not all of them go', () async {
    final (one, store) = await phone('one');
    await one.read(cloudProvider.notifier).keepAll(on: false);
    await record((one, store), 'a', evening);
    await record((one, store), 'c', page);
    await one.read(cloudProvider.notifier).go();
    expect(server.cloud, isEmpty);
    await one.read(cloudProvider.notifier).want(page);
    await until(() => server.cloud.isNotEmpty);
    expect(server.cloud.keys, ['c']);
  });

  test('without the plan nothing goes, and without room the ones that fit', () async {
    final (free, own) = await phone('free', sound: false);
    await record((free, own), 'x', evening);
    await free.read(cloudProvider.notifier).go();
    expect(server.cloud, isEmpty);
    expect((await of(free, evening))!.goesToCloud, isFalse);

    final (one, store) = await phone('one');
    server.mostMs = 3 * 60000;
    await record((one, store), 'a', evening, minutes: 5);
    await record((one, store), 'b', page, began: 9);
    await one.read(cloudProvider.notifier).go();
    expect(server.cloud.keys, ['b']);
    expect(one.read(cloudProvider).stop, CloudStop.full);
    final sound = (await of(one, evening))!;
    expect(whereItIs(sound, now: one.read(cloudProvider)).text, contains('the cloud is full'));
  });

  test('a full session is heard once all of it is there', () async {
    final (one, store) = await phone('one');
    await one.read(cloudProvider.notifier).keepAll(on: false);
    await record((one, store), 'a', evening);
    await record((one, store), 'b', evening, began: 90000);
    final sharing = one.read(sharingProvider.notifier);
    server.offline = true;
    await sharing.shareFull((await of(one, evening))!);
    final by = one.read(heardByProvider(evening));
    expect((by.others, by.waits, by.full), (true, true, true));
    // Recorded after: that one isn't shared.
    await record((one, store), 'late', evening, began: 500000);
    server
      ..offline = false
      ..seen.add('s1');
    // As when the app is opened again.
    await Future.wait([sharing.go(), one.read(cloudProvider.notifier).go()]);
    await until(() => server.shares.isNotEmpty);
    expect(server.shares['s1']!['pieces'], ['a', 'b']);
    await until(() => one.read(sharingProvider).isEmpty);
    expect((await store.wishes()), isEmpty);

    // One more to bring, and the plan is over: it says so, and doesn't seem to be on its way.
    server.plan = false;
    server.shares.clear();
    await sharing.shareFull((await of(one, evening))!);
    await until(() => one.read(sharingProvider).firstOrNull?.held == ShareHold.noPlan);
  });
}
