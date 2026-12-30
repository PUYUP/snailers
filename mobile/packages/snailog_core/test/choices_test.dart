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

  test('how wide the line of a shape is, is kept; one from before is thin', () {
    const thin = Frame(
      id: 'a',
      pose: Pose(Offset(50, 50)),
      size: Size(30, 20),
      line: Color(0xFF84492A),
      filled: Color(0xFFFFE5A6),
    );
    expect(thin.toJson().containsKey('wide'), isFalse);
    expect((Thing.fromJson(thin.toJson())! as Frame).wide, Frame.thinLine);
    final thick = thin.coloured(wide: 2.4);
    final again = Thing.fromJson(thick.toJson())! as Frame;
    expect((again.wide, again.line, again.filled), (2.4, thin.line, thin.filled));
  });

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
    // A line around it: how wide, in what colour, and without the fill.
    Frame now() => editor.single! as Frame;
    final fill = now().filled;
    final way = tester.getCenter(done);
    expect(now().line, isNull);
    await tester.tap(find.bySemanticsLabel('Outline'));
    await settle();
    expect(tester.getCenter(done), way);
    await tester.tap(find.bySemanticsLabel('Thick'));
    await settle();
    expect(now().line, isNotNull);
    expect(now().wide, 2.4);
    expect(now().filled, fill);
    await tester.tap(find.bySemanticsLabel('Colour 3').first);
    await settle();
    await shot(tester, 'set-shape-line');
    final red = now().line;
    expect(red, isNot(const Color(0xFF2B211B)));
    expect(now().filled, fill);
    await tester.tap(find.text('Only the line'));
    await settle();
    expect((now().filled, now().line), (null, red));
    await shot(tester, 'set-shape-only');
    await tester.tap(find.bySemanticsLabel('Very thick'));
    await tester.pump();
    expect((now().filled, now().wide), (null, 4.0));
    await tester.tap(find.text('Fill and line'));
    await tester.pump();
    expect((now().filled, now().line), (fill, red));
    // The next one has it too, until there's none.
    expect((editor.frameEdge, editor.frameWide), (red, 4.0));
    await tester.tap(find.bySemanticsLabel('None'));
    await settle();
    expect((now().filled, now().line, editor.frameEdge), (fill, null, null));
    await tester.tap(find.bySemanticsLabel('Outline'));
    await settle();
    expect(find.bySemanticsLabel('Blend aslant'), findsOneWidget);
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

  testWidgets('what is chosen says how it is set, each time that is opened', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          snailogApiProvider.overrideWithValue(SnailogApiV1(Dio())),
          hasEverythingProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: const CanvasPage(),
        ),
      ),
    );
    Future<void> settle([int times = 3]) async {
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
    const green = Color(0xFF7FA06B);
    const last = Color(0xFF123456);
    final washi = allRolls[5].id;
    editor.use(() {
      editor.things = [
        const Frame(
          id: 'both',
          pose: Pose(Offset(30, 40)),
          size: Size(30, 20),
          filled: green,
          line: last,
          wide: 2.4,
        ),
        const Frame(id: 'fill', pose: Pose(Offset(30, 80)), size: Size(30, 20), filled: green),
        Tape(
          id: 'tape',
          roll: washi,
          width: 7,
          seed: 1,
          line: const [Offset(80, 40), Offset(140, 40)],
          ends: const (TapeEnd.ribbon, TapeEnd.straight),
        ),
        Ink.drawn('ink', const [
          Stroke(
            nib: Nib.marker,
            color: last,
            size: 1.8,
            points: [Offset(80, 100), Offset(120, 110)],
          ),
        ]),
      ];
    });
    await settle();

    Matcher on() => isSemantics(isSelected: true);
    Finder said(String label) => find.bySemanticsLabel(label).hitTestable();
    Future<void> open(String id, Tool tool) async {
      editor.use(() {
        editor
          ..tool = tool
          ..choose(editor.things.where((one) => one.id == id));
      }, keepChoice: true);
      await settle();
      await tester.tap(find.text('Adjust'));
      await settle();
    }

    Future<void> shut() async {
      await tester.tap(said('Done').first);
      await settle();
    }

    /// The one with a ring around it, in sight.
    void ringed(Color color) {
      final row = tester.widget<ColourRow>(find.byType(ColourRow).first);
      expect(row.chosen, color);
      final ring = find.byWidgetPredicate(
        (one) =>
            one is Container &&
            (one.decoration is BoxDecoration) &&
            ((one.decoration! as BoxDecoration).border as Border?)?.top.width == 3,
      );
      expect(ring.hitTestable(), findsWidgets);
    }

    // A shape with a line opens at its line, twice as well.
    for (var time = 0; time < 2; time++) {
      await open('both', Tool.frames);
      expect(tester.getSemantics(said('Outline')), on());
      expect(tester.getSemantics(said('Thick')), on());
      ringed(last);
      await shot(tester, 'now-line');
      await shut();
    }
    // One without, at its fill.
    await open('fill', Tool.frames);
    expect(said('Blend aslant'), findsOneWidget);
    ringed(green);
    await shot(tester, 'now-fill');
    await shut();

    // The strip's own width, ends and roll, not those of the next one.
    editor
      ..letGo()
      ..widenTape(30);
    await open('tape', Tool.washi);
    expect(editor.rollNow, washi);
    expect(tester.getSemantics(said('7 mm')), on());
    expect(tester.getSemantics(said('30 mm')), isNot(on()));
    expect(tester.getSemantics(find.bySemanticsLabel('Like a ribbon')), on());
    expect(tester.getSemantics(find.bySemanticsLabel('Straight')), on());
    expect(find.text('Bends'), findsNothing);
    await shot(tester, 'now-tape');
    await tester.tap(said('15 mm'));
    await settle();
    expect((editor.single! as Tape).width, 15);
    await shut();
    // Another roll for it: it stays chosen, and the roll that's tapped stays where it is.
    final rolls = find.byWidgetPredicate((one) => '${one.runtimeType}' == '_RollPick');
    final spot = tester.getCenter(rolls.at(2));
    await tester.tapAt(spot);
    await settle();
    final roll = (editor.single! as Tape).roll;
    expect(roll, isNot(washi));
    // ignore: avoid_dynamic_calls
    expect((tester.widget(rolls.at(2)) as dynamic).roll, roll);
    // ignore: avoid_dynamic_calls
    expect((tester.widget(rolls.at(2)) as dynamic).on, isTrue);
    expect(tester.getCenter(rolls.at(2)), spot);
    await shot(tester, 'now-roll');

    // And the line that was drawn.
    editor
      ..letGo()
      ..widenInk(0.6);
    await open('ink', Tool.pens);
    expect(tester.getSemantics(said('Thick')), on());
    ringed(last);
    await shot(tester, 'now-ink');
    await tester.tap(said('Medium'));
    await settle();
    expect((editor.single! as Ink).strokes.single.size, 1);
    expect(tester.getSemantics(said('Medium')), on());
    await shut();

    // A side of a shape is pulled, and the strip says how large it is.
    editor.use(
      () => editor.choose(editor.things.where((one) => one.id == 'both')),
      keepChoice: true,
    );
    await settle();
    expect(find.text('Pull a side to make it longer or wider.'), findsOneWidget);
    await shot(tester, 'side-hint');
    final low = editor.toScreen(editor.sides[2]);
    final far = editor.toScreen(editor.sides[2] + const Offset(0, 20));
    final pull = await tester.startGesture(low);
    await pull.moveTo(Offset.lerp(low, far, 0.5)!);
    await pull.moveTo(far);
    await settle();
    expect((editor.single! as Frame).size.height, closeTo(40, 0.01));
    expect(find.text('30 × 40 mm'), findsOneWidget);
    await shot(tester, 'side-pulled');
    await pull.up();
    await settle();
    expect(find.text('30 × 40 mm'), findsNothing);

    // Its corners have a panel of their own, and what it's taken by is out of the way.
    await shot(tester, 'corner-bar');
    await tester.tap(find.text('Rounding'));
    await settle();
    expect(find.text('Tap the corners to make round.'), findsOneWidget);
    expect(tester.getSemantics(said('A little round')), on());
    await tester.tap(said('Rounder'));
    await tester.tap(said('Bottom left'));
    await tester.tap(said('Bottom right'));
    await settle();
    expect(tester.getSemantics(said('Rounder')), on());
    expect(tester.getSemantics(said('Top left')), on());
    expect(tester.getSemantics(said('Bottom left')), isNot(on()));
    expect((editor.single! as Frame).square, 12);
    expect(editor.handles, isEmpty);
    await shot(tester, 'corners');
    await shut();
    expect(editor.chosen, {'both'});
    expect(editor.handles, hasLength(4));
    expect(find.text('Rounding'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle();
    handle.dispose();
  });
}
