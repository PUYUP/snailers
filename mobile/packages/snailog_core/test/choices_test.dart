import 'dart:io';

import 'package:dio/dio.dart' show Dio;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_api/api_v1.dart' show SnailogApiV1;
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/colour_sheet.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/sound/microphone.dart';
import 'package:snailog_core/src/features/sound/record_button.dart';
import 'package:snailog_core/src/features/sound/sound_store.dart';
import 'package:snailog_core/src/features/sound/sounds.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_sound.dart';
import 'support/shots.dart';

/// What can be done with what's chosen, and what there is to say: both beside the page.
void main() {
  setUpAll(loadLetters);

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('choices'));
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

  testWidgets('what is chosen has its buttons in place of the tools', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final mic = FakeMicrophone();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          snailogApiProvider.overrideWithValue(SnailogApiV1(Dio())),
          hasEverythingProvider.overrideWithValue(true),
          microphoneProvider.overrideWithValue(mic),
          soundStoreProvider.overrideWith((ref) async => MemorySoundStore()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const CanvasPage(),
        ),
      ),
    );
    Future<void> settle([int times = 4]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    for (var i = 0; i < 100 && find.text('Washi').evaluate().isEmpty; i++) {
      await settle(1);
    }
    // ignore: avoid_dynamic_calls
    final editor = (tester.state(find.byType(CanvasPage)) as dynamic).editorForTest as CanvasEditor;
    final dock = tester.getRect(find.text('Washi')).top - 100;

    // Nothing chosen: the tools.
    expect(find.text('Pens'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);

    editor.addSticker(allStickers.first, 1);
    await settle();
    await shot(tester, 'bar-one');
    expect(find.text('Pens'), findsNothing);
    expect(find.text('Join'), findsNothing);
    for (final name in ['Copy', 'Bin', 'Up', 'Down', 'Lock', 'Done']) {
      expect(tester.getRect(find.text(name)).top, greaterThan(dock), reason: name);
    }

    await tester.tap(find.text('Copy'));
    await settle();
    expect(editor.things.length, 2);
    editor.use(() => editor.choose(editor.things), keepChoice: true);
    await settle();
    await shot(tester, 'bar-more');
    await tester.tap(find.text('Join'));
    await settle();
    expect(find.text('Split'), findsOneWidget);
    expect(find.bySemanticsLabel('Ungroup'), findsOneWidget);
    await tester.tap(find.text('Lock'));
    await settle();
    expect(editor.allLocked, isTrue);
    expect(find.text('Locked'), findsOneWidget);
    expect(find.bySemanticsLabel('Unlock'), findsOneWidget);
    expect(find.textContaining('it stays where it is'), findsOneWidget);
    await shot(tester, 'bar-locked');
    await tester.tap(find.text('Locked'));
    await tester.pump();

    // Washi has the most of them, and they all fit.
    editor.use(() => editor.tool = Tool.washi, keepChoice: true);
    await settle();
    await shot(tester, 'bar-washi');
    expect(find.text('Ends').hitTestable(), findsOneWidget);
    expect(find.text('Done').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Done'));
    await settle();
    expect(editor.chosen, isEmpty);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Pens'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    // A word of help is beside the page too, for a moment, and gone when it's tapped.
    await tester.tap(find.text('Stickers'));
    await tester.pump();
    final help = find.text('Tap a sticker to stick it on.');
    expect(tester.getRect(help).bottom, lessThan(48 + 36));
    expect(find.text('Record sound').hitTestable(), findsNothing);
    await shot(tester, 'bar-help');
    await tester.tap(help);
    await tester.pump();
    expect(help, findsNothing);
    expect(find.text('Record sound').hitTestable(), findsOneWidget);

    // How a tool is set takes the place of the dock as well: the page stays in sight.
    final done = find.bySemanticsLabel('Done');
    await tester.tap(find.text('Shapes'));
    await tester.pump();
    await tester.drag(find.text('Circle'), const Offset(-60, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Circle'));
    await settle();
    final circle = editor.single!;
    final spot = tester.getTopLeft(find.text('Circle'));
    await tester.tap(find.text('Adjust'));
    await settle();
    await tester.tap(find.bySemanticsLabel('Blend from the middle'));
    await settle();
    await shot(tester, 'set-shape');
    final colours = find.byType(ColourRow);
    expect(colours, findsNWidgets(2));
    expect(find.text('Shapes'), findsNothing);
    final page = editor.toScreen(Offset(0, editor.book.page.height)).dy;
    expect(tester.getRect(colours.first).top, greaterThan(page));
    // Only its line, and filled again.
    await tester.tap(find.bySemanticsLabel('Fill/line'));
    await tester.pump();
    expect((editor.single! as Frame).filled, isNull);
    await tester.tap(find.bySemanticsLabel('Fill/line'));
    await tester.pump();
    expect((editor.single! as Frame).filled, isNotNull);
    // One colour: its row alone, and the buttons where they were.
    final tick = tester.getCenter(done);
    await tester.tap(find.bySemanticsLabel('One colour'));
    await settle();
    expect(colours, findsOneWidget);
    expect(tester.getCenter(done), tick);
    // The way out closes that first, and lets go after that.
    await tester.tap(done);
    await settle();
    expect(colours, findsNothing);
    expect(editor.single?.id, circle.id);
    // The drawer is where it was.
    expect(tester.getTopLeft(find.text('Circle')), spot);
    await tester.tap(done);
    await settle();
    expect(editor.chosen, isEmpty);

    for (final (tool, nib) in [
      (Tool.washi, null),
      (Tool.words, null),
      (Tool.pens, Nib.marker),
      (Tool.pens, Nib.stamp),
    ]) {
      editor.use(() {
        editor.tool = tool;
        if (nib != null) editor.nib = nib;
      });
      await settle(2);
      await tester.tap(find.text('Adjust').first);
      await settle();
      await shot(tester, 'set-${nib?.name ?? tool.name}');
      expect(tester.takeException(), isNull);
      expect(find.text('Pens'), findsNothing);
      await tester.tap(done);
      await settle(2);
      expect(find.text('Pens'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 3));

    // While the sound is recorded, the way to stop stays whatever is said.
    await tester.tap(find.byType(TableRecordButton));
    await settle();
    expect(mic.isOpen, isTrue);
    editor.tell('Peeled off. Move it, or drop it off the page.');
    await tester.pump();
    await shot(tester, 'bar-help-on');
    expect(find.byType(TableRecordButton).hitTestable(), findsOneWidget);
    expect(find.text('Peeled off. Move it, or drop it off the page.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Peeled off. Move it, or drop it off the page.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await settle();
  });
}
