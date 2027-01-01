import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/routing/router.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/shots.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

class _Bell extends PlanBell {
  int asked = 0;

  @override
  Future<void> open(ValueChanged<String> onTap) async {}
  @override
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async {}
  @override
  Future<bool> ask() async => ++asked > 0;
  @override
  Future<bool> isExact() async => true;
}

/// The planners as the home page tells of them.
void main() {
  setUpAll(() => loadLetters(always: true));
  // The card is about the real day.
  final day = dateOf(DateTime.now());
  late Directory folder;
  late _Bell bell;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('today');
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

  final shot = GlobalKey();
  late Shelf shelf;

  Future<void> settle(WidgetTester tester, [int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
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

  Future<void> becomes(WidgetTester tester, Object? Function() what, Object? wanted) async {
    final fits = wrapMatcher(wanted);
    for (var i = 0; i < 400 && !fits.matches(what(), {}); i++) {
      await settle(tester, 1);
    }
    expect(what(), wanted);
    await settle(tester, 2);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await until(tester, what);
    await tester.ensureVisible(what.first);
    await tester.pump();
    await tester.tap(what.first, warnIfMissed: false);
    await settle(tester);
  }

  Future<void> save(WidgetTester tester, String name) async {
    if (_shots.isEmpty) return;
    await settle(tester, 10);
    await tester.runAsync(() async {
      final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await page.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<Book> planner(String id, String name, {PlanEach each = PlanEach.day}) async {
    final book = Book(
      id: id,
      name: name,
      size: BookSize.a5,
      cover: const Cover(color: Color(0xFF84492A)),
      pages: [planPage(id, each.startOf(day))],
    );
    await shelf.addPlanner(book, const PlanLook().but(each: each), day);
    return book;
  }

  Future<void> put(
    String planner,
    String text, {
    int? hour,
    int row = 0,
    int ahead = 0,
    bool done = false,
  }) => shelf.putEntry(
    PlanEntry(
      id: text,
      planner: planner,
      day: dayAfter(day, ahead),
      kind: hour == null ? PlanKind.task : PlanKind.plan,
      text: text,
      begins: hour == null ? null : hour * 60,
      place: hour == null ? row : null,
      done: done,
    ),
  );

  DateTime at(int hour, [int minute = 0]) => DateTime(day.year, day.month, day.day, hour, minute);

  group('what is said', () {
    setUp(() async => shelf = await Shelf.open(Directory('${folder.path}/own')));

    test('nothing without a planner', () {
      final today = PlannerToday(shelf, at(9));
      expect(today.planners, isEmpty);
      expect([...today.tasks, ?today.next, ...today.left], isEmpty);
      expect(today.until, dayAfter(day));
    });

    test('the tasks of all planners, what comes next, and what was left', () async {
      await planner('b1', 'Home');
      await planner('b2', 'Work', each: PlanEach.week);
      await put('b1', 'water the plants', row: 1);
      await put('b1', 'order a cake', done: true);
      await put('b2', 'send the letter');
      await put('b1', 'dentist', hour: 14);
      await put('b2', 'meeting', hour: 11);
      await put('b1', 'swim', hour: 8, ahead: 1);
      await put('b1', 'old one', ahead: -2);
      await put('b1', 'old and done', ahead: -2, row: 1, done: true);

      final morning = PlannerToday(shelf, at(9));
      expect(morning.tasks.map((one) => one.text).toSet(), {
        'water the plants',
        'order a cake',
        'send the letter',
      });
      expect(morning.next!.text, 'meeting');
      expect(morning.until, at(11, 15));
      expect(
        [for (final (book, some) in morning.left) (book.id, some.single.text)],
        [('b1', 'old one')],
      );
      // It has just begun; then the next one is told of, and at last that of tomorrow.
      expect(PlannerToday(shelf, at(11, 10)).next!.text, 'meeting');
      expect(PlannerToday(shelf, at(11, 15)).next!.text, 'dentist');
      final evening = PlannerToday(shelf, at(20));
      expect((evening.next!.text, evening.next!.day), ('swim', dayAfter(day)));
      expect(evening.until, dayAfter(day));
    });

    test('it is told when something is planned, wherever that is done', () async {
      await planner('b1', 'Home');
      final before = shelf.planned.value;
      await put('b1', 'water the plants');
      expect(shelf.planned.value, greaterThan(before));
    });

    test('hundreds of planners and tasks', () async {
      for (var i = 0; i < 200; i++) {
        final id = 'b$i';
        shelf.books.add(
          Book(
            id: id,
            name: 'Planner $i',
            size: BookSize.a5,
            cover: const Cover(color: Color(0xFF84492A)),
            pages: [planPage(id, day)],
          ),
        );
        shelf.plans.take('planner', id, const PlanLook().toJson());
        for (var row = 0; row < 20; row++) {
          shelf.plans.put(
            PlanEntry(
              id: '$id-$row',
              planner: id,
              day: day,
              kind: PlanKind.task,
              text: 'task $row',
              place: row,
            ),
          );
        }
      }
      final watch = Stopwatch()..start();
      final today = PlannerToday(shelf, at(9));
      expect((today.planners.length, today.tasks.length), (200, 4000));
      expect(watch.elapsedMilliseconds, lessThan(1500));
    });

    test('there is always a journal, and planners are not one', () async {
      expect(shelf.journals, hasLength(1));
      await planner('b1', 'Home');
      expect(shelf.journals.single.name, 'Daily journal');
      expect(shelf.planners.single.name, 'Home');
      final undo = await shelf.throwBook(shelf.journals.single);
      expect(shelf.journals, hasLength(1));
      await undo();
      expect((shelf.journals.length, shelf.planners.length), (1, 1));
      // And after the app was closed.
      await shelf.save();
      final again = await Shelf.open(Directory('${folder.path}/own'));
      expect((again.journals.length, again.planners.length), (1, 1));
    });
  });

  group('the card', () {
    late List<String> routes;

    Future<void> begin(
      WidgetTester tester, {
      Future<void> Function()? filled,
      double text = 1,
      Widget? home,
    }) async {
      routes = [];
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
        await filled?.call();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hasEverythingProvider.overrideWithValue(false),
            planBellProvider.overrideWithValue(bell),
          ],
          child: RepaintBoundary(
            key: shot,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
                child: child!,
              ),
              home:
                  home ??
                  Scaffold(
                    body: SafeArea(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(22),
                        child: PlannerPaper(onOpen: (route) async => routes.add(route)),
                      ),
                    ),
                  ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    List<String> seen(WidgetTester tester) => [
      for (final one in tester.widgetList<InkResponse>(
        find.byWidgetPredicate((one) => one is InkResponse && '${one.key}'.contains('tick-')),
      ))
        (one.key! as ValueKey<String>).value.substring('tick-'.length),
    ];

    testWidgets('without a planner it leads to a first one', (tester) async {
      await begin(tester);
      await until(tester, find.text('Plan your day, week or month'));
      await save(tester, 'hp1');
      await tap(tester, find.text('Planner'));
      expect(routes, [Routes.planners(make: true)]);
    });

    testWidgets('ticked off right there, and nothing moves', (tester) async {
      await begin(
        tester,
        filled: () async {
          await planner('b1', 'Home');
          await put('b1', 'order a cake', done: true);
          for (var row = 1; row <= 6; row++) {
            await put('b1', 'task $row', row: row);
          }
          await put('b1', 'swim', hour: 8, ahead: 1);
          await put('b1', 'old one', ahead: -1);
          await put('b1', 'another old one', ahead: -1, row: 1);
        },
      );
      await until(tester, find.text('task 1'));
      // Those still to be done come first.
      expect(seen(tester), ['task 1', 'task 2', 'task 3', 'task 4']);
      expect(find.text('1/7'), findsOneWidget);
      expect(find.textContaining('swim', findRichText: true), findsOneWidget);
      await save(tester, 'hp2');
      await tap(tester, find.byKey(const ValueKey('tick-task 2')));
      await becomes(tester, () => shelf.plans.entries['task 2']!.done, true);
      await until(tester, find.text('2/7'));
      expect(seen(tester), ['task 1', 'task 2', 'task 3', 'task 4']);
      await save(tester, 'hp3');

      // The words go to the page, the rest of the card to that of today.
      await tap(tester, find.text('task 3'));
      await tap(tester, find.text('+3 more'));
      await tap(tester, find.text('Planner'));
      expect(routes, List.filled(3, Routes.planner('b1', day)));

      // What was left before comes along, and goes back again.
      expect(find.text('Still to do from before: 2'), findsOneWidget);
      await tap(tester, find.text('Take to today'));
      await becomes(tester, () => shelf.plans.entries['old one']!.day, day);
      await until(tester, find.text('They’re on today’s page now.'));
      expect(find.text('Take to today'), findsNothing);
      await tap(tester, find.text('Undo'));
      await becomes(tester, () => shelf.plans.entries['old one']!.day, dayAfter(day, -1));
      await until(tester, find.text('Take to today'));
      // Been away: what's done went to the end by now.
      expect(seen(tester), ['task 1', 'task 3', 'task 4', 'task 5']);
      appLanguage = AppLanguage.indonesian;
      await tap(tester, find.byKey(const ValueKey('tick-task 1')));
      await settle(tester, 40);
      await save(tester, 'hp11');
      // The boxes look as they do on the page.
      expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
      await tester.runAsync(
        () => shelf.showFaces(shelf.planners.first, {
          emptyBox: Face.box(round: true),
          tickedBox: const Face('emoji/🌸', alone: true),
        }),
      );
      await becomes(tester, () => find.byIcon(Icons.check_box_rounded).evaluate().length, 0);
      await settle(tester, 12);
      await save(tester, 'hp12');
    });

    testWidgets('something new, in the planner that is chosen', (tester) async {
      await begin(
        tester,
        filled: () async {
          await planner('b1', 'Home');
          await planner('b2', 'Work', each: PlanEach.month);
          await put('b2', 'send the letter');
        },
      );
      await until(tester, find.text('send the letter'));
      await save(tester, 'hp4');
      await tap(tester, find.text('Add a task'));
      final what = find.byKey(const Key('plan-what'));
      await until(tester, what);
      await save(tester, 'hp5');
      Finder pill(String name) =>
          find.descendant(of: find.byType(BottomSheet), matching: find.text(name));
      await tap(tester, pill('Work'));
      // A line without words is only for a page.
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
      await tester.enterText(what, 'call Sari');
      await settle(tester);
      await tap(tester, find.text('Save'));
      await until(tester, find.text('Added to today.'));
      PlanEntry call() => shelf.plans.entries.values.firstWhere((one) => one.text == 'call Sari');
      expect((call().planner, call().place, call().day), ('b2', 1, day));
      expect(find.text('call Sari'), findsOneWidget);
      await save(tester, 'hp6');
      await tap(tester, find.text('Undo'));
      await becomes(
        tester,
        () => shelf.plans.entries.values.any((one) => one.text == 'call Sari'),
        false,
      );

      // With an hour and a bell: the phone is asked whether it may ring.
      await tap(tester, find.text('Add a plan'));
      await until(tester, what);
      await tester.enterText(what, 'dentist');
      await tap(tester, find.text('On time'));
      await tap(tester, find.text('Save'));
      await becomes(tester, () => bell.asked, 1);
      final dentist = shelf.plans.entries.values.firstWhere((one) => one.text == 'dentist');
      expect((dentist.planner, dentist.kind, dentist.remind), ('b2', PlanKind.plan, 0));

      // With two of them the card is the way to both.
      await tap(tester, find.text('Planner'));
      expect(routes, [Routes.planners()]);
    });

    testWidgets('large letters in German, and all of it done', (tester) async {
      appLanguage = AppLanguage.german;
      await begin(
        tester,
        text: 1.6,
        filled: () async {
          await planner('b1', 'Haushalt und Familie');
          await planner('b2', 'Arbeit');
          await put('b1', 'Blumen gießen und danach den Müll hinausbringen');
          await put('b2', 'Brief an die Versicherung', row: 1);
          await put('b1', 'Zahnarzt', hour: 9, ahead: 1);
          await put('b1', 'alt', ahead: -1);
        },
      );
      await until(tester, find.text('Arbeit'));
      expect(tester.takeException(), isNull);
      expect(find.text('Aufgabe\nhinzufügen'), findsOneWidget);
      await save(tester, 'hp7');
      await tap(
        tester,
        find.byKey(const ValueKey('tick-Blumen gießen und danach den Müll hinausbringen')),
      );
      await tap(tester, find.byKey(const ValueKey('tick-Brief an die Versicherung')));
      await becomes(
        tester,
        () => PlannerToday(shelf, DateTime.now()).tasks.every((one) => one.done),
        true,
      );
      await save(tester, 'hp8');
      expect(tester.takeException(), isNull);
    });

    testWidgets('planners and journals each have their own page', (tester) async {
      Future<void> filled() async {
        await planner('b1', 'Home');
        await planner('b2', 'Work', each: PlanEach.week);
      }

      await begin(tester, filled: filled, home: const PlannersPage());
      await until(tester, find.text('Day planner'));
      expect(find.text('Week planner'), findsOneWidget);
      expect(find.textContaining('Pages:'), findsNothing);
      expect(find.text('New planner'), findsOneWidget);
      await save(tester, 'hp9');
      await tester.pumpWidget(const SizedBox());
      await begin(tester, home: const JournalsPage());
      await until(tester, find.text('New book'));
      expect(find.text('Pages: 1'), findsOneWidget);
      expect(find.text('Day planner'), findsNothing);
      await save(tester, 'hp10');
    });
  });
}
