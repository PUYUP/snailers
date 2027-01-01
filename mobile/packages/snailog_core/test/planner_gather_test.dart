import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart' show PlannerToday;
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/finding.dart';
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/plan_page.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart' show ringsOf;
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/recording.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/used.dart';

import 'support/journal_server.dart';
import 'support/shots.dart';

/// Planners that gather others: a week its days, a month its weeks, a year its months.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLetters);

  /// A Wednesday.
  final day = DateTime(2027, 1, 6);
  late Directory root;
  late PretendServer server;
  setUp(() {
    root = Directory.systemTemp.createTempSync('planner_gather');
    server = PretendServer();
  });
  tearDown(() async {
    // Other pages are still set out anew, after what a test waits for.
    for (var i = 0; root.existsSync(); i++) {
      try {
        root.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  Future<Shelf> phone(String name) => Shelf.open(Directory('${root.path}/$name'));
  Future<bool> sync(Shelf shelf) => JournalKeeper(shelf, server.client, server.dio).run();

  Future<Book> planner(
    Shelf shelf,
    String id,
    PlanEach each, {
    List<String> gathers = const [],
    Color? main,
    String? name,
  }) async {
    final look = const PlanLook().but(each: each, gathers: gathers, main: main);
    final book = Book(
      id: id,
      name: name ?? id,
      size: BookSize.a5,
      cover: const Cover(color: Color(0xFFC9654F)),
      pages: [planPage(id, each.startOf(day))],
    );
    await shelf.addPlanner(book, look, day);
    return book;
  }

  PlanEntry at(String planner, DateTime on, int hour, String text) => PlanEntry(
    id: '${planner}_${dayMark(on)}_$hour',
    planner: planner,
    day: on,
    kind: PlanKind.plan,
    text: text,
    begins: hour * 60,
  );
  PlanEntry task(String planner, DateTime on, int place, String text, {bool done = false}) =>
      PlanEntry(
        id: '${planner}_${dayMark(on)}_t$place',
        planner: planner,
        day: on,
        kind: PlanKind.task,
        text: text,
        place: place,
        done: done,
      );

  Future<Leaf> pageOf(Shelf shelf, String planner, DateTime on) async {
    await shelf.renewStale();
    return shelf.read(shelf.pageOf(planner, on));
  }

  Iterable<Thing> role(Leaf leaf, String name) =>
      leaf.things.where((one) => roleOf(one.id) == name);

  /// The moods on its days or months: without those beside the names, which are of all the page.
  Iterable<Thing> felt(Leaf leaf) =>
      role(leaf, 'gotmood').where((one) => RegExp(r'^plan\.gotmood\.[dcm]\d').hasMatch(one.id));
  List<String> said(Leaf leaf, String name) => [
    for (final one in role(leaf, name)) (one as Words).text,
  ];

  /// Work and hobby, a day each; what they're gathered in comes after them.
  Future<(Shelf, Book, Book)> two([String name = 'a']) async {
    final shelf = await phone(name);
    final work = await planner(shelf, 'work', PlanEach.day, name: 'Work');
    final hobby = await planner(
      shelf,
      'hobby',
      PlanEach.day,
      name: 'Hobby',
      main: const Color(0xFFA63A5B),
    );
    return (shelf, work, hobby);
  }

  for (final each in [PlanEach.week, PlanEach.month]) {
    test('a ${each.name} has the moods, habits and plans of its days', () async {
      final (shelf, work, hobby) = await two();
      await shelf.copyHabits(work, hobby, DateTime(2027));
      await shelf.feel(work, day, DayMood.great);
      await shelf.feel(hobby, day, DayMood.low);
      await shelf.feel(hobby, dayAfter(day), DayMood.low);
      final habit = shelf.plans.habitsOn('work', day).first;
      for (final on in [day, dayAfter(day)]) {
        await shelf.keepHabit(work, on, habit.id, kept: true);
      }
      await shelf.putEntry(at('work', day, 9, 'meeting'));
      await shelf.putEntry(at('hobby', day, 19, 'painting'));
      await shelf.putEntry(task('hobby', day, 0, 'buy paint', done: true));
      final gathering = await planner(shelf, 'all', each, gathers: ['work', 'hobby']);
      final out = await shelf.setOut(gathering, day);
      final leaf = await pageOf(shelf, 'all', day);

      // Two moods beside each other, never melted into one.
      final faces = [
        for (final MapEntry(:key, value: one) in out.origins.entries)
          if (roleOf(key) == 'gotmood' && one.day == day) (one.planner, key),
      ];
      expect(faces.map((one) => one.$1), ['work', 'hobby']);
      final [left, right] = [
        for (final (_, id) in faces) leaf.things.firstWhere((one) => one.id == id),
      ];
      expect((left.bounds.center - right.bounds.center).distance, greaterThan(4));
      expect(felt(leaf), hasLength(3));

      // What's planned is there once, in its planner's colour, and isn't written anywhere else.
      final texts = [...said(leaf, 'gotsay'), ...said(leaf, 'gottask')].join(' ');
      // A box of a month has room for the first of them, and counts the others.
      final there = [
        'meeting',
        if (each == PlanEach.week) ...['painting', 'buy paint'],
      ];
      if (each == PlanEach.month) expect(said(leaf, 'more').join(), contains('+2'));
      for (final text in there) {
        expect(text.allMatches(texts), hasLength(1), reason: text);
      }
      expect(said(leaf, 'say').join(), isNot(contains('meeting')));
      expect(out.spots.keys.where(isGathered), isEmpty);

      // A row for each habit of each planner, and how often it was kept up.
      expect(out.gathered.map((one) => one.name), ['Work', 'Hobby']);
      expect(out.gathered.first.color, isNot(out.gathered.last.color));
      expect(out.gathered.first.countOf(habit), (2, each.daysOf(day).length));
      if (each == PlanEach.month) expect(said(leaf, 'gottally'), contains('2/31'));
      expect(out.gathered.last.mood, DayMood.low);
      // Nothing of theirs is another one by it, and the one that gathers has nothing itself.
      expect(shelf.plans.entries.values.where((one) => one.planner == 'all'), isEmpty);
      expect(shelf.plans.moodOf('all', day), isNull);
    });
  }

  test('a year has how every month went', () async {
    final (shelf, work, hobby) = await two();
    final habit = shelf.plans.habitsOn('work', day).first;
    for (var index = 0; index < 5; index++) {
      final on = DateTime(2027, 3, 1 + index);
      await shelf.feel(work, on, index < 2 ? DayMood.low : DayMood.happy);
      await shelf.keepHabit(work, on, habit.id, kept: true);
      await shelf.putEntry(at('hobby', on, 19, 'painting'));
    }
    await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    await planner(shelf, 'months', PlanEach.month, gathers: ['weeks']);
    final year = await planner(shelf, 'year', PlanEach.year, gathers: ['months']);
    await shelf.putEntry(task('year', DateTime(2027, 3), 0, 'show my work'));
    final out = await shelf.setOut(year, day);
    final leaf = await pageOf(shelf, 'year', day);
    // All there is below it, each once.
    expect(out.gathered.map((one) => one.planner), ['months', 'weeks', 'work', 'hobby']);
    final its = out.gathered[2];
    expect(
      (its.months[2].mood, its.months[3].mood, its.mood),
      (DayMood.happy, null, DayMood.happy),
    );
    expect(its.countOf(habit), (5, 365));
    expect(said(leaf, 'gottally').where((one) => one == '5/365'), hasLength(1));
    expect(said(leaf, 'gotsum').single, contains('5'));
    expect(said(leaf, 'task').where((one) => one.isNotEmpty), ['show my work']);
    // One mood for each month that has one.
    expect(felt(leaf), hasLength(1));
    // Another year has nothing of this one.
    expect((await shelf.setOut(year, DateTime(2028))).gathered.every((one) => one.isEmpty), isTrue);
  });

  test('each is there once, and it never goes round', () async {
    final (shelf, _, _) = await two();
    await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    final month = await planner(shelf, 'months', PlanEach.month, gathers: ['work', 'weeks']);
    expect(shelf.plans.sourcesOf('months'), ['work', 'weeks', 'hobby']);
    // Of the same level or a higher one, itself, or one that isn't there: none of them.
    await planner(shelf, 'other', PlanEach.month);
    await shelf.gather(month, ['months', 'other', 'nobody', 'weeks']);
    expect(shelf.plans.sourcesOf('months'), ['weeks', 'work', 'hobby']);
    await shelf.gather(shelf.bookById('weeks')!, ['months', 'work']);
    expect(shelf.plans.sourcesOf('weeks'), ['work']);
    expect(shelf.plans.sourcesOf('months'), ['weeks', 'work']);
    expect(shelf.toGather(PlanEach.month, but: 'months').map((one) => one.id), [
      'work',
      'hobby',
      'weeks',
    ]);
    expect(shelf.toGather(PlanEach.day), isEmpty);
  });

  test('two with the same colour are told apart, and keep it on every level', () async {
    final shelf = await phone('a');
    for (final id in ['one', 'two', 'three']) {
      await planner(shelf, id, PlanEach.day);
    }
    await planner(shelf, 'weeks', PlanEach.week, gathers: ['one', 'two', 'three']);
    await planner(shelf, 'months', PlanEach.month, gathers: ['weeks']);
    final week = {
      for (final one in shelf.gatheredFor(shelf.plans.looks['weeks']!, day)) one.planner: one.color,
    };
    final month = {
      for (final one in shelf.gatheredFor(shelf.plans.looks['months']!, day))
        one.planner: one.color,
    };
    expect(month.values.toSet(), hasLength(4));
    for (final id in ['one', 'two', 'three']) {
      expect(month[id], week[id]);
    }
  });

  test('what changes in one is seen in those that gather it', () async {
    final (shelf, work, hobby) = await two();
    final weeks = await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    await planner(shelf, 'months', PlanEach.month, gathers: ['weeks']);
    Future<String> all(String planner) async {
      final leaf = await pageOf(shelf, planner, day);
      return [
        for (final one in leaf.things.whereType<Words>())
          if (isGathered(one.id)) one.text,
      ].join('|');
    }

    final meeting = at('work', day, 9, 'meeting');
    final undo = await shelf.putEntry(meeting);
    for (final id in ['weeks', 'months']) {
      expect(await all(id), contains('meeting'), reason: id);
    }
    await shelf.putEntry(meeting.but(text: 'long lunch'), before: meeting);
    expect(await all('months'), allOf(contains('long lunch'), isNot(contains('meeting'))));
    await undo();
    expect(await all('months'), isNot(contains('lunch')));
    await shelf.feel(hobby, day, DayMood.great);
    expect(felt(await pageOf(shelf, 'months', day)), hasLength(1));

    // Another name, into the bin and back again.
    await shelf.putEntry(meeting);
    await shelf.dress(work, name: 'Office', cover: work.cover);
    expect(await all('weeks'), allOf(contains('Office'), isNot(contains('Work'))));
    final back = await shelf.throwBook(work);
    for (final id in ['weeks', 'months']) {
      expect(await all(id), isNot(anyOf(contains('Office'), contains('meeting'))), reason: id);
    }
    await back();
    expect(await all('months'), allOf(contains('Office'), contains('meeting')));
    // No longer gathered, and so after all.
    final again = await shelf.gather(weeks, ['hobby'], day);
    expect(await all('months'), isNot(contains('meeting')));
    await again();
    expect(await all('months'), contains('meeting'));
  });

  test('what is gathered stays what it is, whatever is done to the page', () async {
    final (shelf, work, _) = await two();
    final weeks = await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    await shelf.feel(work, day, DayMood.great);
    await shelf.putEntry(at('work', day, 9, 'meeting'));
    await shelf.putEntry(at('weeks', day, 11, 'my own'));
    final before = jsonEncode([for (final one in shelf.plans.entries.values) one.toJson()]);
    final page = shelf.pageOf('weeks', day);
    final leaf = await pageOf(shelf, 'weeks', day);
    final said = leaf.things.whereType<Words>().firstWhere((one) => one.text.contains('meeting'));
    final face = leaf.things.firstWhere((one) => roleOf(one.id) == 'gotmood');
    final now = Leaf(
      paper: leaf.paper,
      things: [
        for (final one in leaf.things)
          if (one.id == said.id)
            said.changed(text: 'something else')
          else if (one.id == face.id)
            one.moved(Offset.zero, const Offset(12, 8))
          else
            one,
      ],
    );
    final settled = (await shelf.settled(page, now)).leaf;
    await shelf.write(page, settled);
    expect(jsonEncode([for (final one in shelf.plans.entries.values) one.toJson()]), before);
    // It lies where somebody put it, and says what its planner says.
    await shelf.feel(work, dayAfter(day), DayMood.fine);
    final after = await pageOf(shelf, 'weeks', day);
    expect(after.things.whereType<Words>().firstWhere((one) => one.id == said.id).text, said.text);
    final away =
        after.things.firstWhere((one) => one.id == face.id).bounds.center - face.bounds.center;
    expect((away - const Offset(12, 8)).distance, lessThan(0.1));
    expect(weeks.pages, [page]);
  });

  test('nobody else sees what is from other planners', () async {
    final (shelf, work, _) = await two();
    await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    await shelf.feel(work, day, DayMood.great);
    await shelf.putEntry(at('work', day, 9, 'meeting'));
    await shelf.putEntry(at('weeks', day, 11, 'my own'));
    final leaf = await pageOf(shelf, 'weeks', day);
    expect(leaf.things.where((one) => isGathered(one.id)), isNotEmpty);
    final shown = forOthers(leaf);
    expect(shown.things.where((one) => isGathered(one.id)), isEmpty);
    expect(shown.text, allOf(contains('my own'), isNot(contains('meeting'))));
    expect(shown.text, isNot(contains('Work')));
    expect(shown.things, hasLength(leaf.things.where((one) => !isGathered(one.id)).length));
    // Nor how the page came to be.
    final editor = CanvasEditor(shelf, pro: true)..roomIs(const Size(360, 440));
    await editor.open('weeks', shelf.pageOf('weeks', day));
    expect(editor.things.where((one) => isGathered(one.id)), isNotEmpty);
    editor.addSticker(allStickers[3], 1);
    final own = editor.things.firstWhere((one) => one is Words && one.text.contains('meeting'));
    // How a mood looks is up to the planner it's from: here it can only lie otherwise.
    editor.choose(editor.things.where((one) => isGathered(one.id) && roleOf(one.id) == 'gotmood'));
    expect(editor.chosen, isNotEmpty);
    expect(editor.canPaint, isFalse);
    expect(editor.faced, isEmpty);
    editor.choose([own]);
    editor.editWords(own as Words);
    expect(editor.message, 'This is from another planner: change it there.');
    final page = shelf.page;
    await editor.save();
    editor.dispose();
    await shelf.keeping;
    final pieces = [
      for (final key in shelf.recordedPieces(page)) shelf.recordingFile(key).readAsBytesSync(),
    ];
    final end = jsonEncode([for (final one in Recording.of(pieces)!.at(1).things) one.toJson()]);
    expect(end, allOf(contains('my own'), contains(allStickers[3])));
    expect(end, isNot(anyOf(contains('meeting'), contains('plan.got'))));
  });

  test('another phone gathers them as well', () async {
    final (shelf, work, _) = await two();
    await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    await shelf.putEntry(at('work', day, 9, 'meeting'));
    await shelf.renewStale();
    expect(await sync(shelf), isTrue);
    final other = await phone('b');
    await sync(other);
    await sync(other);
    expect(other.plans.looks['weeks']!.gathers, ['work', 'hobby']);
    Future<String> there() async => (await pageOf(other, 'weeks', day)).text;
    expect(await there(), contains('meeting'));
    // And what is done there comes here.
    await other.feel(other.bookById('hobby')!, day, DayMood.low);
    await other.putEntry(at('hobby', day, 19, 'painting'));
    await sync(other);
    await sync(shelf);
    final leaf = await pageOf(shelf, 'weeks', day);
    expect(leaf.text, contains('painting'));
    expect(felt(leaf), hasLength(1));
    // Burnt on one, it's gone from the pages of both.
    await shelf.throwBook(work);
    await sync(shelf);
    await sync(other);
    expect(await there(), isNot(contains('meeting')));
  });

  test('all pages: also those that only have something from others', () async {
    final (shelf, work, _) = await two();
    final weeks = await planner(shelf, 'weeks', PlanEach.week, gathers: ['work']);
    for (final on in [day, dayAfter(day, 14), dayAfter(day, 16), dayAfter(day, 70)]) {
      await shelf.feel(work, on, DayMood.happy);
    }
    expect(weeks.pages, hasLength(1));
    await shelf.bringGathered(weeks);
    expect(weeks.pages, [
      for (final days in [0, 14, 70]) shelf.pageOf('weeks', dayAfter(day, days)),
    ]);
    for (final page in weeks.pages) {
      expect(felt(await shelf.read(page)), isNotEmpty);
    }
    await shelf.bringGathered(weeks);
    expect(weeks.pages, hasLength(3));
    // They aren't counted among those that were made, until something is done on them here.
    int counted(JournalSum sum) => sum.begun.where((one) => weeks.pages.contains(one.page)).length;
    expect(counted(await shelf.sum()), 0);
    await shelf.putEntry(at('weeks', dayAfter(day, 15), 9, 'my own'));
    expect(counted(await shelf.sum()), 1);
    expect(shelf.plans.isPageFilled('weeks', dayAfter(day, 70)), isTrue);
    expect(shelf.plans.isPageFilled('weeks', dayAfter(day, 77)), isFalse);
  });

  test('today on the home page has nothing twice, nor what is for a month', () async {
    final (shelf, _, _) = await two();
    await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    await planner(shelf, 'months', PlanEach.month, gathers: ['weeks']);
    await planner(shelf, 'year', PlanEach.year, gathers: ['months']);
    final first = DateTime(2027);
    await shelf.putEntry(task('work', first, 0, 'send the parcel'));
    await shelf.putEntry(task('year', first, 0, 'tidy up'));
    await shelf.putEntry(task('year', DateTime(2026, 12), 0, 'learn to sew'));
    await shelf.putEntry(at('work', first, 9, 'meeting').but(remind: () => 10));
    final today = PlannerToday(shelf, DateTime(2027, 1, 1, 7));
    expect(today.tasks.map((one) => one.text), ['send the parcel']);
    expect(today.next?.text, 'meeting');
    expect(today.left, isEmpty);
    expect(ringsOf(shelf, DateTime(2027, 1, 1, 7)), hasLength(1));
    // And searching finds it where it is.
    await shelf.renewStale();
    final finding = Finding(shelf);
    await finding.look();
    expect(finding.find('meeting').map((one) => one.book.id), ['work']);
    finding.dispose();
  });

  test('what comes back every day is not on every day of a month', () async {
    final (shelf, _, _) = await two();
    await planner(shelf, 'weeks', PlanEach.week, gathers: ['work']);
    await planner(shelf, 'months', PlanEach.month, gathers: ['work']);
    for (final (id, text, weekdays) in [
      ('daily', 'feed the cat', <int>{}),
      ('wednesdays', 'choir', {3}),
    ]) {
      final routine = Routine(
        id: id,
        planner: 'work',
        kind: PlanKind.plan,
        text: text,
        begins: 480,
        weekdays: weekdays,
        since: DateTime(2027),
      );
      await shelf.plan({'routine $id': routine.toJson()});
    }
    int times(Leaf leaf, String text) => text.allMatches(said(leaf, 'gotsay').join('|')).length;
    final week = await pageOf(shelf, 'weeks', day);
    expect((times(week, 'feed'), times(week, 'choir')), (7, 1));
    final month = await pageOf(shelf, 'months', day);
    expect((times(month, 'feed'), times(month, 'choir')), (0, 4));
  });

  test('years of them, all days full', () async {
    final (shelf, work, hobby) = await two();
    for (var index = 0; index < 1000; index++) {
      final on = DateTime(2026, 1, 1 + index);
      for (final book in [work, hobby]) {
        for (final one in [
          for (var n = 0; n < 4; n++) at(book.id, on, 8 + n * 3, 'something $n'),
          for (var n = 0; n < 4; n++) task(book.id, on, n, 'to do $n', done: n.isEven),
        ]) {
          shelf.plans.take('entry', one.id, one.toJson());
        }
        for (final (kind, id, data) in [
          (
            'mood',
            Plans.moodId(book.id, on),
            {
              'planner': book.id,
              'day': PageLabel.dayKey(on),
              'mood': DayMood.values[index % 5].name,
            },
          ),
        ]) {
          shelf.plans.take(kind, id, data);
        }
      }
    }
    final weeks = await planner(shelf, 'weeks', PlanEach.week, gathers: ['work', 'hobby']);
    final months = await planner(shelf, 'months', PlanEach.month, gathers: ['weeks']);
    final years = await planner(shelf, 'years', PlanEach.year, gathers: ['months']);
    for (final (book, most) in [(weeks, 150), (months, 300), (years, 700)]) {
      await shelf.setOut(book, day);
      final watch = Stopwatch()..start();
      await shelf.setOut(book, day);
      final took = watch.elapsedMilliseconds;
      // ignore: avoid_print
      print('${book.id}: $took ms');
      expect(took, lessThan(most * 4), reason: book.id);
    }
  });

  testWidgets('how it looks', (tester) async {
    if (shots.isEmpty) return;
    await tester.runAsync(() async {
      final (shelf, work, hobby) = await two();
      work.name = 'Kerja';
      hobby.name = 'Hobi';
      await shelf.copyHabits(work, hobby, DateTime(2027));
      const plans = ['rapat tim', 'dokter gigi jam sembilan di klinik', 'makan siang', 'futsal'];
      const tasks = ['beli kertas', 'telepon ibu', 'kirim paket ke kantor pos', 'bayar listrik'];
      for (var index = 0; index < 90; index++) {
        final on = DateTime(2027, 1, 1 + index);
        for (final (at_, book) in [work, hobby].indexed) {
          final shift = index + at_ * 3;
          for (var n = 0; n < (shift * 5 + 1) % 3; n++) {
            final one = at(book.id, on, 8 + n * 4 + at_, plans[(shift + n) % 4]);
            shelf.plans.take('entry', one.id, one.toJson());
          }
          for (var n = 0; n < shift * 3 % 4 - 1; n++) {
            final one = task(book.id, on, n, tasks[(shift + n) % 4], done: n.isEven);
            shelf.plans.take('entry', one.id, one.toJson());
          }
          for (final (place, habit) in shelf.plans.habitsOn(book.id, on).indexed) {
            if ((shift * 3 + place * 2) % 7 < 4 - at_) {
              await shelf.keepHabit(book, on, habit.id, kept: true);
            }
          }
          if (shift % 4 != 3) await shelf.feel(book, on, DayMood.values[(shift * 2 + 3) % 5]);
        }
      }
      for (final (id, each, from) in [
        ('minggu', PlanEach.week, ['work', 'hobby']),
        ('bulan', PlanEach.month, ['minggu']),
        ('tahun', PlanEach.year, ['bulan']),
      ]) {
        final book = await planner(shelf, id, each, gathers: from);
        final start = each.startOf(day);
        await shelf.putEntry(task(id, start, 0, 'ulang tahun ibu'));
        if (each == PlanEach.year) {
          for (final (month, text) in const [
            (2, 'ikut pameran'),
            (2, 'selesaikan jurnal'),
            (6, 'liburan ke Lombok bersama keluarga besar'),
          ]) {
            final on = DateTime(2027, month);
            await shelf.putEntry(task(id, on, text.length, text));
          }
          await shelf.putEntry(at(id, DateTime(2027, 3, 12), 9, 'perpanjang paspor'));
        }
        if (each == PlanEach.week) {
          await shelf.feel(book, dayAfter(start, 1), DayMood.great);
          await shelf.putEntry(at(id, dayAfter(start, 1), 10, 'arisan'));
        }
        await shelf.renewStale();
        final (image, whole: _) = await shelf.thumbs.draw(shelf.pageOf(id, day), book.size, 1100);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/gather_$id.png').writeAsBytesSync(png!.buffer.asUint8List());
      }
    });
  });
}
