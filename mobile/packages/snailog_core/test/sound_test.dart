import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/sound/aac.dart';
import 'package:snailog_core/src/features/sound/course.dart';
import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/replay.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_recorder.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/features/sound/sound_voice.dart';

import 'support/fake_sound.dart';

void main() {
  group('the sound itself', () {
    test('is cut into frames however it comes in', () {
      final whole = adts(5);
      for (final size in [1, 6, 7, 40, 1000]) {
        final cutter = AdtsCutter();
        final frames = <Uint8List>[];
        for (var at = 0; at < whole.length; at += size) {
          frames.addAll(
            cutter.add(
              Uint8List.sublistView(whole, at, at + size > whole.length ? whole.length : at + size),
            ),
          );
        }
        expect(frames, hasLength(5), reason: 'by $size');
        expect(cutter.kind, const AacKind(rate: 32000));
        expect([for (final frame in frames) ...frame], whole);
      }
    });

    test('becomes an m4a with the same frames, and a part of it too', () async {
      final folder = Directory.systemTemp.createTempSync('sound');
      addTearDown(() => folder.deleteSync(recursive: true));
      final raw = File('${folder.path}/a.aac')
        // Cut off halfway a frame, as when the phone gave up.
        ..writeAsBytesSync([...adts(100), ...adts(1).take(20)]);
      final whole = File('${folder.path}/a.m4a');
      final size = await m4aOf(raw, whole);
      expect(size, (ms: 3200, bytes: whole.lengthSync()));
      List<int> heard(File file) {
        final bytes = file.readAsBytesSync();
        return [
          for (final frame in M4aFile.read(file)!.frames)
            ...bytes.skip(frame.start).take(frame.length),
        ];
      }

      final frames = [for (var i = 0; i < 100; i++) ...payload(i)];
      expect(heard(whole), frames);
      final part = File('${folder.path}/b.m4a');
      expect((await partOf(whole, part, begin: 960, end: 1920))!.ms, 960);
      expect(heard(part), [for (var i = 30; i < 60; i++) ...payload(i)]);
      final both = File('${folder.path}/c.m4a');
      expect((await joined([whole, part], both))!.ms, 4160);
      expect(heard(both), [...frames, ...heard(part)]);
      expect(await partOf(whole, part, begin: 9000, end: 9500), isNull);
      expect(await m4aOf(File('${folder.path}/none.aac'), part), isNull);
    });
  });

  group('recording', () {
    late FakeMicrophone mic;
    late MemorySoundStore store;
    late ProviderContainer container;
    late DateTime now;
    SoundRecorder recorder() => container.read(soundRecorderProvider.notifier);
    SoundNow state() => container.read(soundRecorderProvider);

    setUp(() {
      now = DateTime(2026, 12, 29, 9);
      SoundRecorder.clock = () => now;
      mic = FakeMicrophone();
      store = MemorySoundStore();
      container = ProviderContainer(
        overrides: [
          microphoneProvider.overrideWithValue(mic),
          soundStoreProvider.overrideWith((ref) async => store),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(() => SoundRecorder.clock = DateTime.now);
    });

    /// So many frames are heard, in the time that takes.
    Future<void> hear(int frames, {int late = 0}) async {
      now = now.add(Duration(milliseconds: frames * 32 + late));
      mic.hear(adts(frames));
      await pumpEventQueue();
    }

    test('writes what it hears, and says when that was', () async {
      expect(await recorder().start(aboutLive('l'), title: 'Rain'), isTrue);
      expect(state().listens, isTrue);
      expect(mic.awake, isTrue);
      final began = now.millisecondsSinceEpoch;
      await hear(50);
      await hear(50);
      expect(recorder().heard.value, 3200);
      final done = await recorder().stop();
      expect(mic.awake, isFalse);
      expect(state().on, isFalse);
      final piece = done.single.pieces.single;
      expect((piece.began, piece.ms, piece.title, piece.open), (began, 3200, 'Rain', false));
      expect(await container.read(soundsProvider.future), hasLength(1));
    });

    test('a pause ends a piece, and going on begins another', () async {
      await recorder().start(aboutLive('l'));
      await hear(100);
      await recorder().pause();
      expect(state().phase, SoundPhase.paused);
      expect(mic.isOpen, isFalse);
      now = now.add(const Duration(minutes: 5));
      expect(await recorder().resume(), isTrue);
      await hear(100);
      expect(recorder().heard.value, 6400);
      final pieces = (await recorder().stop()).single.pieces;
      expect(pieces, hasLength(2));
      expect(pieces.last.began - pieces.first.ended, 300000);
    });

    test('turning the page goes on without a gap, in a piece of the next page', () async {
      await recorder().start(aboutPage('a'), title: 'one');
      await hear(100);
      recorder().moveTo(aboutPage('b'), title: 'two');
      await hear(50);
      final done = await recorder().stop();
      expect([for (final one in done) one.title], ['two', 'one']);
      expect(done.first.pieces.single.began, done.last.pieces.single.ended);
    });

    test('what was never heard is no sound, and what follows is not too early', () async {
      await recorder().start(aboutLive('l'));
      await hear(100);
      await hear(10, late: 60000); // a call
      await hear(40);
      final pieces = (await recorder().stop()).single.pieces;
      expect(pieces, hasLength(2));
      expect(pieces.last.began - pieces.first.ended, 60000);
      expect(pieces.last.ms, 1600);
    });

    test('what only came late is still one piece', () async {
      await recorder().start(aboutLive('l'));
      await hear(100);
      now = now.add(const Duration(seconds: 3)); // the app was held up
      mic.hear(adts(10));
      mic.hear(adts(84));
      await pumpEventQueue();
      final pieces = (await recorder().stop()).single.pieces;
      expect(pieces.single.ms, 194 * 32);
    });

    test('not allowed: it says so, and records nothing', () async {
      mic.allowed = false;
      expect(await recorder().start(aboutLive('l')), isFalse);
      expect(state().problem, contains('Allow the microphone'));
      expect(state().on, isFalse);
    });

    test('taken away by the phone: it pauses, and what was heard stays', () async {
      await recorder().start(aboutLive('l'));
      await hear(100);
      await mic.close();
      await pumpEventQueue();
      expect(state().phase, SoundPhase.paused);
      expect(state().problem, isNotNull);
      expect((await recorder().stop()).single.ms, 3200);
    });

    test('someone dictates a note: it makes way, and comes back', () async {
      await recorder().start(aboutLive('l'));
      await hear(100);
      await recorder().makeWay();
      expect(mic.isOpen, isFalse);
      expect((state().listens, state().waits), (true, true));
      // Meanwhile it doesn't grow on the timeline.
      final ended = recorder().goingOn(aboutLive('l')).single.ended;
      expect(ended, isNotNull);
      now = now.add(const Duration(seconds: 20));
      expect(recorder().goingOn(aboutLive('l')).single.ended, ended);
      await recorder().comeBack();
      expect(state().waits, isFalse);
      expect(recorder().goingOn(aboutLive('l')).last.ended, isNull);
      await hear(100);
      expect((await recorder().stop()).single.pieces, hasLength(2));
    });

    test('nothing heard is nothing kept', () async {
      await recorder().start(aboutLive('l'));
      expect(await recorder().stop(), isEmpty);
      expect(store.pieces, isEmpty);
    });

    test('of when the app was gone in the middle, everything but the end is there', () async {
      final folder = Directory.systemTemp.createTempSync('sound');
      addTearDown(() => folder.deleteSync(recursive: true));
      final files = FileSoundStore(() async => folder);
      final piece = SoundPiece(id: 'p', about: aboutLive('l'), began: 1000, open: true);
      final writer = await files.begin(piece);
      await writer.add(adts(200));
      await writer.close(); // the phone gives up: nothing says it's complete
      final again = ProviderContainer(
        overrides: [
          soundStoreProvider.overrideWith((ref) async => FileSoundStore(() async => folder)),
        ],
      );
      addTearDown(again.dispose);
      final kept = (await again.read(soundsProvider.future)).single;
      expect((kept.ms, kept.open), (6400, false));
      expect(File('${folder.path}/p.aac').existsSync(), isFalse);
      expect(await files.file('p'), isNotNull);
      await files.erase();
      expect(folder.existsSync(), isFalse);
      folder.createSync();
    });
  });

  group('an evening to go through', () {
    SoundPiece piece(int began, int ms, {String id = 'p', int level = 100}) => SoundPiece(
      id: id,
      about: aboutLive('l'),
      began: began,
      ms: ms,
      levels: Uint8List.fromList(List.filled(ms ~/ 500, level)),
    );

    test('takes as long as it took where there is sound, and doesn’t wait where there isn’t', () {
      final course = Course(
        pieces: [
          piece(100000, 20000),
          piece(200000, 10000, id: 'q'),
        ],
        moments: [90000, 90200, 110000, 130000],
        steps: const [90000, 110000, 205000],
      );
      // 200 as they were, 700 of nothing, the sound, 700 and 700 of nothing, the sound.
      expect(course.ms, 200 + 700 + 20000 + 700 + 700 + 10000);
      expect(course.timeAt(100), 90100);
      expect(course.timeAt(900 + 5000), 105000);
      expect(course.positionOf(105000), 5900);
      expect(course.timeAt(course.ms), 210000);
      expect(course.soundAt(100), isNull);
      expect(course.soundAt(5900)!.from, 5000);
      expect(course.soundAt(course.ms - 1)!.piece.id, 'q');
      expect(course.stepAt(0), 0);
      expect(course.stepAt(course.positionOf(110000)), 1);
      for (var at = 0; at < course.ms; at += 37) {
        expect(course.timeAt(at + 37), greaterThanOrEqualTo(course.timeAt(at)));
      }
      final wave = course.wave(100);
      expect(wave.first, 0);
      expect(wave[30], greaterThan(0));
    });

    test('two that heard the same are heard once', () {
      final course = Course(
        pieces: [
          piece(0, 10000),
          piece(4000, 10000, id: 'q'),
        ],
      );
      expect(course.ms, 14000);
      expect(course.soundAt(12000)!.from, 8000);
    });

    test('with nothing in it, it is nothing', () {
      final course = Course(pieces: const []);
      expect((course.ms, course.timeAt(5), course.positionOf(5), course.stepAt(0)), (0, 0, 0, -1));
      expect(course.soundAt(0), isNull);
    });

    testWidgets('the sound leads, the picture follows, and at other speeds it is told', (
      tester,
    ) async {
      final voice = FakeVoice();
      final replay = Replay(
        Course(pieces: [piece(0, 10000)], moments: const [10700], steps: const [0, 5000]),
        voice: voice,
        address: (_) async => Uri.file('a.m4a'),
        on: tester,
      );
      addTearDown(replay.dispose);
      replay.play();
      await tester.pump();
      expect(voice.playing, (id: 'p', from: 0, speed: 1.0));
      expect(replay.heard, Heard.asItWas);
      voice.at = 2500;
      await tester.pump(const Duration(milliseconds: 16));
      expect(replay.at, 2500);
      voice.at = 2400; // told late: never back
      await tester.pump(const Duration(milliseconds: 16));
      expect(replay.at, 2500);
      replay.go(0.5);
      expect(voice.speed, 0.5);
      expect(replay.heard, Heard.slower);
      replay.go(4);
      await tester.pump(const Duration(milliseconds: 16));
      expect(voice.playing, isNull);
      expect(replay.heard, Heard.tooFast);
      await tester.pump(const Duration(milliseconds: 500));
      expect(replay.at, closeTo(4500, 100));
      replay.go(1);
      await tester.pump();
      expect(voice.playing!.from, closeTo(4500, 100));
      replay.seek(1000, holds: true);
      expect(voice.playing, isNull);
      replay.seek(1000);
      await tester.pump();
      expect(voice.playing!.from, 1000);
      replay.step(1);
      await tester.pump();
      expect(voice.playing!.from, 5000);
      voice
        ..at = 10000
        ..isOver = true;
      await tester.pump(const Duration(milliseconds: 16));
      expect(replay.heard, Heard.nothing);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 900));
      expect(replay.playing, isFalse);
      expect(replay.isOver, isTrue);
    });

    testWidgets('a sound that can’t be had is told, and the rest goes on', (tester) async {
      final voice = FakeVoice();
      final replay = Replay(
        Course(pieces: [piece(0, 5000)]),
        voice: voice,
        address: (_) async => null,
        on: tester,
      );
      addTearDown(replay.dispose);
      replay.play();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(replay.heard, Heard.missing);
      await tester.pump(const Duration(seconds: 1));
      expect(replay.at, greaterThan(800));
      replay.pause();
    });

    test('a quiet pen is made louder, a loud room isn’t', () {
      expect(PhoneVoice.gainFor(piece(0, 60000, level: 20)), 20);
      expect(PhoneVoice.gainFor(piece(0, 60000, level: 250)), 0);
      expect(PhoneMicrophone.loudness(-160), 0);
      expect(PhoneMicrophone.loudness(0), closeTo(1, 0.01));
    });
  });
}
