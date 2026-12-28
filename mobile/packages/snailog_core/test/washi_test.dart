import 'dart:io';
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
      repeat: 1.5,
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

  testWidgets('half of a sticker on the edge is cut off, in every repeat', (tester) async {
    await tester.runAsync(() async {
      final red = ui.PictureRecorder();
      Canvas(red).drawColor(const Color(0xFFFF0000), BlendMode.src);
      final picture = await red.endRecording().toImage(20, 20);
      ownWashi['own_3'] = const OwnWashi(
        id: 'own_3',
        color: Color(0xFF00FF00),
        pictures: ['a'],
        spots: [WashiSpot('a', Offset(0.5, -0.5), size: 1)],
        repeat: 2,
      );
      final recorder = ui.PictureRecorder();
      paintTape(
        Canvas(recorder),
        const Tape(
          id: 't',
          roll: 'own_3',
          width: 20,
          seed: 4,
          line: [Offset(10, 50), Offset(110, 50)],
          ends: (TapeEnd.straight, TapeEnd.straight),
        ),
        (_) => picture,
      );
      final page = await recorder.endRecording().toImage(120, 100);
      final bytes = (await page.toByteData())!;
      bool red_(int x, int y) {
        final at = (y * 120 + x) * 4;
        return bytes.getUint8(at) > 200 && bytes.getUint8(at + 1) < 60;
      }

      for (final x in [20, 60, 100]) {
        expect(red_(x, 45), isTrue, reason: '$x');
        expect(red_(x, 55), isFalse, reason: '$x');
        expect(red_(x, 36), isFalse, reason: '$x');
      }
      expect(red_(40, 45), isFalse);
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
    await settle();
    await tester.tap(find.text('Make your own washi'));
    await settle();
    final picks = find.bySemanticsLabel('Sticker');
    await tester.tap(picks.at(0));
    await tester.tap(picks.at(1));
    await settle();
    await save('w1');

    // The first one, up until half of it is gone. It lies at 0.475 of the 92 the tape is wide.
    final strip = tester.getRect(
      find.byWidgetPredicate((one) => one is CustomPaint && one.size.height == 172),
    );
    await tester.dragFrom(strip.centerLeft + const Offset(0.475 * 92, 0), const Offset(30, -45));
    await settle();
    expect(find.bySemanticsLabel('Half over the top'), findsOneWidget);
    await tester.drag(find.byType(Slider).first, const Offset(60, 0));
    await settle();
    await save('w2');
    await tester.tap(find.bySemanticsLabel('Done').first);
    await settle();
    expect(find.text('My own way'), findsOneWidget);
    await save('w3');
    await tester.tap(find.text('Keep this washi'));
    await settle();

    final own = ownWashi.values.single;
    expect(own.byHand, isTrue);
    expect(own.spots, hasLength(2));
    expect(own.spots.first.at.dy, -0.5);
    expect(own.spots.first.at.dx, closeTo(0.475 + 30 / 92, 0.02));
    expect(own.spots.first.size, greaterThan(0.85));
    expect(own.spots.last.size, 0.8);
    expect(own.spots.last.at.dy, 0);
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(tester.takeException(), isNull);
  });
}
