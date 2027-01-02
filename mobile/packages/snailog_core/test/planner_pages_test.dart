import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/colour_sheet.dart';
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/page_painter.dart';
import 'package:snailog_core/src/features/canvas/plan_icons.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/shots.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

/// A phone that says yes, and remembers what it was told.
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

/// A planner as it's used on the phone.
void main() {
  setUpAll(() => loadLetters(always: true));
  final day = DateTime(2027, 1, 6);
  late Directory folder;
  late _Bell bell;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('planning');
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

  /// What the shelf does also waits for what the page began.
  Future<T> work<T>(WidgetTester tester, Future<T> Function() what) async {
    late T out;
    var done = false;
    await tester.runAsync(() async => unawaited(what().then((one) => (out, done) = (one, true))));
    // Many files are written there: on a busy computer that takes a while.
    for (var i = 0; i < 600 && !done; i++) {
      await settle(tester, 1);
    }
    expect(done, isTrue);
    await settle(tester, 2);
    return out;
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

  Book book() => shelf.bookById('b1')!;

  Future<void> begin(
    WidgetTester tester,
    Widget home, {
    double text = 1,
    bool planner = true,
    bool journal = false,
    bool filled = false,
    bool second = false,
    PlanEach each = PlanEach.day,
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
      if (journal) {
        await shelf.addBook(
          Book(
            id: 'trips',
            name: 'Trips',
            size: BookSize.a5,
            cover: const Cover(color: Color(0xFF5C8F62)),
            pages: ['p1'],
          ),
        );
      }
      if (!planner) return;
      await shelf.addPlanner(
        Book(
          id: 'b1',
          name: 'Day planner',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF84492A), print: CoverPrint.dots),
          pages: [planPage('b1', each.startOf(day))],
        ),
        const PlanLook().but(each: each),
        day,
      );
      if (!filled) return;
      PlanEntry one(PlanKind kind, int at, String text, {int? remind, bool done = false}) =>
          PlanEntry(
            id: '${kind.name}$at',
            planner: 'b1',
            day: day,
            kind: kind,
            text: text,
            begins: kind == PlanKind.plan ? at : null,
            place: kind == PlanKind.plan ? null : at,
            remind: remind,
            done: done,
          );
      for (final entry in [
        one(PlanKind.plan, 360, 'morning walk', remind: 10),
        one(PlanKind.plan, 720, 'lunch with Sari'),
        one(PlanKind.task, 0, 'order a cake', done: true),
        one(PlanKind.task, 1, 'water the plants'),
        one(PlanKind.note, 0, 'gift idea: watercolours'),
      ]) {
        await shelf.putEntry(entry);
      }
      await shelf.keepHabit(book(), day, 'habit_read', kept: true);
      if (!second) return;
      await shelf.addPlanner(
        Book(
          id: 'b2',
          name: 'Work',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF3E6C8F)),
          pages: [planPage('b2', day)],
        ),
        const PlanLook(),
        day,
      );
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
            locale: Locale(appLanguage == AppLanguage.indonesian ? 'id' : 'en'),
            supportedLocales: const [Locale('en'), Locale('id')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
              child: child!,
            ),
            home: home,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// Something on the page, by what's said of it.
  Finder said(Pattern what) => find.bySemanticsLabel(what);
  Future<void> press(WidgetTester tester, Pattern what) async {
    await until(tester, said(what));
    await tester.ensureVisible(said(what).first);
    await tester.pump();
    await tester.tapAt(tester.getCenter(said(what).first));
    await settle(tester);
  }

  /// Nothing is told any more over what's at the bottom.
  Future<void> quiet(WidgetTester tester) async {
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).clearSnackBars();
    await settle(tester);
  }

  DayPlan plan([DateTime? on]) => shelf.plans.on('b1', on ?? day);
  final field = find.byKey(const Key('plan-text'));

  testWidgets('a new planner: its name, its style, and it is there', (tester) async {
    await begin(tester, const PlannersPage(), planner: false);
    await save(tester, 'pp1');
    await tap(tester, find.text('New planner'));
    await until(tester, find.text('One page is for'));
    await tester.enterText(find.byType(TextField), 'My days');
    await save(tester, 'pp2');
    await tap(tester, find.text('Next: its style'));
    await save(tester, 'pp3');
    for (final (at, name) in ['Colour', 'Ticks', 'Parts'].indexed) {
      await tap(tester, find.text(name));
      if (name == 'Ticks') await tap(tester, said('Heart'));
      await save(tester, 'pp${4 + at}');
    }
    await tap(tester, find.text('Make the planner'));
    await until(tester, said(RegExp('Decorate the page')));
    final made = shelf.books.last;
    expect((made.name, shelf.isPlanner(made)), ('My days', true));
    // The journal there is to begin with is still there: a planner isn't one.
    expect(shelf.journals.map((one) => one.name), ['Daily journal']);
    expect(shelf.plans.looks[made.id]!.tick, PlanTick.heart);
    await save(tester, 'pp7');
  });

  testWidgets('written on a line, ticked off, felt', (tester) async {
    await begin(tester, PlannerPage('b1', day: day));
    await press(tester, RegExp(r'^06:00, Write here'));
    await until(tester, field);
    await tester.enterText(field, 'morning walk');
    await save(tester, 'pp8');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    // On to the line below, without a wait.
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await save(tester, 'pp8b');
    await tester.enterText(field, 'breakfast');
    await save(tester, 'pp8c');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => [for (final one in plan().plans) one.text], [
      'morning walk',
      'breakfast',
    ]);
    expect(plan().plans.last.begins, greaterThan(360));
    await becomes(tester, () => field.evaluate().length, 0);
    await press(tester, RegExp('^Task, Write here'));
    await until(tester, field);
    await tester.enterText(field, 'buy paper');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => plan().tasks[0]?.text, 'buy paper');
    await press(tester, 'buy paper');
    await becomes(tester, () => plan().tasks[0]?.done, true);
    await press(tester, 'Happy');
    await becomes(tester, () => plan().mood, DayMood.happy);
    final habit = shelf.plans.habitsOn('b1', day).first;
    await press(tester, habit.name);
    await becomes(tester, () => shelf.plans.isKept('b1', habit.id, day), true);
    await save(tester, 'pp9');
    // Emptied, it's off the plan; with a way back.
    await press(tester, RegExp('^06:00, morning walk'));
    await until(tester, field);
    await tester.enterText(field, '');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => plan().plans.length, 1);
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => plan().plans.length, 2);
  });

  testWidgets('an hour, a bell and every Wednesday', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await press(tester, RegExp('^12:00, Time and reminder'));
    await until(tester, find.byKey(const Key('plan-what')));
    await tap(tester, find.text('10 minutes before'));
    await tap(tester, find.text('Choose days'));
    await save(tester, 'pp10');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => shelf.plans.routines.values.map((one) => one.remind), [10]);
    await becomes(tester, () => bell.asked, 1);
    expect(plan(dayAfter(day, 7)).plans.single.text, 'lunch with Sari');
    expect(plan(dayAfter(day)).plans, isEmpty);
    // Off on this day only.
    await press(tester, RegExp('^12:00, Time and reminder'));
    await tap(tester, find.text('Take off the plan'));
    await save(tester, 'pp11');
    await tap(tester, find.text('Only this day'));
    await becomes(tester, () => plan().plans.length, 1);
    expect(plan(dayAfter(day, 7)).plans.length, 1);
  });

  testWidgets('from day to day, and by the calendar', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await until(tester, said(RegExp('^06:00, morning walk')));
    await save(tester, 'pp12');
    await tester.fling(find.byType(SingleChildScrollView).last, const Offset(-260, 0), 1400);
    await until(tester, said(RegExp('^06:00, Write here')));
    await press(tester, RegExp('^08:00, Write here'));
    await until(tester, field);
    await tester.enterText(field, 'dentist');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => plan(dayAfter(day)).plans.length, 1);
    await tap(tester, find.byTooltip('Calendar'));
    await until(tester, find.text('January 2027'));
    await save(tester, 'pp13');
    await tap(tester, said(RegExp('^Wednesday, January 6')));
    await until(tester, said(RegExp('^06:00, morning walk')));
    await tap(tester, find.byTooltip('What to do with this planner'));
    await save(tester, 'pp14');
    await tap(tester, find.text('All pages'));
    await until(tester, find.byType(JournalPagesPage));
    await settle(tester, 20);
    await save(tester, 'pp15');
  });

  testWidgets('habits: another one, and one less', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await tap(tester, find.text('Habits'));
    final before = shelf.plans.habitsOn('b1', day).length;
    await save(tester, 'pp16');
    await tap(tester, find.text('New habit'));
    await tester.enterText(find.byType(TextField).last, 'Yoga');
    await tester.pump();
    await save(tester, 'pp17');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => shelf.plans.habitsOn('b1', day).length, before + 1);
    await tap(tester, find.text('Yoga'));
    await tap(tester, find.text('Take away'));
    await until(tester, find.text('Take “Yoga” away?'));
    await save(tester, 'as1');
    await tap(tester, find.widgetWithText(FilledButton, 'Take away'));
    await becomes(tester, () => shelf.plans.habitsOn('b1', day).length, before);
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.plans.habitsOn('b1', day).length, before + 1);
  });

  testWidgets('the page is marked from the menu', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    expect(find.text('Mark'), findsNothing);
    await tap(tester, find.byTooltip('What to do with this planner'));
    await save(tester, 'pm1');
    await tap(tester, find.text('Mark this page'));
    await until(tester, find.text('Put the tab on'));
    await save(tester, 'pm2');
    await tap(tester, find.text('Put the tab on'));
    await becomes(tester, () => shelf.tabOf(planPage('b1', day)) == null, isFalse);
    await save(tester, 'pm3');
    await tap(tester, find.byTooltip('What to do with this planner'));
    await until(tester, find.text('Edit tab'));
    expect(find.text('Mark this page'), findsNothing);
  });

  testWidgets('all habits taken away, and some of them back', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    List<String> names() => [for (final one in shelf.plans.habitsOn('b1', day)) one.name];
    await tap(tester, find.text('Habits'));
    for (final name in names()) {
      await tap(tester, find.widgetWithText(ListTile, name));
      await tap(tester, find.text('Take away'));
      await tap(tester, find.widgetWithText(FilledButton, 'Take away'));
      await becomes(tester, () => names().contains(name), isFalse);
    }
    await save(tester, 'ps1');
    Navigator.pop(tester.element(find.text('New habit')));
    await becomes(tester, () => said('Change the habits').evaluate().length, 0);
    await save(tester, 'ps2');
    // Nothing of them is on the page, and still there's a way.
    await tap(tester, find.text('Habits'));
    await tap(tester, find.text('Read'));
    await becomes(tester, names, ['Read']);
    await tap(tester, find.text('Drink water'));
    await becomes(tester, names, ['Read', 'Drink water']);
    await save(tester, 'ps3');
    Navigator.pop(tester.element(find.text('New habit')));
    await until(tester, said('Change the habits'));
    await save(tester, 'ps4');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second planner is empty, and takes the habits of another one', (tester) async {
    await begin(tester, PlannerPage('b2', day: day), filled: true, second: true);
    Iterable<String> names() => [for (final one in shelf.plans.habitsOn('b2', day)) one.name];
    expect(names(), isEmpty);
    await save(tester, 'po1');
    await tap(tester, find.text('Habits'));
    await save(tester, 'po2');
    await tap(tester, find.text('Copy from “Day planner”'));
    await becomes(tester, () => names().length, 4);
    await until(tester, find.text('Copied from “Day planner”: 4.'));
    expect(find.textContaining('Copy from'), findsNothing);
    await save(tester, 'po3');
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => names().length, 0);

    // With more of them it's asked which one.
    await work(
      tester,
      () => shelf.addPlanner(
        Book(
          id: 'b3',
          name: 'A planner with a name that goes on and on and on',
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFF5C8F62)),
          pages: [planPage('b3', day)],
        ),
        const PlanLook(),
        day,
      ),
    );
    await work(
      tester,
      () =>
          shelf.plan({'habit b3_g': const Habit(id: 'g', planner: 'b3', name: 'Guitar').toJson()}),
    );
    Navigator.pop(tester.element(find.text('New habit')));
    await becomes(tester, () => find.text('New habit').evaluate().length, 0);
    await tap(tester, find.text('Habits'));
    await save(tester, 'po4');
    await tap(tester, find.text('Copy from another planner'));
    await until(tester, find.textContaining('goes on and on'));
    expect(find.text('Day planner'), findsOneWidget);
    expect(find.text('Work'), findsOneWidget); // the page itself, below
    expect(find.text('In which planner?'), findsNothing);
    await save(tester, 'po5');
    await tap(tester, find.textContaining('goes on and on'));
    await becomes(tester, names, ['Guitar']);
    await save(tester, 'po6');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a planner thrown away says what goes with it, also when it’s for good', (
    tester,
  ) async {
    const along = 'What’s planned, its habits and its moods go with it.';
    await begin(tester, PlannerPage('b1', day: day), filled: true, second: true);
    await tap(tester, find.byTooltip('What to do with this planner'));
    await tap(tester, find.textContaining('Throw'));
    await until(tester, find.textContaining(along));
    await save(tester, 'po8');
    await tap(tester, find.text('Cancel'));
    expect(shelf.bin, isEmpty);
    await work(tester, () => shelf.throwBook(book()));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [planBellProvider.overrideWithValue(bell)],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(theme: AppTheme.light(), home: const JournalsPage()),
        ),
      ),
    );
    await tap(tester, find.byTooltip('The bin, 1'));
    await tap(tester, find.byTooltip('Empty the bin'));
    await until(tester, find.textContaining(along));
    await save(tester, 'po9');
    expect(tester.takeException(), isNull);
  });

  testWidgets('copying habits from a planner with a long name, in large letters', (tester) async {
    appLanguage = AppLanguage.german;
    await begin(tester, PlannerPage('b2', day: day), second: true, filled: true, text: 1.6);
    await work(
      tester,
      () => shelf.dress(
        book(),
        name: 'Alles, was ich dieses Jahr mit der Familie vorhabe',
        cover: book().cover,
      ),
    );
    await tap(tester, find.text(tr('Habits')));
    await tap(tester, find.textContaining('kopieren'));
    await becomes(tester, () => shelf.plans.habitsOn('b2', day).length, 4);
    await save(tester, 'po7');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a mood and a habit in another colour, and two things joined', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await tap(tester, find.text('Decorate the page'));
    await until(tester, find.byType(CanvasPage));
    final page = planPage('b1', day);
    Future<Map<String, Thing>> now() async => {
      for (final one in (await work(tester, () => shelf.read(page))).things) one.id: one,
    };
    Future<void> colour(String row, int which) async {
      await tester.tap(
        find
            .descendant(
              of: find.byKey(Key(row)),
              matching: find.bySemanticsLabel(RegExp(r'^Colour \d')),
            )
            .at(which),
      );
      await settle(tester);
    }

    final (happy, reading, hour, below) = (
      const Offset(288, 166),
      const Offset(239, 570),
      const Offset(33, 356),
      const Offset(33, 388),
    );
    // The moods have their own way: an icon and two colours for each, on this page only.
    await tester.tapAt(happy);
    await until(tester, find.text('Change the icon'));
    expect(find.byType(ColourRow), findsNothing);
    await save(tester, 'pc1');
    await tap(tester, find.text('Change the icon'));
    await tap(tester, find.bySemanticsLabel('Icon 18'));
    await save(tester, 'pc2');
    await tap(tester, find.text('Colours').last);
    await until(tester, find.byKey(const Key('face-chosen')));
    await colour('face-chosen', 0);
    await save(tester, 'pc7');
    Navigator.pop(tester.element(find.text('When it’s another one')));
    final plans = shelf.plans;
    await becomes(tester, () => plans.ownFace('happy', 'b1', day)?.line, isNotNull);
    final star = plans.ownFace('happy', 'b1', day)!;
    expect(star.chosen, Face.usual(DayMood.awful).chosen);
    expect(plans.faceOf('b1', 'happy').line, 'happy');
    int lines(Map<String, Thing> all) => (all['plan.face.happy']! as Ink).strokes.length;
    expect(lines(await now()), planIcons[star.line]!.length);
    expect((await now())['plan.face.happy']!.printed, isTrue);
    await save(tester, 'pc8');
    // Undone in one go, and done again.
    await settle(tester, 12);
    await tap(tester, find.byTooltip('Undo'));
    await becomes(tester, () => plans.ownFace('happy', 'b1', day), isNull);
    expect(lines(await now()), planIcons['happy']!.length);
    await tap(tester, find.byTooltip('Redo'));
    await becomes(tester, () => plans.ownFace('happy', 'b1', day)?.line, star.line);
    // On all of them.
    await tester.tapAt(happy);
    await tap(tester, find.text('All alike'));
    await until(tester, find.text('Make all of them look like this?'));
    expect(find.text('On every page of this planner, also those to come.'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(plans.faceOf('b1', 'happy').line, isNot(star.line));
    await tap(tester, find.text('All alike'));
    await tap(tester, find.widgetWithText(FilledButton, 'All alike'));
    await becomes(tester, () => plans.faceOf('b1', 'happy').line, star.line);
    expect(plans.ownFace('happy', 'b1', day), isNull);
    await settle(tester, 12);
    expect(lines(await now()), planIcons[star.line]!.length);
    await save(tester, 'pc9');
    // A habit has the same: an icon and two colours, here or everywhere.
    await tap(tester, find.text('Done'));
    await tester.tapAt(reading);
    await until(tester, find.text('Change the icon'));
    expect(find.byType(ColourRow), findsNothing);
    expect(find.text('Read'), findsOneWidget);
    await save(tester, 'pc3');
    final main = const PlanLook().main;
    Frame ring(Map<String, Thing> all) => all['plan.habit.habit_read']! as Frame;
    Color sign(Map<String, Thing> all) => (all['plan.icon.habit_read']! as Ink).strokes.first.color;
    // Ticked: full of the colour of the planner, with the sign light on it.
    expect(ring(await now()).filled, main);
    expect(sign(await now()).computeLuminance(), greaterThan(0.6));
    await tap(tester, find.text('Colours'));
    await until(tester, find.text('When it’s ticked'));
    expect(find.text('As the planner'), findsNWidgets(2));
    await colour('face-chosen', 0);
    await colour('face-color', 2);
    await save(tester, 'pc10');
    Navigator.pop(tester.element(find.text('When it’s ticked')));
    await becomes(tester, () => plans.ownFace('habit_read', 'b1', day)?.color, isNotNull);
    final read = plans.ownFace('habit_read', 'b1', day)!;
    expect((read.line, plans.faceOf('b1', 'habit_read').chosen), ('book', null));
    expect(ring(await now()).filled, read.chosen);
    // An emoji, which others have nothing of.
    await tap(tester, find.text('Change the icon'));
    await tap(tester, find.text('Emoji'));
    await save(tester, 'pc11');
    await tap(tester, find.bySemanticsLabel('📖'));
    Navigator.pop(tester.element(find.byKey(const Key('face-emoji'))));
    await becomes(tester, () => plans.ownFace('habit_read', 'b1', day)?.sign, '📖');
    await save(tester, 'pc12');
    await tester.tapAt(reading);
    await tap(tester, find.text('All alike'));
    await tap(tester, find.widgetWithText(FilledButton, 'All alike'));
    await becomes(tester, () => plans.faceOf('b1', 'habit_read').sign, '📖');
    expect(plans.ownFace('habit_read', 'b1', day), isNull);
    await settle(tester, 12);
    await tap(tester, find.byTooltip('Undo'));
    await becomes(tester, () => plans.faceOf('b1', 'habit_read').line, 'book');

    // One, another one, joined; and moved together.
    final was = await now();
    await tester.tapAt(hour);
    await until(tester, find.text('+ Other'));
    await tap(tester, find.text('+ Other'));
    await save(tester, 'pc4');
    await tester.tapAt(below);
    await until(tester, find.text('Join'));
    await save(tester, 'pc5');
    await tap(tester, find.text('Join'));
    await until(tester, find.text('Split'));
    await save(tester, 'pc6');
    await tap(tester, find.text('Done'));
    await tester.tapAt(hour);
    await until(tester, find.text('Split'));
    await tester.dragFrom(hour, const Offset(0, -60));
    await settle(tester, 12);
    final moved = await now();
    for (final id in ['plan.hour.1200', 'plan.hour.1400']) {
      expect(
        (moved[id]! as Boxed).pose.at.dy,
        lessThan((was[id]! as Boxed).pose.at.dy - 10),
        reason: id,
      );
    }
    await tap(tester, find.text('Done'));
    // Filled in: the mood in its own colour, and the habit not kept up.
    await tap(tester, find.byIcon(Icons.arrow_back_rounded));
    await until(tester, find.text('Decorate the page'));
    await work(tester, () => shelf.feel(book(), day, DayMood.happy));
    await work(tester, () => shelf.keepHabit(book(), day, 'habit_read', kept: false));
    final after = await now();
    expect((after['plan.mood.happy']! as Frame).filled, star.chosen);
    expect(ring(after).filled, isNull);
    final icon = after['plan.icon.habit_read']! as Sticker;
    expect((icon.picture, icon.pale), ('emoji/📖', true));
    expect(tester.takeException(), isNull);
  });

  testWidgets('five moods with the icons someone likes, on every page', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await work(tester, () => shelf.feel(book(), day, DayMood.great));
    await tap(tester, find.byTooltip('What to do with this planner'));
    await tap(tester, find.text('Mood'));
    await until(tester, find.text('Mood: Very happy'));
    await save(tester, 'pm1');
    // One that's in the list, and one from the keyboard.
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.text('Animals'));
    await tap(tester, find.bySemanticsLabel('🐌'));
    await save(tester, 'pm2');
    await tap(tester, find.bySemanticsLabel('Very sad').last);
    await until(tester, find.text('Mood: Very sad'));
    final typed = find.byKey(const Key('face-emoji'));
    await tester.enterText(typed, 'abc 1');
    await settle(tester, 1);
    await tester.enterText(typed, 'abc 👨‍👩‍👧');
    await settle(tester);
    await tap(tester, find.bySemanticsLabel('Sad').last);
    await tap(tester, find.text('Stickers'));
    await settle(tester, 10);
    await save(tester, 'pm3');
    await tap(tester, find.bySemanticsLabel('Sticker'));
    await tap(tester, find.text('Colours'));
    expect(find.text('Emoji and stickers keep their own colours.'), findsOneWidget);
    await save(tester, 'pm4');
    // Nothing is changed as long as it's open.
    expect(shelf.plans.faceOf('b1', 'great').line, 'great');
    Navigator.pop(tester.element(find.text('Mood: Sad')));
    await until(tester, find.text('Use this on every page?'));
    expect(shelf.plans.faceOf('b1', 'great').line, 'great');
    await save(tester, 'as2');
    await tap(tester, find.text('Use on every page'));
    await becomes(tester, () => shelf.plans.faceOf('b1', 'great').sign, '🐌');
    expect(shelf.plans.faceOf('b1', 'awful').sign, '👨‍👩‍👧');
    expect(shelf.plans.faceOf('b1', 'low').picture, contains('/'));
    expect(shelf.plans.faceOf('b1', 'fine').line, 'fine');
    await settle(tester, 12);
    var leaf = await work(tester, () => shelf.read(planPage('b1', day)));
    // The page is written a while after it's drawn.
    for (var i = 0; i < 200; i++) {
      if (leaf.things.any((one) => one.id == 'plan.face.great' && one is Sticker)) break;
      await settle(tester, 1);
      leaf = await work(tester, () => shelf.read(planPage('b1', day)));
    }
    Sticker face(String mood) =>
        leaf.things.firstWhere((one) => one.id == 'plan.face.$mood') as Sticker;
    expect((face('great').picture, face('great').pale), ('emoji/🐌', false));
    expect(face('awful').pale, isTrue);
    await save(tester, 'pm5');
    // And a way back.
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.plans.faceOf('b1', 'great').line, 'great');
    expect(tester.takeException(), isNull);
  });

  testWidgets('boxes and ticks as someone likes them', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    final page = planPage('b1', day);
    final plans = shelf.plans;
    Future<Map<String, Thing>> now() async => {
      for (final one in (await work(tester, () => shelf.read(page))).things) one.id: one,
    };
    Future<void> shows(bool Function(Map<String, Thing> all) what) async {
      for (var i = 0; i < 200 && !what(await now()); i++) {
        await settle(tester, 1);
      }
      expect(what(await now()), isTrue);
    }

    // For every page.
    await tap(tester, find.byTooltip('What to do with this planner'));
    await tap(tester, find.text('Tick boxes'));
    await until(tester, find.text('When it’s ticked'));
    await save(tester, 'px1');
    await tap(tester, find.bySemanticsLabel('Heart'));
    await tap(tester, find.text('Colours'));
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const Key('face-color')),
            matching: find.bySemanticsLabel(RegExp(r'^Colour \d')),
          )
          .first,
    );
    await settle(tester);
    await save(tester, 'px2');
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.bySemanticsLabel('🌸').first);
    expect(find.text('In the box'), findsOneWidget);
    await save(tester, 'px3');
    await tap(tester, find.text('In place of the box'));
    await save(tester, 'px4');
    await tap(tester, find.bySemanticsLabel('As long as it isn’t ticked'));
    expect(find.text('In the box'), findsNothing);
    await tap(tester, find.text('Shapes'));
    await tap(tester, find.bySemanticsLabel('Round box'));
    await save(tester, 'px5');
    expect(plans.boxesOf('b1'), isEmpty);
    Navigator.pop(tester.element(find.text('Shapes')));
    await until(tester, find.text('Use this on every page?'));
    await tap(tester, find.text('Use on every page'));
    await becomes(tester, () => plans.faceOf('b1', tickedBox).sign, '🌸');
    expect(plans.faceOf('b1', emptyBox).isRound, isTrue);
    await shows((all) => all['plan.box.0'] is Sticker);
    await settle(tester, 12);
    await save(tester, 'px6');
    // A tap on the flower takes it back, and on the circle puts it there.
    await press(tester, 'order a cake');
    await shows((all) => all['plan.box.0'] is Frame);
    await press(tester, 'water the plants');
    await shows((all) => all['plan.box.1'] is Sticker);
    expect(plan().tasks[1]!.done, isTrue);

    // On this page only: one with a picture has nothing but that to choose.
    await quiet(tester);
    await tap(tester, find.text('Decorate the page'));
    await until(tester, find.byType(CanvasPage));
    final canvas = find.byWidgetPredicate(
      (one) => one is CustomPaint && one.painter is PagePainter,
    );
    Future<Offset> where(String id) async {
      final painter = tester.widget<CustomPaint>(canvas).painter! as PagePainter;
      return tester.getTopLeft(canvas) +
          painter.editor.toScreen(((await now())[id]! as Boxed).pose.at);
    }

    await tester.tapAt(await where('plan.box.1'));
    await until(tester, find.text('Change the icon'));
    expect(find.byType(ColourRow), findsNothing);
    await save(tester, 'px7');
    await tap(tester, find.text('Change the icon'));
    await until(tester, find.text('When it’s ticked'));
    await tap(tester, find.text('All on this page'));
    await tap(tester, find.text('Shapes'));
    await tap(tester, find.bySemanticsLabel('Check mark'));
    Navigator.pop(tester.element(find.text('When it’s ticked')));
    await becomes(tester, () => plans.ownFace(tickedBox, 'b1', day)?.tick, PlanTick.check);
    expect(plans.faceOf('b1', tickedBox).sign, '🌸');
    await shows((all) => all['plan.tick.1'] is Ink && all['plan.box.1'] is Frame);
    // And one that's the planner's own can be coloured by itself, as before.
    await tester.tapAt(await where('plan.box.0'));
    await settle(tester);
    await save(tester, 'px8');
    await tester.tapAt(await where('plan.box.1'));
    await until(tester, find.text('Change the icon'));
    expect(find.byType(ColourRow), findsOneWidget);
    await save(tester, 'px9');
    await tap(tester, find.text('Plain'));
    await becomes(tester, () => plans.ownFace(tickedBox, 'b1', day), isNull);
    await shows((all) => all['plan.box.1'] is Sticker);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a task with a sign of its own, from its sheet', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    final page = planPage('b1', day);
    Future<void> shows(bool Function(Map<String, Thing> all) what) async {
      for (var i = 0; i < 200; i++) {
        final leaf = await work(tester, () => shelf.read(page));
        if (what({for (final one in leaf.things) one.id: one})) return;
        await settle(tester, 1);
      }
      fail('not on the page');
    }

    Map<Faced, Face> boxes(int slot) => plan().tasks[slot]!.boxes;
    // From the line that's being written on.
    await press(tester, 'Task, water the plants');
    await until(tester, field);
    await save(tester, 'pb1');
    await tap(tester, find.text('Icon'));
    await until(tester, find.text('Tick box'));
    await save(tester, 'pb2');
    await tap(tester, find.bySemanticsLabel('🛒'));
    await save(tester, 'pb3');
    expect(boxes(1), isEmpty);
    await tap(tester, find.text('Save'));
    await becomes(tester, () => plan().tasks[1]!.boxes[emptyBox]?.sign, '🛒');
    expect(boxes(0), isEmpty);
    expect(shelf.plans.boxesOf('b1'), isEmpty);
    await shows((all) => all['plan.box.1'] is Sticker && all['plan.box.0'] is Frame);
    await settle(tester, 12);
    await save(tester, 'pb4');
    await press(tester, 'water the plants');
    await becomes(tester, () => plan().tasks[1]!.done, true);
    await shows(
      (all) =>
          all['plan.tick.1'] is Ink &&
          switch (all['plan.box.1']) {
            Sticker(:final pale) => pale,
            _ => false,
          },
    );
    await settle(tester, 12);
    await save(tester, 'pb5');

    // Anything else there is, also for when it's done; on another one it's at hand now.
    await quiet(tester);
    await press(tester, 'Task, order a cake');
    await until(tester, field);
    await tap(tester, find.text('Icon'));
    await until(tester, find.text('Tick box'));
    expect(find.bySemanticsLabel('🛒'), findsOneWidget);
    await tap(tester, find.bySemanticsLabel('Emoji, icon or sticker'));
    await until(tester, find.text('When it’s ticked'));
    expect(find.text('Only this task'), findsOneWidget);
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.bySemanticsLabel('🌸').first);
    await tap(tester, find.text('In place of the box'));
    await save(tester, 'pb6');
    Navigator.pop(tester.element(find.text('When it’s ticked')));
    await until(tester, find.text('Save'));
    await settle(tester);
    await save(tester, 'pb7');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => plan().tasks[0]!.boxes[tickedBox]?.sign, '🌸');
    expect(boxes(0).keys, [tickedBox]);
    await shows((all) => all['plan.box.0'] is Sticker && !all.containsKey('plan.tick.0'));
    await settle(tester, 12);
    await save(tester, 'pb8');

    // As the planner again.
    await quiet(tester);
    await press(tester, 'Task, order a cake');
    await until(tester, field);
    await tap(tester, find.text('Icon'));
    await tap(tester, find.bySemanticsLabel('As the planner'));
    await tap(tester, find.text('Save'));
    await becomes(tester, () => boxes(0).length, 0);
    await shows((all) => all['plan.box.0'] is Frame);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a task with a sign of its own, from the page', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    final page = planPage('b1', day);
    Future<Map<String, Thing>> now() async => {
      for (final one in (await work(tester, () => shelf.read(page))).things) one.id: one,
    };
    await tap(tester, find.text('Decorate the page'));
    await until(tester, find.byType(CanvasPage));
    final canvas = find.byWidgetPredicate(
      (one) => one is CustomPaint && one.painter is PagePainter,
    );
    final icon = find.bySemanticsLabel(RegExp('^Change the icon'));
    await settle(tester, 12);
    Future<void> choose(String id) async {
      final painter = tester.widget<CustomPaint>(canvas).painter! as PagePainter;
      final at = painter.editor.things.firstWhere((one) => one.id == id) as Boxed;
      await tester.tapAt(tester.getTopLeft(canvas) + painter.editor.toScreen(at.pose.at));
      await settle(tester, 12);
      await until(tester, icon);
    }

    await choose('plan.box.1');
    await tap(tester, icon);
    await until(tester, find.text('Only this task'));
    await save(tester, 'pb9');
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.bySemanticsLabel('🥤'));
    Navigator.pop(tester.element(find.text('Only this task')));
    await becomes(tester, () => plan().tasks[1]!.boxes[emptyBox]?.sign, '🥤');
    expect(shelf.plans.ownFace(emptyBox, 'b1', day), isNull);
    expect(plan().tasks[0]!.boxes, isEmpty);
    await settle(tester, 12);
    await save(tester, 'pb10');
    // Back and again.
    await tap(tester, find.byTooltip('Undo'));
    await becomes(tester, () => plan().tasks[1]!.boxes.length, 0);
    await tap(tester, find.byTooltip('Redo'));
    await becomes(tester, () => plan().tasks[1]!.boxes.length, 1);

    // All on this page: the task keeps its own.
    await choose('plan.box.0');
    await tap(tester, icon);
    await until(tester, find.text('Only this task'));
    await tap(tester, find.text('All on this page'));
    await tap(tester, find.bySemanticsLabel('As long as it isn’t ticked'));
    await tap(tester, find.text('Shapes'));
    await tap(tester, find.bySemanticsLabel('Round box'));
    await save(tester, 'pb11');
    Navigator.pop(tester.element(find.text('Only this task')));
    await becomes(tester, () => shelf.plans.ownFace(emptyBox, 'b1', day)?.isRound, true);
    expect(plan().tasks[1]!.boxes[emptyBox]?.sign, '🥤');

    // Plain: that one is as the others.
    await choose('plan.box.1');
    await tap(tester, find.text('Plain'));
    await becomes(tester, () => plan().tasks[1]!.boxes.length, 0);
    await becomes(tester, () => shelf.plans.ownFace(emptyBox, 'b1', day), isNull);
    await settle(tester, 12);
    expect((await now())['plan.box.1'], isA<Frame>());
    expect(tester.takeException(), isNull);
  });

  testWidgets('what comes back can have its sign every time or on one day', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    final tomorrow = dayAfter(day);
    await press(tester, 'Task, water the plants');
    await until(tester, field);
    await tap(tester, find.text('Repeat'));
    await until(tester, find.text('Tick box'));
    await tap(tester, find.text('Every day'));
    await tap(tester, find.bySemanticsLabel('💊'));
    await tap(tester, find.text('Save'));
    await becomes(tester, () => plan(tomorrow).tasks[1]?.boxes[emptyBox]?.sign, '💊');
    expect(plan().tasks[1]!.boxes[emptyBox]?.sign, '💊');
    // Another one today.
    await quiet(tester);
    await press(tester, 'Task, water the plants');
    await until(tester, field);
    await tap(tester, find.text('Icon'));
    await tap(tester, find.bySemanticsLabel('🛒'));
    await tap(tester, find.text('Save'));
    await until(tester, find.text('Only this day'));
    await tap(tester, find.text('Only this day'));
    await becomes(tester, () => plan().tasks[1]!.boxes[emptyBox]?.sign, '🛒');
    expect(plan(tomorrow).tasks[1]!.boxes[emptyBox]?.sign, '💊');
    expect(tester.takeException(), isNull);
  });

  for (final text in [1.0, 1.6]) {
    testWidgets('a planner in any colour, its parts by other names: letters × $text', (
      tester,
    ) async {
      await begin(tester, PlannerPage('b1', day: day), filled: true, text: text);
      final large = text > 1 ? 'x' : '';
      PlanLook look() => shelf.plans.looks['b1']!;
      await tap(tester, find.byTooltip('What to do with this planner'));
      await tap(tester, find.text('Planner style'));
      await until(tester, find.text('Use this style'));
      await tap(tester, find.text('Colour'));
      await save(tester, 'pc1$large');
      Finder mix(String key) => find.descendant(
        of: find.byKey(Key(key)),
        matching: find.bySemanticsLabel('Mix a colour'),
      );
      await tester.dragUntilVisible(
        mix('planner-colour'),
        find.byKey(const Key('planner-colour')),
        const Offset(-80, 0),
      );
      await tap(tester, mix('planner-colour'));
      await until(tester, find.byType(ColourMixer));
      await save(tester, 'pc2$large');
      await tester.enterText(
        find.descendant(of: find.byType(ColourMixer), matching: find.byType(EditableText)),
        '#7B1FA2',
      );
      await settle(tester);
      // Back is as it was; and then once more, kept.
      await tester.binding.handlePopRoute();
      await becomes(tester, () => find.byType(ColourMixer).evaluate().length, 0);
      expect(find.text('Use this style'), findsOneWidget);
      await tap(tester, mix('planner-colour'));
      await until(tester, find.byType(ColourMixer));
      await tester.enterText(
        find.descendant(of: find.byType(ColourMixer), matching: find.byType(EditableText)),
        '#7B1FA2',
      );
      await settle(tester);
      await save(tester, 'pc3$large');
      await tap(tester, find.byTooltip('Use this colour'));
      await becomes(tester, () => find.byType(ColourMixer).evaluate().length, 0);
      final paper = find.byKey(const Key('planner-paper'));
      await tester.ensureVisible(paper);
      await tester.dragUntilVisible(mix('planner-paper'), paper, const Offset(-80, 0));
      await tap(tester, mix('planner-paper'));
      await until(tester, find.byType(ColourMixer));
      await tester.enterText(
        find.descendant(of: find.byType(ColourMixer), matching: find.byType(EditableText)),
        '#23262B',
      );
      await settle(tester);
      await save(tester, 'pc4$large');
      await tap(tester, find.byTooltip('Use this colour'));
      await becomes(tester, () => find.byType(ColourMixer).evaluate().length, 0);
      await save(tester, 'pc5$large');

      await tap(tester, find.text('Parts'));
      await until(tester, find.text('What they’re called'));
      await save(tester, 'pc6$large');
      await tap(tester, find.bySemanticsLabel('Another name: Tasks'));
      final name = find.byKey(const Key('part-name'));
      await until(tester, name);
      await save(tester, 'pc7$large');
      await tester.enterText(name, 'To-do');
      await tap(tester, find.text('Use'));
      await until(tester, find.bySemanticsLabel('Another name: To-do'));
      await save(tester, 'pc8$large');
      expect(look().names, isEmpty);
      await tap(tester, find.text('Use this style'));
      await tap(tester, find.widgetWithText(FilledButton, 'Use this style').last);
      await becomes(tester, () => look().names, {PlanSection.task: 'To-do'});
      expect(look().main, const Color(0xFF7B1FA2));
      expect(look().paper, const Color(0xFF23262B));
      await settle(tester, 12);
      await save(tester, 'pc9$large');
      // And what they're called to begin with.
      await quiet(tester);
      await tap(tester, find.byTooltip('What to do with this planner'));
      await tap(tester, find.text('Planner style'));
      await tap(tester, find.text('Parts'));
      await tap(tester, find.bySemanticsLabel('Another name: To-do'));
      await tap(tester, find.text('As it was to begin with'));
      await until(tester, find.bySemanticsLabel('Another name: Tasks'));
      await tap(tester, find.text('Use this style'));
      await tap(tester, find.widgetWithText(FilledButton, 'Use this style').last);
      await becomes(tester, () => look().names, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tick of one’s own in the style of a planner', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    final plans = shelf.plans;
    Future<void> style() async {
      await tap(tester, find.byTooltip('What to do with this planner'));
      await tap(tester, find.text('Planner style'));
      await until(tester, find.text('Use this style'));
      await tap(tester, find.text('Ticks'));
    }

    Future<void> use() async {
      await tap(tester, find.text('Use this style'));
      await tap(tester, find.widgetWithText(FilledButton, 'Use this style').last);
      await becomes(tester, () => find.text('Use this style').evaluate().length, 0);
      await settle(tester, 12);
    }

    await style();
    await tap(tester, find.text('Emoji, icon or sticker'));
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.bySemanticsLabel('🐌').first);
    Navigator.pop(tester.element(find.text('When it’s ticked')));
    await settle(tester);
    // Only asked once, when all of it is used.
    expect(find.text('Use this on every page?'), findsNothing);
    expect(said('Your own'), findsOneWidget);
    await save(tester, 'px10');
    expect(plans.boxesOf('b1'), isEmpty);
    await use();
    expect(plans.faceOf('b1', tickedBox).sign, '🐌');
    await save(tester, 'px11');
    // Another sign of the planner takes its place again.
    await quiet(tester);
    await style();
    expect(said('Your own'), findsOneWidget);
    await tap(tester, said('Star'));
    expect(said('Your own'), findsNothing);
    await use();
    expect(plans.boxesOf('b1'), isEmpty);
    expect(plans.looks['b1']!.tick, PlanTick.star);
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => plans.faceOf('b1', tickedBox).sign, '🐌');
    expect(plans.looks['b1']!.tick, PlanTick.check);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another style for the whole planner is asked, and undone', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    final before = shelf.plans.looks['b1']!.toJson();
    Future<void> restyle() async {
      await tap(tester, find.byTooltip('What to do with this planner'));
      await tap(tester, find.text('Planner style'));
      await until(tester, find.text('Use this style'));
    }

    // Nothing chosen, nothing asked.
    await restyle();
    await tap(tester, find.text('Use this style'));
    await becomes(tester, () => find.text('Use this style').evaluate().length, 0);
    await restyle();
    await tap(tester, find.text('Colour'));
    await tap(tester, find.bySemanticsLabel('Paper 4'));
    await tap(tester, find.text('Use this style'));
    await until(tester, find.text('Use this style for the whole planner?'));
    await save(tester, 'as3');
    await tap(tester, find.text('Cancel'));
    // Still there, with what was chosen.
    expect(shelf.plans.looks['b1']!.toJson(), before);
    await tap(tester, find.text('Use this style'));
    await tap(tester, find.widgetWithText(FilledButton, 'Use this style').last);
    await becomes(tester, () => shelf.plans.looks['b1']!.toJson(), isNot(before));
    await until(tester, find.text('Every page has the new style.'));
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.plans.looks['b1']!.toJson(), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('habits with the icons someone likes', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    final plans = shelf.plans;
    await tap(tester, find.text('Habits'));
    await until(tester, find.text('New habit'));
    await save(tester, 'ph1');
    await tap(tester, find.byTooltip('Read, Change the icon'));
    await until(tester, find.text('On every page of this planner, also those to come.'));
    await save(tester, 'ph2');
    await tap(tester, find.bySemanticsLabel('Icon 3'));
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.bySemanticsLabel('📚'));
    await tap(tester, find.text('Colours'));
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const Key('face-chosen')),
            matching: find.bySemanticsLabel(RegExp(r'^Colour \d')),
          )
          .at(1),
    );
    await settle(tester);
    await save(tester, 'ph3');
    await tap(tester, find.text('These colours for all habits'));
    // Another one, which has a picture made with lines.
    await tap(tester, find.bySemanticsLabel('Exercise').last);
    await save(tester, 'ph4');
    expect(plans.faceOf('b1', 'habit_read').line, 'book');
    Navigator.pop(tester.element(find.text('When it’s ticked')));
    // Not after all, and then again.
    await tap(tester, find.text('Leave it as it was'));
    expect(plans.faceOf('b1', 'habit_read').line, 'book');
    await tap(tester, find.byTooltip('Read, Change the icon'));
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.bySemanticsLabel('📚'));
    await tap(tester, find.text('Colours'));
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const Key('face-chosen')),
            matching: find.bySemanticsLabel(RegExp(r'^Colour \d')),
          )
          .at(1),
    );
    await settle(tester);
    await tap(tester, find.text('These colours for all habits'));
    Navigator.pop(tester.element(find.text('When it’s ticked')));
    await tap(tester, find.text('Use on every page'));
    await until(tester, find.text('They all look like this now, on every page.'));
    await becomes(tester, () => plans.faceOf('b1', 'habit_read').sign, '📚');
    final orange = Face.usual(DayMood.low).chosen;
    expect(
      {for (final one in plans.habitsOn('b1', day)) plans.faceOf('b1', one.id).chosen},
      {orange},
    );
    expect(plans.faceOf('b1', 'habit_move').line, 'shoe');
    await save(tester, 'ph5');

    // A new one, with an icon of its own from the start.
    await tap(tester, find.text('New habit'));
    await tester.enterText(find.byType(TextField), 'Guitar');
    await tap(tester, find.text('Change the icon'));
    await tap(tester, find.text('Emoji'));
    await tester.enterText(find.byKey(const Key('face-emoji')), '🎸');
    await settle(tester);
    Navigator.pop(tester.element(find.byKey(const Key('face-emoji'))));
    await settle(tester);
    await save(tester, 'ph6');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => plans.habitsOn('b1', day).last.name, 'Guitar');
    final guitar = plans.habitsOn('b1', day).last.id;
    expect((plans.faceOf('b1', guitar).sign, plans.faceOf('b1', guitar).chosen), ('🎸', null));
    // Only its name: how it looks stays.
    await tap(tester, find.text('Guitar'));
    await tester.enterText(find.byType(TextField), 'Play');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => plans.habitsOn('b1', day).last.name, 'Play');
    expect(plans.faceOf('b1', guitar).sign, '🎸');
    Navigator.pop(tester.element(find.text('New habit')));
    await settle(tester, 12);
    await save(tester, 'ph7');
    // Ticked: in its colours, on a light circle.
    await press(tester, 'Play');
    await becomes(tester, () => plans.isKept('b1', guitar, day), true);
    late Sticker icon;
    for (var i = 0; i < 100; i++) {
      // It's drawn on the page right after.
      final leaf = await work(tester, () => shelf.read(planPage('b1', day)));
      icon = leaf.things.firstWhere((one) => one.id == 'plan.icon.$guitar') as Sticker;
      if (!icon.pale) break;
      await settle(tester, 1);
    }
    expect((icon.picture, icon.pale), ('emoji/🎸', false));
    await save(tester, 'ph8');
    expect(tester.takeException(), isNull);
  });

  testWidgets('decorated: an hour moved, all alike, as on the next pages, and plain again', (
    tester,
  ) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await tap(tester, find.text('Decorate the page'));
    await until(tester, find.byType(CanvasPage));
    await save(tester, 'pp18');
    // "12", on the left.
    const hour = Offset(33, 356);
    await tester.tapAt(hour);
    await until(tester, find.text('All alike'));
    expect(find.text('Lock'), findsNothing);
    await save(tester, 'pp19');
    await tester.dragFrom(hour, const Offset(0, 60));
    await settle(tester, 10);
    Future<Thing> thing(DateTime on, String id) async => (await work(
      tester,
      () => shelf.dayPage(book(), on),
    )).things.firstWhere((one) => one.id == id);
    await tester.tapAt(const Offset(180, 760 / 2 + 250)); // beside everything
    await settle(tester, 10);
    await save(tester, 'pp19b');
    // It's asked first: a tap by mistake changes nothing.
    await tap(tester, find.text('Use this arrangement'));
    await until(tester, find.text('Use this arrangement?'));
    await save(tester, 'pu1');
    await tap(tester, find.text('Cancel'));
    await settle(tester, 12);
    Future<double> after() async =>
        (await thing(dayAfter(day, 3), 'plan.hour.1200') as Boxed).pose.at.dy;
    final was = await after();
    expect(was, lessThan((await thing(day, 'plan.hour.1200') as Boxed).pose.at.dy - 10));
    // Used, told, undone with what's beside that, and done again the same way.
    await tap(tester, find.text('Use this arrangement'));
    await until(tester, find.text('Use this arrangement?'));
    await tap(tester, find.widgetWithText(FilledButton, 'Use this arrangement').last);
    await until(tester, find.text('The pages from here on are set out like this one.'));
    await save(tester, 'pu2');
    await tap(tester, find.text('Undo'));
    await until(tester, find.text('Undone, on the other pages too.'));
    await save(tester, 'pu3');
    await settle(tester, 6);
    expect(await after(), closeTo(was, 0.05));
    expect(find.text('Use this arrangement'), findsOneWidget);
    await tap(tester, find.text('Redo'));
    await settle(tester, 20);
    final low = (await thing(day, 'plan.hour.1200') as Boxed).pose.at.dy;
    final next = (await thing(dayAfter(day, 3), 'plan.hour.1200') as Boxed).pose.at.dy;
    final before = (await thing(dayAfter(day, -3), 'plan.hour.1200') as Boxed).pose.at.dy;
    expect(next, closeTo(low, 0.05));
    expect(before, lessThan(low - 10));
    // What's planned is that still, wherever it stands.
    expect(plan().plans.last.begins, 720);
    final leaf = (await tester.runAsync(() => shelf.read(planPage('b1', day))))!;
    expect([
      ...leaf.paper.gone,
      for (final one in leaf.things)
        if (!one.printed) one.id,
    ], isEmpty);
    await save(tester, 'pp19c');
    await becomes(tester, () => find.text('Use this arrangement').evaluate().length, 0);

    // Back to the planner's style is asked too, and undone in one go, moods and all.
    await work(tester, () => shelf.showFacesOn(book(), day, {'happy': const Face('line/star')}));
    await tap(tester, find.byIcon(Icons.arrow_back_rounded));
    await tap(tester, find.text('Decorate the page'));
    await until(tester, find.byType(CanvasPage));
    const line = Offset(33, 416);
    await tester.tapAt(line);
    await until(tester, find.text('All alike'));
    await tester.dragFrom(line, const Offset(40, 0));
    await settle(tester, 12);
    // By its corner: it's larger, and turned.
    final large = (await thing(day, 'plan.hour.1600') as Boxed).pose.scale;
    await tester.tapAt(const Offset(180, 760 / 2 + 250));
    await settle(tester, 10);
    await tap(tester, find.byTooltip('The whole page back to the planner style'));
    await until(tester, find.text('This page back to the planner style?'));
    await save(tester, 'pu4');
    await tap(tester, find.widgetWithText(FilledButton, 'Back to the planner style'));
    await until(tester, find.text('This page has the planner style again.'));
    await save(tester, 'pu5');
    await becomes(tester, () => shelf.plans.ownFace('happy', 'b1', day), isNull);
    await settle(tester, 12);
    expect((await thing(day, 'plan.hour.1600') as Boxed).pose.scale, lessThan(large / 2));
    await tap(tester, find.byTooltip('Undo'));
    await until(tester, find.text('Undone.'));
    await becomes(tester, () => shelf.plans.ownFace('happy', 'b1', day)?.line, 'star');
    await settle(tester, 12);
    expect((await thing(day, 'plan.hour.1600') as Boxed).pose.scale, closeTo(large, 0.1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('every hour of the day, written on up close', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await tester.runAsync(
      () => shelf.restyle(
        book(),
        const PlanLook().but(hours: [for (var hour = 0; hour < 24; hour++) hour * 60]),
        day,
      ),
    );
    shelf.arrived.value++;
    await until(tester, said(RegExp('^23:00, Write here')));
    await save(tester, 'pq1');
    await press(tester, RegExp('^03:00, Write here'));
    await until(tester, field);
    double large(Finder what) =>
        tester.getSize(what).height *
        tester.renderObject<RenderBox>(what).getTransformTo(null).getMaxScaleOnAxis();
    expect(large(field), greaterThan(18));
    await tester.enterText(field, 'the first train');
    await save(tester, 'pq2');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await settle(tester);
    await save(tester, 'pq3');
    // Done: the page as a whole again.
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => plan().plans.first.text, 'the first train');
    await becomes(tester, () => find.byTooltip('The whole page').evaluate().length, 0);
    // Two fingers.
    final middle = tester.getCenter(find.byType(LeafThumb));
    final one = await tester.startGesture(middle - const Offset(20, 0));
    final two = await tester.startGesture(middle + const Offset(20, 0));
    for (var i = 0; i < 8; i++) {
      await one.moveBy(const Offset(-7, 0));
      await two.moveBy(const Offset(7, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await one.up();
    await two.up();
    await settle(tester);
    expect(find.byTooltip('The whole page'), findsOneWidget);
    await save(tester, 'pq4');
    // It's moved with one, and stays this day.
    final before = tester.getTopLeft(find.byType(LeafThumb));
    await tester.dragFrom(middle, const Offset(-120, -60));
    await settle(tester);
    await save(tester, 'pq5');
    expect(tester.getTopLeft(find.byType(LeafThumb)).dx, lessThan(before.dx - 60));
    expect(said(RegExp('^03:00, the first train')), findsOneWidget);
    await tap(tester, find.byTooltip('The whole page'));
    await becomes(tester, () => find.byTooltip('The whole page').evaluate().length, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long one: its row grows while it’s typed, and what comes next is below it', (
    tester,
  ) async {
    await begin(tester, PlannerPage('b1', day: day));
    Rect row(String hour) => tester.getRect(said(RegExp('^$hour:00')).first);
    // How far it is between two hours, whatever part of the page is in sight.
    double apart(String one, String other) => row(other).top - row(one).top;
    await press(tester, RegExp('^12:00, Write here'));
    await until(tester, field);
    final before = apart('12', '14');
    await tester.enterText(field, 'lunch');
    await settle(tester);
    expect(apart('12', '14'), closeTo(before, 0.5));
    const long = 'lunch with everyone of the office in the garden behind the station';
    await tester.enterText(field, long);
    await settle(tester);
    final now = apart('12', '14');
    expect(now, greaterThan(before * 1.8));
    await save(tester, 'pu1');
    // All of it is in sight, and it's one text, also when a line is pasted below another.
    final box = tester.getRect(field);
    expect(box.height, greaterThan(before));
    await tester.enterText(field, 'lunch\nwith Ana');
    await settle(tester);
    expect(tester.widget<TextField>(field).controller!.text, isNot(contains('\n')));
    await tester.enterText(field, long);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await settle(tester);
    // On to the next: what was written stays as high as it is.
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await becomes(tester, () => plan().plans.single.text, long);
    expect(apart('12', '14'), closeTo(now, 2));
    await save(tester, 'pu2');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => field.evaluate().length, 0);
    await save(tester, 'pu3');
    // Shorter again: the others have their room back.
    await press(tester, RegExp('^12:00, lunch'));
    await until(tester, field);
    await tester.enterText(field, 'lunch');
    await settle(tester);
    expect(apart('12', '14'), closeTo(before, 1));
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => plan().plans.single.text, 'lunch');
    expect(tester.takeException(), isNull);
  });

  testWidgets('another plan and another task, and a line less', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await save(tester, 'pr1');
    // Ten o'clock isn't needed today, or on any day.
    await press(tester, RegExp('^10:00, Write here'));
    await until(tester, field);
    await save(tester, 'pr2');
    await tap(tester, find.byTooltip('Take this line off'));
    await until(tester, find.text('Every day'));
    await save(tester, 'pr3');
    await tap(tester, find.text('Only this day'));
    await becomes(tester, () => said(RegExp('^10:00')).evaluate().length, 0);
    await save(tester, 'pr4');
    await tap(tester, find.text('Undo'));
    await until(tester, said(RegExp('^10:00')));

    // An hour that isn't there, with nothing on it yet.
    await tap(tester, find.text('Add a plan'));
    await until(tester, find.byKey(const Key('plan-what')));
    await save(tester, 'pr5');
    await tap(tester, find.text('Add an empty line'));
    await until(tester, said(RegExp('^09:00, Write here')));
    expect(plan().plans.map((one) => one.text), ['morning walk', 'lunch with Sari']);
    // And with something on it: gone with its line, and back.
    await press(tester, RegExp('^12:00, lunch with Sari'));
    await until(tester, field);
    await tap(tester, find.byTooltip('Take this line off'));
    await becomes(tester, () => plan().plans.length, 1);
    await becomes(tester, () => said(RegExp('^12:00')).evaluate().length, 0);
    await tap(tester, find.text('Undo'));
    await until(tester, said(RegExp('^12:00, lunch with Sari')));

    // Eight becomes one o'clock: the line goes along.
    await press(tester, RegExp('^08:00, Write here'));
    await until(tester, field);
    await tap(tester, find.text('08:00'));
    await until(tester, find.byKey(const Key('plan-what')));
    await tap(tester, find.text('08:00').last);
    await until(tester, find.byType(TimePickerDialog));
    await tap(tester, find.byIcon(Icons.keyboard_outlined));
    final hour = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(EditableText),
    );
    await until(tester, hour);
    await tester.enterText(hour.first, '13');
    await save(tester, 'pr8');
    await tap(tester, find.text('OK'));
    await until(tester, find.text('13:00'));
    await tap(tester, find.text('Save'));
    await until(tester, said(RegExp('^13:00, Write here')));
    expect(said(RegExp('^08:00')), findsNothing);
    await save(tester, 'pr9');

    // Tasks: on the first free line, and more of them than there were lines for.
    int boxes() => said(RegExp('^Task, ')).evaluate().length;
    final before = boxes();
    for (var i = 0; i < before; i++) {
      await tap(tester, find.text('Add a task'));
      await until(tester, field);
      await tester.enterText(field, 'task $i');
      await tap(tester, find.byTooltip('Done'));
      await becomes(tester, () => plan().tasks.length, i + 3);
    }
    await becomes(tester, boxes, before + 3);
    await save(tester, 'pr6');
    await press(tester, RegExp('^Task, water the plants'));
    await until(tester, field);
    await tap(tester, find.byTooltip('Take this line off'));
    await becomes(tester, () => said(RegExp('^Task, water')).evaluate().length, 0);
    await save(tester, 'pr7');
    expect(plan().tasks.length, before + 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long note: how it begins is on the page, all of it is kept', (tester) async {
    final long = [
      for (var i = 1; i < 40; i++) 'Line $i: after dinner a bath, and to bed with the black cat.',
    ].join('\n');
    await begin(tester, PlannerPage('b1', day: day), filled: true);
    await press(tester, RegExp('^Notes, gift idea'));
    final note = find.byKey(const Key('plan-note'));
    await until(tester, note);
    await tester.enterText(note, long);
    await save(tester, 'pq6');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => plan().note?.text, long);
    await until(tester, find.text('Read the whole note'));
    await save(tester, 'pq7');
    final page = planPage('b1', day);
    Future<Words> there() async => (await work(
      tester,
      () => shelf.read(page),
    )).things.whereType<Words>().firstWhere((one) => one.id == 'plan.note.0');
    final shown = await there();
    expect(shown.text, endsWith('…'));
    expect(shown.pose.at.dy + shown.size.height / 2, lessThan(BookSize.a5.height));
    // Moved on the page: it still says all it did.
    await work(tester, () async {
      final leaf = await shelf.read(page);
      final moved = Leaf(
        paper: leaf.paper,
        things: [
          for (final one in leaf.things)
            one.id == 'plan.note.0' ? one.moved(Offset.zero, const Offset(0, -60)) : one,
        ],
      );
      final settled = await shelf.settled(page, moved);
      await shelf.write(page, settled.leaf);
      await shelf.renew(page);
    });
    expect(plan().note!.text, long);
    final higher = await there();
    expect(higher.text.length, greaterThan(shown.text.length));
    expect(higher.pose.at.dy + higher.size.height / 2, lessThan(BookSize.a5.height));
  });

  testWidgets('a planner with a week on each page', (tester) async {
    await begin(tester, const PlannersPage(make: true), planner: false);
    await tap(tester, find.text('One week'));
    await save(tester, 'pw1');
    await tap(tester, find.text('Next: its style'));
    await until(tester, find.text('Make the planner'));
    await save(tester, 'pw2');
    await tap(tester, find.text('Parts'));
    expect(find.text('Hours with a line of their own'), findsNothing);
    await tap(tester, find.text('Make the planner'));
    await until(tester, said(RegExp('Decorate the page')));
    final made = shelf.books.last;
    expect((made.name, shelf.plans.eachOf(made.id)), ('Week planner', PlanEach.week));
    expect(made.pages, [planPage(made.id, PlanEach.week.startOf(DateTime.now()))]);
  });

  testWidgets('a week: written on, ticked, and one day of it up close', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true, each: PlanEach.week);
    await until(tester, said(RegExp('^06:00, morning walk')));
    await save(tester, 'pw3');
    // On the first line of Thursday.
    final thursday = dayAfter(day);
    final before = shelf.plans.entries.length;
    await press(tester, RegExp('^Task, Write here, Thursday'));
    await until(tester, field);
    await save(tester, 'pw4');
    await tester.enterText(field, 'buy paper');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    await tester.enterText(field, 'buy glue');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => shelf.plans.entries.length, before + 2);
    final [paper, glue] = shelf.plans.entries.values.toList().sublist(before);
    expect((paper.text, glue.text), ('buy paper', 'buy glue'));
    expect((paper.day, glue.day), (thursday, thursday));
    await press(tester, 'buy paper');
    await becomes(tester, () => shelf.plans.entries[paper.id]!.done, true);
    // A habit, right on the page.
    final habit = shelf.plans.habitsOn('b1', day).first;
    await press(tester, RegExp('^${habit.name}, Friday'));
    await becomes(tester, () => shelf.plans.isKept('b1', habit.id, dayAfter(day, 2)), true);
    // One day with everything there is to do about it.
    await press(tester, RegExp('^Thursday, January 7'));
    await until(tester, find.text('Add a plan').hitTestable());
    await save(tester, 'pw5');
    await tap(tester, find.byKey(const ValueKey('mood-great')));
    await becomes(tester, () => plan(thursday).mood, DayMood.great);
    await tap(tester, find.text('Add a plan').last);
    await until(tester, find.byKey(const Key('plan-what')));
    await tester.enterText(find.byKey(const Key('plan-what')), 'swim');
    await save(tester, 'pw6');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => plan(thursday).plans.map((one) => one.text), ['swim']);
    await until(tester, find.byType(ListTile));
    await save(tester, 'pw7');
    await tester.tapAt(const Offset(180, 20));
    await settle(tester);
    await save(tester, 'pw8');
    // A week on, by a swipe, and another one by the calendar.
    await tester.fling(find.byType(SingleChildScrollView).last, const Offset(-260, 0), 1400);
    await until(tester, said(RegExp('^Monday, January 11')));
    await tap(tester, find.byTooltip('Calendar'));
    await until(tester, find.text('January 2027'));
    await save(tester, 'pw9');
    await tap(tester, said(RegExp('^Wednesday, January 20')));
    await until(tester, said(RegExp('^Monday, January 18')));
    await tap(tester, find.text('Decorate the page'));
    await until(tester, find.byType(CanvasPage));
    await save(tester, 'pw10');
    // The page asks who's logged in, and tries again a moment later.
    await settle(tester, 12);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a month: a day is filled in from its box', (tester) async {
    await begin(tester, PlannerPage('b1', day: day), filled: true, each: PlanEach.month);
    await until(tester, said(RegExp('^Wednesday, January 6.*morning walk')));
    await save(tester, 'pm1');
    // Anywhere in the box, not just on its number.
    await until(tester, said(RegExp('^Thursday, January 14')));
    final box = tester.getCenter(said(RegExp('^Thursday, January 14')).first);
    await tester.tapAt(box + const Offset(12, 22));
    await until(tester, find.text('Nothing is planned on this day yet.'));
    await save(tester, 'pm2');
    await tap(tester, find.text('Add a task').last);
    await until(tester, find.byKey(const Key('plan-what')));
    await tester.enterText(find.byKey(const Key('plan-what')), 'order a cake');
    await tap(tester, find.text('Save'));
    final on = DateTime(2027, 1, 14);
    await becomes(tester, () => plan(on).tasks.values.map((one) => one.text), ['order a cake']);
    await tap(tester, find.byTooltip('Tick it off'));
    await becomes(tester, () => plan(on).tasks.values.single.done, true);
    final habit = shelf.plans.habitsOn('b1', day).first;
    await tap(tester, find.byKey(ValueKey('kept-${habit.id}')));
    await becomes(tester, () => shelf.plans.isKept('b1', habit.id, on), true);
    await save(tester, 'pm3');
    await tester.tapAt(const Offset(180, 20));
    await settle(tester);
    // All the days of a habit.
    await press(tester, habit.name);
    await tap(tester, find.byKey(const ValueKey('kept-20270120')));
    await becomes(tester, () => shelf.plans.isKept('b1', habit.id, DateTime(2027, 1, 20)), true);
    await save(tester, 'pm4');
    await tester.tapAt(const Offset(180, 20));
    await settle(tester);
    await tap(tester, find.byTooltip('Calendar'));
    await until(tester, find.text('2027'));
    await save(tester, 'pm5');
    await tap(tester, said(RegExp('^March 2027')));
    await until(tester, said(RegExp('^Monday, March 1')));
    await tap(tester, find.byTooltip('What to do with this planner'));
    await tap(tester, find.text('All pages'));
    await until(tester, find.textContaining('January 2027'));
    await save(tester, 'pm6');
    expect(tester.takeException(), isNull);
  });

  for (final each in [PlanEach.week, PlanEach.month]) {
    testWidgets('a ${each.name} in large letters', (tester) async {
      appLanguage = AppLanguage.german;
      await begin(tester, PlannerPage('b1', day: day), filled: true, text: 1.6, each: each);
      await press(tester, RegExp('^Mittwoch, .*morning walk'));
      await until(tester, find.byType(ListTile));
      await save(tester, 'pl_${each.name}a');
      await tester.tapAt(const Offset(180, 20));
      await settle(tester);
      await save(tester, 'pl_${each.name}b');
      await tester.tap(find.byIcon(Icons.calendar_month_rounded));
      await settle(tester);
      await save(tester, 'pl_${each.name}c');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('large letters', (tester) async {
    appLanguage = AppLanguage.german;
    await begin(tester, PlannerPage('b1', day: day), filled: true, text: 1.6);
    await until(tester, said(RegExp('^06:00, morning walk')));
    await save(tester, 'pp20');
    await tester.tap(find.byIcon(Icons.calendar_month_rounded));
    await settle(tester);
    await save(tester, 'pp21');
    await tester.pageBack();
    await settle(tester);
    // The choice of a habit's looks, where words are long as well.
    await tap(tester, find.text(tr('Habits')).last);
    await until(tester, find.text(tr('New habit')));
    await save(tester, 'pp22');
    await tap(tester, find.byType(ListTile));
    await until(tester, find.text(tr('Change the habit')));
    await save(tester, 'pp23');
    await tap(tester, find.text(tr('Colours')));
    await until(tester, find.text(tr('When it’s ticked')));
    await save(tester, 'pp24');
    expect(tester.takeException(), isNull);
  });

  test('the phone is told what to ring for', () async {
    final at = Directory('${folder.path}/rings');
    final shelf = await Shelf.open(at);
    await shelf.addPlanner(
      Book(
        id: 'b1',
        name: 'Days',
        size: BookSize.a5,
        cover: const Cover(color: Color(0xFF84492A)),
        pages: [planPage('b1', day)],
      ),
      const PlanLook(),
      day,
    );
    PlanEntry one(String id, DateTime on, int begins, int? remind, {bool done = false}) =>
        PlanEntry(
          id: id,
          planner: 'b1',
          day: on,
          kind: PlanKind.plan,
          text: id,
          begins: begins,
          remind: remind,
          done: done,
        );
    await shelf.putEntry(one('past', day, 300, 0));
    await shelf.putEntry(one('done', day, 720, 0, done: true));
    await shelf.putEntry(one('silent', day, 730, null));
    await shelf.putEntry(one('night', dayAfter(day), 10, 30));
    final now = DateTime(2027, 1, 6, 8);
    expect(
      [for (final ring in ringsOf(shelf, now)) (ring.title, ring.at, ring.body)],
      [
        ('done', DateTime(2027, 1, 6, 12), '12:00 · Days'),
        ('night', DateTime(2027, 1, 6, 23, 40), '00:10 · Days'),
      ],
    );
    await shelf.plan(
      {
        'routine r': Routine(
          id: 'r',
          planner: 'b1',
          kind: PlanKind.plan,
          since: day,
          text: 'gym',
          begins: 1080,
          remind: 10,
          weekdays: const {3},
        ).toJson(),
      },
      on: shelf.books.last,
      day: day,
    );
    final all = ringsOf(shelf, now, most: 20);
    expect(all.length, 20);
    expect({for (final ring in all) ring.id}.length, 20);
    expect(all[1].at, DateTime(2027, 1, 6, 17, 50));
    expect(planIn(PlanRing.pageOf(all.last.payload)), isNotNull);
    // One day of it at another time.
    final next = shelf.plans.on('b1', dayAfter(day, 7)).plans.single;
    await shelf.putEntry(next.but(begins: () => 600));
    expect(
      [
        for (final ring in ringsOf(shelf, now))
          if (dateOf(ring.at) == dayAfter(day, 7)) ring.at.hour,
      ],
      [9],
    );
    await shelf.throwBook(shelf.books.last);
    expect(ringsOf(shelf, now), isEmpty);
  });
}
