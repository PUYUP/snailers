import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/colour_sheet.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/page_painter.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/shots.dart';

/// A colour that's on the page already, taken from there.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLetters);
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('colour'));
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  testWidgets('from the page into the pen', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    Future<void> settle([int times = 12]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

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
    for (var i = 0; i < 60 && find.text('Washi').evaluate().isEmpty; i++) {
      await settle(2);
    }
    expect(openPages, hasLength(1));
    final CanvasEditor editor = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((one) => one.painter)
        .whereType<TipPainter>()
        .single
        .editor;
    const red = Color(0xFFD22730);
    final page = editor.book.page;
    // The lower half of the page.
    editor
      ..use(
        () => editor.things = [
          Frame(
            id: 'f',
            pose: Pose(Offset(page.width / 2, page.height * 0.75)),
            size: Size(page.width, page.height / 2),
            line: red,
            filled: red,
          ),
        ],
      )
      ..use(() => editor.tool = Tool.pens);
    await settle(2);
    final before = editor.inks[editor.nib];
    await tester.tap(find.text('Adjust'));
    await settle(4);
    final low = editor.toScreen(Offset(0, page.height)).dy;
    await tester.tap(find.bySemanticsLabel('Mix a colour'));
    await settle(4);
    // Nothing lies over the page: it went up for the bar.
    expect(find.byType(BottomSheet), findsNothing);
    final square = tester.getRect(find.byKey(const Key('colour-square')));
    expect(editor.toScreen(Offset(0, page.height)).dy, lessThan(low));
    expect(editor.toScreen(Offset(0, page.height)).dy, lessThan(square.top));
    await shot(tester, 'mixer');

    await tester.tap(find.byTooltip('Take a colour from the page'));
    await settle(6);
    // A finger that slides: from the paper to the red.
    String code() => tester.widget<TextField>(find.byType(TextField)).controller!.text;
    Offset on(double down) => editor.toScreen(Offset(page.width / 2, page.height * down));
    var finger = await tester.startGesture(on(0.2));
    // Its picture is made meanwhile: on a busy computer that takes a while.
    for (var i = 0; i < 60 && editor.inks[editor.nib] == before; i++) {
      await settle(2);
      await finger.up();
      finger = await tester.startGesture(on(0.2));
    }
    expect(code(), isNot(codeOf(red)));
    await finger.moveTo(on(0.8));
    await tester.pump();
    await shot(tester, 'pipette');
    expect(code(), codeOf(red));
    // The pen has it already.
    expect(codeOf(editor.inks[editor.nib]!), codeOf(red));
    await finger.up();
    await settle(2);
    expect(editor.things, hasLength(1)); // nothing was drawn meanwhile

    await tester.tap(find.byTooltip('Use this colour'));
    await settle(3);
    expect(find.byKey(const Key('colour-square')), findsNothing);
    expect(codeOf(editor.inks[editor.nib]!), codeOf(red));
    expect(ownColours.value.map(codeOf), contains(codeOf(red)));
    expect(editor.toScreen(Offset(0, page.height)).dy, closeTo(low, 0.01));

    // On what's chosen: seen at once, one step back, and as it was with the cross.
    editor
      ..use(() => editor.tool = Tool.frames)
      ..use(() => editor.chosen = {'f'}, keepChoice: true);
    await settle(2);
    Color line() => (editor.things.single as Frame).line!;
    Future<void> mix() async {
      if (find.bySemanticsLabel('Mix a colour').evaluate().isEmpty) {
        await tester.tap(find.text('Adjust'));
        await settle(3);
      }
      await tester.tap(find.bySemanticsLabel('Mix a colour').first);
      await settle(3);
    }

    await mix();
    final hue = tester.getRect(find.byKey(const Key('colour-hue')));
    final pull = await tester.startGesture(hue.centerLeft + const Offset(20, 0));
    for (var x = 40.0; x < 200; x += 20) {
      await pull.moveTo(hue.centerLeft + Offset(x, 0));
    }
    await pull.up();
    await settle(2);
    await shot(tester, 'mixer-frame');
    expect(line(), isNot(red));
    await tester.tap(find.byTooltip('As it was'));
    await settle(2);
    expect(codeOf(line()), codeOf(red));
    expect(editor.canUndo, isFalse);

    await mix();
    await tester.enterText(find.byType(TextField), '12AB34');
    await settle(2);
    expect(codeOf(line()), '12AB34');
    await tester.tap(find.byTooltip('Use this colour'));
    await settle(2);
    expect(codeOf(line()), '12AB34');
    editor.undo();
    expect(codeOf(line()), codeOf(red));
    expect(editor.canUndo, isFalse);

    // Seen closely it stays so; what's chosen only comes out from under the bar.
    editor.use(() => editor.chosen = {'f'}, keepChoice: true);
    final (near, there) = (editor.scale * 1.5, editor.origin.translate(-90, -330));
    editor.use(() {
      editor
        ..scale = near
        ..origin = there;
    }, keepChoice: true);
    await settle(2);
    await mix();
    expect(editor.scale, near);
    expect(editor.origin.dx, there.dx);
    expect(editor.origin.dy, lessThanOrEqualTo(there.dy));
    await tester.tap(find.byTooltip('As it was'));
    await settle(2);
    expect((editor.scale, editor.origin), (near, there));
    editor.fit();

    // On to something else on the page: the colour stays as it is by then.
    editor.use(() => editor.chosen = {'f'}, keepChoice: true);
    await settle(2);
    await mix();
    await tester.enterText(find.byType(TextField), '0A0B0C');
    await settle(2);
    await tester.tapAt(editor.toScreen(Offset(page.width / 2, page.height * 0.2)));
    await settle(3);
    expect(editor.mixing, isFalse);
    expect(codeOf(line()), '0A0B0C');

    await tester.pumpWidget(const SizedBox());
    await settle(6);
    expect(openPages, isEmpty);
  });

  for (final dark in [false, true]) {
    testWidgets('all of it fits on a narrow phone with large letters, dark: $dark', (tester) async {
      tester.view
        ..physicalSize = const Size(640, 1000)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: ColourMixer.height,
                child: ColourMixer(
                  start: const Color(0xFFDDBBDD),
                  own: true,
                  taking: true,
                  onTake: () {},
                  onChanged: (_) {},
                  onDone: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await shot(tester, 'mixer-narrow-$dark');
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byTooltip('Use this colour')).right, lessThanOrEqualTo(320));
      // The code in one line.
      expect(tester.getSize(find.byType(TextField)).width, greaterThan(80));
    });
  }

  testWidgets('with no page open there’s nothing to take one from', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ColourRow(chosen: null, colors: const [Colors.red], onColor: (_) {}),
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('Mix a colour'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('colour-square')), findsOneWidget);
    expect(find.byTooltip('Take a colour from the page'), findsNothing);
  });
}
