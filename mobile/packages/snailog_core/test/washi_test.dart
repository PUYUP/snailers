import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  setUpAll(() async {
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('washi'));
  tearDown(() {
    ownWashi.clear();
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  const made = OwnWashi(id: 'own_1', color: Color(0xFFFFE5A6), pictures: ['a', 'b', 'c']);

  test('stickers lie in a row by themselves', () {
    final (:spots, :repeat) = made.laid;
    expect([for (final one in spots) one.picture], ['a', 'b', 'c']);
    expect(spots[1].at.dx - spots[0].at.dx, closeTo(0.95, 1e-9));
    expect(repeat, closeTo(2.85, 1e-9));
    // Three go up and down in turn: only after six it begins again.
    const zigzag = OwnWashi(
      id: 'z',
      color: Color(0xFFFFFFFF),
      pictures: ['a', 'b', 'c'],
      lay: Lay.zigzag,
    );
    expect(zigzag.laid.spots, hasLength(6));
    expect(zigzag.laid.spots[3].at.dy, 0.13);
    expect(made.toJson().keys, isNot(contains('spots')));
  });

  test('where someone put them is kept, with some of each on the tape', () {
    final own = OwnWashi(
      id: 'own_2',
      color: made.color,
      pictures: const ['a'],
      spots: const [WashiSpot('a', Offset(0.4, -0.5), size: 1.3, turn: 0.4)],
    );
    final back = OwnWashi.fromJson(own.toJson());
    expect(back.toJson(), own.toJson());
    expect(back.byHand, isTrue);
    expect(back.laid.spots.single.at, const Offset(0.4, -0.5));
    final far = const WashiSpot('a', Offset(9, -7)).but(size: 40, turn: 7).kept;
    expect(far.size, WashiSpot.most);
    expect(far.at.dy, greaterThan(-0.5 - far.size / 2));
    expect(far.turn, closeTo(7 - 2 * 3.14159265, 1e-6));
  });

  testWidgets('half of a sticker on the edge is cut off, once in every piece', (tester) async {
    await tester.runAsync(() async {
      final red = ui.PictureRecorder();
      Canvas(red).drawColor(const Color(0xFFFF0000), BlendMode.src);
      final picture = await red.endRecording().toImage(20, 20);
      ownWashi['own_3'] = const OwnWashi(
        id: 'own_3',
        color: Color(0xFF00FF00),
        pictures: ['a'],
        spots: [WashiSpot('a', Offset(0.5, -0.5), size: 1)],
      );
      final recorder = ui.PictureRecorder();
      paintTape(
        Canvas(recorder),
        const Tape(
          id: 't',
          roll: 'own_3',
          width: 20,
          seed: 4,
          line: [Offset(10, 50), Offset(210, 50)],
          ends: (TapeEnd.straight, TapeEnd.straight),
        ),
        (_) => picture,
      );
      final page = await recorder.endRecording().toImage(220, 100);
      final bytes = (await page.toByteData())!;
      bool red_(int x, int y) {
        final at = (y * 220 + x) * 4;
        return bytes.getUint8(at) > 200 && bytes.getUint8(at + 1) < 60;
      }

      // A piece is four times as long as it's wide.
      for (final x in [20, 100, 180]) {
        expect(red_(x, 45), isTrue, reason: '$x');
        expect(red_(x, 55), isFalse, reason: '$x');
        expect(red_(x, 36), isFalse, reason: '$x');
      }
      for (var x = 32; x < 88; x++) {
        expect(red_(x, 45) || red_(x + 80, 45), isFalse, reason: '$x');
      }
    });
  });

  testWidgets('a sticker is dragged over the edge, sized, and all kept', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final shot = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> save(String name) => tester.runAsync(() async {
      if (_shots.isEmpty) return;
      final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await page.toImage(pixelRatio: 2))
          .toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });

    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [hasEverythingProvider.overrideWithValue(true)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CollectionThingsPage(kind: OwnKind.washi),
          ),
        ),
      ),
    );
    // Opening the shelf takes as long as the disk does.
    for (var i = 0; i < 40 && find.text('Make your own washi').evaluate().isEmpty; i++) {
      await settle();
    }
    await tester.tap(find.text('Make your own washi'));
    await settle();
    await tester.tap(find.text('Stickers').last);
    await settle();
    final picks = find.bySemanticsLabel('Sticker');
    await tester.tap(picks.at(0));
    await tester.tap(picks.at(1));
    await settle();
    await save('w1');

    // By hand each is there once, and each tap puts one more there.
    await tester.tap(find.text('My own way'));
    await settle();
    await tester.tap(picks.at(3));
    await settle();
    expect(find.text('Each tap puts one on the tape (3/24)'), findsOneWidget);

    // The first one, up until half of it is gone. The piece begins 0.15 of its width in.
    const wide = 360 / 4.3;
    final strip = tester.getRect(
      find.byWidgetPredicate((one) => one is CustomPaint && one.size.height == 172),
    );
    await tester.dragFrom(strip.centerLeft + const Offset(0.65 * wide, 0), const Offset(-20, -41));
    await settle();
    expect(find.bySemanticsLabel('Half over the top'), findsOneWidget);
    await tester.drag(find.byType(Slider).first, const Offset(60, 0));
    await settle();
    await save('w2');
    // The last one is taken off again.
    await tester.tapAt(strip.centerLeft + const Offset(2.45 * wide, 0));
    await settle();
    await tester.tap(find.bySemanticsLabel('Take off'));
    await settle();
    await save('w3');

    // What lies by itself is still there, and so is one's own.
    await tester.tap(find.text('Straight'));
    await settle();
    expect(find.text('Space'), findsOneWidget);
    await tester.tap(find.text('My own way'));
    await settle();
    await tester.tap(find.text('Keep this washi'));
    await settle();

    final own = ownWashi.values.single;
    expect(own.byHand, isTrue);
    expect(own.pictures, hasLength(2));
    expect(own.spots, hasLength(2));
    expect(own.spots.first.at.dy, -0.5);
    expect(own.spots.first.at.dx, closeTo(0.5 - 20 / wide, 0.02));
    expect(own.spots.first.size, greaterThan(0.85));
    expect(own.spots.last.size, 0.8);
    expect(own.spots.last.at.dy, 0);
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(tester.takeException(), isNull);
  });

  test('a print and shapes are kept, and what is unknown is left out', () {
    const print = WashiPrint(Weave.checks, [Color(0xFFD9574A), Color(0xFF4F7FA8)], rows: 4);
    final id = shapeId(FrameForm.heart, const Color(0xFFD9574A));
    final own = OwnWashi(id: 'own_5', color: made.color, pictures: [id], print: print);
    final back = OwnWashi.fromJson(own.toJson());
    expect(back.toJson(), own.toJson());
    expect(shapeOf(back.pictures.single), (FrameForm.heart, const Color(0xFFD9574A)));
    expect(shapeOf('sakura/2'), isNull);
    expect(shapeOf('shape/nothing/ffd9574a'), isNull);
    expect(
      WashiPrint.fromJson({
        'weave': 'later',
        'colors': <int>[1],
      }),
      isNull,
    );
    expect(made.toJson().keys, isNot(contains('print')));
  });

  testWidgets('checks in two colours, and every print on a bent strip', (tester) async {
    await tester.runAsync(() async {
      const tape = Color(0xFFFFFFFF);
      const red = Color(0xFFFF0000);
      const blue = Color(0xFF0000FF);
      ownWashi['own_6'] = const OwnWashi(
        id: 'own_6',
        color: tape,
        pictures: [],
        print: WashiPrint(Weave.checks, [red, blue], rows: 2),
      );
      var recorder = ui.PictureRecorder();
      paintTape(
        Canvas(recorder),
        const Tape(
          id: 't',
          roll: 'own_6',
          width: 20,
          seed: 4,
          line: [Offset(0, 20), Offset(100, 20)],
          ends: (TapeEnd.straight, TapeEnd.straight),
        ),
        (_) => null,
      );
      final page = await recorder.endRecording().toImage(100, 40);
      final bytes = (await page.toByteData())!;
      String at(int x, int y) {
        final i = (y * 100 + x) * 4;
        return switch ((bytes.getUint8(i), bytes.getUint8(i + 2))) {
          (> 200, < 90) => 'red',
          (< 90, > 200) => 'blue',
          _ => 'tape',
        };
      }

      // Squares of 10, a coloured one next to one of the tape itself.
      expect(
        [
          for (final x in [25, 35, 45, 55, 65]) at(x, 15),
        ],
        ['tape', 'blue', 'tape', 'red', 'tape'],
      );
      expect(
        [
          for (final x in [25, 35, 45, 55, 65]) at(x, 25),
        ],
        ['blue', 'tape', 'red', 'tape', 'blue'],
      );

      recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..scale(6)
        ..drawColor(const Color(0xFFF2EEE8), BlendMode.src);
      for (final (index, weave) in Weave.values.indexed) {
        for (final (side, rows) in [3, 5].indexed) {
          final id = 'own_p$index$side';
          ownWashi[id] = OwnWashi(
            id: id,
            color: made.color,
            pictures: [if (side == 1) shapeId(FrameForm.heart, const Color(0xFFFFFFFF))],
            gap: 1,
            print: WashiPrint(weave, const [
              Color(0xFFD9574A),
              Color(0xFF4F7FA8),
              Color(0xFF7FA06B),
            ], rows: rows),
          );
          final y = 14.0 + index * 20;
          paintTape(
            canvas,
            Tape(
              id: id,
              roll: id,
              width: 15,
              seed: 4,
              line: side == 0
                  ? [Offset(6, y), Offset(74, y)]
                  : [for (var i = 0; i <= 60; i++) Offset(84 + i * 1.1, y + 3 * math.sin(i / 10))],
            ),
            (_) => null,
          );
        }
      }
      final all = await recorder.endRecording().toImage(960, 1040);
      if (_shots.isEmpty) return;
      final png = await all.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/p.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });

  testWidgets('washi without stickers: plain, checks in colours, shapes', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final shot = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> save(String name) => tester.runAsync(() async {
      if (_shots.isEmpty) return;
      final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await page.toImage(pixelRatio: 2))
          .toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    Future<void> tap(Finder what) async {
      await tester.ensureVisible(what);
      await settle();
      await tester.tap(what);
      await settle();
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [hasEverythingProvider.overrideWithValue(true)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CollectionThingsPage(kind: OwnKind.washi),
          ),
        ),
      ),
    );
    // Opening the shelf takes as long as the disk does.
    for (var i = 0; i < 40 && find.text('Make your own washi').evaluate().isEmpty; i++) {
      await settle();
    }
    await tester.tap(find.text('Make your own washi'));
    await settle();
    await tester.tap(find.text('Keep this washi'));
    await settle();
    final plain = ownWashi.values.single;
    await save('p0');
    await settle();
    expect(plain.pictures, isEmpty);
    expect(plain.print, isNull);

    await tester.tap(find.text('Make your own washi'));
    await settle();
    await tap(find.text('Checks'));
    await tap(find.bySemanticsLabel('One more colour'));
    await save('p1');
    await tap(find.text('Shapes'));
    await tap(find.bySemanticsLabel('Heart'));
    expect(find.text('Pick shapes, each in a colour you like (1/8)'), findsOneWidget);
    await save('p2');
    await tap(find.text('My own way'));
    await tap(find.bySemanticsLabel('Star'));
    await save('p3');
    await tester.tap(find.text('Keep this washi'));
    await settle();
    final own = ownWashi.values.last;
    expect(own.print!.weave, Weave.checks);
    expect(own.print!.colors, hasLength(2));
    expect(
      [for (final one in own.spots) shapeOf(one.picture)!.$1],
      [FrameForm.heart, FrameForm.star],
    );
    await save('p4');
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(tester.takeException(), isNull);
  });
}
