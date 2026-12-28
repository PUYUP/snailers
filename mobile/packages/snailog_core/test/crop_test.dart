import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/crop_page.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

const _red = Color(0xFFB4483A);

/// A red card with a white line at its top, 20 degrees off.
ui.Image _crooked() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawColor(const Color(0xFFCFB08A), BlendMode.src)
    ..translate(450, 600)
    ..rotate(20 * math.pi / 180)
    ..drawRect(Rect.fromCenter(center: Offset.zero, width: 700, height: 940), Paint()..color = _red)
    ..drawRect(const Rect.fromLTWH(-150, -200, 300, 60), Paint()..color = const Color(0xFFFFFFFF));
  return recorder.endRecording().toImageSync(900, 1200);
}

void main() {
  setUpAll(() async {
    final bytes = File('assets/fonts/PlusJakartaSans.ttf').readAsBytesSync();
    await (FontLoader(
      'packages/snailog_core/PlusJakartaSans',
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  final shot = GlobalKey();
  Crop? crop;

  Future<void> save(WidgetTester tester, String name, [ui.Image? image]) =>
      tester.runAsync(() async {
        if (_shots.isEmpty) return;
        final page = shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        final png = await (image ?? await page!.toImage(pixelRatio: 2)).toByteData(
          format: ui.ImageByteFormat.png,
        );
        File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });

  Future<void> open(WidgetTester tester, ui.Image photo, Rect part, double tilt) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    crop = null;
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => crop = await Navigator.push<Crop>(
                context,
                MaterialPageRoute(
                  builder: (_) => CropPage(photo, part: part, tilt: tilt),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Slider slider(WidgetTester tester) => tester.widget<Slider>(find.byType(Slider));

  Future<Crop> done(WidgetTester tester) async {
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    return crop!;
  }

  test('how far it’s turned is kept, and only when it is', () {
    const photo = Photo(id: 'a', picture: 'p', pose: Pose(Offset(50, 50)), size: Size(40, 50));
    expect(photo.toJson().containsKey('tilt'), isFalse);
    final turned = photo.dressed(tilt: -0.3);
    final back = Thing.fromJson(turned.toJson())! as Photo;
    expect(back.tilt, -0.3);
    expect(back.dressed(look: PhotoLook.polaroid).tilt, -0.3);
    expect(back.marked(locked: true), isA<Photo>().having((one) => one.tilt, 'tilt', -0.3));
  });

  testWidgets('a crooked photo lies straight on the page', (tester) async {
    final photo = _crooked();
    await open(tester, photo, Photo.whole, 0);
    slider(tester).onChangeStart!(0);
    slider(tester).onChanged!(-20);
    await tester.pump();
    expect(find.text('-20°'), findsOneWidget);
    expect(tester.getSize(find.text('-20°')).height, lessThan(30));
    await save(tester, 'crop1');
    final made = await done(tester);
    expect(made.tilt, closeTo(20 * math.pi / 180, 0.0001));
    expect(made.ratio, closeTo(4 / 3, 0.001));

    // As it's painted on the page: the card up to the corners, and its line straight.
    final thing = const Photo(
      id: 'a',
      picture: 'p',
      pose: Pose(Offset(50, 50)),
      size: Size(60, 80),
      look: PhotoLook.plain,
    ).dressed(part: made.part, tilt: made.tilt, ratio: made.ratio);
    final recorder = ui.PictureRecorder();
    paintThing(Canvas(recorder)..scale(5), thing, (_) => photo);
    final image = recorder.endRecording().toImageSync(500, 500);
    await save(tester, 'crop2', image);
    await tester.runAsync(() async {
      final pixels = (await image.toByteData())!;
      int at(double x, double y) => pixels.getUint32((y.round() * 500 + x.round()) * 4);
      final box = Rect.fromLTRB(100, 50, 400, 450).deflate(8);
      for (final corner in [box.topLeft, box.topRight, box.bottomLeft, box.bottomRight]) {
        expect(at(corner.dx, corner.dy), 0xB4483AFF, reason: '$corner');
      }
      int top(double x) => [
        for (var y = 60; y < 440; y++)
          if (at(x, y.toDouble()) == 0xFFFFFFFF) y,
      ].first;
      expect(top(190), closeTo(top(310), 1));
    });

    // Opened again it's as it was left.
    await open(tester, photo, made.part, made.tilt);
    expect(slider(tester).value, closeTo(-20, 0.01));
    final again = await done(tester);
    expect(again.tilt, closeTo(made.tilt, 0.0001));
    expect((again.part.center - made.part.center).distance, lessThan(0.001));
    expect(again.part.width, closeTo(made.part.width, 0.001));
  });

  testWidgets('a quarter turn is the whole photo lying down', (tester) async {
    final photo = _crooked();
    await open(tester, photo, Photo.whole, 0);
    await tester.tap(find.byTooltip('Turn'));
    await tester.pump();
    final made = await done(tester);
    expect(made.ratio, closeTo(3 / 4, 0.001));
    expect(made.tilt, closeTo(-math.pi / 2, 0.0001));
    await open(tester, photo, made.part, made.tilt);
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Whole photo')).selected,
      isTrue,
    );
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Turn'));
      await tester.pump();
    }
    final back = await done(tester);
    expect(back.tilt, closeTo(0, 0.0001));
    expect((back.part.topLeft - Offset.zero).distance, lessThan(0.001));
    expect(back.part.size.width, closeTo(1, 0.001));
  });

  testWidgets('dragged while it’s turned, it follows the finger and stays on the photo', (
    tester,
  ) async {
    final photo = _crooked();
    await open(tester, photo, const Rect.fromLTWH(0.3, 0.3, 0.4, 0.4), math.pi / 2);
    // The photo stands on its side: a drag to the right is up or down on it.
    await tester.drag(find.byType(CustomPaint).hitTestable().first, const Offset(60, 0));
    await tester.pump();
    final made = await done(tester);
    expect(made.part.center.dx, closeTo(0.5, 0.001));
    expect(made.part.center.dy, lessThan(0.49));
    await open(tester, photo, Photo.whole, 0.4);
    await tester.drag(find.byType(CustomPaint).hitTestable().first, const Offset(900, 900));
    await tester.pump();
    final far = await done(tester);
    final (w, h) = (far.part.width * 900, far.part.height * 1200);
    final wide = w * math.cos(0.4) + h * math.sin(0.4);
    expect(far.part.center.dx * 900 - wide / 2, greaterThan(-0.5));
    expect(tester.takeException(), isNull);
  });
}
