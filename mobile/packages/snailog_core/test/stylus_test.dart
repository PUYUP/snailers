import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/page_painter.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// What a pen can do that a finger can't: a button on its side, pressing, lying down, and
/// being near without touching.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('stylus'));
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  const pen = PointerDeviceKind.stylus;

  group('on the page', () {
    late CanvasEditor editor;
    setUp(() async {
      editor = CanvasEditor(await Shelf.open(folder), pro: true)..roomIs(const Size(360, 440));
      await editor.load();
      editor.use(() => editor.tool = Tool.pens);
    });
    tearDown(() async {
      await editor.save();
      editor.dispose();
      await editor.shelf.keeping;
    });

    List<Stroke> lines() => [
      for (final thing in editor.things)
        if (thing is Ink) ...thing.strokes,
    ];

    var clock = Duration.zero;
    void draw(
      double y, {
      double tilt = 0,
      double pressure = 0.5,
      bool button = false,
      bool Function(int step)? held,
      PointerDeviceKind kind = pen,
    }) {
      clock += const Duration(seconds: 2);
      editor.down(1, Offset(80, y), clock, kind, pressure, tilt: tilt, button: button);
      for (var i = 1; i <= 16; i++) {
        editor.move(
          1,
          Offset(80.0 + i * 10, y),
          pressure,
          tilt: tilt,
          button: held?.call(i) ?? button,
        );
      }
      editor.up(1, Offset(240, y), clock + const Duration(milliseconds: 500));
    }

    test('its button rubs out as long as it’s held', () {
      draw(120);
      expect(lines(), hasLength(1));
      draw(120, button: true);
      expect(lines(), isEmpty);
      expect(editor.erasing, isFalse);
      draw(120);
      expect(lines(), hasLength(1));
    });

    test('pressed or let go on the way, it changes from there', () {
      draw(120);
      // Starts to write below it, and has the button held in the middle: nothing's rubbed there.
      draw(200, held: (step) => step > 5 && step < 9);
      expect(lines(), hasLength(3));
      final [_, first, second] = lines();
      expect(first.points.length, lessThan(second.points.length));
      expect(editor.busy, isFalse);
      // Each is taken back by itself.
      editor.undo();
      expect(lines(), hasLength(2));
    });

    test('a pencil laid down shades, one held upright writes', () {
      draw(120, tilt: 0.7);
      final [line] = lines();
      expect((line.flat, line.size), (0, editor.nibSize));
      expect(line.toJson().containsKey('flat'), isFalse);
      draw(200, tilt: 1.3);
      final shade = lines().last;
      expect(shade.flat, greaterThan(0.7));
      expect(shade.width, greaterThan(line.width * 4));
      final again = Stroke.fromJson(shade.toJson());
      expect(again.flat, closeTo(shade.flat, 0.01));
      expect(again.toJson(), shade.toJson());
      for (final copy in [
        shade.coloured(Colors.blue),
        shade.upTo(4),
        shade.shifted(const Offset(1, 1)),
      ]) {
        expect(copy.flat, shade.flat);
      }
      // Other pens don't have a side.
      editor.use(() => editor.nib = Nib.pen);
      draw(260, tilt: 1.3);
      expect((lines().last.flat, lines().last.size), (0, editor.nibSize));
    });

    test('resting at the end of a line that’s nearly straight makes it straight', () async {
      Future<Stroke> rested(List<Offset> way, {bool rest = true, Offset? on}) async {
        clock += const Duration(seconds: 2);
        editor.down(1, way.first, clock, PointerDeviceKind.touch, 1);
        for (final at in way.skip(1)) {
          editor.move(1, at, 1);
        }
        if (rest) await Future<void>.delayed(const Duration(milliseconds: 620));
        if (on != null) editor.move(1, on, 1);
        editor.up(1, on ?? way.last, clock + const Duration(seconds: 1));
        return lines().last;
      }

      double off(Stroke stroke) {
        final (from, to) = (stroke.points.first, stroke.points.last);
        final way = to - from;
        return [
          for (final point in stroke.points)
            ((point - from).dx * way.dy - (point - from).dy * way.dx).abs() / way.distance,
        ].reduce(math.max);
      }

      List<Offset> shaky(double high, {double slope = 0.4}) => [
        for (var i = 0; i <= 40; i++)
          Offset(80 + i * 4.0, 120 + i * 4 * slope + math.sin(i / 3) * high),
      ];
      expect(off(await rested(shaky(3), rest: false)), greaterThan(0.5));
      expect(off(await rested(shaky(3))), lessThan(0.001));
      // Not what's meant to be a wave, nor a loop.
      expect(off(await rested(shaky(16))), greaterThan(2));
      final back = shaky(1);
      expect((await rested([...back, ...back.reversed.take(30)])).points.length, greaterThan(60));

      // The end still goes along with the finger, and is level when that's nearly so.
      final level = await rested(shaky(2, slope: 0.01), on: const Offset(290, 122));
      expect(level.points.last.dy, closeTo(level.points.first.dy, 0.001));
      expect(level.points.length, greaterThan(20));
      expect(editor.busy, isFalse);
    });

    test('a finger isn’t a pen, nor is a mouse', () {
      draw(120, kind: PointerDeviceKind.mouse);
      expect(lines().single.pressures, isNull);
    });

    test('its tip is shown while it writes, and only then', () {
      const at = Offset(100, 100);
      editor.hover(at);
      expect(editor.hovering.value, at);
      final writes = editor.reach;
      editor.hover(at, button: true);
      expect(editor.reach, greaterThan(writes));
      editor.down(1, at, clock, pen, 0.5);
      expect(editor.hovering.value, isNull);
      editor
        ..hover(at)
        ..up(1, at, clock + const Duration(milliseconds: 40));
      expect(editor.hovering.value, isNull);
      editor
        ..hover(at)
        ..hover(null);
      expect(editor.hovering.value, isNull);
      editor
        ..use(() => editor.tool = Tool.washi)
        ..hover(at);
      expect(editor.hovering.value, isNull);
    });
  });

  test('pressed harder a pencil is darker', () async {
    Future<double> ink(double? pressure, {double flat = 0}) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(8);
      paintStroke(
        canvas,
        Stroke(
          nib: Nib.pencil,
          color: const Color(0xFF000000),
          size: 1 + 5 * flat,
          flat: flat,
          points: [for (var i = 0; i < 30; i++) Offset(5.0 + i, 10 + math.sin(i / 4))],
          pressures: pressure == null ? null : List.filled(30, pressure),
        ),
      );
      final image = await recorder.endRecording().toImage(320, 160);
      final dots = (await image.toByteData())!.buffer.asUint8List();
      // In the middle of it, where it's all covered but for the grain.
      final all = [for (var i = 3; i < dots.length; i += 4) dots[i]]..sort();
      return all.last / 255;
    }

    final (light, hard) = (await ink(0.15), await ink(0.9));
    expect(light, inInclusiveRange(0.45, 0.65));
    expect(hard, greaterThan(0.92));
    expect(await ink(null), closeTo(0.86, 0.02));
    expect(await ink(0.5, flat: 1), lessThan(await ink(0.5) * 0.65));
  });

  testWidgets('near the page there’s a ring, and the button works through the screen', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(Shelf.open);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(true)],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: GoRouter(
            routes: [GoRoute(path: '/', builder: (_, _) => const CanvasPage())],
          ),
        ),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 60));
    }
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((one) => one.painter)
        .whereType<TipPainter>()
        .single;
    final editor = painter.editor..use(() => painter.editor.tool = Tool.pens);
    await tester.pump();

    final gesture = await tester.createGesture(kind: pen, pointer: 7);
    await gesture.addPointer(location: const Offset(150, 300));
    await gesture.moveTo(const Offset(170, 310));
    await tester.pump();
    expect(editor.hovering.value, isNotNull);
    await gesture.down(const Offset(170, 310));
    expect(editor.hovering.value, isNull);
    for (var i = 1; i < 10; i++) {
      await gesture.moveTo(Offset(170.0 + i * 8, 310));
    }
    await gesture.up();
    await tester.pump();
    expect(editor.things, hasLength(1));

    // The same way back, with its button held.
    await gesture.removePointer();
    expect(editor.hovering.value, isNull);
    final rubber = await tester.createGesture(
      kind: pen,
      pointer: 8,
      buttons: kPrimaryButton | kPrimaryStylusButton,
    );
    await rubber.down(const Offset(170, 310));
    for (var i = 1; i < 10; i++) {
      await rubber.moveTo(Offset(170.0 + i * 8, 310));
    }
    await rubber.up();
    await tester.pump();
    expect(editor.things, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  });
}
