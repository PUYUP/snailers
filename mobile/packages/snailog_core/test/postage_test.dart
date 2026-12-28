import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/colour_sheet.dart';
import 'package:snailog_core/src/features/canvas/cut_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/postage_page.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/turned_frame.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

Future<void> _save(String name, ui.Image image) async {
  if (_shots.isEmpty) return;
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
}

/// Sky, a hill and two suns to put a frame around.
ui.Image _photo() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(
      const Rect.fromLTWH(0, 0, 900, 1200),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(0, 1200), const [
          Color(0xFF7FB6D6),
          Color(0xFFE9D9B0),
        ]),
    )
    ..drawCircle(const Offset(280, 330), 150, Paint()..color = const Color(0xFFF08A3C))
    ..drawCircle(const Offset(640, 860), 130, Paint()..color = const Color(0xFFB4483A))
    ..drawOval(
      const Rect.fromLTWH(-200, 1000, 1300, 500),
      Paint()..color = const Color(0xFF6D8F4E),
    );
  return recorder.endRecording().toImageSync(900, 1200);
}

void main() {
  setUpAll(() async {
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  Tape tape(TapeEnd first, TapeEnd last, {List<Offset>? line, double width = 20}) => Tape(
    id: 't',
    roll: allRolls.first.id,
    width: width,
    seed: 4,
    line: line ?? const [Offset(20, 50), Offset(120, 50)],
    ends: (first, last),
  );

  test('each end of washi is cut on its own, inside its length', () {
    final ribbon = tapeOutline(tape(TapeEnd.straight, TapeEnd.ribbon));
    expect(ribbon.contains(const Offset(21, 41)), isTrue); // straight: whole up to its corner
    expect(ribbon.contains(const Offset(118, 50)), isFalse); // the notch
    expect(ribbon.contains(const Offset(118.5, 41)), isTrue); // a tail
    final point = tapeOutline(tape(TapeEnd.point, TapeEnd.straight));
    expect(point.contains(const Offset(21, 50)), isTrue);
    expect(point.contains(const Offset(21, 42)), isFalse);
    expect(point.contains(const Offset(119, 42)), isTrue);
    for (final end in TapeEnd.values.skip(1)) {
      for (final length in [3.0, 12.0, 100.0]) {
        final box = tapeOutline(
          tape(end, end, line: [const Offset(20, 50), Offset(20 + length, 50)]),
        ).getBounds();
        expect(box.left, closeTo(20, 0.01), reason: '$end $length');
        expect(box.right, closeTo(20 + length, 0.01), reason: '$end $length');
      }
    }
  });

  test('how it was cut is kept, and only when it was', () {
    final cut = tape(TapeEnd.straight, TapeEnd.ribbon);
    expect(cut.toJson()['ends'], ['straight', 'ribbon']);
    final back = Thing.fromJson(cut.toJson())! as Tape;
    expect(back.ends, cut.ends);
    expect(back.moved(Offset.zero, const Offset(5, 5)).ends, cut.ends);
    expect(back.marked(id: 'u').ends, cut.ends);
    expect(tape(TapeEnd.torn, TapeEnd.torn).toJson().containsKey('ends'), isFalse);
    expect(
      (Thing.fromJson({
                ...cut.toJson(),
                'ends': ['of a newer app', 'round'],
              })!
              as Tape)
          .ends,
      (TapeEnd.torn, TapeEnd.round),
    );
  });

  testWidgets('one end is cut, the other stays, and it can be undone', (tester) async {
    final folder = Directory.systemTemp.createTempSync('ends');
    addTearDown(() => folder.existsSync() ? folder.deleteSync(recursive: true) : null);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final shelf = (await tester.runAsync(Shelf.open))!;
    final editor = CanvasEditor(shelf, pro: true)
      ..things = [tape(TapeEnd.torn, TapeEnd.torn)]
      ..chosen = {'t'}
      ..endAt = 1
      ..cutEnds(TapeEnd.ribbon);
    expect((editor.things.single as Tape).ends, (TapeEnd.torn, TapeEnd.ribbon));
    editor
      ..endAt = 0
      ..cutEnds(TapeEnd.straight);
    expect((editor.things.single as Tape).ends, (TapeEnd.straight, TapeEnd.ribbon));
    expect(editor.tapeEnds, (TapeEnd.straight, TapeEnd.ribbon)); // the next ones as well
    editor.undo();
    expect((editor.things.single as Tape).ends, (TapeEnd.torn, TapeEnd.ribbon));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('all ends, to look at', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawColor(const Color(0xFFFFFDF7), BlendMode.src)
        ..scale(5);
      for (final (index, end) in TapeEnd.values.indexed) {
        final y = 14.0 + index * 22;
        paintThing(
          canvas,
          tape(end, end, line: [Offset(10, y), Offset(70, y)], width: 15),
          (_) => null,
        );
        paintThing(
          canvas,
          tape(
            TapeEnd.straight,
            end,
            width: 15,
            line: smoothLine([
              for (var i = 0; i <= 12; i++) Offset(85 + i * 5, y + 5 * math.sin(i / 2)),
            ]),
          ),
          (_) => null,
        );
      }
      await _save('ends', await recorder.endRecording().toImage(800, 960));
    });
  });

  testWidgets('two frames on a photo are two stamps', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1500)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    List<CutOut>? made;
    Future<void> look(String name) => tester.runAsync(() async {
      final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await _save(name, await page.toImage(pixelRatio: 2));
    });
    final photo = _photo();
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => made = await Navigator.push<List<CutOut>>(
                context,
                MaterialPageRoute(builder: (_) => PostagePage(photo)),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    final area = find.byWidgetPredicate(
      (one) => one is CustomPaint && one.size.width > 100 && one.painter != null,
    );
    final photoAt = tester.getRect(area.last);
    final fit = photoAt.width / 900;
    Offset at(double x, double y) => photoAt.topLeft + Offset(x, y) * fit;
    // The first is in the middle, 450 wide: onto the first sun, and its corner to fit.
    await tester.dragFrom(at(450, 600), Offset(280 - 450, 330 - 600) * fit);
    await tester.pump();
    await tester.dragFrom(at(505, 611), const Offset(-55, -81) * fit);
    await tester.pump();
    await tester.tap(find.text('Another frame'));
    await tester.pump();
    expect(find.text('Make 2 stamps'), findsOneWidget);
    await look('postage1');
    await tester.tap(find.text('Remove frame'));
    await tester.pump();
    expect(find.text('Make the stamp'), findsOneWidget);
    await tester.tap(find.text('Another frame'));
    await tester.pump();
    await tester.tap(find.text('Make 2 stamps'));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNWidgets(2));
    await look('postage2');
    // Its paper in any colour, one's own as well.
    await tester.tap(find.bySemanticsLabel('Mix a colour'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Colour code'), '3A6EA5');
    await tester.pump();
    await tester.tap(find.text('Use this colour'));
    await tester.pumpAndSettle();
    expect(ownColours.value, contains(const Color(0xFF3A6EA5)));
    await look('postage4');
    // Back is to the frames, which are still there.
    await tester.tap(find.text('Change the frames'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make 2 stamps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep them'));
    for (var i = 0; i < 40 && made == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(made, hasLength(2));
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(made!.first.png));
      final image = (await codec.getNextFrame()).image;
      expect(image.height / image.width, closeTo(made!.first.ratio, 0.001));
      final pixels = (await image.toByteData())!;
      int alpha(int x, int y) => pixels.getUint8((y * image.width + x) * 4 + 3);
      expect(alpha(0, 0), 0);
      expect(alpha(image.width ~/ 2, image.height ~/ 2), 255);
      // The paper, between the holes and the picture.
      expect(pixels.getUint32((image.height ~/ 2 * image.width + 22) * 4), 0x3A6EA5FF);
      // Holes along the side.
      final side = [for (var y = 0; y < image.height; y++) alpha(4, y) > 128];
      var changes = 0;
      for (var i = 1; i < side.length; i++) {
        if (side[i] != side[i - 1]) changes++;
      }
      expect(changes, greaterThan(16));
      await _save('postage3', image);
    });
  });

  test('a turned frame stays on the photo, and a side pulled out leaves the other', () {
    const room = Rect.fromLTWH(0, 0, 900, 1200);
    for (final turn in [-2.0, -0.6, 0.0, 0.4, math.pi / 2, 3.0]) {
      for (final spot in const [Offset.zero, Offset(450, 600), Offset(890, 1190)]) {
        final frame = TurnedFrame(
          Rect.fromCenter(center: spot, width: 700, height: 1100),
          turn,
        ).inside(room);
        final it = frame.bounds;
        expect(room.inflate(0.01).contains(it.topLeft), isTrue, reason: '$turn $spot');
        expect(room.inflate(0.01).contains(it.bottomRight), isTrue, reason: '$turn $spot');
        expect(frame.box.width / frame.box.height, closeTo(7 / 11, 0.001));
      }
    }
    const frame = TurnedFrame(Rect.fromLTWH(300, 400, 200, 300), 0.5);
    final wider = frame.sized(const Rect.fromLTRB(300, 400, 560, 700));
    // The corner across, turned as it is, on the photo.
    Offset corner(TurnedFrame of) {
      final from = of.box.topLeft - of.center;
      return of.center +
          Offset(
            from.dx * math.cos(of.turn) - from.dy * math.sin(of.turn),
            from.dx * math.sin(of.turn) + from.dy * math.cos(of.turn),
          );
    }

    expect((corner(wider) - corner(frame)).distance, lessThan(0.001));
  });

  testWidgets('a crooked picture becomes a straight stamp', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // A red card, 20 degrees off.
    const off = 20 * math.pi / 180;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawColor(const Color(0xFFCFB08A), BlendMode.src)
      ..translate(450, 600)
      ..rotate(off)
      ..drawRect(
        Rect.fromCenter(center: Offset.zero, width: 460, height: 580),
        Paint()..color = const Color(0xFFB4483A),
      )
      ..drawRect(
        const Rect.fromLTWH(-150, -200, 300, 60),
        Paint()..color = const Color(0xFFFFFFFF),
      );
    final photo = recorder.endRecording().toImageSync(900, 1200);
    final shot = GlobalKey();
    List<CutOut>? made;
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => made = await Navigator.push<List<CutOut>>(
                context,
                MaterialPageRoute(builder: (_) => PostagePage(photo)),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(0);
    slider.onChanged!(20);
    await tester.pump();
    expect(find.text('20°'), findsOneWidget);
    await tester.runAsync(() async {
      final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await _save('postage5', await page.toImage(pixelRatio: 2));
    });
    await tester.tap(find.text('Make the stamp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep them'));
    for (var i = 0; i < 40 && made == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(made!.single.png));
      final image = (await codec.getNextFrame()).image;
      await _save('postage6', image);
      final pixels = (await image.toByteData())!;
      // The frame is a little smaller than the card: red up to every corner of the picture.
      final inset = (image.width * 0.14).round();
      for (final x in [inset, image.width - inset]) {
        for (final y in [inset, image.height - inset]) {
          expect(pixels.getUint32((y * image.width + x) * 4), 0xB4483AFF, reason: '$x $y');
        }
      }
    });

    // With two fingers as well; and a quarter with the button.
    made = null;
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    final middle = tester.getCenter(
      find
          .byWidgetPredicate(
            (one) => one is CustomPaint && one.size.width > 100 && one.painter != null,
          )
          .last,
    );
    final a = await tester.startGesture(middle + const Offset(-120, 0), pointer: 7);
    final b = await tester.startGesture(middle + const Offset(120, 0), pointer: 8);
    for (var i = 1; i <= 30; i++) {
      final way = Offset(math.cos(i * math.pi / 180), math.sin(i * math.pi / 180)) * 120;
      await a.moveTo(middle - way);
      await b.moveTo(middle + way);
    }
    await a.up();
    await b.up();
    await tester.pump();
    final degrees = tester.widget<Slider>(find.byType(Slider)).value;
    // The first bit goes to telling a turn from a tap.
    expect(degrees, inInclusiveRange(15, 30));
    await tester.tap(find.byTooltip('Turn'));
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, closeTo(degrees, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a postage stamp is a sticker with a place of its own', (tester) async {
    final folder = Directory.systemTemp.createTempSync('postage');
    addTearDown(() => folder.existsSync() ? folder.deleteSync(recursive: true) : null);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      final shelf = await Shelf.open();
      final stamp = await shelf.addSticker([1, 2, 3], 1.2, postage: true);
      final cut = await shelf.addSticker([1, 2, 3], 1.2);
      expect((stamp.isPostage, cut.isPostage), (true, false));
      expect(shelf.stickers, containsAll([stamp, cut]));
    });
  });

  testWidgets('no more frames than there are free stamps left', (tester) async {
    var (left, full) = (2, 0);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PostagePage(_photo(), room: () => left, onFull: () => full++),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Another frame'));
    await tester.pump();
    expect((find.text('Make 2 stamps').evaluate().length, full), (1, 0));
    await tester.tap(find.text('Another frame'));
    await tester.pump();
    expect((find.text('Make 2 stamps').evaluate().length, full), (1, 1));
    left = PostagePage.most; // a member now
    await tester.tap(find.text('Another frame'));
    await tester.pump();
    expect((find.text('Make 3 stamps').evaluate().length, full), (1, 1));
  });
}
