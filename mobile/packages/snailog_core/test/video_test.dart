import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/features/live/presentation/live_maker.dart' show CameraPanel;
import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_recorder.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart' show soundStoreProvider;
import 'package:snailog_core/src/features/video/stage_camera.dart';
import 'package:snailog_core/src/features/video/video_controls.dart' show videoIsThereProvider;
import 'package:snailog_core/src/features/video/video_recorder.dart';
import 'package:snailog_core/src/features/video/video_store.dart';

import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_sound.dart';
import 'support/shots.dart';

class _Lens implements Lens {
  _Lens(this.log, this.folder, {required this.heard});

  final List<String> log;
  final Directory folder;
  @override
  final bool heard;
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

class _Phone extends Phone {
  PhoneState now = const PhoneState(heat: 0, free: 30000000000);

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

  setUp(() {
    folder = Directory.systemTemp.createTempSync('video');
    log = [];
    phone = _Phone();
    microphone = FakeMicrophone();
    clock = DateTime(2026, 12, 30, 9);
    container = ProviderContainer(
      overrides: [
        openLensProvider.overrideWithValue(({required heard}) async {
          log.add(heard ? 'open heard' : 'open');
          return _Lens(log, folder, heard: heard);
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
    expect(log, ['open heard', 'film']);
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
      ..listen(heard: true)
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

  test('without sound from the middle on', () async {
    await recorder().start(about);
    clock = clock.add(const Duration(seconds: 10));
    await recorder().hear(on: false);
    expect(log, ['open heard', 'film', 'cut', 'close', 'open', 'film']);
    clock = clock.add(const Duration(seconds: 5));
    final done = await recorder().stop();
    expect([for (final piece in done) piece.heard], [true, false]);
  });

  test('nobody allows the microphone: it’s a silent one', () async {
    microphone.allowed = false;
    await recorder().start(about);
    expect(log.first, 'open');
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
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(now().phase, VideoPhase.paused);
    expect(now().problem, contains('you left the app'));
    expect(now().done, hasLength(1));
    for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }
  });

  test('a hot or a full phone: it doesn’t begin, and says why', () async {
    phone.now = const PhoneState(heat: 3, free: 30000000000);
    expect(await recorder().start(about), isFalse);
    expect(now().problem, contains('too hot'));
    expect(now().on, isFalse);
    phone.now = const PhoneState(heat: 0, free: 1000000);
    expect(await recorder().start(about), isFalse);
    expect(now().problem, contains('no room left'));
    expect(log, isEmpty);
  });

  testWidgets('a new piece every five minutes', (tester) async {
    await tester.runAsync(() => recorder().start(about));
    // The timer of the recorder is a real one there: the clock alone decides.
    clock = clock.add(const Duration(minutes: 5, seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1300)));
    expect(log, ['open heard', 'film', 'cut', 'film']);
    expect(now().films, isTrue);
    expect(now().done, hasLength(1));
    await tester.runAsync(() => recorder().stop());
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
    Future<void> settle() async {
      for (var i = 0; i < 14; i++) {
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
    await settle();
    expect(now().films, isTrue);
    clock = clock.add(const Duration(minutes: 1, seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1:05'), findsOneWidget);
    await shot(tester, 'video-recording');
    // Not in the middle of it.
    await tester.tap(find.text('Photo'));
    await settle();
    expect(now().films, isTrue);

    await tester.tap(find.byTooltip('Pause'));
    await settle();
    expect(find.text('Paused'), findsOneWidget);
    await shot(tester, 'video-paused');
    await tester.tap(find.byTooltip('Go on filming'));
    await settle();
    await tester.tap(find.text('With sound'));
    await settle();
    expect(find.text('Without sound'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Stop the video'));
    await settle();
    expect(find.text('Your video is kept on this phone.'), findsOneWidget);
    await tester.tap(find.text('Photo'));
    await settle();
    expect(find.textContaining('Next photo in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(log.last, 'close');
  });
}
