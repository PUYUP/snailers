import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Pictures of the digital journal for snailog.com, as it is on a phone:
/// `flutter test tool/site_shots.dart --dart-define=SHOTS=/some/folder`, then `cwebp`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  testWidgets('a page being decorated', (tester) async {
    tester.view
      ..physicalSize = const Size(786, 1704)
      ..devicePixelRatio = 2
      ..padding = const FakeViewPadding(top: 60, bottom: 40);
    addTearDown(tester.view.reset);
    final folder = Directory.systemTemp.createTempSync('site');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      final flutter = File(Platform.resolvedExecutable).parent.parent.parent.path;
      for (final (family, file) in [
        ('MaterialIcons', '$flutter/material_fonts/MaterialIcons-Regular.otf'),
        ('packages/snailog_core/Caveat', 'assets/fonts/Caveat.ttf'),
        ('packages/snailog_core/PlusJakartaSans', 'assets/fonts/PlusJakartaSans.ttf'),
      ]) {
        final bytes = File(file).readAsBytesSync();
        await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
      final shelf = await Shelf.open();
      await shelf.write(shelf.page, _page);
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const CanvasPage(),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await box.toImage(pixelRatio: 2))
          .toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/canvas.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
    folder.deleteSync(recursive: true);
  });
}

Tape _tape(String roll, Offset from, Offset to, {double width = 15}) =>
    Tape(id: 'tape$from', roll: roll, width: width, seed: 5, line: [from, to]);

Sticker _sticker(String picture, Offset at, double side, [double turn = 0]) => Sticker(
  id: 'sticker$at',
  picture: picture,
  pose: Pose(at, turn: turn),
  size: Size.square(side),
);

Words _words(String text, Offset at, double letters, Size size, {double turn = 0, Color? color}) =>
    Words(
      id: 'words$at',
      text: text,
      style: WordStyle(
        size: letters,
        color: color ?? const Color(0xFF2B211B),
        align: TextAlign.center,
      ),
      pose: Pose(at, turn: turn),
      size: size,
    );

/// Dabs of a sponge under it all.
Ink _dab(Color color, List<Offset> points) => Ink.drawn('dab$points', [
  Stroke(nib: Nib.sponge, color: color, size: 3, points: points, seed: 3),
]);

final _page = Leaf(
  things: [
    _dab(const Color(0xFFF2B7A6), const [Offset(24, 66), Offset(60, 72), Offset(94, 64)]),
    _dab(const Color(0xFFCFE0B4), const [Offset(66, 142), Offset(100, 148), Offset(126, 138)]),
    _tape('botanical/2', const Offset(-4, 20), const Offset(96, 13)),
    _tape('botanical/1', const Offset(58, 196), const Offset(152, 190)),
    _tape('cafe/0', const Offset(-4, 186), const Offset(66, 194)),
    _words('Sunday, slowly', const Offset(76, 42), 15, const Size(110, 20), turn: -0.04),
    _sticker('cafe/0', const Offset(38, 84), 46, -0.12),
    _sticker('botanical/1', const Offset(82, 76), 34, 0.1),
    _sticker('botanical/0', const Offset(116, 82), 30, 0.3),
    Frame(
      id: 'heart',
      form: FrameForm.heart,
      pose: const Pose(Offset(112, 112), turn: 0.18),
      size: const Size(22, 20),
      filled: const Color(0xFFD9574A),
    ),
    _words(
      'coffee, rain,\nand nowhere to be',
      const Offset(58, 128),
      11,
      const Size(96, 30),
      turn: 0.02,
      color: const Color(0xFF84492A),
    ),
    _sticker('night-sky/0', const Offset(24, 160), 22, -0.2),
    _sticker('sakura/0', const Offset(98, 160), 34, 0.1),
    _sticker('sakura/0', const Offset(126, 150), 24, -0.2),
  ],
);
