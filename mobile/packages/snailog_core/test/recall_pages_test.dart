import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/coming_back.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/recall.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart' show hobbyProvider;
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/features/share/share_page.dart';
import 'package:snailog_core/src/i18n/dates.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/routing/router.dart' show Routes;
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/hobbies.dart';
import 'support/shots.dart' show loadLetters;

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

class _Bell extends PlanBell {
  int asked = 0;
  List<PlanRing> rings = const [];
  ValueChanged<String>? onTap;
  @override
  Future<void> open(ValueChanged<String> onTap) async => this.onTap = onTap;
  @override
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async => this.rings = rings;
  @override
  Future<bool> ask() async => ++asked > 0;
  @override
  Future<bool> isExact() async => true;
}

/// "Take me back here", as it's used on the phone.
void main() {
  setUpAll(() => loadLetters(always: true));

  late Directory folder;
  late _Bell bell;
  late Shelf shelf;
  final shot = GlobalKey();
  setUp(() {
    folder = Directory.systemTemp.createTempSync('recalls');
    bell = _Bell();
  });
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

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final inAYear = monthsAfter(today, 12);

  Leaf leaf(int number, {bool rich = true}) => Leaf(
    paper: Paper(
      color: const [Color(0xFFFFF4E0), Color(0xFFE9F3EC), Color(0xFFF7E8EC)][number % 3],
    ),
    things: [
      Tape(
        id: 't$number',
        roll: allRolls[number % allRolls.length].id,
        width: 15,
        seed: 3,
        line: [Offset(8, 20.0 + number % 9), Offset(136, 25.0 + number % 9)],
      ),
      if (rich)
        Frame(
          id: 'f$number',
          pose: const Pose(Offset(74, 84), turn: -0.04),
          size: const Size(96, 62),
          line: const Color(0xFF84492A),
        ),
      Sticker(
        id: 's$number',
        picture: allStickers[number % 40],
        pose: const Pose(Offset(42, 160)),
        size: const Size(36, 36),
      ),
      Words(
        id: 'w$number',
        text: 'Hujan di Café Laut, hari ke-$number',
        style: const WordStyle(),
        pose: const Pose(Offset(74, 132)),
        size: const Size(120, 18),
      ),
    ],
  );

  Future<void> settle(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> until(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 300 && what.evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    expect(what, findsWidgets);
    await settle(tester, 3);
  }

  Future<void> becomes(WidgetTester tester, Object? Function() what, Object? wanted) async {
    for (var i = 0; i < 300 && !wrapMatcher(wanted).matches(what(), {}); i++) {
      await settle(tester, 1);
    }
    expect(what(), wanted);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    for (var i = 0; i < 300 && what.hitTestable().evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    await tester.tap(what.hitTestable().first);
    await settle(tester);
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

  Future<void> begin(
    WidgetTester tester,
    Widget Function() home, {
    int pages = 4,
    double text = 1,
    Size size = const Size(360, 800),
    ThemeData? theme,
    Future<void> Function()? before,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    await tester.runAsync(() async {
      shelf = await Shelf.open();
      await shelf.addBook(
        Book(
          id: 'trips',
          name: 'Trips',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF5C8F62)),
          pages: [for (var i = 1; i <= pages; i++) 'p$i'],
        ),
      );
      for (var i = 1; i <= pages; i++) {
        if (i <= 6) await shelf.write('p$i', leaf(i));
        shelf.labels['p$i'] = PageLabel(
          name: i == 2 ? 'At the sea' : '',
          day: i == 1 ? monthsAfter(yesterday, -12) : today,
        );
      }
      await shelf.save();
      await before?.call();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hobbyProvider.overrideWithValue(journalApp),
          preferencesProvider.overrideWithValue(preferences),
          hasEverythingProvider.overrideWithValue(false),
          planBellProvider.overrideWithValue(bell),
        ],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme ?? AppTheme.light(),
            locale: Locale(appLanguage == AppLanguage.indonesian ? 'id' : 'en'),
            supportedLocales: const [Locale('en'), Locale('id')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
              child: child!,
            ),
            routerConfig: GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => home()),
                GoRoute(
                  path: '/canvas',
                  builder: (_, _) => const Scaffold(body: Text('the journals')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> leave(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester, 3);
  }

  Recall came({bool yearly = false, List<String> things = const []}) => Recall(
    id: 'r1',
    page: 'p1',
    day: yesterday,
    yearly: yearly,
    things: things,
    words: 'Masih suka kopi yang sama? Jangan lupa telepon Ibu.',
    since: monthsAfter(yesterday, -12),
  );

  testWidgets('a page is sent ahead from its menu, changed and called off', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    await tap(tester, find.byTooltip('What to do with this page').first);
    await save(tester, 'r1');
    await tap(tester, find.text('Take me back here'));
    await until(tester, find.text('In a year'));
    await save(tester, 'r2');
    await tester.enterText(find.byType(TextField), 'Masih suka kopi yang sama?');
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls.length, 1);
    final one = shelf.recalls.values.single;
    expect(
      (one.page, one.day, one.at, one.yearly, one.words, one.things.length),
      ('p4', inAYear, 19 * 60, false, 'Masih suka kopi yang sama?', 0),
    );
    await becomes(tester, () => bell.asked, 1);
    expect(find.textContaining('See you here again on'), findsOneWidget);
    await save(tester, 'r3');

    // Changed: every year, and another hour stays as it was.
    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Take me back here'));
    await until(tester, find.text('One more day'));
    await save(tester, 'r4');
    await tap(tester, find.byIcon(Icons.edit_outlined));
    await tap(tester, find.text('In a month'));
    await tap(tester, find.byType(Switch));
    await tap(tester, find.text('Save'));
    await becomes(tester, () => shelf.recalls.values.single.yearly, true);
    expect(shelf.recalls.values.single.day, monthsAfter(today, 1));
    // A second one, and that's taken off again and put back.
    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Take me back here'));
    await tap(tester, find.text('One more day'));
    await tap(tester, find.text('In 6 months'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls.length, 2);
    await tap(tester, find.byTooltip('What to do with this page').first);
    expect(find.textContaining('2 in all'), findsOneWidget);
    await tap(tester, find.text('Take me back here'));
    await tap(tester, find.byIcon(Icons.edit_outlined));
    await tap(tester, find.text('Cancel this reminder'));
    await becomes(tester, () => shelf.recalls.length, 1);
    await until(tester, find.text('This page doesn’t come back.'));
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.recalls.length, 2);
    await leave(tester);
  });

  testWidgets('today, in a few minutes: the sheet says how far away it is', (tester) async {
    await begin(tester, () => const JournalPagesPage('trips'));
    await until(tester, find.text('New page'));
    await tap(tester, find.byTooltip('What to do with this page').first);
    await tap(tester, find.text('Take me back here'));
    // The same date a year on can't be taken for today's.
    await until(tester, find.text('Today'));
    expect(find.text('In a year'), findsNWidgets(2));
    await tap(tester, find.text('Today'));
    expect(find.text('In a year'), findsOneWidget);
    expect(find.text('That time is over already. Pick a later one.'), findsNothing);
    await save(tester, 'r2today');
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls.length, 1);
    final one = shelf.recalls.values.single;
    expect(one.day, today);
    expect(one.momentOn(one.day).isAfter(DateTime.now()), isTrue);
    expect(find.textContaining('See you here again today at'), findsOneWidget);
    // In the list it's seen which page that is, and when.
    expect(find.byType(RecallSign), findsOneWidget);
    expect(find.text(shortDay(today)), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Page 4.*Take me back here')), findsOneWidget);
    await settle(tester, 70);
    await save(tester, 'r3list');
    await leave(tester);
  });

  testWidgets('a page that’s back: its words, an answer, and both beside each other', (
    tester,
  ) async {
    await begin(
      tester,
      () => const BackPage('r1'),
      before: () => shelf.recall(came(things: ['s1'])),
    );
    await until(tester, find.text('Write an answer'));
    await settle(tester, 20);
    await save(tester, 'r5');
    expect(find.textContaining('Masih suka kopi'), findsOneWidget);
    expect(find.textContaining('From you, '), findsOneWidget);
    await tap(tester, find.text('Write an answer'));
    await until(tester, find.text('The same layout'));
    await save(tester, 'r6');
    await tap(tester, find.text('Begin'));
    await until(tester, find.byType(CanvasPage));
    await settle(tester, 20);
    await save(tester, 'r7');
    final answer = shelf.labels.entries.singleWhere((one) => one.value.answers == 'p1').key;
    expect(shelf.recalls['r1']!.waiting(DateTime.now()), isNull);
    Navigator.of(tester.element(find.byType(CanvasPage))).pop();
    await until(tester, find.text('Then'));
    await settle(tester, 20);
    expect(find.text('Now'), findsOneWidget);
    await save(tester, 'r8');
    await tap(tester, find.text('Go on next year'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recallsOn(answer).length, 1);
    expect(find.textContaining('Comes back on'), findsOneWidget);
    await save(tester, 'r9');
    await tap(tester, find.byType(Image).first);
    await until(tester, find.byType(InteractiveViewer));
    await settle(tester, 12);
    await save(tester, 'r14');
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text('Share'));
    await until(tester, find.byType(SharePage));
    await settle(tester, 20);
    await save(tester, 'r15');
    await leave(tester);
  });

  testWidgets('the bell has a small picture of the page, and leads to it', (tester) async {
    await begin(
      tester,
      () => const Scaffold(body: Text('home')),
      before: () => shelf.recall(came().but(day: inAYear)),
    );
    final there = ProviderScope.containerOf(tester.element(find.text('home')));
    await tester.runAsync(() => there.read(planRingsProvider).look(shelf));
    expect(bell.rings.single.title, '2 years ago on this page');
    final file = File(bell.rings.single.picture!);
    await becomes(tester, file.existsSync, true);
    await settle(tester);
    final (width, height) = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
      final image = (await codec.getNextFrame()).image;
      return (image.width, image.height);
    }))!;
    expect((width, height), (256, 256));
    if (_shots.isNotEmpty) file.copySync('$_shots/bell.png');
    expect(Routes.comesBack('r1'), '/canvas/back/r1');
    expect(bell.rings.single.page, 'back/r1');
    await leave(tester);
  });

  testWidgets('enough, and once more', (tester) async {
    await begin(tester, () => const BackPage('r1'), before: () => shelf.recall(came()));
    await tap(tester, find.text('That’s enough'));
    await becomes(tester, () => shelf.recalls['r1']!.waiting(DateTime.now()), null);
    await until(tester, find.text('the journals'));
    expect(find.text('It stays in your journal as it is.'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('once more, a year on', (tester) async {
    await begin(tester, () => const BackPage('r1'), before: () => shelf.recall(came()));
    await tap(tester, find.text('Remind me again'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls['r1']!.day, inAYear);
    expect(shelf.recalls['r1']!.waiting(DateTime.now()), isNull);
    await until(tester, find.text('the journals'));
    await leave(tester);
  });

  testWidgets('a bell for a page that isn’t there any more', (tester) async {
    await begin(tester, () => const BackPage('elsewhere'));
    await until(tester, find.text('This page isn’t in a journal here any more.'));
    await tap(tester, find.text('Done'));
    await until(tester, find.text('the journals'));
    await leave(tester);
  });

  testWidgets('hundreds that come back: by month, found, and called off', (tester) async {
    await begin(
      tester,
      () => const ComingBackPage(),
      pages: 320,
      before: () async {
        for (var i = 2; i <= 320; i++) {
          shelf.recalls['x$i'] = Recall(
            id: 'x$i',
            page: 'p$i',
            day: today.add(Duration(days: i * 3)),
            yearly: i % 10 == 0,
            words: i == 300 ? 'Ulang tahun Ibu' : '',
          );
        }
        await shelf.recall(came());
      },
    );
    await until(tester, find.text('All 320'));
    await settle(tester, 20);
    expect(find.text('Waiting for you'), findsOneWidget);
    await save(tester, 'r10');
    expect(find.text('At the sea'), findsOneWidget);
    await tap(tester, find.text('Every year'));
    expect(find.text('At the sea'), findsNothing);
    expect(find.text('each year'), findsNothing);
    expect(find.textContaining('· each year'), findsWidgets);
    await tap(tester, find.text('All 320'));
    await tester.enterText(find.byType(TextField), 'ulang tahun');
    await settle(tester);
    expect(find.text('Ulang tahun Ibu'), findsOneWidget);
    expect(find.text('Page 300'), findsOneWidget);
    await tap(tester, find.byTooltip('Change'));
    await save(tester, 'r11');
    await tap(tester, find.text('Cancel this reminder'));
    await becomes(tester, () => shelf.recalls.containsKey('x300'), false);
    await until(tester, find.text('Nothing matches'));
    await tap(tester, find.text('Undo'));
    await until(tester, find.text('Page 300'));
    await leave(tester);
  });

  CanvasEditor editorOn(WidgetTester tester) =>
      (tester.state(find.byType(CanvasPage)) as dynamic).editorForTest as CanvasEditor;

  testWidgets('a reminder that’s ready, put on the page', (tester) async {
    await begin(tester, () => const CanvasPage(page: 'p3'));
    await until(tester, find.text('Stickers'));
    await tap(tester, find.text('Stickers'));
    await save(tester, 'e1');
    await tap(tester, find.text('Reminder'));
    await until(tester, find.text('Hourglass'));
    await settle(tester, 10);
    await save(tester, 'e2');
    await tap(tester, find.text('Calendar'));
    await until(tester, find.text('In a year'));
    await tester.enterText(find.byType(TextField), 'Lihat lagi ya');
    await tap(tester, find.text('Remind me'));
    final editor = editorOn(tester);
    await becomes(tester, () => shelf.recalls.length, 1);
    await settle(tester, 12);
    final thing = editor.things.last as Sticker;
    final one = shelf.recalls.values.single;
    expect((one.page, one.things.single, one.day), ('p3', thing.id, inAYear));
    expect(RecallLook.of(thing.picture), (RecallLook.calendar, inAYear));
    await save(tester, 'e3');
    // Another day: what's on the page shows it.
    await tap(tester, find.text('Change'));
    await tap(tester, find.text('In 6 months'));
    await tap(tester, find.text('Save'));
    await becomes(
      tester,
      () => RecallLook.of((editor.things.last as Sticker).picture)?.$2,
      monthsAfter(today, 6),
    );
    expect(shelf.recalls.values.single.day, monthsAfter(today, 6));
    // Taken off, its reminder goes with it; undone, both are back.
    editor.remove();
    await settle(tester);
    expect(shelf.recalls, isEmpty);
    expect(find.text('Taken off the page, and its reminder with it.'), findsOneWidget);
    await save(tester, 'e4');
    await tap(tester, find.text('Undo'));
    expect(editor.things.last.id, thing.id);
    expect(shelf.recalls.values.single.day, monthsAfter(today, 6));
    // Further back, to before there was one.
    editor.undo();
    await becomes(tester, () => shelf.recalls.values.single.day, inAYear);
    editor.undo();
    await settle(tester);
    expect(shelf.recalls, isEmpty);
    editor.redo();
    await settle(tester);
    expect(shelf.recalls, hasLength(1));
    // Kept with the page.
    Navigator.of(tester.element(find.byType(CanvasPage))).maybePop();
    await settle(tester);
    await tester.runAsync(() async {
      final again = await Shelf.open();
      expect(again.recalls, hasLength(1));
      expect((await again.read('p3')).things.last.id, thing.id);
    });
    await leave(tester);
  });

  testWidgets('anything on the page can be one, several of them together as well', (tester) async {
    await begin(tester, () => const CanvasPage(page: 'p3'));
    await until(tester, find.text('Stickers'));
    final editor = editorOn(tester);
    void choose(List<String> which) => editor.use(
      () => editor.choose([
        for (final thing in editor.things)
          if (which.contains(thing.id)) thing,
      ]),
      keepChoice: true,
    );
    choose(['s3', 'w3']);
    await settle(tester);
    await save(tester, 'e5');
    await tap(tester, find.text('Remind'));
    await tap(tester, find.text('In a month'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls.length, 1);
    expect(shelf.recalls.values.single.things, unorderedEquals(['s3', 'w3']));
    await until(tester, find.text('Change'));
    await save(tester, 'e6');
    // The way back is of the reminder: the page is as it was.
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.recalls.length, 0);
    expect(editor.things, hasLength(4));
    await tap(tester, find.text('Remind'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recalls.length, 1);
    // A copy has none. One of the two gone, the other still brings it back.
    choose(['s3']);
    editor.duplicate();
    await settle(tester);
    expect(editor.recallNow, isNull);
    choose(['s3']);
    editor.remove();
    await settle(tester);
    expect(shelf.recalls, hasLength(1));
    expect(find.text('Taken off the page.'), findsOneWidget);
    choose(['w3']);
    editor.remove();
    await settle(tester);
    expect(shelf.recalls, isEmpty);
    editor.undo();
    await settle(tester);
    expect(shelf.recalls, hasLength(1));
    await leave(tester);
  });

  testWidgets('the ribbon above the page, and the whole page from its paper', (tester) async {
    await begin(
      tester,
      () => const CanvasPage(page: 'p3'),
      before: () => shelf.recall(Recall(id: 'r3', page: 'p3', day: inAYear, yearly: true)),
    );
    await until(tester, find.text('Stickers'));
    await settle(tester, 10);
    await save(tester, 'e7');
    await tap(tester, find.textContaining(shortDay(inAYear)));
    await until(tester, find.text('Cancel this reminder'));
    await tap(tester, find.text('Cancel this reminder'));
    await becomes(tester, () => shelf.recalls.length, 0);
    await settle(tester);
    expect(find.textContaining(shortDay(inAYear)), findsNothing);
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.recalls.length, 1);
    // Another page, from the books: held, and sent ahead without leaving this one.
    await tap(tester, find.text('3/4'));
    await settle(tester, 12);
    await save(tester, 'e8');
    await tester.longPress(find.text('2').hitTestable().first);
    await settle(tester);
    await save(tester, 'e9');
    await tap(tester, find.text('Take me back here'));
    await tap(tester, find.text('In 6 months'));
    await tap(tester, find.text('Remind me'));
    await becomes(tester, () => shelf.recallsOn('p2').length, 1);
    await settle(tester);
    await save(tester, 'e10');
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.recallsOn('p2').length, 0);
    await leave(tester);
  });

  testWidgets('nothing in the list, and above the journals only when there’s something', (
    tester,
  ) async {
    await begin(tester, () => const ComingBackPage());
    await until(tester, find.text('No page comes back yet'));
    await save(tester, 'r12');
    await leave(tester);
  });

  testWidgets('above the journals', (tester) async {
    await begin(tester, () => const JournalsPage(), before: () => shelf.recall(came()));
    await until(tester, find.text('Coming back'));
    await settle(tester, 20);
    expect(find.textContaining('ago'), findsOneWidget);
    await save(tester, 'r13');
    await tap(tester, find.textContaining('Masih suka kopi'));
    await until(tester, find.text('Write an answer'));
    await leave(tester);
  });

  for (final (name, size, text, dark) in [
    ('large letters', const Size(360, 800), 1.6, false),
    ('a low phone', const Size(360, 640), 1.0, false),
    ('a tablet in the dark', const Size(1180, 820), 1.0, true),
  ]) {
    testWidgets('everything fits: $name', (tester) async {
      appLanguage = AppLanguage.indonesian;
      final key = name.split(' ').last;
      final theme = dark ? AppTheme.dark() : null;
      await begin(
        tester,
        () => const BackPage('r1'),
        size: size,
        text: text,
        theme: theme,
        before: () => shelf.recall(came(yearly: true, things: ['s1'])),
      );
      await until(tester, find.text(tr('Write an answer')));
      await settle(tester, 12);
      await save(tester, 'b1$key');
      await tap(tester, find.text(tr('Write an answer')));
      await until(tester, find.text(tr('The same layout')));
      await save(tester, 'b2$key');
      await tester.ensureVisible(find.text(tr('Begin')));
      await tap(tester, find.text(tr('Begin')));
      await until(tester, find.byType(CanvasPage));
      await tap(tester, find.text(tr('Stickers')));
      await tap(tester, find.text(tr('Reminder')));
      await until(tester, find.text(tr('Hourglass')));
      await settle(tester, 10);
      await save(tester, 'b3$key');
      await tap(tester, find.text(tr('Ticket')));
      await until(tester, find.text(tr('In a year')));
      await save(tester, 'b4$key');
      await tester.ensureVisible(find.text(tr('Remind me')));
      await tap(tester, find.text(tr('Remind me')));
      await until(tester, find.text(tr('Change')));
      await settle(tester, 12);
      await save(tester, 'b5$key');
      Navigator.of(tester.element(find.byType(CanvasPage))).pop();
      await until(tester, find.text(tr('Then')));
      await settle(tester, 20);
      await save(tester, 'b6$key');
      await leave(tester);
    });

    testWidgets('the list fits: $name', (tester) async {
      appLanguage = AppLanguage.indonesian;
      final key = name.split(' ').last;
      await begin(
        tester,
        () => const ComingBackPage(),
        size: size,
        text: text,
        theme: dark ? AppTheme.dark() : null,
        pages: 12,
        before: () async {
          for (var i = 2; i <= 12; i++) {
            shelf.recalls['x$i'] = Recall(
              id: 'x$i',
              page: 'p$i',
              day: monthsAfter(today, i ~/ 3).add(Duration(days: i)),
              yearly: i.isEven,
              words: 'Jangan lupa telepon Ibu dan beli bunga',
            );
          }
          await shelf.recall(came());
        },
      );
      await until(tester, find.text(tr('Waiting for you')));
      await settle(tester, 12);
      await save(tester, 'b7$key');
      await leave(tester);
    });
  }
}
