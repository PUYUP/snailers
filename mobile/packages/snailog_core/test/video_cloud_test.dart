import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/two/arrivals.dart' show soundFilesProvider;
import 'package:snailog_core/src/features/video/cloud/video_cloud.dart';
import 'package:snailog_core/src/features/video/cloud/where_a_video_is.dart';
import 'package:snailog_core/src/features/video/video_address.dart';
import 'package:snailog_core/src/features/video/video_piece.dart';
import 'package:snailog_core/src/features/video/video_recorder.dart';
import 'package:snailog_core/src/features/video/video_store.dart';
import 'package:snailog_core/src/features/video/videos.dart';

import 'support/fake_videos.dart';

class _In extends AuthController {
  @override
  Future<AuthStatus> build() async => AuthStatus.signedIn;
}

class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

class _Phone extends Phone {
  bool metered = false;

  @override
  Future<bool> isMetered() async => metered;
}

class _Recorder extends VideoRecorder {
  @override
  VideoNow build() => const VideoNow();
  set phase(VideoPhase phase) => state = VideoNow(phase: phase);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late VideoServer server;
  late _Phone line;
  final containers = <ProviderContainer>[];

  setUp(() {
    folder = Directory.systemTemp.createTempSync('videos');
    server = VideoServer();
    line = _Phone();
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

  Future<(ProviderContainer, VideoStore)> phone(String name, {bool plan = true}) async {
    final store = VideoStore(() async => Directory('${folder.path}/$name'));
    SharedPreferences.setMockInitialValues({
      'pro': jsonEncode({
        'on_sale': true,
        'member': plan,
        'customer': 'c',
        'until': null,
        'renews': plan,
        'trial': false,
        'plan': '',
        'store': '',
        'sound': plan,
        'sound_on_sale': true,
      }),
    });
    SharedPreferences.resetStatic();
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(_In.new),
        tokenStorageProvider.overrideWithValue(_NoTokens()),
        preferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        videoStoreProvider.overrideWith((ref) async => store),
        videoRecorderProvider.overrideWith(_Recorder.new),
        phoneProvider.overrideWithValue(line),
        snailogApiProvider.overrideWithValue(server.api),
        soundFilesProvider.overrideWithValue(server.net),
      ],
    );
    containers.add(container);
    container.listen(videoCloudProvider, (_, _) {});
    await container.read(videosProvider.future);
    return (container, store);
  }

  Future<void> record(
    (ProviderContainer, VideoStore) phone,
    String id, {
    String take = 't',
    String session = 's',
    int began = 0,
    int minutes = 5,
  }) async {
    final from = File('${folder.path}/$id.from')..writeAsStringSync('how $id looks');
    phone.$1
        .read(videosProvider.notifier)
        .put(
          await phone.$2.take(
            VideoPiece(
              id: id,
              about: aboutLive(session),
              take: take,
              title: 'Tuesday',
              began: began,
              ms: minutes * 60000,
              heard: true,
            ),
            from,
          ),
        );
  }

  List<VideoTake> takes(ProviderContainer on) =>
      VideoTake.all(on.read(videosProvider).requireValue);
  VideoTake take(ProviderContainer on, [String id = 't']) =>
      takes(on).firstWhere((one) => one.id == id);
  VideoCloud cloud(ProviderContainer on) => on.read(videoCloudProvider.notifier);
  VideoHold? hold(ProviderContainer on) => on.read(videoCloudProvider).hold;

  Future<void> until(bool Function() there) async {
    for (var i = 0; i < 200 && !there(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(there(), isTrue);
  }

  test('every video goes by itself, and is watched and fetched on another phone', () async {
    final one = await phone('one');
    await record(one, 'a');
    await record(one, 'b', began: 300800);
    await record(one, 'c', take: 'u', session: 's2', began: 900000, minutes: 1);
    server.page = 2;
    await cloud(one.$1).go();
    expect(server.cloud.keys, {'a', 'b', 'c'});
    expect(take(one.$1).inCloud, isTrue);
    expect(one.$1.read(videoCloudProvider).usedMs, 11 * 60000);
    expect(one.$1.read(videoCloudUnsentProvider), 0);

    // Read page by page, and only what's known of them.
    final two = await phone('two', plan: false);
    await cloud(two.$1).go();
    expect(takes(two.$1), hasLength(2));
    final there = take(two.$1);
    expect((there.pieces.length, there.isHere, there.inCloud), (2, false, true));
    expect((there.title, there.heard, there.ms), ('Tuesday', true, 600000));
    expect('${await two.$1.read(videoAddressProvider)('b')}', 'http://x/files/whole-b');
    final parts = <double>[];
    await cloud(two.$1).bring(there, onProgress: parts.add);
    expect(parts.last, 1);
    expect(take(two.$1).isHere, isTrue);
    expect(await (await two.$2.file('b')).readAsString(), 'how b looks');
    expect((await two.$1.read(videoAddressProvider)('b')).scheme, 'file');
  });

  test('without Wi-Fi they wait, unless mobile data is fine', () async {
    final one = await phone('one');
    line.metered = true;
    await record(one, 'a');
    await cloud(one.$1).go();
    expect(server.brought, isEmpty);
    expect(hold(one.$1), VideoHold.wifi);
    expect(one.$1.read(videoCloudUnsentProvider), 1);
    expect(
      whereAVideoIs(take(one.$1), now: one.$1.read(videoCloudProvider)).text,
      'Goes to the cloud once there’s Wi-Fi',
    );
    await cloud(one.$1).onlyWifi(on: false);
    await until(() => take(one.$1).inCloud && hold(one.$1) == null);

    // Known after the app was closed too.
    final again = await phone('one');
    await cloud(again.$1).go();
    expect(again.$1.read(videoCloudProvider).wifiOnly, isFalse);
  });

  test('while one is recorded none is sent; afterwards they go by themselves', () async {
    final one = await phone('one');
    final recorder = one.$1.read(videoRecorderProvider.notifier) as _Recorder;
    recorder.phase = VideoPhase.recording;
    await record(one, 'a');
    await cloud(one.$1).go();
    expect(server.brought, isEmpty);
    expect(hold(one.$1), VideoHold.recording);
    recorder.phase = VideoPhase.idle;
    await until(() => take(one.$1).inCloud);
  });

  test('without a connection it’s tried again, and what was there isn’t sent twice', () async {
    final one = await phone('one');
    await record(one, 'a');
    await record(one, 'b', began: 300800);
    server.onTheWay = (id) async {
      if (id == 'b') throw const SocketException('gone');
    };
    await cloud(one.$1).go();
    expect(
      (hold(one.$1), take(one.$1).partInCloud, take(one.$1).inCloud),
      (VideoHold.stuck, true, false),
    );
    server.onTheWay = null;
    await cloud(one.$1).go();
    expect(server.brought, ['a', 'b']);
    expect((take(one.$1).inCloud, hold(one.$1)), (true, null));
  });

  test('without the plan none goes; when it’s full a shorter one still may', () async {
    final free = await phone('free', plan: false);
    await record(free, 'x', take: 'x');
    await cloud(free.$1).go();
    expect(server.brought, isEmpty);
    expect(take(free.$1, 'x').goesToCloud, false);

    final one = await phone('one');
    server.mostMs = 6 * 60000;
    await record(one, 'a', take: 'a');
    await record(one, 'b', take: 'b', began: 1000000);
    await record(one, 'c', take: 'c', began: 2000000, minutes: 1);
    await cloud(one.$1).go();
    expect(server.cloud.keys, ['a', 'c']);
    expect(hold(one.$1), VideoHold.full);
    // That waits for room, not for a connection.
    expect(one.$1.read(videoCloudUnsentProvider), 0);

    server.plan = false;
    server.mostMs = 100 * 3600000;
    await cloud(one.$1).go();
    expect(hold(one.$1), VideoHold.plan);
  });

  test('what’s never taken doesn’t keep the others', () async {
    final one = await phone('one');
    server.never.add('a');
    await record(one, 'a', take: 'a');
    await record(one, 'b', take: 'b', began: 1000000);
    await cloud(one.$1).go();
    expect(server.cloud.keys, ['b']);
    expect(take(one.$1, 'a').pieces.single.cloud, CloudPlace.never);
  });

  test('off this phone it stays in the cloud; out of the cloud it stays on this phone', () async {
    final one = await phone('one');
    await record(one, 'a', take: 'a');
    await record(one, 'b', take: 'b', began: 1000000);
    await cloud(one.$1).go();
    await cloud(one.$1).letGo(take(one.$1, 'a'));
    expect((await one.$2.file('a')).existsSync(), isFalse);
    expect((take(one.$1, 'a').isHere, take(one.$1, 'a').inCloud), (false, true));

    server.offline = true;
    await cloud(one.$1).takeOut(take(one.$1, 'b'));
    await cloud(one.$1).go();
    expect((hold(one.$1), one.$1.read(videoCloudUnsentProvider)), (VideoHold.stuck, 1));
    server.offline = false;
    await cloud(one.$1).go();
    await cloud(one.$1).go();
    expect(server.cloud.keys, ['a']); // and it doesn't go there again by itself
    expect((await one.$2.file('b')).existsSync(), isTrue);
    await cloud(one.$1).want(take(one.$1, 'b'));
    await until(() => take(one.$1, 'b').inCloud);

    // Thrown out on another phone: nothing is left of what was only there.
    server.cloud.clear();
    await cloud(one.$1).go();
    expect(takes(one.$1).map((one) => one.id), ['b']);
  });

  test('thrown away while it was on its way, it isn’t left there', () async {
    final one = await phone('one');
    await record(one, 'a');
    server.onTheWay = (id) async {
      server.onTheWay = null;
      await one.$1.read(videosProvider.notifier).remove(take(one.$1));
    };
    await cloud(one.$1).go();
    expect(server.cloud, isEmpty);
    expect(one.$1.read(videoCloudProvider).gone, isEmpty);
  });

  test('not all of them any more: what hadn’t left stays here', () async {
    final one = await phone('one');
    line.metered = true;
    await record(one, 'a');
    await cloud(one.$1).go();
    expect(take(one.$1).goesToCloud, isTrue);
    await cloud(one.$1).keepAll(on: false);
    line.metered = false;
    await cloud(one.$1).go();
    expect(server.brought, isEmpty);
    expect(take(one.$1).goesToCloud, false);
    await cloud(one.$1).keepAll(on: true);
    expect(server.brought, ['a']);
  });
}
