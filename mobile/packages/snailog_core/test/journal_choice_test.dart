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
import 'package:snailog_core/src/routing/router.dart';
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
  setUp(() => folder = Directory.systemTemp.createTempSync('choice'));
  tearDown(() => folder.deleteSync(recursive: true));

  final now = DateTime.now();
  var count = 0;

  /// An id as something gets that was made [days] ago.
  String idFrom(int days) =>
      '${now.subtract(Duration(days: days)).microsecondsSinceEpoch.toRadixString(36)}'
      '${(1000 + count++).toRadixString(36)}';

  Book book(String name, {int days = 100, List<int> pages = const [100]}) => Book(
    id: idFrom(days),
    name: name,
    size: BookSize.a5,
    cover: const Cover(color: Color(0xFFE8B15A)),
    pages: [for (final page in pages) idFrom(page)],
  );

  /// Someone was at [page] so many [days] ago.
  void satAt(Shelf shelf, String page, int days) {
    final at = now.subtract(Duration(days: days)).millisecondsSinceEpoch;
    shelf.times['${page}_${at.toRadixString(36)}'] = 60;
  }

  group('the most used journal first', () {
    late Shelf shelf;
    setUp(() async {
      shelf = await Shelf.open(folder);
      shelf.books.clear();
    });

    List<String> order() => [for (final one in booksByUse(shelf)) one.name];

    test('the one with the most done in it, whichever was open last', () {
      final (trips, garden) = (book('Trips'), book('Garden', pages: [100, 90]));
      shelf.books.addAll([trips, garden]);
      for (var days = 1; days <= 6; days++) {
        satAt(shelf, garden.pages.first, days);
      }
      satAt(shelf, trips.pages.first, 0);
      shelf.book = trips.id;
      expect(order(), ['Garden', 'Trips']);
    });

    test('what was done lately counts for more than long ago', () {
      final (old, fresh) = (book('Old', days: 700, pages: [700]), book('Fresh'));
      shelf.books.addAll([old, fresh]);
      for (var days = 690; days > 670; days--) {
        satAt(shelf, old.pages.first, days);
      }
      satAt(shelf, fresh.pages.first, 2);
      satAt(shelf, fresh.pages.first, 9);
      expect(order(), ['Fresh', 'Old']);
    });

    test('one that was just made is near the top; without use, as they stand', () {
      shelf.books.addAll([
        book('A', days: 900, pages: [900]),
        book('B', days: 900, pages: [900]),
        book('New', days: 0, pages: [0]),
      ]);
      expect(order().first, 'New');
      // Nothing is lost on the way, whatever its id looks like.
      shelf.books.add(
        Book(
          id: 'odd',
          name: 'Odd',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF123456)),
          pages: ['page'],
        ),
      );
      expect(order(), hasLength(4));
    });
  });

  testWidgets('a new page from home: into which of forty journals', (tester) async {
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

    late Shelf shelf;
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      shelf.books.clear();
      for (var n = 1; n <= 40; n++) {
        shelf.books.add(book(n == 33 ? 'Garden' : 'Journal $n'));
      }
      // The third is used the most, though the last page was made in another.
      for (var days = 1; days < 9; days++) {
        satAt(shelf, shelf.books[2].pages.first, days);
      }
      shelf
        ..book = shelf.books[20].id
        ..page = shelf.books[20].pages.first;
      await shelf.save();
    });

    final shot = GlobalKey();
    final routes = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(false)],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListView(children: [JournalPaper(onOpen: (route) async => routes.add(route))]),
            ),
          ),
        ),
      ),
    );
    await settle(3);
    Future<void> ask() async {
      await tester.tap(find.text('New page'));
      await settle();
      expect(find.text('In which journal?'), findsOneWidget);
    }

    // Changed their mind: still at home, and nothing was made.
    await ask();
    if (_shots.isNotEmpty) {
      await tester.runAsync(() async {
        final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final png = await (await page.toImage(pixelRatio: 2))
            .toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/choice.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await tester.tapAt(const Offset(180, 20));
    await settle();
    expect(find.text('In which journal?'), findsNothing);
    expect(routes, isEmpty);
    expect(shelf.books.every((one) => one.pages.length == 1), isTrue);

    // The most used, a few at a time.
    await ask();
    final names = find.textContaining(RegExp('^(Journal |Garden)'));
    expect(names, findsNWidgets(5));
    expect(tester.widget<Text>(names.first).data, 'Journal 3');
    expect(find.text('Pages: 1'), findsNWidgets(5));
    await tester.tap(find.text('Show more (35)'));
    await settle(2);
    expect(find.textContaining(RegExp('^(Journal |Garden)')), findsNWidgets(15));

    // Looked for by its name, in either case.
    await tester.enterText(find.byType(TextField), 'gARd');
    await settle();
    expect(names, findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nothing called this');
    await settle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'garden');
    await settle();
    await tester.tap(find.text('Garden'));
    await settle();
    expect(routes, [Routes.canvasNew(shelf.books[32].id)]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(2);
  });

  testWidgets('the page lands in the journal it was for', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    late Shelf shelf;
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      shelf.books.addAll([book('Trips'), book('Garden')]);
      // An empty last page would be the one to begin on.
      await shelf.write(
        shelf.books.last.pages.single,
        Leaf(
          things: [
            Sticker(
              id: 's',
              picture: allStickers.first,
              pose: const Pose(Offset(70, 90)),
              size: const Size(50, 50),
            ),
          ],
        ),
      );
      await shelf.save();
    });
    final garden = shelf.books.last;
    expect(shelf.current.name, isNot('Garden'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(false)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: JournalsPage(newPage: true, book: garden.id),
        ),
      ),
    );
    Future<void> until(Finder found) async {
      for (var i = 0; i < 200 && found.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(found, findsWidgets);
    }

    await until(find.text('Who is this page for?'));
    expect(find.text('In which journal?'), findsNothing); // that was asked at home
    await tester.pump(const Duration(seconds: 1)); // until it has slid in
    await tester.tap(find.text('Private').last);
    await until(find.byType(CanvasPage));
    expect(garden.pages, hasLength(2));
    expect(shelf.current, garden);
    final canvas = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    expect((canvas.editorForTest as CanvasEditor).shelf.page, garden.pages.last);
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  });
}
