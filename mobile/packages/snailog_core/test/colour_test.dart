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
    await tester.tap(find.text('Adjust'));
    await settle(4);
    await tester.tap(find.bySemanticsLabel('Mix a colour'));
    await settle(6);
    await tester.tap(find.byTooltip('Take a colour from the page'));
    final seen = find.byKey(const Key('colour-page'));
    // Its picture is made meanwhile: on a busy computer that takes a while.
    for (var i = 0; i < 60 && seen.evaluate().isEmpty; i++) {
      await settle(2);
    }
    await settle(4);
    expect(find.byKey(const Key('colour-square')), findsNothing);
    final box = tester.getRect(seen);
    expect(box.height / box.width, closeTo(page.height / page.width, 0.02));

    // A finger that slides: from the paper to the red.
    final finger = await tester.startGesture(box.center.translate(0, -box.height * 0.3));
    await tester.pump();
    final paper = tester.widget<TextField>(find.byType(TextField)).controller!.text;
    expect(paper, isNot(codeOf(red)));
    await finger.moveTo(box.center.translate(20, box.height * 0.3));
    await tester.pump();
    await shot(tester, 'pipette');
    await finger.up();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, codeOf(red));
    // It can be mixed further from there.
    await tester.tap(find.byTooltip('Mix a colour'));
    await tester.pump();
    expect(find.byKey(const Key('colour-square')), findsOneWidget);
    await tester.tap(find.text('Use this colour'));
    await settle(6);
    expect(codeOf(editor.inks[editor.nib]!), codeOf(red));
    expect(ownColours.value.map(codeOf), contains(codeOf(red)));

    await tester.pumpWidget(const SizedBox());
    await settle(6);
    expect(openPages, isEmpty);
  });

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
