import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart' show LiveClient, LiveSessionDetail, UpdateRequest;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/live/application/live_outbox.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/presentation/live_maker.dart' show CameraPanel;
import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_recorder.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart' show soundStoreProvider;
import 'package:snailog_core/src/features/video/footage.dart';
import 'package:snailog_core/src/features/video/stage_camera.dart';
import 'package:snailog_core/src/features/video/video_controls.dart'
    show VideoSays, videoIsThereProvider;
import 'package:snailog_core/src/features/video/video_recorder.dart';
import 'package:snailog_core/src/features/video/video_piece.dart';
import 'package:snailog_core/src/features/video/video_store.dart';
import 'package:snailog_core/src/features/video/video_watch_page.dart';
import 'package:snailog_core/src/features/video/videos.dart';

import 'package:snailog_core/src/theme/app_theme.dart';

// ignore: depend_on_referenced_packages, it comes with video_player
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_sound.dart';
import 'support/fake_video.dart';
import 'live_test.dart' show sessionJson;
import 'support/shots.dart';

import 'package:snailog_core/src/features/sound/record_button.dart';

import 'package:snailog_core/src/features/live/presentation/live_moments.dart';

class _Lens implements Lens {
  _Lens(this.log, this.folder, this.use);

  final List<String> log;
  final Directory folder;
  @override
  final LensUse use;
  var _count = 0;

  @override
  Size get size => const Size(720, 1280);
  @override
  Widget view() => const Placeholder();
  @override
  Future<XFile> photo() async => XFile('photo.jpg');
  @override
  Future<void> film() async => log.add('film');
  @override
  Future<String> cut() async {
    log.add('cut');
    final file = File('${folder.path}/raw-${_count++}-${log.length}.mp4');
    await file.writeAsBytes(List.filled(100, 1));
    return file.path;
  }

  @override
  Future<void> close() async => log.add('close');
}

class _Live extends Mock implements LiveClient {}

/// Stills that say which second they're of.
class _Footage extends Footage {
  /// How large each was to be, and whether it kept away from the chip for video.
  static final asked = <(int, bool)>[];

  @override
  Future<void> still(
    File video,
    File to, {
    int at = 0,
    int side = 480,
    bool exact = false,
    bool light = false,
  }) {
    asked.add((side, light));
    return to.writeAsBytes(
      light ? img.encodeJpg(img.Image(width: 64, height: 36)) : List.filled(at ~/ 1000, 1),
    );
  }
}

class _Uploader implements PhotoUploader {
  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async =>
      PreparedPhoto(photo: file, thumbnail: file);
  @override
  Future<String> send(PreparedPhoto photo, {void Function(double)? onProgress}) async =>
      photo.aspectRatio == 64 / 36 ? 'as it is' : 'at ${photo.photo.length}';
}

class _NoTokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

class _Phone extends Phone {
  PhoneState now = const PhoneState(heat: 0, celsius: 38.4, battery: 87, free: 30000000000);

  @override
  Future<PhoneState> state() async => now;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory folder;
  late ProviderContainer container;
  late List<String> log;
  late _Phone phone;
  late FakeMicrophone microphone;
  var clock = DateTime(2026, 12, 30, 9);

  /// What the server was told, and what was taken back there.
  final told = <UpdateRequest>[];
  final takenBack = <String>[];

  setUpAll(() => registerFallbackValue(const UpdateRequest()));

  setUp(() {
    told.clear();
    takenBack.clear();
    _Footage.asked.clear();
    final live = _Live();
    when(
      () => live.liveUpdatesCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((call) async {
      told.add(call.namedArguments[#body] as UpdateRequest);
      return _Session();
    });
    when(
      () => live.liveUpdatesDestroy(
        id: any(named: 'id'),
        updateId: any(named: 'updateId'),
      ),
    ).thenAnswer((call) async => takenBack.add(call.namedArguments[#updateId] as String));
    folder = Directory.systemTemp.createTempSync('video');
    log = [];
    phone = _Phone();
    microphone = FakeMicrophone();
    clock = DateTime(2026, 12, 30, 9);
    container = ProviderContainer(
      overrides: [
        liveApiProvider.overrideWithValue(live),
        photoUploaderProvider.overrideWithValue(_Uploader()),
        footageProvider.overrideWithValue(_Footage()),
        tokenStorageProvider.overrideWithValue(_NoTokens()),
        openLensProvider.overrideWithValue((use) async {
          log.add(['open', if (use.film) 'video', if (use.heard) 'heard'].join(' '));
          return _Lens(log, folder, use);
        }),
        videoIsThereProvider.overrideWithValue(true),
        phoneProvider.overrideWithValue(phone),
        microphoneProvider.overrideWithValue(microphone),
        soundClockProvider.overrideWithValue(() => clock),
        soundStoreProvider.overrideWith((_) async => MemorySoundStore()),
        videoStoreProvider.overrideWith(
          (_) async => VideoStore(() async => Directory('${folder.path}/kept')),
        ),
      ],
    );
  });

  tearDown(() {
    container.dispose();
    folder.deleteSync(recursive: true);
  });

  VideoRecorder recorder() => container.read(videoRecorderProvider.notifier);
  VideoNow now() => container.read(videoRecorderProvider);
  StageCamera camera() => container.read(stageCameraProvider.notifier);
  final about = aboutLive('a');

  test('a pause ends a piece, and what was recorded is there again', () async {
    expect(await recorder().start(about, title: 'Tuesday page'), isTrue);
    expect(log, ['open video heard', 'film']);
    expect(recorder().of, about);
    clock = clock.add(const Duration(seconds: 90));
    await recorder().pause();
    expect(now().phase, VideoPhase.paused);
    expect(recorder().length.value, 90000);
    clock = clock.add(const Duration(minutes: 10));
    expect(await recorder().resume(), isTrue);
    clock = clock.add(const Duration(seconds: 30));
    final done = await recorder().stop();
    expect([for (final piece in done) piece.ms], [90000, 30000]);
    expect(done.last.began - done.first.ended, 600000);
    expect(now().on, isFalse);

    final store = await container.read(videoStoreProvider.future);
    final kept = await store.load();
    expect(
      [for (final piece in kept) (piece.title, piece.heard, piece.bytes)],
      [('Tuesday page', true, 100), ('Tuesday page', true, 100)],
    );
    expect((await store.file(kept.first.id)).existsSync(), isTrue);
    await store.remove(kept.first.id);
    expect(await store.load(), hasLength(1));
  });

  test('it goes on while nobody looks through the camera, which closes after it', () async {
    camera()
      ..turnTo((film: true, heard: true))
      ..watch('panel');
    await recorder().start(about);
    camera().leave('panel');
    await pumpEventQueue();
    expect(log, isNot(contains('close')));
    await recorder().stop();
    await pumpEventQueue();
    expect(log.last, 'close');
    expect(container.read(stageCameraProvider).lens, isNull);
  });

  test('photos have a camera of their own, and a video isn’t disturbed by who looks', () async {
    camera().watch('panel');
    await pumpEventQueue();
    expect(log, ['open']);
    camera().turnTo((film: true, heard: true));
    await pumpEventQueue();
    expect(log, ['open', 'close', 'open video heard']);
    await recorder().start(about);
    camera().turnTo((film: false, heard: false));
    await pumpEventQueue();
    expect(log.last, 'film');
    await recorder().stop();
    camera().turnTo((film: false, heard: false));
    await pumpEventQueue();
    expect(log.sublist(log.length - 2), ['close', 'open']);
  });

  Future<void> until(bool Function() there) async {
    for (var i = 0; i < 200 && !there(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(there(), isTrue);
  }

  test('it’s a moment of the session, which grows with every piece', () async {
    await recorder().start(about);
    await until(() => told.length == 1);
    expect((told.single.videoMs, told.single.videoGoing, told.single.photo), (0, true, null));
    clock = clock.add(const Duration(seconds: 90));
    await recorder().pause();
    await until(() => told.length == 2);
    expect((told.last.videoMs, told.last.videoGoing, told.last.photo), (90000, true, 'as it is'));
    await recorder().resume();
    clock = clock.add(const Duration(seconds: 30));
    await recorder().stop();
    await until(() => told.length == 3);
    expect((told.last.videoMs, told.last.videoGoing, told.last.photo), (120000, false, 'at 28'));
    // While the camera may be at work its still is small and sent as it is; the last one isn't.
    expect(_Footage.asked, [(640, true), (1600, false)]);
    expect({for (final one in told) one.clientId}, hasLength(1));
    expect({for (final one in told) one.takenAt}, {DateTime(2026, 12, 30, 9)});
    expect(container.read(liveOutboxProvider).waiting, isEmpty);

    final take = container.read(videosOfProvider(about)).single;
    expect(take.id, told.first.clientId);
  });

  test('the app was gone in the middle of it: it’s over, as long as what was kept', () async {
    await recorder().start(about);
    await until(() => told.length == 1);
    clock = clock.add(const Duration(seconds: 20));
    await recorder().pause();
    await until(() => told.length == 2);
    container.invalidate(videoRecorderProvider);
    await recorder().tidy();
    await until(() => told.length == 3);
    expect((told.last.videoMs, told.last.videoGoing, told.last.photo), (20000, false, null));
    expect(told.last.clientId, told.first.clientId);
    await recorder().tidy();
    expect(told, hasLength(3));

    // Nothing of it was kept yet: then there's no video.
    await recorder().start(about);
    await until(() => told.length == 4);
    container.invalidate(videoRecorderProvider);
    await recorder().tidy();
    await until(() => takenBack.isNotEmpty);
    expect(takenBack.single, told.last.clientId);
  });

  test('without sound from the middle on', () async {
    await recorder().start(about);
    clock = clock.add(const Duration(seconds: 10));
    await recorder().hear(on: false);
    expect(log, ['open video heard', 'film', 'cut', 'close', 'open video', 'film']);
    clock = clock.add(const Duration(seconds: 5));
    final done = await recorder().stop();
    expect([for (final piece in done) piece.heard], [true, false]);
  });

  test('nobody allows the microphone: it’s a silent one', () async {
    microphone.allowed = false;
    await recorder().start(about);
    expect(log.first, 'open video');
    expect((await recorder().stop()).single.heard, isFalse);
  });

  test('the recording of the sound alone waits for it, and goes on after it', () async {
    final sound = container.read(soundRecorderProvider.notifier);
    await sound.start(about);
    expect(microphone.isOpen, isTrue);
    await recorder().start(about);
    expect(microphone.isOpen, isFalse);
    await recorder().pause();
    expect(microphone.isOpen, isFalse);
    await recorder().stop();
    expect(microphone.isOpen, isTrue);
    await sound.stop();
  });

  test('behind another app it pauses, and says why', () async {
    await recorder().start(about);
    clock = clock.add(const Duration(seconds: 5));
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }
    await pumpEventQueue();
    for (var i = 0; i < 200 && now().done.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(now().phase, VideoPhase.paused);
    expect(now().problem, contains('you left the app'));
    expect(now().done, hasLength(1));
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }
  });

  test('a hot or a full phone: it doesn’t begin, and says why', () async {
    phone.now = const PhoneState(heat: 4, free: 30000000000);
    expect(await recorder().start(about), isFalse);
    expect(now().problem, contains('too hot'));
    expect(now().on, isFalse);
    phone.now = const PhoneState(heat: 0, free: 1000000);
    expect(await recorder().start(about), isFalse);
    expect(now().problem, contains('no room left'));
    expect(log, isEmpty);
  });

  test('a battery that gets hot is said, and it pauses before it’s too much', () async {
    PhoneState at(double celsius, {bool charging = false}) =>
        PhoneState(heat: 0, celsius: celsius, charging: charging, free: 30000000000);
    // Where a phone settles that films for an hour: nothing to say about it.
    phone.now = at(48);
    await recorder().start(about);
    expect(now().warm, isFalse);
    phone.now = at(49.6, charging: true);
    await recorder().look();
    expect((now().films, now().warm), (true, false));
    phone.now = at(52, charging: true);
    await recorder().look();
    expect((now().films, now().warm), (true, true));
    phone.now = at(51.5);
    await recorder().look();
    expect(now().warm, isTrue);
    phone.now = at(50.9);
    await recorder().look();
    expect((now().films, now().warm), (true, false));
    // The phone slows itself down: said too, but it goes on.
    phone.now = const PhoneState(heat: 3, celsius: 48, free: 30000000000);
    await recorder().look();
    expect((now().films, now().warm), (true, true));
    clock = clock.add(const Duration(minutes: 1));
    phone.now = at(55);
    await recorder().look();
    expect((now().phase, now().done.length), (VideoPhase.paused, 1));
    expect(now().problem, contains('55.0 °C'));
    expect(now().hot, isTrue);
    // Not at once again: it has to cool down first.
    phone.now = at(54);
    expect(await recorder().resume(), isFalse);
    expect(now().phase, VideoPhase.paused);
    phone.now = at(52.5);
    expect(await recorder().resume(), isTrue);
    expect((now().warm, now().hot), (true, false));
    expect(await recorder().stop(), hasLength(2));
  });

  testWidgets('the bar with what was added last counts along while it’s recorded', (tester) async {
    await loadLetters();
    await tester.runAsync(() => recorder().start(about));
    clock = clock.add(const Duration(minutes: 2, seconds: 19));
    await tester.runAsync(() => recorder().pause());
    await tester.runAsync(() => recorder().resume());
    await tester.runAsync(() => recorder().told);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: LastActionBar(
              session: LiveSessionDetail.fromJson({...sessionJson(mine: true), 'id': about.id}),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    recorder().length.value = 333000;
    await tester.pump();
    expect(find.textContaining('· 5:33'), findsOneWidget);
    await tester.runAsync(() => recorder().stop());
    await tester.runAsync(() => recorder().told);
    await settle();
    expect(find.textContaining('· 2:19'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('meanwhile the phone says what goes on, not that sound is recorded', () async {
    final sound = container.read(soundRecorderProvider.notifier);
    await sound.start(about);
    expect(microphone.says, 'Recording your sound');
    await recorder().start(about);
    expect(microphone.says, 'Recording a video');
    await recorder().pause();
    expect((microphone.awake, microphone.says), (true, 'Recording is paused'));
    await recorder().resume();
    expect(microphone.says, 'Recording a video');
    await recorder().stop();
    expect((microphone.isOpen, microphone.says), (true, 'Recording your sound'));
    await sound.stop();
  });

  testWidgets('a new piece every five minutes', (tester) async {
    await tester.runAsync(() => recorder().start(about));
    // The timer of the recorder is a real one there: the clock alone decides.
    clock = clock.add(const Duration(minutes: 5, seconds: 1));
    // The piece is really written meanwhile: that takes longer on a busy computer.
    await tester.runAsync(() async {
      for (var i = 0; i < 500 && (log.length < 4 || now().done.isEmpty); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await pumpEventQueue();
    });
    expect(log, ['open video heard', 'film', 'cut', 'film']);
    expect(now().films, isTrue);
    expect(now().done, hasLength(1));
    await tester.runAsync(() => recorder().stop());
  });

  testWidgets('sound or a video: who records the one isn’t offered the other', (tester) async {
    await loadLetters();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Stack(
              children: [
                const CameraPanel(sessionId: 'a', title: 'Tuesday page', top: 60),
                StageRecordButton(about: about, title: 'Tuesday page'),
              ],
            ),
          ),
        ),
      ),
    );
    // Files are really written meanwhile: that takes longer on a busy computer.
    Future<void> settle([Finder? until]) async {
      for (var i = 0; i < 14 || i < 150 && until != null && until.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final sound = container.read(soundRecorderProvider.notifier);
    await settle();
    await tester.tap(find.text('Video'));
    await settle();
    expect(find.bySemanticsLabel('Record a video'), findsOneWidget);
    unawaited(sound.start(about));
    await settle();
    expect(find.text('Video'), findsNothing);
    expect(find.bySemanticsLabel('Record a video'), findsNothing);
    expect(find.textContaining('Next photo in'), findsOneWidget);
    unawaited(sound.pause());
    await settle();
    expect(find.text('Video'), findsNothing);
    await shot(tester, 'sound-no-video');
    unawaited(sound.stop());
    await settle();
    expect(find.text('Record'), findsOneWidget);
    await tester.tap(find.text('Video'));
    await settle();
    await tester.tap(find.bySemanticsLabel('Record a video'));
    await settle(find.bySemanticsLabel('Stop the video'));
    // Still there, but resting: a tap says why.
    double shell() => tester
        .widget<AnimatedOpacity>(
          find.descendant(
            of: find.byType(StageRecordButton),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(shell(), lessThan(0.5));
    await tester.tap(find.byType(StageRecordButton));
    await settle();
    expect(find.textContaining('A video is being recorded'), findsOneWidget);
    expect(container.read(soundRecorderProvider).on, isFalse);
    await shot(tester, 'video-no-shell');
    await tester.tap(find.bySemanticsLabel('Stop the video'));
    await settle(find.text('Your video is kept on this phone.'));
    expect(shell(), 1);
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('photo or video, a pause in large, and the sound on or off', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await loadLetters();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: CameraPanel(sessionId: 'a', title: 'Tuesday page', top: 60),
          ),
        ),
      ),
    );
    // Files are really written meanwhile: that takes longer on a busy computer.
    Future<void> settle([Finder? until]) async {
      for (var i = 0; i < 14 || i < 150 && until != null && until.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(find.textContaining('Next photo in'), findsOneWidget);
    await tester.tap(find.text('Video'));
    await settle();
    expect(find.textContaining('Next photo in'), findsNothing);
    expect(find.text('With sound'), findsOneWidget);
    await shot(tester, 'video-ready');

    await tester.tap(find.bySemanticsLabel('Record a video'));
    await settle(find.bySemanticsLabel('Stop the video'));
    expect(now().films, isTrue);
    clock = clock.add(const Duration(minutes: 1, seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1:05'), findsOneWidget);
    phone.now = const PhoneState(heat: 0, celsius: 53, charging: true, free: 30000000000);
    await tester.runAsync(() => recorder().look());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Small, and out of the way; it shakes now and then.
    final warm = find.byTooltip('This phone is getting hot');
    expect(tester.getSize(warm).width, lessThanOrEqualTo(44));
    expect(find.descendant(of: warm, matching: find.text('53°')), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);
    await shot(tester, 'video-recording');
    // On a small phone it's over what the camera sees, at the right under it.
    tester.view.physicalSize = const Size(1080, 1500);
    await tester.pump(const Duration(seconds: 1));
    final panel = tester.getRect(find.byType(VideoSays));
    expect(tester.getCenter(warm).dx, greaterThan(panel.center.dx + panel.width / 4));
    expect(tester.getCenter(warm).dy, greaterThan(panel.center.dy));
    await shot(tester, 'video-warm-small');
    tester.view.physicalSize = const Size(1080, 2400);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(warm);
    await settle();
    expect(find.text('Unplug the charger, and keep it out of the sun.'), findsOneWidget);
    expect(find.text('53.0 °C'), findsOneWidget);
    expect(find.text('About 49 h 10 m of video'), findsOneWidget);
    await shot(tester, 'video-warm-sheet');
    await tester.tapAt(const Offset(180, 20));
    await settle();
    phone.now = const PhoneState(heat: 0, celsius: 40, free: 30000000000);
    // Nothing to choose in the middle of it.
    expect(find.text('Photo'), findsNothing);
    expect(now().films, isTrue);

    // Too hot: how hot, and from when on it can go on; also on a small phone.
    phone.now = const PhoneState(heat: 0, celsius: 55.4, free: 30000000000);
    unawaited(recorder().look());
    tester.view.physicalSize = const Size(1080, 1500);
    await settle(find.text('55.4 °C'));
    expect(find.text('Paused: too hot'), findsOneWidget);
    expect(find.textContaining('You can go on below 53 °C'), findsOneWidget);
    expect(
      tester.getRect(find.textContaining('You can go on below')).bottom,
      lessThan(tester.getRect(find.text('With sound')).top),
    );
    await shot(tester, 'video-too-hot');
    // Cool enough by its degrees, but the phone itself says no: then no degrees to wait for.
    phone.now = const PhoneState(heat: 4, celsius: 48, free: 30000000000);
    await tester.pump(const Duration(seconds: 5));
    await settle(find.text('48.0 °C'));
    expect(find.textContaining('You can go on below'), findsNothing);
    expect(find.textContaining('Let it cool down'), findsOneWidget);
    phone.now = const PhoneState(heat: 0, celsius: 41, free: 30000000000);
    await tester.pump(const Duration(seconds: 5));
    await settle(find.text('41.0 °C'));
    expect(find.text('Cool enough. Tap ▶ to go on.'), findsOneWidget);
    tester.view.physicalSize = const Size(1080, 2400);
    await tester.tap(find.byTooltip('Go on filming'));
    await settle(find.byTooltip('Pause'));

    await tester.tap(find.byTooltip('Pause'));
    await settle(find.text('Paused'));
    expect(find.text('Paused'), findsOneWidget);
    await shot(tester, 'video-paused');
    await tester.tap(find.byTooltip('Go on filming'));
    await settle(find.byTooltip('Pause'));
    await tester.tap(find.text('With sound'));
    await settle(find.text('Without sound'));
    expect(find.text('Without sound'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Stop the video'));
    await settle(find.text('Your video is kept on this phone.'));
    expect(find.text('Your video is kept on this phone.'), findsOneWidget);
    await tester.tap(find.text('Photo'));
    await settle();
    expect(find.textContaining('Next photo in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(log.last, 'close');
  });

  testWidgets('the pieces of a video are played as one', (tester) async {
    final players = VideoPlayerPlatform.instance = FakePlayers();
    await tester.runAsync(() async {
      final store = await container.read(videoStoreProvider.future);
      for (final (id, begins) in [('a', 0), ('b', 400000)]) {
        final raw = File('${folder.path}/raw')..writeAsBytesSync([1]);
        await store.take(
          VideoPiece(id: id, about: about, take: 't', began: begins, ms: 60000, heard: true),
          raw,
        );
      }
    });
    final pieces = await tester.runAsync(
      () async => (await container.read(videoStoreProvider.future)).load(),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: VideoWatchPage(VideoTake.all(pieces!).single),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(find.text('2:00'), findsOneWidget);
    expect(players.playing, 'a');
    // The first ends, and the next goes on by itself.
    players.ends('a');
    await settle();
    expect(players.playing, 'b');
    expect(find.text('1:00'), findsOneWidget);
    // To another place: that's in the first again.
    await tester.tapAt(tester.getTopLeft(find.byType(Slider)) + const Offset(150, 20));
    await settle();
    expect(players.playing, 'a');
    await tester.tap(find.byTooltip('Pause'));
    await settle();
    expect(players.playing, isNull);
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(players.open, isEmpty);
  });
}

class _Session extends Fake implements LiveSessionDetail {}
