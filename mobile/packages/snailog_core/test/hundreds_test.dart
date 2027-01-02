import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

/// The sheets of the digital journal for someone who has hundreds of everything.
void main() {
  setUpAll(() async {
    for (final file in ['Caveat', 'PlusJakartaSans']) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(
        'packages/snailog_core/$file',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  testWidgets('hundreds of hashtags, papers and layouts', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final folder = Directory.systemTemp.createTempSync('hundreds');
    addTearDown(() => folder.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final shot = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> save(String name) async {
      if (_shots.isEmpty) return;
      await tester.runAsync(() async {
        final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await page.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(true)],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(theme: AppTheme.light(), home: const CanvasPage()),
        ),
      ),
    );
    for (var i = 0; i < 20 && find.byTooltip('Paper and layouts').evaluate().isEmpty; i++) {
      await settle();
    }
    final canvas = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    final editor = canvas.editorForTest as CanvasEditor;
    final shelf = editor.shelf;
    await tester.runAsync(() async {
      for (var i = 0; i < 200; i++) {
        shelf.papers.add(PhotoPaper(id: 'paper_$i', average: Colors.white, strength: 0.4));
        shelf.layouts.add(
          Layout(id: 'mine$i', name: 'Mine $i', size: BookSize.a5.page, things: const []),
        );
      }
      for (var i = 0; i < 300; i++) {
        shelf.tags['nothing$i'] = {'word$i'};
      }
      await shelf.save();
    });

    // The paper sheet: ten, and the way to all of them.
    await tester.tap(find.byTooltip('Paper and layouts'));
    await settle();
    await save('h1');
    await tester.drag(find.text('Photo 1'), const Offset(-1200, 0));
    await settle();
    expect(find.text('Photo 11', skipOffstage: false), findsNothing);
    await tester.tap(find.bySemanticsLabel('See more').hitTestable().first);
    await settle();
    await save('h2');
    await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -900));
    await settle();
    await tester.tap(find.text('Photo 20'));
    await settle();
    expect(editor.paper.photo, 'paper_19');
    // Chosen out of all of them, it's in the row too.
    expect(find.text('Photo 20', skipOffstage: false), findsOneWidget);

    await tester.drag(find.text('Dots and lines'), const Offset(0, -250));
    await settle();
    await tester.ensureVisible(find.text('Mine 0'));
    await settle();
    await tester.drag(find.text('Mine 0'), const Offset(-900, 0));
    await settle();
    expect(find.text('Mine 10', skipOffstage: false), findsNothing);
    await tester.tap(find.bySemanticsLabel('See more').hitTestable().last);
    await settle();
    await save('h3');
    expect(find.text('Mine 11'), findsOneWidget);
    await tester.ensureVisible(find.text('Mine 11'));
    await settle();
    await tester.tap(find.text('Mine 11'));
    await settle();
    expect(find.text('Mine 0', skipOffstage: false), findsNothing);

    // The hashtags of a sticker: a few, the others by typing.
    await tester.tap(find.text('Stickers'));
    await settle();
    await tester.drag(find.bySemanticsLabel('Sticker').first, const Offset(-200, 0));
    await settle();
    await tester.longPress(find.bySemanticsLabel('Sticker').hitTestable().at(1));
    await settle();
    expect(find.byType(FilterChip), findsNWidgets(12));
    expect(find.textContaining('288 more'), findsOneWidget);
    await save('h4');
    await tester.enterText(find.byType(TextField), 'word27');
    await tester.pump();
    // 27, and 270 to 279.
    expect(find.byType(FilterChip), findsNWidgets(11));
    await tester.tap(find.text('#word271'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
