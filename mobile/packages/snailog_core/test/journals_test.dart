import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/journal_paper.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_core/src/ui/washi.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      ('packages/snailog_core/Caveat', 'Caveat'),
      ('packages/snailog_core/PlusJakartaSans', 'PlusJakartaSans'),
    ]) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('journals'));
  tearDown(() => folder.deleteSync(recursive: true));

  Leaf leaf(int number) => Leaf(
    things: [
      Tape(
        id: 't$number',
        roll: allRolls[number % allRolls.length].id,
        width: 15,
        seed: 3,
        line: [Offset(10, 20.0 + number * 8), Offset(130, 24.0 + number * 8)],
      ),
      Sticker(
        id: 's$number',
        picture: allStickers[number],
        pose: const Pose(Offset(74, 120)),
        size: const Size(60, 60),
      ),
    ],
  );

  test('a page in small is drawn once, and again when the page has changed', () async {
    final shelf = await Shelf.open(folder);
    final book = shelf.current;
    expect(await shelf.thumbs.of(book.pages.first, book.size), isNull, reason: 'nothing on it');
    final page = await shelf.append(book, leaf(1));
    expect(book.pages.last, page);
    final first = (await shelf.thumbs.of(page, book.size))!;
    final drawn = first.lastModifiedSync();
    expect((await shelf.thumbs.of(page, book.size))!.path, first.path);
    expect(first.lastModifiedSync(), drawn);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await shelf.write(page, leaf(2));
    final second = (await shelf.thumbs.of(page, book.size))!;
    expect(second.path, isNot(first.path));
    expect(first.existsSync(), isFalse);
    await shelf.tear(page);
    expect(second.existsSync(), isFalse);
  });

  test('a page that was left is kept as its own, not as the one opened next', () async {
    final shelf = await Shelf.open(folder);
    final one = shelf.page;
    final other = await shelf.append(shelf.current, leaf(4));
    final editor = CanvasEditor(shelf, pro: false)..roomIs(const Size(360, 440));
    await editor.load();
    editor.addSticker(allStickers[2], 1);
    shelf.page = other;
    await editor.save();
    expect((await shelf.read(one)).things.single, isA<Sticker>());
    expect((await shelf.read(other)).things, hasLength(2));
    final before = shelf.changedAt(one);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await editor.save();
    expect(shelf.changedAt(one), before, reason: 'nothing changed, nothing written');
    editor.dispose();
  });

  testWidgets('from the journals to a book, its pages, and a new one', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final shot = GlobalKey();
    Future<void> settle([int times = 8]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    Future<void> until(Finder found) async {
      for (var i = 0; i < 150 && found.evaluate().isEmpty; i++) {
        await settle(1);
      }
      expect(found, findsWidgets);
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

    late Shelf shelf;
    late Future<Shelf> opening;
    await tester.runAsync(() async {
      opening = Shelf.open();
      shelf = await opening;
      for (var i = 1; i <= 5; i++) {
        await shelf.append(shelf.current, leaf(i));
      }
      await shelf.tear(shelf.current.pages.first);
    });
    Widget app(Widget home) => ProviderScope(
      overrides: [hasEverythingProvider.overrideWithValue(false)],
      child: RepaintBoundary(
        key: shot,
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ),
    );

    // On the home page.
    final routes = <String>[];
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.fromLTRB(22, 60, 22, 0),
            child: ListView(
              children: [
                TapedPaper(
                  color: AppTheme.sage,
                  print: PaperPrint.dots,
                  tape: const Color(0xFFF5B63F),
                  pattern: WashiPattern.hearts,
                  label: 'Digital journal',
                  onTap: () {},
                  holdsButton: true,
                  child: JournalPaper(onOpen: (route) async => routes.add(route)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await until(find.byType(Image));
    await settle();
    await save('u1');
    expect(find.byType(Image), findsNWidgets(3));
    await tester.tap(find.text('Ink stamp'));
    expect(routes, ['/canvas/things?kind=stamps&make=1']);
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(app(const JournalsPage()));
    await until(find.text('New book'));
    await settle();
    await save('u2');
    await tester.tap(find.text('Pages: 5'));
    await until(find.text('New page'));
    await until(find.byType(Image));
    await settle(30);
    await save('u3');
    // The empty one first, the newest at the end.
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text('New page'));
    await until(find.text('Pens'));
    expect(shelf.current.pages, hasLength(6));
    expect(shelf.page, shelf.current.pages.last);
    final canvas = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    (canvas.editorForTest as CanvasEditor).addSticker(allStickers[7], 1);
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await settle(14);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await settle(2);
    expect(find.text('6'), findsOneWidget);
    // With what was put on it.
    final thumb = find.descendant(
      of: find.ancestor(of: find.text('6'), matching: find.byType(Column)).first,
      matching: find.byType(Image),
    );
    await until(thumb);
    await settle();
    await save('u4');
    late Leaf last;
    await tester.runAsync(() async => last = await shelf.read(shelf.current.pages.last));
    expect(last.things, hasLength(1));

    // An empty last page isn't there twice: it's the new one.
    await tester.runAsync(() => shelf.append(shelf.current));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(JournalPagesPage(shelf.current.id)));
    await until(find.text('New page'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await settle();
    expect(find.text('7'), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await settle();
    await tester.tap(find.text('New page'));
    await until(find.text('Pens'));
    expect(shelf.current.pages, hasLength(7));
    expect(shelf.page, shelf.current.pages.last);

    // All that was collected.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(const CollectionThingsPage(kind: OwnKind.stamps)));
    await until(find.text('All stamps'));
    await settle();
    await save('u5');
    for (final (kind, title) in const [
      ('Washi', 'Make your own washi'),
      ('Paper', 'Make from a photo'),
      ('Stickers', 'All stickers'),
    ]) {
      await tester.tap(find.widgetWithText(ChoiceChip, kind));
      await settle(3);
      expect(find.text(title), findsOneWidget);
    }
    await save('u6');
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(tester.takeException(), isNull);
  });
}
