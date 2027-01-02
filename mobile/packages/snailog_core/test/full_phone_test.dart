import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// A phone with no room left: nothing goes missing, nothing is there by half, and they're
/// told. A folder nothing can be put in does the same to the app.
void main() {
  late Directory folder;
  void full(bool now) =>
      expect(Process.runSync('chmod', [now ? '555' : '755', folder.path]).exitCode, 0);

  setUp(() => folder = Directory.systemTemp.createTempSync('full'));
  tearDown(() {
    full(false);
    folder.deleteSync(recursive: true);
  });

  final aSticker = Leaf(
    things: [
      Sticker(
        id: 's',
        picture: allStickers.first,
        pose: const Pose(Offset(74, 120)),
        size: const Size(60, 60),
      ),
    ],
  );

  test('pages, books and things of one’s own are there whole, or not at all', () async {
    final shelf = await Shelf.open(folder);
    final book = shelf.current;
    final first = await shelf.append(book, aSticker);
    const washi = OwnWashi(id: 'own_1', color: Color(0xFFAA3344), pictures: ['heart']);
    const paper = PhotoPaper(id: 'paper_1', average: Color(0xFFDDCCBB), strength: 0.4);
    await shelf.keepWashi(washi);
    await shelf.keepPaper(paper, png: [1]);
    final (pages, books) = ([...book.pages], [...shelf.books]);
    final (current, page) = (shelf.book, shelf.page);

    full(true);
    final lost = throwsA(isA<FileSystemException>());
    await expectLater(shelf.append(book, aSticker), lost);
    await expectLater(shelf.insert([const Leaf(), aSticker]), lost);
    await expectLater(
      shelf.addBook(
        Book(
          id: freshId(),
          name: 'Trips',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF123456)),
          pages: [freshId()],
        ),
      ),
      lost,
    );
    await expectLater(
      shelf.keepLayout(Layout(id: 'mine', name: 'Mine', size: BookSize.a5.page, things: const [])),
      lost,
    );
    await expectLater(shelf.addSticker([1, 2, 3], 1), lost);
    await expectLater(shelf.addStamp([1, 2, 3]), lost);
    // Another look for what there was.
    await expectLater(
      shelf.keepWashi(const OwnWashi(id: 'own_1', color: Color(0xFF000000), pictures: ['heart'])),
      lost,
    );
    await expectLater(
      shelf.keepPaper(const PhotoPaper(id: 'paper_1', average: Color(0xFF000000), strength: 1)),
      lost,
    );
    await expectLater(
      shelf.keepWashi(const OwnWashi(id: 'own_2', color: Color(0xFF0000FF), pictures: ['heart'])),
      lost,
    );
    await shelf.written;

    expect(book.pages, pages);
    expect(shelf.books, books);
    expect((shelf.book, shelf.page), (current, page));
    expect([...shelf.layouts, ...shelf.stickers, ...shelf.stamps], isEmpty);
    expect((shelf.washi.single, shelf.papers.single), (washi, paper));
    expect((ownWashi['own_1'], photoPapers['paper_1']), (washi, paper));
    expect(ownWashi.keys, isNot(contains('own_2')));

    // With room again it all works, and what was there still is.
    full(false);
    final next = await shelf.append(book, aSticker);
    final again = await Shelf.open(folder);
    expect(again.current.pages, [...pages, next]);
    expect((await again.read(first)).things, hasLength(1));
  });

  test('the page someone is at stays as it was last kept', () async {
    final shelf = await Shelf.open(folder);
    final page = await shelf.append(shelf.current, aSticker);
    full(true);
    await expectLater(shelf.write(page, const Leaf()), throwsA(isA<FileSystemException>()));
    full(false);
    expect((await shelf.read(page)).things, hasLength(1));
  });

  testWidgets('a new page that can’t be made: told, and still on the one before', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    Future<void> settle([int times = 8]) async {
      for (var i = 0; i < times; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(false)],
        child: MaterialApp(theme: AppTheme.light(), home: const CanvasPage()),
      ),
    );
    for (var i = 0; i < 40 && find.byTooltip('Add a page').evaluate().isEmpty; i++) {
      await settle(2);
    }
    final canvas = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    final editor = canvas.editorForTest as CanvasEditor;
    editor.addSticker(allStickers[2], 1);
    await settle(4);
    await tester.runAsync(editor.save);
    final (book, page) = (editor.shelf.current, editor.shelf.page);

    // `journal_canvas` lies in it.
    final inner = Directory('${folder.path}/journal_canvas');
    Process.runSync('chmod', ['555', inner.path]);
    addTearDown(() => Process.runSync('chmod', ['755', inner.path]));
    await tester.tap(find.byTooltip('Add a page'));
    await settle();
    await tester.tap(find.text('Public'));
    await settle();
    await tester.tap(find.text('Begin'));
    await settle();
    expect(find.text('This couldn’t be saved. Is your phone full?'), findsOneWidget);
    expect((book.pages.length, editor.shelf.page), (1, page));
    expect(editor.things, hasLength(1));
    expect(editor.shelf.posts, isEmpty); // and that one didn't become public instead
    Process.runSync('chmod', ['755', inner.path]);
    await tester.pumpWidget(const SizedBox());
    await settle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('journals that can’t be opened: that’s said, and they can try again', (tester) async {
    var root = folder.path;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root,
    );
    Future<void> until(Finder found) async {
      for (var i = 0; i < 60 && found.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(found, findsOneWidget);
    }

    for (final (page, there) in [
      (const JournalsPage(), find.text('New book')),
      (const CanvasPage(), find.text('Stickers')),
    ]) {
      // Something else lies where they should be. Elsewhere each time: once open, a shelf
      // stays open.
      root = folder.createTempSync().path;
      final inTheWay = File('$root/journal_canvas')..writeAsStringSync('?');
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [hasEverythingProvider.overrideWithValue(false)],
          child: MaterialApp(theme: AppTheme.light(), home: page),
        ),
      );
      await until(find.text('Couldn\'t load this'));
      inTheWay.deleteSync();
      await tester.tap(find.text('Try again'));
      await until(there);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(seconds: 1));
    }
  });

  test('journals of an account that’s gone go with it', () async {
    final shelf = await Shelf.open(folder);
    await shelf.append(shelf.current, aSticker);
    await Shelf.erase(folder.path);
    expect(folder.existsSync(), isFalse);
    final anew = await Shelf.open(folder);
    expect(anew.current.pages, hasLength(1));
    expect(anew.anew, isTrue);
  });
}
