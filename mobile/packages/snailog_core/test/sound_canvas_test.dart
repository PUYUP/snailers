import 'dart:io';

import 'package:dio/dio.dart' show Dio;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_api/api_v1.dart' show SnailogApiV1;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/record_button.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sound_voice.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_sound.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadLetters);

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('sounds'));
  tearDown(() async {
    // A page that was just left can still be on its way to its file.
    for (var i = 0; folder.existsSync(); i++) {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  testWidgets('each page has its own sound, and is played with it', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    late final Shelf shelf;
    await tester.runAsync(() async => shelf = await Shelf.open());
    final (mic, store, voice) = (FakeMicrophone(), MemorySoundStore(), FakeVoice());
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          snailogApiProvider.overrideWithValue(SnailogApiV1(Dio())),
          hasEverythingProvider.overrideWithValue(true),
          microphoneProvider.overrideWithValue(mic),
          soundStoreProvider.overrideWith((ref) async => store),
          soundVoiceProvider.overrideWithValue(() => voice),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: navigator,
          theme: AppTheme.light(),
          home: const Scaffold(body: Text('the shelf')),
        ),
      ),
    );
    Future<void> settle([int times = 6]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    /// So long is heard, in the time it takes.
    Future<void> hear(int frames) async {
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: frames * 32)));
      mic.hear(adts(frames));
      await tester.pump(const Duration(milliseconds: 210));
    }

    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const CanvasPage()));
    await settle();
    expect(find.text('Record'), findsOneWidget);
    await shot(tester, 'canvas-rec-idle');
    final first = shelf.page;
    await tester.tap(find.byType(TableRecordButton));
    await settle(2);
    expect(mic.isOpen, isTrue);
    final state = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    final editor = state.editorForTest as CanvasEditor;
    await hear(16);
    editor.addSticker(allStickers.first, 1);
    await hear(20);
    await settle(2);
    await shot(tester, 'canvas-rec-on');
    await tester.runAsync(() => editor.turn(1));
    await settle(2);
    final second = shelf.page;
    expect(second, isNot(first));
    await hear(16);
    editor.addSticker(allStickers[2], 1);
    await hear(16);

    // Leaving the journal ends it.
    navigator.currentState!.pop();
    await settle(10);
    expect(mic.isOpen, isFalse);
    expect(find.text('Your sound is kept on this phone.'), findsOneWidget);
    final sounds = SoundOf.all(store.pieces.values);
    expect([for (final one in sounds) one.about.id], [second, first]);
    expect(sounds.last.title, endsWith('Page 1'));
    expect(sounds.last.ms, 36 * 32);

    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).clearSnackBars();

    // Back in it, each page says how much there is of it.
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const CanvasPage()));
    await settle();
    expect(mic.isOpen, isFalse);
    expect(
      find.descendant(of: find.byType(TableRecordButton), matching: find.text('0:01')),
      findsOneWidget,
    );
    await shot(tester, 'canvas-rec-kept');
    navigator.currentState!.pop();
    await settle(10);

    // In the time it took: nothing yet, and then the sticker.
    openMakingOf(navigator.currentContext!, first).ignore();
    await settle(14);
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.text('Step 1 of 1'), findsOneWidget);
    expect(voice.playing!.id, sounds.last.pieces.single.id);
    voice.at = 900;
    await settle(2);
    await shot(tester, 'canvas-heard');
    expect(find.text('Stickers'), findsOneWidget);
    expect(find.text('The sound as it was'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close'));
    await settle();
    expect(voice.playing, isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(2);
  });
}
