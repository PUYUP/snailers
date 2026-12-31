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
  Future<void> set(List<PlanRing> rings) async => this.rings = rings;
  @override
  Future<bool> ask() async => ++asked > 0;
  @override
  Future<bool> isExact() async => true;
}

/// A planner as it's used on the phone.
void main() {
  setUpAll(loadLetters);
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
    for (var i = 0; i < 80 && what.evaluate().isEmpty; i++) {
      await settle(tester, 1);
    }
    expect(what, findsWidgets);
    await settle(tester, 3);
  }

  Future<void> becomes(WidgetTester tester, Object? Function() what, Object? wanted) async {
    final fits = wrapMatcher(wanted);
    for (var i = 0; i < 60 && !fits.matches(what(), {}); i++) {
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

  Book book() => shelf.bookById('b1')!;

  Future<void> begin(
    WidgetTester tester,
    Widget home, {
    double text = 1,
    bool planner = true,
    bool journal = false,
    bool filled = false,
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
          pages: [planPage('b1', day)],
        ),
        const PlanLook(),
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

  DayPlan plan([DateTime? on]) => shelf.plans.on('b1', on ?? day);
  final field = find.byKey(const Key('plan-text'));

  testWidgets('a new planner: its name, its style, and it is there', (tester) async {
    await begin(tester, const JournalsPage(), planner: false);
    await save(tester, 'pp1');
    await tap(tester, find.textContaining('New'));
    await until(tester, find.text('New book'));
    await tap(tester, find.text('Planner'));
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
    final habit = shelf.plans.habitsOn(day).first;
    await press(tester, habit.name);
    await becomes(tester, () => shelf.plans.isKept(habit.id, day), true);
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
    await tap(tester, find.byTooltip('What to do with this planner'));
    await tap(tester, find.text('Habits'));
    final before = shelf.plans.habitsOn(day).length;
    await save(tester, 'pp16');
    await tap(tester, find.text('New habit'));
    await tester.enterText(find.byType(TextField).last, 'Yoga');
    await tester.pump();
    await save(tester, 'pp17');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => shelf.plans.habitsOn(day).length, before + 1);
    await tap(tester, find.text('Yoga'));
    await tap(tester, find.text('Take away'));
    await becomes(tester, () => shelf.plans.habitsOn(day).length, before);
    await tap(tester, find.text('Undo'));
    await becomes(tester, () => shelf.plans.habitsOn(day).length, before + 1);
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
    Future<Thing> thing(DateTime on, String id) async =>
        (await tester.runAsync(() => shelf.dayPage(book(), on)))!.things
            .firstWhere((one) => one.id == id);
    await tester.tapAt(const Offset(180, 760 / 2 + 250)); // beside everything
    await settle(tester, 10);
    await save(tester, 'pp19b');
    await tap(tester, find.text('Use this arrangement'));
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
  });

  testWidgets('large letters', (tester) async {
    appLanguage = AppLanguage.german;
    await begin(tester, PlannerPage('b1', day: day), filled: true, text: 1.6);
    await until(tester, said(RegExp('^06:00, morning walk')));
    await save(tester, 'pp20');
    await tester.tap(find.byIcon(Icons.calendar_month_rounded));
    await settle(tester);
    await save(tester, 'pp21');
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
