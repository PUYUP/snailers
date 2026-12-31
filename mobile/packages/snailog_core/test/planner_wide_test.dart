import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/finding.dart';
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/plan_page.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/journal_server.dart';
import 'support/shots.dart';

/// Planners with a week or a month on a page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLetters);

  /// A Wednesday.
  final day = DateTime(2027, 1, 6);
  late Directory root;
  late PretendServer server;
  setUp(() {
    root = Directory.systemTemp.createTempSync('planner_wide');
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

  Future<Book> planner(Shelf shelf, PlanEach each, {PlanLook look = const PlanLook()}) async {
    final book = Book(
      id: 'b1',
      name: 'Planner',
      size: BookSize.a5,
      cover: const Cover(color: Color(0xFFC9654F)),
      pages: [planPage('b1', each.startOf(day))],
    );
    await shelf.addPlanner(book, look.but(each: each), day);
    return book;
  }

  PlanEntry at(DateTime on, int hour, String text, {String? id, int? remind}) => PlanEntry(
    id: id ?? 'e${on.month}_${on.day}_$hour',
    planner: 'b1',
    day: on,
    kind: PlanKind.plan,
    text: text,
    begins: hour * 60,
    remind: remind,
  );
  PlanEntry task(DateTime on, int place, String text, {bool done = false}) => PlanEntry(
    id: 't${on.month}_${on.day}_$place',
    planner: 'b1',
    day: on,
    kind: PlanKind.task,
    text: text,
    place: place,
    done: done,
  );
  PlanEntry note(DateTime on, String text) => PlanEntry(
    id: 'n${on.month}_${on.day}',
    planner: 'b1',
    day: on,
    kind: PlanKind.note,
    place: 0,
    text: text,
  );

  Thing on(Leaf leaf, String id) => leaf.things.firstWhere((one) => one.id == id);
  Words words(Leaf leaf, String id) => on(leaf, id) as Words;
  bool has(Leaf leaf, String id) => leaf.things.any((one) => one.id == id);
  Leaf but(Leaf leaf, String id, Thing? Function(Thing one) change) => Leaf(
    paper: leaf.paper,
    things: [for (final one in leaf.things) ?(one.id == id ? change(one) : one)],
  );
  Thing down(Thing one) => one.moved(Offset.zero, const Offset(0, 30));

  /// As the editor does it.
  Future<Leaf> keep(Shelf shelf, String page, Leaf leaf) async {
    final settled = await shelf.settled(page, leaf);
    await shelf.write(page, settled.leaf);
    await shelf.save();
    return settled.leaf;
  }

  const long = 'dentist at the clinic behind the station, bring the card and the old pictures';

  test('weeks begin on Monday, months on the first', () {
    const week = PlanEach.week, month = PlanEach.month;
    expect(week.startOf(day), DateTime(2027, 1, 4));
    expect(week.startOf(DateTime(2027, 1, 10, 23)), DateTime(2027, 1, 4));
    expect(week.startOf(DateTime(2027, 1, 3)), DateTime(2026, 12, 28));
    expect(month.startOf(day), DateTime(2027));
    for (final each in PlanEach.values) {
      var at = each.startOf(DateTime(2026, 2, 27));
      for (var i = 0; i < 500; i++) {
        final next = each.after(at);
        expect(each.daysOf(at).last, dayAfter(next, -1));
        expect(each.startOf(each.daysOf(at).last), at);
        expect(each.numbered(each.numberOf(at)), at);
        expect(each.after(next, -1), at);
        at = next;
      }
    }
    expect(week.daysOf(day), hasLength(7));
    expect(month.daysOf(DateTime(2028, 2, 9)), hasLength(29));
  });

  for (final each in [PlanEach.week, PlanEach.month]) {
    final slot = each == PlanEach.week ? 'd2' : 'c09';
    // The names of what's on that Wednesday.
    final (say, todo) = each == PlanEach.week
        ? ('plan.say.$slot-0900', 'plan.task.$slot-0')
        : ('plan.say.$slot-0', 'plan.task.$slot-1');

    test('${each.name}: what is on any of its days is on the page', () async {
      final shelf = await phone('a');
      final book = await planner(shelf, each);
      final page = planPage('b1', each.startOf(day));
      expect(shelf.pageOf('b1', day), page);
      await shelf.putEntry(at(day, 9, long, remind: 10));
      await shelf.putEntry(task(day, 0, 'paper', done: true));
      await shelf.putEntry(at(dayAfter(day, 2), 9, 'run'));
      await shelf.feel(book, day, DayMood.happy);
      await shelf.keepHabit(book, day, 'habit_read', kept: true);
      await shelf.putEntry(note(each.startOf(day), 'watercolours'));
      expect(book.pages, [page]);
      final leaf = await shelf.read(page);
      expect(long.startsWith(words(leaf, say).text.replaceAll('…', '')), isTrue);
      expect(words(leaf, todo).text, 'paper');
      expect(words(leaf, PlanPage.noteId).text, 'watercolours');
      expect(facedIn(on(leaf, 'plan.mood.$slot')), 'happy');
      expect(shelf.dayOf(page), each.startOf(day));
      if (each == PlanEach.week) {
        expect(words(leaf, 'plan.day.0').text, 'January 4–10');
        expect(words(leaf, 'plan.date.0').text, '2027 · Week 1');
        expect([has(leaf, 'plan.tick.d2-0'), has(leaf, 'plan.bell.d2-0900')], [true, true]);
        expect((on(leaf, 'plan.kept.d2-habit_read') as Frame).filled, isNotNull);
        expect((on(leaf, 'plan.kept.d3-habit_read') as Frame).filled, isNull);
      } else {
        expect(words(leaf, 'plan.day.0').text, 'January');
        expect(words(leaf, todo).style.strike, isTrue);
        expect((on(leaf, 'plan.dots.habit_read') as Ink).strokes, hasLength(31));
      }
      // Nothing is another one when it's set out again, or read from its file: nor is what there
      // was only room for the beginning of.
      expect(await shelf.renew(page), isFalse);
      final again = await phone('a');
      final read = await again.read(page);
      expect((await again.settled(page, read)).leaf.text, read.text);
      expect(again.plans.entries['e1_6_9']!.text, long);
    });

    test('${each.name}: moved, written over and taken away on the page', () async {
      final shelf = await phone('a');
      final book = await planner(shelf, each);
      final page = planPage('b1', each.startOf(day));
      await shelf.putEntry(at(day, 9, long));
      await shelf.putEntry(task(day, 0, 'paper', done: true));
      await shelf.feel(book, day, DayMood.happy);
      var leaf = await shelf.read(page);
      leaf = await keep(shelf, page, but(leaf, say, down));
      expect(on(leaf, say).printed, isFalse);
      expect(shelf.plans.entries['e1_6_9']!.text, long);
      // In another mood the circle stays where it was put, and what's in it goes along.
      final ring = (on(leaf, 'plan.mood.$slot') as Frame).pose.at;
      leaf = await keep(
        shelf,
        page,
        but(but(leaf, 'plan.mood.$slot', down), 'plan.face.$slot', down),
      );
      await shelf.feel(book, day, DayMood.low);
      leaf = await shelf.read(page);
      expect(facedIn(on(leaf, 'plan.mood.$slot')), 'low');
      for (final role in ['mood', 'face']) {
        final now = (on(leaf, 'plan.$role.$slot') as Boxed).pose.at;
        expect((now - ring - const Offset(0, 30)).distance, lessThan(0.05));
      }
      // Other words, and none.
      final low = words(leaf, say).pose.at.dx;
      leaf = await keep(shelf, page, but(leaf, say, (one) => (one as Words).changed(text: 'run')));
      expect(shelf.plans.entries['e1_6_9']!.text, 'run');
      expect(words(leaf, say).pose.at.dx, closeTo(low, 25));
      await keep(shelf, page, but(leaf, todo, (_) => null));
      expect(shelf.plans.entries.keys, ['e1_6_9']);
      expect(shelf.plans.entries.values.single.day, day);
    });

    test('${each.name}: the pages after it like this one', () async {
      final shelf = await phone('a');
      final book = await planner(shelf, each);
      final page = planPage('b1', each.startOf(day)), next = each.after(day);
      await shelf.putEntry(at(day, 9, 'swim'));
      // On the same place of the next page.
      final there = each == PlanEach.week ? dayAfter(day, 7) : DateTime(2027, 2, 10);
      await shelf.putEntry(at(there, 9, 'dance'));
      var leaf = await shelf.read(page);
      final head = each == PlanEach.week ? 'plan.when.d2' : 'plan.num.c09';
      leaf = but(but(leaf, head, down), say, down);
      await keep(shelf, page, but(leaf, 'plan.washi.0', (_) => null));
      await shelf.arrangeLike(book, each.startOf(day));
      final here = await shelf.read(page);
      final after = await shelf.read(planPage('b1', next));
      expect(has(after, 'plan.washi.0'), isFalse);
      expect(words(after, head).text, contains(each == PlanEach.week ? '13' : '10'));
      expect(words(after, say).text, 'dance');
      for (final id in [head, say]) {
        expect((words(after, id).pose.at - words(here, id).pose.at).distance, lessThan(12));
        expect(words(after, id).printed, isTrue);
      }
      expect((await keep(shelf, page, here)).things.where((one) => !one.printed), isEmpty);
    });
  }

  test('all alike: on every day of it, and on the other pages', () async {
    final shelf = await phone('a');
    const red = Color(0xFFAA2233);
    for (final (each, id, other) in [
      (PlanEach.week, 'plan.when.d2', 'plan.when.d5'),
      (PlanEach.month, 'plan.num.c09', 'plan.num.c20'),
    ]) {
      if (shelf.bookById('b1') case final book?) {
        await shelf.throwBook(book);
        shelf.bin.clear();
      }
      final book = await planner(shelf, each);
      final page = planPage('b1', each.startOf(day));
      await shelf.putEntry(at(each.after(day), 9, 'run', id: 'later'));
      Thing coloured(Thing one) => switch (one) {
        final Words words =>
          words.changed(style: words.style.copyWith(color: red)).marked(printed: false),
        _ => one,
      };
      final leaf = await keep(shelf, page, but(await shelf.read(page), id, coloured));
      expect(words(leaf, other).style.color, isNot(red));
      await shelf.styleAll(book, each.startOf(day), [on(leaf, id)]);
      final next = planPage('b1', each.after(day));
      for (final one in [page, next]) {
        expect(words(await shelf.read(one), other).style.color, red);
      }
      // Moods and habits on every day of it look the same.
      await shelf.feel(book, day, DayMood.happy);
      await shelf.showFacesOn(book, each.startOf(day), {
        'happy': Face(Face.emoji('😀')),
        'habit_read': Face(Face.drawnBy('star'), chosen: red),
      });
      await shelf.keepHabit(book, day, 'habit_read', kept: true);
      final faced = await shelf.read(page);
      final slot = each == PlanEach.week ? 'd2' : 'c09';
      expect((on(faced, 'plan.face.$slot') as Sticker).picture, Face.emoji('😀'));
      expect(
        each == PlanEach.week
            ? (on(faced, 'plan.kept.d2-habit_read') as Frame).filled
            : (on(faced, 'plan.dots.habit_read') as Ink).strokes[5].color,
        red,
      );
    }
  });

  test('a tick taken off the page, a line off it, and what was left over', () async {
    final shelf = await phone('a');
    final book = await planner(shelf, PlanEach.week);
    final page = planPage('b1', DateTime(2027, 1, 4));
    await shelf.putEntry(task(day, 0, 'paper', done: true));
    var leaf = await keep(shelf, page, but(await shelf.read(page), 'plan.tick.d2-0', (_) => null));
    expect(shelf.plans.entries.values.single.done, isFalse);
    expect(has(leaf, 'plan.box.d2-1'), isTrue);
    await shelf.setLines(book, DateTime(2027, 1, 4), {
      PlanPage.lineMark(PlanKind.task, 'd2-1', there: false),
    });
    leaf = await shelf.read(page);
    expect([has(leaf, 'plan.box.d2-1'), has(leaf, 'plan.box.d3-1')], [false, true]);
    await shelf.putEntry(task(dayAfter(day, 3), 0, 'glue'));
    final later = DateTime(2027, 1, 13);
    final left = shelf.plans.leftBefore('b1', later);
    expect(left.map((one) => one.text), ['paper', 'glue']);
    await shelf.takeAlong(left, book, later);
    expect(shelf.plans.on('b1', later).tasks.length, 2);
    expect(book.pages, [page, planPage('b1', DateTime(2027, 1, 11))]);
    final now = await shelf.read(book.pages.last);
    expect(words(now, 'plan.task.d2-1').text, 'glue');
  });

  test('two phones, and found by what there is no room for', () async {
    final (a, b) = (await phone('a'), await phone('b'));
    final book = await planner(a, PlanEach.month);
    for (var n = 0; n < 9; n++) {
      await a.putEntry(at(day, 7 + n, n == 8 ? 'violin' : 'thing $n'));
    }
    await a.feel(book, dayAfter(day), DayMood.great);
    expect(await sync(a), isTrue);
    expect(await sync(b), isTrue);
    final page = planPage('b1', DateTime(2027));
    expect(b.plans.eachOf('b1'), PlanEach.month);
    expect(b.bookById('b1')!.pages, [page]);
    final leaf = await b.read(page);
    expect(leaf.text, (await a.read(page)).text);
    expect(leaf.things.whereType<Words>().any((one) => one.text == 'violin'), isFalse);
    expect(words(leaf, 'plan.more.c09').text, startsWith('+'));
    final finder = Finding(b);
    addTearDown(finder.dispose);
    await finder.look();
    expect(finder.find('violin').single.page, page);
    expect(finder.find('17 january').single.page, page);
    expect(finder.find('17 march'), isEmpty);
  });

  test('two years of them, all days full', () async {
    final shelf = await phone('a');
    for (final each in [PlanEach.week, PlanEach.month]) {
      final book = Book(
        id: each.name,
        name: each.name,
        size: BookSize.a5,
        cover: const Cover(color: Color(0xFFC9654F)),
        pages: [planPage(each.name, each.startOf(day))],
      );
      await shelf.addPlanner(book, const PlanLook().but(each: each), day);
      for (var i = 0; i < 730; i++) {
        final on = dayAfter(day, i);
        for (var n = 0; n < 5; n++) {
          final one = PlanEntry(
            id: '${each.name}${i}_$n',
            planner: each.name,
            day: on,
            kind: n.isEven ? PlanKind.plan : PlanKind.task,
            text: 'thing number $n of $i',
            begins: n.isEven ? 480 + n * 60 : null,
            place: n.isEven ? null : n,
          );
          shelf.plans.take('entry', one.id, one.toJson());
        }
        final page = shelf.pageOf(each.name, on);
        if (!book.pages.contains(page)) book.pages.add(page);
      }
      final watch = Stopwatch()..start();
      await shelf.restyle(book, shelf.plans.looks[each.name]!.but(round: true));
      final asked = watch.elapsedMilliseconds;
      await shelf.renewStale();
      final all = watch.elapsedMilliseconds;
      watch.reset();
      final leaf = await shelf.read(book.pages[2]);
      await keep(shelf, book.pages[2], leaf);
      // ignore: avoid_print
      print(
        '${each.name}: ${book.pages.length} pages of ${leaf.things.length} things, '
        '${leaf.text.length ~/ 1024} kB; asked $asked, all $all, kept '
        '${watch.elapsedMilliseconds} ms',
      );
      expect(asked, lessThan(1500));
      expect(watch.elapsedMilliseconds, lessThan(1000));
    }
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('how it looks', (tester) async {
    if (shots.isEmpty) return;
    await tester.runAsync(() async {
      for (final each in [PlanEach.week, PlanEach.month]) {
        final shelf = await phone(each.name);
        final book = await planner(shelf, each);
        final start = each.startOf(day);
        final page = shelf.pageOf('b1', day);
        Future<void> save(String name) async {
          await shelf.renewStale();
          final (image, whole: _) = await shelf.thumbs.draw(page, book.size, 1100);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$shots/${each.name}_$name.png').writeAsBytesSync(png!.buffer.asUint8List());
        }

        await save('empty');
        const plans = ['rapat tim', 'dokter gigi jam sembilan di klinik', 'makan siang', 'futsal'];
        const tasks = ['beli kertas', 'telepon ibu', 'kirim paket ke kantor pos', 'bayar listrik'];
        final days = each.daysOf(day);
        for (final (index, on) in days.indexed) {
          for (var n = 0; n < (index * 5 + 1) % 4; n++) {
            await shelf.putEntry(
              at(on, 7 + n * 3, plans[(index + n) % 4], remind: n == 1 ? 10 : null),
            );
          }
          for (var n = 0; n < (index * 3) % 5 - 1; n++) {
            await shelf.putEntry(task(on, n, tasks[(index + n) % 4], done: n.isEven));
          }
          for (final (at, habit) in shelf.plans.habitsOn('b1', on).indexed) {
            if ((index * 3 + at) % 5 < 3) {
              await shelf.keepHabit(book, on, habit.id, kept: true);
            }
          }
          if (index % 4 != 3) await shelf.feel(book, on, DayMood.values[(index * 2 + 3) % 5]);
        }
        await shelf.putEntry(
          note(start, 'Minggu ini ibu ulang tahun, jangan lupa pesan kue dan beli bunga di pasar.'),
        );
        await save('full');
        File('$shots/${each.name}.json').writeAsStringSync((await shelf.read(page)).text);
        await shelf.plan({
          for (var n = 0; n < 5; n++)
            'habit b1_h$n': Habit(
              id: 'h$n',
              planner: 'b1',
              name: 'habit $n',
              place: 10 + n,
            ).toJson(),
        });
        await save('habits');
        await shelf.restyle(
          book,
          shelf.plans.looks['b1']!.but(
            title: 'PlusJakartaSans',
            text: 'PlusJakartaSans',
            main: planColours[3].main,
            soft: planColours[3].soft,
            tick: PlanTick.heart,
            round: true,
            sections: {PlanSection.plan, PlanSection.task, PlanSection.habit},
          ),
        );
        await save('sans');
      }
    });
  });
}
