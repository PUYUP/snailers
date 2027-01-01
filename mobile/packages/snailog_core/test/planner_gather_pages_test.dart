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
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/shots.dart';

class _Silent extends PlanBell {
  @override
  Future<void> open(ValueChanged<String> onTap) async {}
  @override
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async {}
  @override
  Future<bool> ask() async => true;
  @override
  Future<bool> isExact() async => true;
}

/// Planners in planners, as they're used on the phone.
void main() {
  setUpAll(() => loadLetters(always: true));
  final day = DateTime(2027, 1, 6);
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('gathering'));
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

  final screen = GlobalKey();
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

  Finder said(Pattern what) => find.bySemanticsLabel(what);
  Future<void> press(WidgetTester tester, Pattern what) async {
    await until(tester, said(what));
    await tester.ensureVisible(said(what).first);
    await tester.pump();
    await tester.tapAt(tester.getCenter(said(what).first));
    await settle(tester);
  }

  Future<void> away(WidgetTester tester) async {
    await tester.tapAt(const Offset(180, 20));
    await settle(tester);
  }

  Future<void> save(WidgetTester tester, String name) async {
    if (shots.isEmpty) return;
    await settle(tester, 10);
    await tester.runAsync(() async {
      final page = screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await page.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> planner(
    String id,
    PlanEach each,
    String name, {
    List<String> gathers = const [],
    Color main = const Color(0xFF84492A),
  }) => shelf.addPlanner(
    Book(
      id: id,
      name: name,
      size: BookSize.a5,
      cover: Cover(color: main),
      pages: [planPage(id, each.startOf(day))],
    ),
    const PlanLook().but(each: each, gathers: gathers, main: main),
    day,
  );

  PlanEntry entry(String planner, DateTime on, String text, {int? hour, bool done = false}) =>
      PlanEntry(
        id: '$planner ${on.month}${on.day} $text',
        planner: planner,
        day: on,
        kind: hour == null ? PlanKind.task : PlanKind.plan,
        text: text,
        begins: hour == null ? null : hour * 60,
        place: hour == null ? 0 : null,
        done: done,
      );

  /// Work and hobby, a day on each page, with [others] that gather them; and [home] open.
  Future<void> begin(
    WidgetTester tester,
    Widget home, {
    Future<void> Function()? others,
    bool filled = true,
    double text = 1,
    bool dark = false,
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
      if (filled) {
        await planner('work', PlanEach.day, 'Work');
        await planner('hobby', PlanEach.day, 'Hobby', main: const Color(0xFFA63A5B));
        final (work, hobby) = (shelf.bookById('work')!, shelf.bookById('hobby')!);
        await shelf.feel(work, day, DayMood.great);
        await shelf.feel(hobby, day, DayMood.low);
        await shelf.keepHabit(work, day, 'habit_read', kept: true);
        await shelf.putEntry(entry('work', day, 'meeting', hour: 9));
        await shelf.putEntry(entry('work', day, 'send the parcel', done: true));
        await shelf.putEntry(entry('hobby', day, 'painting', hour: 19));
      }
      await others?.call();
      await shelf.renewStale();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hasEverythingProvider.overrideWithValue(false),
          planBellProvider.overrideWithValue(_Silent()),
        ],
        child: RepaintBoundary(
          key: screen,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.dark() : AppTheme.light(),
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

  testWidgets('a week gathers two planners, and leads to them', (tester) async {
    await begin(
      tester,
      PlannerPage('weeks', day: day),
      others: () => planner('weeks', PlanEach.week, 'All of it'),
    );
    List<String> gathers() => shelf.plans.looks['weeks']!.gathers;
    await tap(tester, find.text('Gather from other planners'));
    await until(tester, find.byType(Checkbox));
    await tap(tester, find.text('Work'));
    await tap(tester, find.text('Hobby'));
    await save(tester, 'pg1');
    await tap(tester, find.text('Save'));
    await becomes(tester, gathers, ['work', 'hobby']);
    await until(tester, said(RegExp('^Work, meeting')));
    await save(tester, 'pg2');
    await tap(tester, find.text('Undo'));
    await becomes(tester, gathers, isEmpty);
    await becomes(tester, () => said(RegExp('^Work, meeting')).evaluate().length, 0);

    await tap(tester, find.text('Gather from other planners'));
    await tap(tester, find.text('Work'));
    await tap(tester, find.text('Hobby'));
    await tap(tester, find.text('Save'));
    // A tap leads to where it is; what's changed there is changed here.
    await press(tester, RegExp('^Hobby, painting'));
    await until(tester, said(RegExp('^19:00, painting')));
    expect(find.text('Hobby'), findsWidgets);
    await press(tester, RegExp('^19:00, painting'));
    await until(tester, find.byKey(const Key('plan-text')));
    await tester.enterText(find.byKey(const Key('plan-text')), 'pottery');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => shelf.plans.on('hobby', day).plans.single.text, 'pottery');
    await tester.pageBack();
    await settle(tester);
    await until(tester, said(RegExp('^Hobby, pottery')));
    expect(said(RegExp('painting')), findsNothing);

    // One day of it: its own things first, and those of the others below.
    await press(tester, RegExp('^Wednesday, January 6'));
    await until(tester, find.text('Add a plan').hitTestable());
    expect(find.text('pottery'), findsOneWidget);
    await save(tester, 'pg3');
    await tap(tester, find.byKey(const ValueKey('mood-fine')));
    await becomes(tester, () => shelf.plans.moodOf('weeks', day), DayMood.fine);
    expect(shelf.plans.moodOf('work', day), DayMood.great);
    await tap(tester, find.text('send the parcel'));
    await until(tester, said(RegExp('^Task, send the parcel')));
    await save(tester, 'pg4');
    await tester.pageBack();
    await settle(tester);
    await save(tester, 'pg5');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a month: counted, a day of it, and all its habits', (tester) async {
    await begin(
      tester,
      PlannerPage('months', day: day),
      others: () async {
        await planner('weeks', PlanEach.week, 'All of it', gathers: ['work', 'hobby']);
        await planner('months', PlanEach.month, 'Month planner', gathers: ['weeks']);
      },
    );
    await until(tester, find.text('Gathered from All of it'));
    await press(tester, RegExp('^Read, 1 of 31 days, Work'));
    await until(tester, find.text('1 of 31 days'));
    await save(tester, 'pg6');
    await away(tester);
    await press(tester, RegExp('^Wednesday, January 6'));
    await until(tester, find.text('meeting'));
    await save(tester, 'pg7');
    await tap(tester, find.text('meeting'));
    await until(tester, said(RegExp('^09:00, meeting')));
    await tester.pageBack();
    await settle(tester);
    await away(tester);
    await tap(tester, find.byTooltip('What to do with this planner'));
    await until(tester, find.text('Gather from other planners'));
    await save(tester, 'pg8');
    await away(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new planner for a year gathers what there is', (tester) async {
    await begin(tester, const PlannersPage(make: true));
    await until(tester, find.text('One page is for'));
    expect(find.text('Gather from other planners'), findsNothing);
    await tap(tester, find.text('One year'));
    await until(tester, find.text('Gather from other planners'));
    await save(tester, 'pg9');
    await tester.ensureVisible(said('Hobby').last);
    await tester.pump();
    await save(tester, 'pg10');
    await tap(tester, find.text('Hobby'));
    await tap(tester, find.text('Next: its style'));
    await until(tester, find.text('Make the planner'));
    await save(tester, 'pg11');
    await tap(tester, find.text('Make the planner'));
    await until(tester, find.text('Gathered from Work'));
    final made = shelf.books.last;
    expect((made.name, shelf.plans.eachOf(made.id)), ('Year planner', PlanEach.year));
    expect(shelf.plans.looks[made.id]!.gathers, ['work']);
    expect(made.pages, [planPage(made.id, DateTime(DateTime.now().year))]);
    await save(tester, 'pg12');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a year: something for a month, and other years', (tester) async {
    await begin(
      tester,
      PlannerPage('year', day: day),
      others: () => planner('year', PlanEach.year, 'Year planner', gathers: ['work', 'hobby']),
    );
    DayPlan month(int month) => shelf.plans.on('year', DateTime(2027, month));
    await press(tester, RegExp('^Task, Write here, March 2027'));
    final field = find.byKey(const Key('plan-text'));
    await until(tester, field);
    await tester.enterText(field, 'show my work');
    await tap(tester, find.byTooltip('Done'));
    await becomes(tester, () => month(3).tasks.values.map((one) => one.text), ['show my work']);
    await press(tester, RegExp('^January 2027'));
    await until(tester, find.textContaining('Planned: '));
    await save(tester, 'pg13');
    await tap(tester, find.text('Add a task').last);
    await until(tester, find.byKey(const Key('plan-what')));
    await tester.enterText(find.byKey(const Key('plan-what')), 'tidy up');
    await save(tester, 'pg14');
    await tap(tester, find.text('Save'));
    await becomes(tester, () => month(1).tasks.values.map((one) => one.text), ['tidy up']);
    // The month is there again, with what was added to it.
    await until(tester, find.byType(ListTile));
    await away(tester);
    await becomes(tester, () => find.byType(ListTile).evaluate().length, 0);
    await save(tester, 'pg15');
    await tap(tester, find.byTooltip('Calendar'));
    // Last year, this one and those to plan for.
    await until(tester, find.byTooltip('Next years'));
    await save(tester, 'pg16');
    await tap(tester, find.text('2029').last);
    await until(tester, said(RegExp('^January 2029')));
    expect(said(RegExp('show my work')), findsNothing);
    await tap(tester, find.byTooltip('What to do with this planner'));
    await tap(tester, find.text('All pages'));
    await until(tester, find.textContaining('2027'));
    await save(tester, 'pg17');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a planner that others gather is thrown away', (tester) async {
    await begin(
      tester,
      PlannerPage('work', day: day),
      others: () => planner('weeks', PlanEach.week, 'All of it', gathers: ['work']),
    );
    await tap(tester, find.byTooltip('What to do with this planner'));
    // One with a page for each day has nothing smaller to gather.
    expect(find.text('Gather from other planners'), findsNothing);
    await tap(tester, find.textContaining('Throw'));
    await until(tester, find.textContaining('The planners that gather it don’t show it any more.'));
    await save(tester, 'pg18');
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a smaller one there is nothing to gather yet', (tester) async {
    await begin(
      tester,
      PlannerPage('weeks', day: day),
      filled: false,
      others: () => planner('weeks', PlanEach.week, 'All of it'),
    );
    await tap(tester, find.text('Gather from other planners'));
    await until(tester, find.textContaining('There’s no planner with smaller pages yet.'));
    await save(tester, 'pg19');
    await tap(tester, find.text('Close'));
    expect(shelf.plans.looks['weeks']!.gathers, isEmpty);
  });

  testWidgets('hundreds of planners to choose from', (tester) async {
    await begin(
      tester,
      PlannerPage('weeks', day: day),
      filled: false,
      others: () async {
        for (var index = 0; index < 200; index++) {
          await planner('d$index', PlanEach.day, 'Project $index');
        }
        await planner('weeks', PlanEach.week, 'All of it', gathers: ['d150']);
      },
    );
    await until(tester, find.text('Gathered from Project 150'));
    await tap(tester, find.text('Gathered from Project 150'));
    await until(tester, find.text('Project 150'));
    await save(tester, 'pg20');
    // Not all of them at once, and found by their name.
    expect(find.byType(Checkbox).evaluate().length, lessThan(12));
    await tester.enterText(find.byType(TextField), 'project 77');
    await until(tester, find.text('Project 77'));
    expect(find.byType(Checkbox), findsOneWidget);
    await tap(tester, find.text('Project 77'));
    await tester.enterText(find.byType(TextField), 'nothing like it');
    await until(tester, find.text('Nothing matches'));
    await tap(tester, find.text('Save'));
    await becomes(tester, () => shelf.plans.looks['weeks']!.gathers, ['d150', 'd77']);
    expect(tester.takeException(), isNull);
  });

  for (final each in [PlanEach.week, PlanEach.year]) {
    testWidgets('a ${each.name} in German, in large letters, in the dark', (tester) async {
      appLanguage = AppLanguage.german;
      await begin(
        tester,
        PlannerPage('all', day: day),
        text: 1.6,
        dark: true,
        others: () async {
          await planner(
            'long',
            PlanEach.day,
            'Haushalt, Garten und alles andere, was sonst liegen bleibt',
          );
          await shelf.feel(shelf.bookById('long')!, day, DayMood.happy);
          await planner('all', each, 'Alles', gathers: ['work', 'long', 'hobby']);
        },
      );
      await save(tester, 'pgd_${each.name}a');
      await press(tester, each == PlanEach.week ? RegExp('^Mittwoch, ') : RegExp('^Januar 2027'));
      await until(tester, find.byType(ListTile));
      await save(tester, 'pgd_${each.name}b');
      await away(tester);
      await tap(tester, find.byIcon(Icons.merge_rounded));
      await until(tester, find.byType(Checkbox));
      await save(tester, 'pgd_${each.name}c');
      await away(tester);
      await tap(tester, find.byIcon(Icons.calendar_month_rounded));
      await save(tester, 'pgd_${each.name}d');
      expect(tester.takeException(), isNull);
    });
  }
}
