import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

/// Throwing away, moving, copying and finding pages, as it's done on the phone.
/// The day of the last page: with its year, once that's over.
final lastDay = DateTime.now().year == 2026 ? 'December 28' : 'December 28, 2026';

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      ('MaterialIcons', ''),
      ('packages/snailog_core/Caveat', 'Caveat'),
      ('packages/snailog_core/PlusJakartaSans', 'PlusJakartaSans'),
    ]) {
      final bytes = File(
        file.isEmpty
            ? '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'
            : 'assets/fonts/$file.ttf',
      ).readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('moves'));
  tearDown(() async {
    appLanguage = AppLanguage.english;
    for (var i = 0; folder.existsSync(); i++) {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Leaf leaf(int number, {String? text}) => Leaf(
    paper: Paper(color: Colors.primaries[number % 18].shade50),
    things: [
      Tape(
        id: 't$number',
        roll: allRolls[number % allRolls.length].id,
        width: 15,
        seed: 3,
        line: [Offset(10, 20.0 + number % 9 * 6), Offset(130, 24.0 + number % 9 * 6)],
      ),
      Sticker(
        id: 's$number',
        picture: allStickers[number % 40],
        pose: const Pose(Offset(74, 130)),
        size: const Size(60, 60),
      ),
      if (text != null)
        Words(
          id: 'w$number',
          text: text,
          style: const WordStyle(),
          pose: const Pose(Offset(74, 85)),
          size: const Size(110, 20),
        ),
    ],
  );

  final shot = GlobalKey();
  late Shelf shelf;

  Future<void> settle(WidgetTester tester, [int times = 8]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> until(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 400 && what.evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    expect(what, findsWidgets);
    await settle(tester, 3);
  }

  Future<void> save(WidgetTester tester, String name) async {
    if (_shots.isEmpty) return;
    await settle(tester, 14);
    await tester.runAsync(() async {
      final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await page.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  /// "Trips" with six pages in November and December, and "Food" in another size.
  Future<void> begin(
    WidgetTester tester,
    Widget Function() home, {
    int pages = 6,
    double text = 1,
    bool pro = false,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      final trips = Book(
        id: 'trips',
        name: 'Trips',
        size: BookSize.a5,
        cover: const Cover(color: Color(0xFF5C8F62)),
        pages: [for (var i = 1; i <= pages; i++) 'p$i'],
      );
      await shelf.addBook(trips);
      for (var i = 1; i <= pages; i++) {
        await shelf.write('p$i', leaf(i, text: i == 2 ? 'Hujan di Café Laut' : null));
        final day = DateTime(2026, 12, 28).subtract(Duration(days: (pages - i) * 9));
        await shelf.label('p$i', name: i == 5 ? 'At the sea' : '', day: day);
      }
      await shelf.addBook(
        Book(
          id: 'food',
          name: 'Food',
          size: BookSize.square,
          cover: const Cover(color: Color(0xFFD9574A)),
          pages: ['f1'],
        ),
      );
      await shelf.write('f1', leaf(9, text: 'Nasi goreng'));
      await shelf.label('f1', name: '', day: DateTime(2026, 11, 3));
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(pro)],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            locale: Locale(appLanguage == AppLanguage.indonesian ? 'id' : 'en'),
            supportedLocales: const [Locale('en'), Locale('id')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
              child: child!,
            ),
            home: home(),
          ),
        ),
      ),
    );
  }

  List<String> trips() => shelf.bookById('trips')!.pages;

  /// It goes by way of the files: that takes as long as it takes.
  Future<void> becomes(WidgetTester tester, Object? Function() what, Object? wanted) async {
    final fits = wrapMatcher(wanted);
    bool done() {
      try {
        return fits.matches(what(), {});
      } on StateError {
        return false; // not one of them yet
      }
    }

    for (var i = 0; i < 400 && !done(); i++) {
      await settle(tester, 1);
    }
    expect(what(), wanted);
  }

  Future<void> roll(WidgetTester tester, Finder what) async {
    await tester.scrollUntilVisible(
      what,
      120,
      scrollable: find
          .byWidgetPredicate((one) => one is Scrollable && one.axisDirection == AxisDirection.down)
          .first,
    );
    await settle(tester, 2);
  }

  Future<void> tap(WidgetTester tester, Finder what, [int times = 5]) async {
    // Whatever comes in from the side is there first.
    for (var i = 0; i < 400 && what.hitTestable().evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    await tester.tap(what);
    await settle(tester, times);
  }

  testWidgets('a page goes to the bin, undone at once, or put back from there', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    expect(find.text(lastDay), findsOneWidget);
    expect(find.text('At the sea'), findsOneWidget);
    await save(tester, 'm1');

    await tap(tester, find.byTooltip('What to do with this page').first);
    expect(find.text('Page 6'), findsOneWidget);
    await save(tester, 'm2');
    await tap(tester, find.text('Bin'));
    await until(tester, find.text('Put page 6 in the bin?'));
    await save(tester, 'as4');
    await tap(tester, find.text('Cancel'));
    expect(trips(), hasLength(6));
    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Bin'));
    await tap(tester, find.text('Put in the bin'));
    await becomes(tester, trips, ['p1', 'p2', 'p3', 'p4', 'p5']);
    await until(tester, find.text('Page 6 is in the bin.'));
    await save(tester, 'm3');
    await tap(tester, find.text('Undo'), 8);
    await until(tester, find.text('6'));
    await becomes(tester, trips, hasLength(6));

    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Bin'));
    await tap(tester, find.text('Put in the bin'), 64);
    expect(find.text('Undo'), findsNothing, reason: 'said for a while only');
    await tap(tester, find.byTooltip('What to do with this journal'));
    await save(tester, 'm4');
    await tap(tester, find.text('The bin'));
    await until(tester, find.text('Days left: 29 · Trips'));
    await save(tester, 'm5');
    await tap(tester, find.text('Days left: 29 · Trips'));
    await save(tester, 'm6');
    await tap(tester, find.text('Put back'));
    expect(find.text('Back in “Trips”.'), findsOneWidget);
    expect(find.text('Nothing in the bin'), findsOneWidget);
    await save(tester, 'm7');
    await becomes(tester, () => trips().last, 'p6');
    await tap(tester, find.byType(BackButton));
    expect(find.text('6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a name and a day for a page', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Page 6'));
    expect(find.text('Name and date'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Home again');
    await save(tester, 'm8');
    await tap(tester, find.text(lastDay).hitTestable());
    await tap(tester, find.text('24'));
    await tap(tester, find.text('OK'));
    await tap(tester, find.text('Save'));
    expect((shelf.nameOf('p6'), shelf.dayOf('p6')), ('Home again', DateTime(2026, 12, 24)));
    expect(find.text('Home again'), findsOneWidget);
  });

  testWidgets('held and dragged, a page gets another place', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    // The newest first: 6 beside the new one, then 5 and 4.
    final finger = await tester.startGesture(tester.getCenter(find.text('6')));
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester, 2);
    expect(find.text('Chosen: 1'), findsOneWidget);
    final four = tester.getCenter(find.text('4'));
    for (var i = 0; i < 5; i++) {
      await finger.moveTo(four + Offset(110, -60.0 + i));
      await settle(tester, 1);
    }
    await save(tester, 'm9');
    await finger.up();
    await settle(tester);
    // On the right of 4: before it in the book.
    await becomes(tester, trips, ['p1', 'p2', 'p3', 'p6', 'p4', 'p5']);
    expect(find.text('Moved.'), findsOneWidget);
    expect(find.text('Chosen: 1'), findsNothing);
    await tap(tester, find.text('Undo'), 8);
    await becomes(tester, trips, ['p1', 'p2', 'p3', 'p4', 'p5', 'p6']);

    // Only held: it's chosen, and stays where it is.
    await tester.longPress(find.text('6'));
    await settle(tester, 3);
    expect(find.text('Chosen: 1'), findsOneWidget);
    await tap(tester, find.text('5'), 2);
    expect(find.text('Chosen: 2'), findsOneWidget);
    await save(tester, 'm10');
    // Back leaves the choosing, not the journal.
    await tester.binding.handlePopRoute();
    await settle(tester, 3);
    expect(find.text('Trips'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('near the edge the list goes on by itself while a page is dragged', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'), pages: 20);
    await until(tester, find.text('New page'));
    final finger = await tester.startGesture(tester.getCenter(find.text('20')));
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 40 && find.text('3').hitTestable().evaluate().isEmpty; i++) {
      await finger.moveTo(Offset(200, 690.0 + i % 2));
      await settle(tester, 1);
    }
    expect(find.text('3').hitTestable(), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await finger.moveTo(tester.getCenter(find.text('3')) + Offset(12, -60.0 + i));
      await settle(tester, 1);
    }
    await finger.up();
    await settle(tester);
    await becomes(tester, () => trips().take(5), ['p1', 'p2', 'p3', 'p20', 'p4']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('several to another journal, of another size, and back again', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    await tester.longPress(find.text('6'));
    await settle(tester, 3);
    await tap(tester, find.text('5'), 2);
    await tap(tester, find.text('Move'));
    await until(tester, find.text('Move pages (2)'));
    expect(find.text('Where it is now'), findsOneWidget);
    await save(tester, 'm11');
    // Where they are already there's nothing to do.
    await tap(tester, find.text('Move here'));
    expect(find.text('Move pages (2)'), findsOneWidget);
    await tap(tester, find.text('Change'));
    await tap(tester, find.text('Food'));
    await until(tester, find.text('At the end'));
    expect(
      find.text('This journal has another size: what’s on the page is made to fit.'),
      findsOneWidget,
    );
    await tap(tester, find.widgetWithText(InkWell, 'At the start'));
    await save(tester, 'm12');
    await tap(tester, find.text('Move here'), 10);
    await until(tester, find.text('Moved to “Food”.'));
    await settle(tester, 6);
    await becomes(tester, () => shelf.bookById('food')!.pages, ['p5', 'p6', 'f1']);
    await becomes(tester, trips, ['p1', 'p2', 'p3', 'p4']);
    expect(find.text('Moved to “Food”.'), findsOneWidget);
    await tap(tester, find.text('Undo'), 10);
    await until(tester, find.text('6'));
    await becomes(tester, () => shelf.bookById('food')!.pages, ['f1']);
    await becomes(tester, trips, hasLength(6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a copy, right after the page itself', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    await tap(tester, find.byTooltip('What to do with this page').at(1));
    await tap(tester, find.text('Copy'));
    await until(tester, find.text('Copy page 5'));
    expect(find.text('Between page 5 and 6'), findsOneWidget);
    // Tapped on a page before it: it goes there.
    await save(tester, 'm13');
    await tap(tester, find.text('Copy here'), 10);
    await until(tester, find.text('Copied.'));
    await settle(tester, 6);
    await becomes(tester, trips, hasLength(7));
    await becomes(tester, () => shelf.nameOf(trips()[5]), 'At the sea');
    expect(find.text('Copied.'), findsOneWidget);
    await tap(tester, find.text('Undo'), 10);
    await becomes(tester, trips, hasLength(6));
    await becomes(tester, () => shelf.inBin, isEmpty);
  });

  testWidgets('without PRO a copy needs washi for it', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    final roll = allRolls.firstWhere((one) => !endlessRolls.contains(one.id));
    await tester.runAsync(
      () => shelf.write(
        'p6',
        Leaf(
          things: [
            for (var i = 0; i < 11; i++)
              Tape(
                id: 'x$i',
                roll: roll.id,
                width: 15,
                seed: 1,
                line: [Offset(10, 9.0 * i + 5), Offset(130, 9.0 * i + 5)],
              ),
          ],
        ),
      ),
    );
    await until(tester, find.text('New page'));
    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Copy'));
    await until(tester, find.text('Copy here'));
    await tap(tester, find.text('Copy here'));
    expect(find.text('Not enough washi for a copy'), findsOneWidget);
    await save(tester, 'm14');
    await becomes(tester, trips, hasLength(6));
  });

  testWidgets('hundreds of pages: to a far place with the slider', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'), pages: 312);
    await until(tester, find.text('New page'));
    await save(tester, 'm15');
    await tap(tester, find.text('283–312 of 312'));
    expect(find.text('Apr 2026 – Dec 2026'), findsOneWidget);
    await save(tester, 'm16');
    await tap(tester, find.text('283–312').last);
    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Move'));
    await until(tester, find.byType(Slider));
    final slider = tester.getRect(find.byType(Slider));
    await tester.tapAt(slider.centerLeft + Offset(slider.width * 0.35, 0));
    await settle(tester);
    expect(find.textContaining('Between page 10'), findsOneWidget);
    await save(tester, 'm17');
    await tap(tester, find.text('Move here'), 10);
    await becomes(tester, () => trips().indexOf('p312'), inInclusiveRange(90, 112));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a whole journal: thrown away, back, and gone for good', (tester) async {
    await begin(tester, () => const JournalsPage());
    await until(tester, find.text('New book'));
    await save(tester, 'n1');
    Future<void> throwIt() async {
      // Its name is on the cover, which isn't a text.
      await tester.longPress(find.text('Pages: 6'));
      await settle(tester, 4);
      await tester.ensureVisible(find.text('Throw away the journal'));
      await tap(tester, find.text('Throw away the journal'));
      expect(find.text('Put “Trips” in the bin?'), findsOneWidget);
      await save(tester, 'n2');
      await tap(tester, find.text('Put in the bin'));
      await becomes(tester, () => shelf.bookById('trips'), isNull);
    }

    await throwIt();
    await until(tester, find.text('“Trips” is in the bin.'));
    await save(tester, 'n3');
    await tap(tester, find.text('Undo'));
    await until(tester, find.text('Pages: 6'));

    await throwIt();
    unawaited(shelf.throwPages(['f1']));
    await becomes(tester, () => shelf.inBin.length, 2);
    shelf.arrived.value++;
    await settle(tester, 3);
    await tap(tester, find.byTooltip('The bin, 2'));
    await until(tester, find.text('Journals · 1'));
    await save(tester, 'n4');
    await tap(tester, find.text('Journals · 1'));
    expect(find.text('Page 1'), findsNothing);
    await tap(tester, find.text('Trips'));
    await save(tester, 'n5');
    await tap(tester, find.text('Delete forever'));
    expect(find.text('Delete it forever?'), findsOneWidget);
    await tap(tester, find.text('Delete forever').last);
    await becomes(tester, () => shelf.inBin.single.pages, ['f1']);
    // Chosen, and put back.
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.byTooltip('The bin, 1'));
    await until(tester, find.text('Page 1'));
    await tester.longPress(find.text('Page 1'));
    await settle(tester, 3);
    expect(find.text('Chosen: 1'), findsOneWidget);
    await save(tester, 'n6');
    await tap(tester, find.text('Put back'));
    await becomes(tester, () => shelf.inBin, isEmpty);
    await becomes(tester, () => shelf.bookById('food')!.pages, contains('f1'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page is found by its words, and by the month', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    await tap(tester, find.byTooltip('Find a page'));
    await until(tester, find.text('December 2026'));
    await save(tester, 'n7');
    await tester.enterText(find.byType(TextField), 'cafe');
    await until(tester, find.textContaining('Hujan di Café Laut', findRichText: true));
    expect(find.text('Page 2'), findsOneWidget);
    await save(tester, 'n8');
    // In the other journal.
    await tester.enterText(find.byType(TextField), 'goreng');
    await until(tester, find.text('Nothing matches'));
    await tap(tester, find.text('All journals'));
    expect(find.textContaining('Food'), findsOneWidget);
    await tap(tester, find.byTooltip('Clear search'));
    await tap(tester, find.text('November 2026'));
    expect(find.text('Pages: 3'), findsOneWidget);
    await save(tester, 'n9');
    // Out of the month first, then out of here.
    await tester.binding.handlePopRoute();
    await settle(tester, 3);
    expect(find.text('December 2026'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'sea');
    await until(tester, find.text('At the sea'));
    await tap(tester, find.text('At the sea'), 12);
    expect(find.byType(CanvasPage), findsOneWidget);
    await becomes(tester, () => shelf.page, 'p5');
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on the canvas: a page held among the books', (tester) async {
    await begin(tester, () => const CanvasPage(page: 'p6'));
    await until(tester, find.text('Pens'));
    await tap(tester, find.textContaining('6/6'));
    await tester.ensureVisible(find.text('5'));
    await tester.longPress(find.text('6').last);
    await settle(tester);
    await save(tester, 'n10');
    await tap(tester, find.text('Bin').last);
    await tap(tester, find.text('Put in the bin'));
    await becomes(tester, trips, ['p1', 'p2', 'p3', 'p4', 'p5']);
    await becomes(tester, () => shelf.page, 'p5');
    await until(tester, find.text('Page 6 is in the bin.'));
    await save(tester, 'n11');
    await tester.ensureVisible(find.text('Undo'));
    await tap(tester, find.text('Undo'), 8);
    await becomes(tester, trips, hasLength(6));
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page gets a tab and is seen at the top', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    expect(find.text('Marked'), findsNothing);
    await tap(tester, find.byTooltip('What to do with this page').at(1));
    await tap(tester, find.text('Mark'));
    expect(find.text('Mark page 5'), findsOneWidget);
    expect(find.text('Take the tab off'), findsNothing);
    await tap(tester, find.bySemanticsLabel('blue'));
    await tester.enterText(find.byType(TextField), ' Beach ');
    await settle(tester, 3);
    await save(tester, 'tab1');
    await tap(tester, find.text('Put the tab on'), 10);
    expect(shelf.tabOf('p5'), const PageTab(TabColour.blue, 'Beach'));
    expect(shelf.nameOf('p5'), 'At the sea', reason: 'it keeps its name');
    expect(find.text('Marked'), findsOneWidget);
    expect(find.text('All pages'), findsOneWidget);
    // At the top and in its own place.
    expect(find.text('Beach'), findsNWidgets(2));
    expect(trips(), ['p1', 'p2', 'p3', 'p4', 'p5', 'p6'], reason: 'nothing moved');
    await save(tester, 'tab2');

    // Its name changed, the tab stays; and folded away it's one line.
    unawaited(shelf.label('p5', name: 'Sea', day: null));
    await becomes(tester, () => shelf.nameOf('p5'), 'Sea');
    expect(shelf.tabOf('p5'), isNotNull);
    await tap(tester, find.text('Marked'));
    expect(find.text('Beach'), findsOneWidget);
    await tap(tester, find.text('Marked'));

    // Taken off, and on again at once.
    await tester.longPress(find.text('Beach').first);
    await settle(tester, 4);
    expect(find.text('Mark'), findsNothing, reason: 'it has one');
    await save(tester, 'tab5');
    await tap(tester, find.text('Edit tab'));
    await tap(tester, find.text('Take the tab off'));
    expect(shelf.tabOf('p5'), isNull);
    expect(find.text('Marked'), findsNothing);
    await tap(tester, find.text('Undo'), 8);
    expect(shelf.tabOf('p5'), const PageTab(TabColour.blue, 'Beach'));
    await until(tester, find.text('Marked'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('several pages get one tab, and are seen by its kind', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await tester.runAsync(() => shelf.mark(['p1'], const PageTab(TabColour.green)));
    await until(tester, find.text('Marked'));
    await tap(tester, find.byTooltip('What to do with this journal'));
    await tap(tester, find.text('Choose pages'));
    await tap(tester, find.text('6'));
    await roll(tester, find.text('5'));
    await tap(tester, find.text('5'));
    await tap(tester, find.byTooltip('Mark'));
    expect(find.text('Mark pages (2)'), findsOneWidget);
    await tap(tester, find.text('Important'));
    await save(tester, 'tab3');
    await tap(tester, find.text('Put the tab on'), 8);
    expect(shelf.markedIn(shelf.bookById('trips')!), ['p6', 'p5', 'p1']);
    // Where it was in the list: there were some already.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await settle(tester, 4);
    expect(find.text('All 3'), findsOneWidget);
    await save(tester, 'tab4');
    await tap(tester, find.text('Important 2'));
    expect(find.text('Page 1'), findsNothing);
    expect(find.text('Page 6'), findsOneWidget);
    await tap(tester, find.text('All 3'));
    expect(find.text('Page 1'), findsOneWidget);

    // Found from the search as well: all of them, and by the word on the tab.
    await tap(tester, find.byTooltip('Find a page'));
    await until(tester, find.text('Marked'));
    await save(tester, 'tab5');
    await tap(tester, find.text('Marked'));
    expect(find.text('Pages: 3'), findsOneWidget);
    await tap(tester, find.text('Important 2'));
    expect(find.text('Pages: 2'), findsOneWidget);
    await save(tester, 'tab6');
    await tester.enterText(find.byType(TextField), 'import');
    await settle(tester, 6);
    expect(find.text('Pages: 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hundreds of pages with a tab, in large Indonesian letters', (tester) async {
    appLanguage = AppLanguage.indonesian;
    await begin(tester, () => const JournalPagesPage('trips'), pages: 312, text: 1.4);
    await tester.runAsync(() async {
      for (final (index, tab) in [
        PageTab(TabColour.red, tr('Important')),
        const PageTab(TabColour.blue, 'Pekerjaan rumah sakit'),
        const PageTab(TabColour.yellow),
      ].indexed) {
        await shelf.mark([for (var i = 1 + index; i <= 312; i += 3) 'p$i'], tab);
      }
    });
    await until(tester, find.text('Ditandai'));
    expect(find.text('Semua 312'), findsOneWidget);
    await save(tester, 'tab7');
    // Only those that are seen are there.
    expect(find.text('Halaman 312'), findsOneWidget);
    expect(find.text('Halaman 200'), findsNothing);
    await roll(tester, find.byTooltip('Pilihan untuk halaman ini').first);
    await tap(tester, find.byTooltip('Pilihan untuk halaman ini').first);
    await save(tester, 'tab8');
    await tap(tester, find.text('Edit tanda'));
    await save(tester, 'tab9');
    expect(tester.takeException(), isNull);
  });

  testWidgets('with large letters, in Indonesian', (tester) async {
    appLanguage = AppLanguage.indonesian;
    await begin(tester, () => const JournalPagesPage('trips'), text: 1.4);
    await until(tester, find.text('Halaman baru'));
    await save(tester, 'x1');
    await tap(tester, find.byTooltip(tr('What to do with this page')).first);
    await save(tester, 'x2');
    await tap(tester, find.text('Pindahkan'));
    await until(tester, find.text('Pindahkan ke sini'));
    await save(tester, 'x3');
    await tap(tester, find.byType(BackButton));
    await tester.longPress(find.text('6'));
    await settle(tester, 3);
    await save(tester, 'x4');
    await tap(tester, find.text('Buang'));
    await until(tester, find.text(tr('Put in the bin')));
    await save(tester, 'as9');
    await tap(tester, find.text(tr('Put in the bin')));
    await tap(tester, find.byTooltip(tr('Find a page')));
    await until(tester, find.text('November 2026'));
    await save(tester, 'x5');
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.byTooltip(tr('What to do with this journal')));
    await save(tester, 'x6');
    await tester.ensureVisible(find.text('Tempat sampah'));
    await tap(tester, find.text('Tempat sampah'));
    await save(tester, 'x7');
    expect(tester.takeException(), isNull);
  });
}
