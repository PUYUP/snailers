import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/sound/aac.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_recorder.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/features/sound/two/arrivals.dart';
import 'package:snailog_core/src/features/sound/two/far_phone.dart';
import 'package:snailog_core/src/features/sound/two/passing.dart';
import 'package:snailog_core/src/features/sound/two/room_log.dart';
import 'package:snailog_core/src/features/sound/two/second_phone.dart';

import 'support/fake_sound.dart';
import 'support/two_phones.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('which part belongs to what', () {
    final (one, two) = (aboutPage('one'), aboutPage('two'));
    List<(String, int, int)> cuts(RoomLog log, int began, int ms) => [
      for (final cut in log.cuts(began, ms)) (cut.of.about.id, cut.begin, cut.end),
    ];

    test('a page that’s turned begins another', () {
      final log = RoomLog(id: 'r')
        ..begin(one, '', 1000)
        ..begin(two, '', 5000)
        ..end(9000);
      expect(cuts(log, 2000, 10000), [('one', 0, 3000), ('two', 3000, 7000)]);
      expect(cuts(log, 6000, 1000), [('two', 0, 1000)]);
    });

    test('what was paused here isn’t kept, whatever the other phone heard', () {
      final log = RoomLog(id: 'r')
        ..begin(one, '', 0)
        ..pause(4000)
        ..begin(one, '', 8000)
        ..end(10000);
      expect(cuts(log, 0, 20000), [('one', 0, 4000), ('one', 8000, 10000)]);
      // Begun over there, in the pause: someone wanted that.
      expect(cuts(log, 5000, 1000), [('one', 0, 1000)]);
    });

    test('a page someone leafed past has none, and it’s the same after it was written down', () {
      final log = RoomLog(id: 'r')
        ..begin(one, 'One', 0)
        ..begin(two, 'Two', 5000)
        ..begin(one, 'One', 5200)
        ..end(9000);
      final again = RoomLog.fromJson(log.toJson());
      for (final it in [log, again]) {
        expect(cuts(it, 0, 9000), [('one', 0, 5000), ('one', 5200, 9000)]);
      }
      expect(again.title, 'One');
      expect(partId('00000000-0000-4000-8000-00000000abcd', 0), endsWith('abcd'));
      expect(partId('00000000-0000-4000-8000-00000000abcd', 3), endsWith('abce'));
    });
  });

  group('two phones', () {
    late Directory folder;
    late Hub hub;
    late Phone main, second;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('two');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => folder.path,
      );
      hub = Hub();
      Phone phone(String name, int behind) => Phone(
        hub,
        name,
        FileSoundStore(() async => Directory('${folder.path}/$name')),
        behind: Duration(milliseconds: behind),
      );
      // Neither has the right time.
      (main, second) = (phone('main', -2500), phone('second', 7000));
    });
    tearDown(() async {
      main.app.dispose();
      second.app.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      folder.deleteSync(recursive: true);
    });

    Future<void> until(bool Function() what, [String? why]) async {
      for (var i = 0; i < 400; i++) {
        if (what()) return;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      fail('never: $why');
    }

    SoundNow mainSound() => main.app.read(soundRecorderProvider);
    SecondNow secondNow() => second.app.read(secondPhoneProvider);
    SoundRecorder recorder() => main.app.read(soundRecorderProvider.notifier);

    /// So long is heard over there, in the time it takes.
    Future<void> hear(int frames) async {
      await Future<void>.delayed(Duration(milliseconds: frames * 32));
      second.mic.hear(adts(frames));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    Future<void> meet() async {
      await recorder().useOther(aboutPage('one'), title: 'One');
      await until(() => hub.room != null, 'it’s asked');
      await second.app.read(secondPhoneProvider.notifier).look();
      expect(secondNow().phase, SecondPhase.asked);
      expect(secondNow().room!.title, 'One');
      await second.app.read(secondPhoneProvider.notifier).join();
      expect(secondNow().phase, SecondPhase.on);
      await until(() => mainSound().far?.phase == FarPhase.listening, 'they meet');
    }

    Future<List<SoundPiece>> pieces(Phone phone) => phone.app.read(soundsProvider.future);

    test('one listens, and what it heard ends up beside the pages of the other', () async {
      expect(mainSound().phase, SoundPhase.idle);
      await meet();
      expect(main.mic.isOpen, isFalse);
      expect(second.mic.isOpen, isTrue);
      expect(mainSound().far!.battery, 82);
      expect(hub.room, isNull, reason: 'nobody else is asked');

      await hear(40);
      recorder().moveTo(aboutPage('two'), title: 'Two');
      await hear(40);
      await recorder().pause();
      await until(() => second.app.read(soundRecorderProvider).phase == SoundPhase.paused);
      await recorder().resume();
      await until(() => second.app.read(soundRecorderProvider).listens);
      await hear(30);
      final about = DateTime.now().millisecondsSinceEpoch + 2500;

      expect(await recorder().stop(), isEmpty);
      expect(recorder().comes, isTrue);
      expect(mainSound().phase, SoundPhase.idle);
      await until(() => secondNow().phase == SecondPhase.over, 'it hears that it’s over');
      await until(() => main.app.read(arrivalsProvider).isEmpty, 'it arrives');
      final here = SoundOf.all(await pieces(main));
      expect([for (final one in here) one.title], ['Two', 'One']);
      final (two, one) = (here[0], here[1]);
      expect(one.ms, closeTo(40 * 32, 130));
      expect(two.pieces.length, 2);
      expect(two.ms, closeTo(70 * 32, 130));
      expect(two.pieces.last.ended, closeTo(about, 400), reason: 'by the clock of the main phone');
      expect(one.pieces.single.ended, closeTo(two.pieces.first.began, 40));
      for (final piece in [...one.pieces, ...two.pieces]) {
        final file = await main.store.file(piece.id);
        final sound = M4aFile.read(file!)!;
        expect(sound.kind.lasting(sound.frames.length), piece.ms);
        expect(await file.length(), piece.bytes);
      }

      // Nothing of it stays anywhere else.
      await until(() => second.app.read(passingPiecesProvider).isEmpty, 'it’s let go');
      expect(hub.files, isEmpty);
      expect(await second.store.load(), isEmpty);
      expect(await main.store.rooms(), isEmpty);
    });

    test('without a connection it goes on, and hears of the end later', () async {
      await meet();
      await hear(20);
      hub.cut('second');
      await until(() => mainSound().far!.phase == FarPhase.silent);
      expect(mainSound().phase, SoundPhase.recording);
      expect(secondNow().linked, isFalse);
      await hear(30);
      await recorder().stop();
      await hear(40); // it doesn't know better
      expect(second.mic.isOpen, isTrue);
      expect(main.app.read(arrivalsProvider).single.title, 'One');

      hub.offline.clear();
      await until(() => secondNow().phase == SecondPhase.over);
      await until(() => main.app.read(arrivalsProvider).isEmpty);
      final sound = SoundOf.all(await pieces(main)).single;
      expect(sound.ms, closeTo(50 * 32, 200), reason: 'not what came after the end');
    });

    test('no internet when it’s over: it’s kept, counted, and sent later', () async {
      await meet();
      await hear(20);
      hub.cut('second');
      await second.app.read(secondPhoneProvider.notifier).stop();
      expect(secondNow().phase, SecondPhase.over);
      await until(() => second.app.read(passingProvider).stuck);
      expect(second.app.read(passingUnsentProvider), 1);
      hub.offline.clear();
      await second.app.read(passingProvider.notifier).go();
      expect(second.app.read(passingUnsentProvider), 0);
      // The main phone still thinks it's being recorded: it's told, and that ends it there.
      await until(() => !mainSound().on);
      await until(() => main.app.read(arrivalsProvider).isEmpty);
      expect((await pieces(main)).single.about, aboutPage('one'));
    });

    test('stopped over there, it’s over here', () async {
      await meet();
      await hear(20);
      await second.app.read(secondPhoneProvider.notifier).pause();
      await until(() => mainSound().phase == SoundPhase.paused);
      await second.app.read(secondPhoneProvider.notifier).resume();
      await until(() => mainSound().phase == SoundPhase.recording);
      await second.app.read(secondPhoneProvider.notifier).stop();
      await until(() => !mainSound().on);
      expect(recorder().comes, isTrue);
      await until(() => main.app.read(arrivalsProvider).isEmpty);
      expect(await pieces(main), isNotEmpty);
    });

    test('nobody came: this phone listens itself', () async {
      await recorder().start(aboutPage('one'), title: 'One');
      await recorder().useOther(aboutPage('one'), title: 'One');
      expect(main.mic.isOpen, isFalse);
      await until(() => hub.room != null);
      expect(await recorder().useThis(), isTrue);
      expect(main.mic.isOpen, isTrue);
      expect(mainSound().far, isNull);
      await recorder().stop();
      expect(recorder().comes, isFalse);
      expect(main.app.read(arrivalsProvider), isEmpty);
      expect(await main.store.rooms(), isEmpty);
      expect(hub.room, isNull);
    });

    test('a third phone isn’t needed', () async {
      await recorder().useOther(aboutPage('one'), title: 'One');
      await until(() => hub.room != null);
      final third = Phone(hub, 'third', FileSoundStore(() async => Directory('${folder.path}/3')));
      addTearDown(third.app.dispose);
      for (final phone in [second, third]) {
        await phone.app.read(secondPhoneProvider.notifier).look();
        expect(phone.app.read(secondPhoneProvider).phase, SecondPhase.asked);
      }
      await second.app.read(secondPhoneProvider.notifier).join();
      await until(() => mainSound().far?.phase == FarPhase.listening);
      await third.app.read(secondPhoneProvider.notifier).join();
      await until(() => third.app.read(secondPhoneProvider).problem != null);
      expect(third.mic.isOpen, isFalse);
      expect(second.mic.isOpen, isTrue);
      await recorder().stop();
      await until(() => secondNow().phase == SecondPhase.over);
      expect(secondNow().heard, isFalse);
      await until(() => main.app.read(arrivalsProvider).isEmpty, 'there’s nothing to wait for');
    });

    test('the main phone was gone in the middle: it gets it when it’s back', () async {
      await meet();
      await hear(30);
      main.app.dispose();
      main = Phone(hub, 'main', main.store);
      await main.app.read(arrivalsProvider.notifier).start();
      expect(main.app.read(arrivalsProvider), hasLength(1));
      await until(() => secondNow().phase == SecondPhase.over);
      await until(() => main.app.read(arrivalsProvider).isEmpty);
      expect((await pieces(main)).single.about, aboutPage('one'));
    });

    test('never fetched, it stays with the phone that recorded it', () async {
      await meet();
      await hear(20);
      hub.cut('main');
      await second.app.read(secondPhoneProvider.notifier).stop();
      await until(() => second.app.read(passingUnsentProvider) == 0);
      hub.handovers.clear(); // a month later
      await second.app.read(passingProvider.notifier).go();
      final own = (await pieces(second)).single;
      expect(own.about.kind, SoundKind.left);
      expect(await second.store.file(own.id), isNotNull);
      expect(second.app.read(passingPiecesProvider), isEmpty);
    });

    test('who doesn’t want to isn’t asked again', () async {
      await recorder().useOther(aboutPage('one'));
      await until(() => hub.room != null);
      final phone = second.app.read(secondPhoneProvider.notifier);
      await phone.look();
      phone.leave();
      await phone.look(asked: true);
      expect(secondNow().phase, SecondPhase.none);
      // Nor does the main phone ask itself.
      await main.app.read(secondPhoneProvider.notifier).look(asked: true);
      expect(main.app.read(secondPhoneProvider).phase, SecondPhase.none);
      await recorder().stop();
    });
  });
}
