import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/auth/application/auth_controller.dart';
import 'package:snailog_core/src/features/canvas/journal_stock.dart';
import 'package:snailog_core/src/features/kept/kept_collection.dart';
import 'package:snailog_core/src/features/sound/aac.dart';
import 'package:snailog_core/src/features/sound/course.dart';
import 'package:snailog_core/src/features/sound/replay.dart';
import 'package:snailog_core/src/features/sound/share/excerpts.dart';
import 'package:snailog_core/src/features/sound/share/my_shares.dart';
import 'package:snailog_core/src/features/sound/share/share_wish.dart';
import 'package:snailog_core/src/features/sound/share/sharing.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/features/sound/two/arrivals.dart' show soundFilesProvider;

import 'support/fake_shares.dart';
import 'support/fake_sound.dart';

class _In extends AuthController {
  @override
  Future<AuthStatus> build() async => AuthStatus.signedIn;
}

SoundPiece piece(String id, int began, int ms, {SoundAbout? about}) => SoundPiece(
  id: id,
  about: about ?? aboutLive('s'),
  began: began,
  ms: ms,
  levels: Uint8List.fromList([for (var i = 0; i < ms ~/ 500; i++) i % 200]),
);

SoundStep step(int at) => (at: at, name: 'at $at', what: '');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('excerpts', () {
    final sound = SoundOf(aboutLive('s'), [piece('a', 100000, 60000), piece('b', 300000, 8000)]);

    test('are what was heard before a photo, and a little after', () {
      final (one, two, short) = switch (excerptsOf(sound, [
        step(130000),
        step(101000),
        step(306000),
        step(250000),
      ])) {
        [final a, final b, final c] => (a, b, c),
        final other => throw StateError('$other'),
      };
      expect((one.began, one.ms), (120000, 15000));
      expect((two.began, two.ms), (100000, 15000)); // it begins with the recording
      expect((short.piece.id, short.began, short.ms), ('b', 300000, 8000));
    });

    test('of a page go on after what was done', () {
      final page = SoundOf(aboutPage('p'), [piece('a', 0, 60000, about: aboutPage('p'))]);
      final [one] = excerptsOf(page, [step(20000)]);
      expect((one.from, one.ms), (18000, 15000));
    });

    test('when nothing is known of what was done, are from all over it', () {
      final long = SoundOf(aboutLive('s'), [piece('a', 0, 600000), piece('b', 900000, 600000)]);
      final some = excerptsOf(long, const []);
      expect(some, hasLength(6));
      expect(some.map((one) => one.piece.id), ['a', 'a', 'a', 'b', 'b', 'b']);
      expect(some.every((one) => one.ms == 15000), isTrue);
      expect(excerptsOf(SoundOf(aboutLive('s'), [piece('a', 0, 4000)]), const []).single.ms, 4000);
    });

    test('of hundreds of steps a few are chosen, from the first to the last', () {
      final evening = SoundOf(aboutLive('s'), [piece('a', 0, 3600000)]);
      final all = excerptsOf(evening, [for (var i = 0; i < 300; i++) step(20000 + i * 11000)]);
      final some = suggested(all, evening.ms);
      expect(some, hasLength(8));
      expect((some.first, some.last), (0, 299));
      expect(suggested(all.take(5).toList(), evening.ms), hasLength(5));
    });

    test('that run into each other are heard once', () {
      final parts = partsOf(
        excerptsOf(sound, [step(135000), step(130000), step(306000), step(150000)]),
      );
      expect(
        [for (final part in parts) (part.began, part.ms, part.offset)],
        [(120000, 35000, 20000), (300000, 8000, 0)],
      );
      expect(lengthOf(parts), 43000);
      expect(parts.first.levels, piece('a', 0, 60000).levels.sublist(40, 110));
    });
  });

  testWidgets('parts of one file are heard from their place in it', (tester) async {
    final whole = piece('a', 0, 60000);
    final voice = FakeVoice();
    final replay = Replay(
      Course.excerpts([
        whole.part(10000, 5000, began: 700000),
        whole.part(30000, 5000, began: 900000),
      ]),
      voice: voice,
      address: (_) async => Uri.file('a.m4a'),
      on: tester,
    );
    addTearDown(replay.dispose);
    replay.play();
    await tester.pump();
    expect(voice.playing!.from, 10000);
    voice.at = 12000;
    await tester.pump(const Duration(milliseconds: 16));
    expect((replay.at, replay.time.millisecondsSinceEpoch), (2000, 702000));
    // The file goes on after it; what's heard doesn't.
    voice.at = 15010;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
    expect(voice.playing!.from, 30000);
    expect(replay.time.millisecondsSinceEpoch, 900000);
    voice.at = 35010;
    await tester.pump(const Duration(milliseconds: 16));
    expect((replay.playing, voice.playing), (false, null));
  });

  group('sharing', () {
    late Directory folder;
    late ShareServer server;
    late FileSoundStore store;
    late SoundPiece recorded;

    setUp(() async {
      folder = Directory.systemTemp.createTempSync('shares');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => folder.path,
      );
      server = ShareServer();
      store = FileSoundStore(() async => Directory('${folder.path}/store'));
      final about = aboutLive('s');
      final open = SoundPiece(id: 'a', about: about, began: 100000, open: true);
      final writer = await store.begin(open);
      await writer.add(adts(1000));
      await writer.close();
      recorded = (await store.seal(open))!;
    });
    tearDown(() => folder.deleteSync(recursive: true));

    ProviderContainer app() {
      final app = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(_In.new),
          tokenStorageProvider.overrideWithValue(_Tokens()),
          soundStoreProvider.overrideWith((ref) async => store),
          snailogApiProvider.overrideWithValue(server.api),
          soundFilesProvider.overrideWithValue(server.net),
          keptProvider.overrideWith(_NothingKept.new),
          journalStockProvider.overrideWith(_NoJournals.new),
        ],
      );
      addTearDown(app.dispose);
      return app;
    }

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(done(), isTrue);
    }

    List<SoundPiece> parts() => [recorded.part(3200, 6400), recorded.part(16000, 3200)];

    test('cuts them out into one file, and tells where each is and when it was', () async {
      server.seen.add('s');
      final phone = app();
      phone.listen(heardByProvider(aboutLive('s')), (_, _) {});
      await phone.read(sharingProvider.notifier).share(aboutLive('s'), parts());
      expect(phone.read(heardByProvider(aboutLive('s'))).others, isTrue);
      await until(() => phone.read(sharingProvider).isEmpty);
      final kept = server.shares['s']!;
      expect(kept['ms'], 9600);
      final file = File('${folder.path}/heard.m4a')..writeAsBytesSync(server.files.values.single);
      final bytes = file.readAsBytesSync();
      expect(
        [
          for (final frame in M4aFile.read(file)!.frames)
            ...bytes.skip(frame.start).take(frame.length),
        ],
        [
          for (var i = 100; i < 300; i++) ...payload(i),
          for (var i = 500; i < 600; i++) ...payload(i),
        ],
      );
      expect(phone.read(heardByProvider(aboutLive('s'))).others, isTrue);
      expect(await store.wishes(), isEmpty);
      expect(phone.read(mySharesProvider).value!.left, 1);

      await phone.read(sharingProvider.notifier).takeBack(aboutLive('s'));
      expect(phone.read(heardByProvider(aboutLive('s'))).others, isFalse);
      await until(() => phone.read(sharingProvider).isEmpty);
      expect(server.shares, isEmpty);
      expect(phone.read(heardByProvider(aboutLive('s'))).others, isFalse);
    });

    test('without a connection it’s kept, also when the recording is gone', () async {
      server
        ..offline = true
        ..seen.add('s');
      final phone = app();
      await phone.read(sharingProvider.notifier).share(aboutLive('s'), parts());
      await phone.read(sharingProvider.notifier).go();
      expect(phone.read(sharesUnsentProvider), 1);
      await store.remove('a');
      phone.dispose();

      // Opened again, with a connection.
      server.offline = false;
      final again = app();
      await again.read(sharingProvider.notifier).go();
      expect(again.read(sharingProvider), isEmpty);
      expect(server.shares['s']!['ms'], 9600);
      // What others hear is still known without one.
      server.offline = true;
      final later = app();
      await later.read(mySharesProvider.future);
      later.listen(heardByProvider(aboutLive('s')), (_, _) {});
      expect(later.read(heardByProvider(aboutLive('s'))).others, isTrue);
    });

    test('of a page that isn’t in the feed yet it waits, and is brought only once', () async {
      final phone = app();
      await phone.read(sharingProvider.notifier).share(aboutPage('p'), parts());
      await phone.read(sharingProvider.notifier).go();
      expect(phone.read(sharingProvider).single.held, ShareHold.notSeen);
      expect(phone.read(sharesUnsentProvider), 0); // it's not for lack of a connection
      server.seen.add('p');
      await phone.read(sharingProvider.notifier).go();
      expect(phone.read(sharingProvider), isEmpty);
      expect(server.brought, 1);
    });

    test('when the month is used up it says so, and what was shared can be changed', () async {
      server
        ..seen.addAll(['s', 'x'])
        ..counted.addAll(['x', 'y']);
      final phone = app();
      final sharing = phone.read(sharingProvider.notifier);
      await sharing.share(aboutLive('s'), parts());
      await sharing.go();
      expect(phone.read(sharingProvider).single.held, ShareHold.usedUp);
      final mine = (await phone.read(mySharesProvider.future))!;
      expect(
        (mine.left, mine.allows(aboutLive('s')), mine.allows(aboutLive('x'))),
        (0, false, true),
      );
      await sharing.share(aboutLive('x'), parts());
      await sharing.go();
      expect(server.shares.keys, ['x']);
      // Chosen otherwise: only the last choice counts.
      await sharing.takeBack(aboutLive('s'));
      await sharing.go();
      expect(phone.read(sharingProvider), isEmpty);
      expect(server.shares.keys, ['x']);
    });

    test('hundreds of them are all known', () async {
      server.limit = null;
      for (var i = 0; i < 450; i++) {
        server.put('live', 's$i');
      }
      final mine = (await app().read(mySharesProvider.future))!;
      expect((mine.all.length, mine.left, mine.by.containsKey(aboutLive('s0'))), (450, null, true));
      expect(
        MyShares.fromJson((jsonDecode(jsonEncode(mine.toJson())) as Map).cast()).all.length,
        450,
      );
    });
  });
}

class _Tokens extends TokenStorage {
  @override
  Future<AuthTokens?> read() async => null;
}

class _NothingKept extends KeptCollection {
  @override
  KeptNow build() => const KeptNow();
}

class _NoJournals extends JournalStocktaking {
  @override
  JournalStock? build() => null;
}
