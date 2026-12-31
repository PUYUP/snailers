import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/canvas/finding.dart';
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/plan_icons.dart';
import 'package:snailog_core/src/features/canvas/plan_page.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/journal_server.dart';
import 'support/shots.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2027, 1, 6);
  late Directory root;
  late PretendServer server;
  setUp(() async {
    root = Directory.systemTemp.createTempSync('planner');
    server = PretendServer();
    await loadLetters();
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

  Future<Book> planner(Shelf shelf, {PlanLook look = const PlanLook(), String id = 'b1'}) async {
    final book = Book(
      id: id,
      name: 'Day planner',
      size: BookSize.a5,
      cover: const Cover(color: Color(0xFFC9654F)),
      pages: [planPage(id, day)],
    );
    await shelf.addPlanner(book, look, day);
    return book;
  }

  PlanEntry at(int hour, String text, {int? remind, String id = '', DateTime? on}) => PlanEntry(
    id: id.isEmpty ? 'e$hour' : id,
    planner: 'b1',
    day: on ?? day,
    kind: PlanKind.plan,
    text: text,
    begins: hour * 60,
    remind: remind,
  );
  PlanEntry task(int place, String text, {bool done = false}) => PlanEntry(
    id: 't$place',
    planner: 'b1',
    day: day,
    kind: PlanKind.task,
    text: text,
    place: place,
    done: done,
  );

  Thing on(Leaf leaf, String id) => leaf.things.firstWhere((one) => one.id == id);
  bool has(Leaf leaf, String id) => leaf.things.any((one) => one.id == id);
  Leaf but(Leaf leaf, String id, Thing? Function(Thing one) change) => Leaf(
    paper: leaf.paper,
    things: [for (final one in leaf.things) ?(one.id == id ? change(one) : one)],
  );
  Thing down(Thing one) => one.moved(Offset.zero, const Offset(0, 60));

  /// As the editor does it.
  Future<Leaf> keep(Shelf shelf, String page, Leaf leaf) async {
    final settled = await shelf.settled(page, leaf);
    await shelf.write(page, settled.leaf);
    await shelf.save();
    return settled.leaf;
  }

  test('a day is set out, and is an ordinary page', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    await shelf.putEntry(at(6, 'morning walk', remind: 10));
    await shelf.putEntry(at(9, 'meeting'));
    await shelf.putEntry(task(0, 'buy paper', done: true));
    await shelf.keepHabit(book, day, 'habit_read', kept: true);
    await shelf.feel(book, day, DayMood.fine);
    final page = planPage('b1', day);
    final leaf = await shelf.read(page);
    expect((on(leaf, 'plan.say.0600') as Words).text, 'morning walk');
    expect((on(leaf, 'plan.day.0') as Words).text, 'Wednesday');
    expect((on(leaf, 'plan.date.0') as Words).text, 'January 6, 2027');
    expect(has(leaf, 'plan.bell.0600'), isTrue);
    expect(has(leaf, 'plan.bell.0900'), isFalse);
    expect(has(leaf, 'plan.tick.0'), isTrue);
    expect(leaf.tape, isEmpty);
    expect(shelf.dayOf(page), day);
    // Nothing is another one when it's set out again, or read from its file.
    expect(await shelf.renew(page), isFalse);
    final again = await phone('a');
    expect(again.plans.on('b1', day).plans.map((one) => one.text), ['morning walk', 'meeting']);
    final read = await again.read(page);
    expect((await again.settled(page, read)).leaf.text, read.text);
  });

  test('wherever something is moved, it stays what it was', () async {
    final shelf = await phone('a');
    await planner(shelf);
    await shelf.putEntry(at(6, 'morning walk', remind: 10));
    final page = planPage('b1', day);
    var leaf = await shelf.read(page);
    leaf = but(leaf, 'plan.hour.0600', down);
    leaf = await keep(shelf, page, but(leaf, 'plan.say.0600', down));
    expect(on(leaf, 'plan.say.0600').printed, isFalse);
    expect(on(leaf, 'plan.bell.0600').printed, isTrue);
    expect(shelf.plans.entries.values.single.toJson(), at(6, 'morning walk', remind: 10).toJson());
    // Written otherwise in the planner, it's that on the page, where it was moved to.
    final low = (on(leaf, 'plan.say.0600') as Words).pose.at;
    await shelf.putEntry(at(6, 'run'));
    leaf = await shelf.read(page);
    final say = on(leaf, 'plan.say.0600') as Words;
    expect((say.text, say.pose.at), ('run', low));
    expect(has(leaf, 'plan.bell.0600'), isFalse);
  });

  test('words written over on the page are written over in the plans', () async {
    final shelf = await phone('a');
    await planner(shelf);
    await shelf.putEntry(at(6, 'morning walk', remind: 10));
    final page = planPage('b1', day);
    final before = await shelf.read(page);
    Leaf saying(String text) =>
        but(before, 'plan.say.0600', (one) => (one as Words).changed(text: text));
    await keep(shelf, page, saying('run'));
    expect(shelf.plans.entries['e6']!.text, 'run');
    // Taken away, and there again with undo.
    var leaf = await keep(shelf, page, but(before, 'plan.say.0600', (_) => null));
    expect(shelf.plans.entries, isEmpty);
    expect(has(leaf, 'plan.bell.0600'), isFalse);
    expect(has(leaf, 'plan.hour.0600'), isTrue);
    leaf = await keep(shelf, page, before);
    expect(shelf.plans.entries.values.single.toJson(), at(6, 'morning walk', remind: 10).toJson());
    // What only shows something is only gone from the page.
    leaf = await keep(shelf, page, but(before, 'plan.bell.0600', (_) => null));
    expect(shelf.plans.entries['e6']!.remind, 10);
    expect(leaf.paper.gone, {'plan.bell.0600'});
    await shelf.putEntry(at(7, 'coffee'));
    expect(has(await shelf.read(page), 'plan.bell.0600'), isFalse);
  });

  test('a day is in the book once something is written on it, in its place', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final (before, after) = (DateTime(2027, 1, 2), DateTime(2027, 2, 1));
    expect((await shelf.dayPage(book, after)).things, isNotEmpty);
    expect(book.pages, [planPage('b1', day)]);
    final undo = await shelf.putEntry(at(8, 'trip', on: after));
    await shelf.putEntry(at(8, 'tidy up', on: before, id: 'x'));
    expect(book.pages, [
      for (final one in [before, day, after]) planPage('b1', one),
    ]);
    await undo();
    expect(shelf.plans.on('b1', after).isEmpty, isTrue);
    expect(has(await shelf.read(planPage('b1', after)), 'plan.say.0800'), isFalse);
  });

  test('the look of all, and of all of a kind', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final next = dayAfter(day);
    await shelf.putEntry(at(6, 'morning walk'));
    await shelf.putEntry(at(6, 'sleep late', on: next, id: 'n'));
    final page = planPage('b1', day), other = planPage('b1', next);
    final leaf = await keep(
      shelf,
      page,
      but(
        await shelf.read(page),
        'plan.hour.0600',
        (one) => (one as Words).changed(style: one.style.copyWith(color: const Color(0xFF00AA00))),
      ),
    );
    final undo = await shelf.styleAll(book, day, [on(leaf, 'plan.hour.0600')]);
    Future<Color> colour(String page, String id) async =>
        (on(await shelf.read(page), id) as Words).style.color;
    expect(await colour(other, 'plan.hour.0600'), const Color(0xFF00AA00));
    expect(await colour(page, 'plan.hour.0800'), const Color(0xFF00AA00));
    expect(on(await shelf.read(page), 'plan.hour.0600').printed, isTrue);
    await undo();
    expect(await colour(other, 'plan.hour.0600'), const PlanLook().main);
    // Another colour for the whole planner: only what someone changed stays.
    await shelf.restyle(book, const PlanLook().but(main: const Color(0xFF14607C)));
    await shelf.renewStale();
    expect(await colour(other, 'plan.hour.0600'), const Color(0xFF14607C));
    expect(await colour(page, 'plan.hour.0600'), const Color(0xFF00AA00));
  });

  test('the pages from a day on are set out like it', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final next = dayAfter(day), last = dayAfter(day, -1);
    await shelf.putEntry(at(6, 'morning walk'));
    await shelf.putEntry(at(6, 'late', on: next, id: 'n'));
    await shelf.putEntry(at(6, 'early', on: last, id: 'l'));
    final page = planPage('b1', day);
    var leaf = await shelf.read(page);
    leaf = but(leaf, 'plan.hour.0600', down);
    leaf = but(leaf, 'plan.washi.0', (_) => null);
    leaf = Leaf(
      paper: leaf.paper.withColor(const Color(0xFFEAF4F8)),
      things: [
        ...leaf.things,
        const Sticker(id: 's1', picture: 'cafe/1', pose: Pose(Offset(40, 40)), size: Size(20, 20)),
      ],
    );
    await keep(shelf, page, leaf);
    await shelf.arrangeLike(book, day);
    List<String> own(Leaf leaf) => [
      ...leaf.paper.gone,
      for (final one in leaf.things)
        if (isPlanned(one.id) && !one.printed) one.id,
    ];
    final eased = await shelf.read(page);
    expect(own(eased), isEmpty);
    expect(own(await keep(shelf, page, eased)), isEmpty);
    final low = (on(leaf, 'plan.hour.0600') as Words).pose.at.dy;
    final after = await shelf.read(planPage('b1', next));
    expect((on(after, 'plan.hour.0600') as Words).pose.at.dy, closeTo(low, 0.02));
    expect((on(after, 'plan.say.0600') as Words).text, 'late');
    expect([has(after, 'plan.washi.0'), has(after, 's1')], [false, false]);
    expect(after.paper.color, const Color(0xFFEAF4F8));
    final before = await shelf.read(planPage('b1', last));
    expect(has(before, 'plan.washi.0'), isTrue);
    expect((on(before, 'plan.hour.0600') as Words).pose.at.dy, lessThan(low - 50));
    // Again from the next day on: the page before it keeps how it was.
    var there = await shelf.read(planPage('b1', next));
    there = but(there, 'plan.hour.0800', down);
    await keep(shelf, planPage('b1', next), there);
    await shelf.arrangeLike(book, next);
    final kept = await shelf.read(page);
    expect((on(kept, 'plan.hour.0600') as Words).pose.at.dy, closeTo(low, 0.02));
    expect([has(kept, 'plan.washi.0'), has(kept, 's1')], [false, true]);
    final far = await shelf.dayPage(book, dayAfter(day, 30));
    expect((on(far, 'plan.hour.0600') as Words).pose.at.dy, closeTo(low, 0.02));
    expect(has(far, 'plan.washi.0'), isFalse);
  });

  test('something that comes back: ticked, another on one day, over', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final routine = Routine(
      id: 'r1',
      planner: 'b1',
      kind: PlanKind.plan,
      since: day,
      text: 'gym',
      begins: 1080,
      weekdays: const {3, 5},
    );
    await shelf.plan({'routine r1': routine.toJson()}, on: book, day: day);
    List<String> texts(DateTime day) => [
      for (final one in shelf.plans.on('b1', day).plans) one.text,
    ];
    expect(texts(day), ['gym']);
    expect(
      [texts(dayAfter(day)), texts(dayAfter(day, 2))],
      [
        <String>[],
        ['gym'],
      ],
    );
    // Taken away on one day only.
    await shelf.dropEntry(shelf.plans.on('b1', day).plans.single);
    expect(
      [texts(day), texts(dayAfter(day, 2))],
      [
        <String>[],
        ['gym'],
      ],
    );
  });

  test('two phones have the same planner', () async {
    var one = await phone('a');
    await planner(one);
    await one.putEntry(at(6, 'morning walk', remind: 10));
    expect(await sync(one), isTrue);
    var two = await phone('b');
    expect(await sync(two), isTrue);
    final page = planPage('b1', day);
    expect((await two.read(page)).text, (await one.read(page)).text);
    expect(two.plans.told, one.plans.told);
    // Each does something without internet.
    await two.putEntry(at(9, 'meeting'));
    await keep(two, page, but(await two.read(page), 'plan.hour.0600', down));
    one = await phone('a');
    await one.putEntry(task(0, 'buy paper'));
    await one.putEntry(at(8, 'other day', on: dayAfter(day), id: 'y'));
    expect(await sync(one), isTrue);
    two = await phone('b');
    await sync(two);
    expect(await sync(two), isTrue);
    one = await phone('a');
    await sync(one);
    expect(await sync(one), isTrue);
    for (final shelf in [one, two]) {
      final leaf = await shelf.read(page);
      expect((on(leaf, 'plan.say.0900') as Words).text, 'meeting');
      expect((on(leaf, 'plan.task.0') as Words).text, 'buy paper');
      expect(on(leaf, 'plan.hour.0600').printed, isFalse);
      expect(shelf.bookById('b1')!.pages, [page, planPage('b1', dayAfter(day))]);
    }
    expect((await two.read(page)).text, (await one.read(page)).text);
    final calls = server.pageWrites.length;
    expect(await sync(await phone('b')), isTrue);
    expect(server.pageWrites.length, calls);
  });

  test('a planner in the bin is whole when it comes back, and gone when it is burnt', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    await shelf.putEntry(at(6, 'morning walk'));
    await sync(shelf);
    final undo = await shelf.throwBook(book);
    expect(shelf.plans.entries, isNotEmpty);
    await undo();
    expect(shelf.isPlanner(shelf.bookById('b1')!), isTrue);
    await shelf.throwBook(book);
    await shelf.burn([book]);
    expect(shelf.plans.entries, isEmpty);
    expect(shelf.plans.looks, isEmpty);
    expect(await sync(shelf), isTrue);
    expect(
      server.kept.entries.where((one) => one.key.startsWith('entry') && one.value.$2 != null),
      isEmpty,
    );
    expect(shelf.plans.told, isEmpty);
    expect(shelf.plans.moods, isEmpty);
    expect(server.kept.keys.where((one) => one.startsWith('habit')), isNotEmpty);
  });

  test('every hour of the day has its line, whatever else is on the page', () async {
    final shelf = await phone('a');
    final hours = [for (var hour = 0; hour < 24; hour++) hour * 60];
    for (final (index, sections) in [
      const PlanLook().sections,
      const {PlanSection.plan},
      const {PlanSection.plan, PlanSection.note},
      const {PlanSection.plan, PlanSection.task, PlanSection.mood},
    ].indexed) {
      final id = 'p$index';
      final book = await planner(
        shelf,
        id: id,
        look: const PlanLook().but(hours: hours, sections: {...sections}),
      );
      final leaf = await shelf.dayPage(book, day);
      final paper = Offset.zero & book.size.page;
      final rows = [
        for (final hour in hours)
          on(leaf, 'plan.hour.${'${hour ~/ 60}'.padLeft(2, '0')}00') as Words,
      ];
      for (final (row, one) in rows.indexed) {
        expect(paper.contains(one.bounds.center), isTrue, reason: '$sections ${one.text}');
        if (row > 0) {
          final apart = one.pose.at.dy - rows[row - 1].pose.at.dy;
          expect(apart, greaterThan(one.style.size * one.pose.scale * 0.95));
        }
      }
      for (final one in leaf.things.whereType<Boxed>()) {
        expect(one.bounds.bottom, lessThan(paper.bottom), reason: '$sections ${one.id}');
      }
    }
  });

  test('a long note is kept whole, whatever is seen of it', () async {
    final shelf = await phone('a');
    await planner(shelf);
    final long = '${'A walk along the river, and tea after it. ' * 40}The end was a rainbow.';
    await shelf.putEntry(
      PlanEntry(id: 'n1', planner: 'b1', day: day, kind: PlanKind.note, text: long),
    );
    final page = planPage('b1', day);
    String kept() => shelf.plans.on('b1', day).note!.text;
    var leaf = await shelf.read(page);
    expect((on(leaf, 'plan.note.0') as Words).text, allOf(startsWith('A walk'), endsWith('…')));
    // Kept as it is, moved, and in another colour: it says the same.
    leaf = await keep(shelf, page, leaf);
    expect(kept(), long);
    leaf = await keep(
      shelf,
      page,
      but(leaf, 'plan.note.0', (one) => one.moved(Offset.zero, const Offset(0, -80))),
    );
    expect(kept(), long);
    final words = on(leaf, 'plan.note.0') as Words;
    leaf = await keep(
      shelf,
      page,
      but(leaf, 'plan.note.0', (_) => words.changed(style: words.style.copyWith(size: 9))),
    );
    expect(kept(), long);
    expect(await shelf.renew(page), isFalse);
    // Found by how it ends, which isn't seen on the page.
    final finding = Finding(shelf);
    await finding.look();
    expect(finding.find('rainbow').single.page, page);
    finding.dispose();
    // Written over on the page.
    await keep(
      shelf,
      page,
      but(leaf, 'plan.note.0', (one) => (one as Words).changed(text: 'short')),
    );
    expect(kept(), 'short');
  });

  test('lines are put on a day and taken off it, and on every day', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final (page, next) = (planPage('b1', day), DateTime(2027, 1, 7));
    String mark(PlanKind kind, String slot, {bool there = false}) =>
        PlanPage.lineMark(kind, slot, there: there);
    Future<List<String>> hours([DateTime? on]) async => [
      for (final one in (await shelf.dayPage(book, on ?? day)).things)
        if (one.id.startsWith('plan.hour.')) one.id.split('.').last,
    ]..sort();
    Future<List<String>> boxes() async => [
      for (final one in (await shelf.dayPage(book, day)).things)
        if (one.id.startsWith('plan.box.')) one.id.split('.').last,
    ];
    final usual = await hours();
    expect(usual, ['0600', '0800', '1000', '1200', '1400', '1600', '1900']);
    // Ten o'clock becomes one o'clock, on this day.
    final back = await shelf.setLines(book, day, {
      mark(PlanKind.plan, '1000'),
      mark(PlanKind.plan, '1300', there: true),
    });
    final changed = ['0600', '0800', '1200', '1300', '1400', '1600', '1900'];
    expect(await hours(), changed);
    expect(await hours(next), usual);
    expect(shelf.plans.isFilled('b1', day), isFalse, reason: 'a line says nothing');
    // It stays so on another phone, and when it's kept by the editor.
    await keep(shelf, page, await shelf.read(page));
    expect(await hours(), changed);
    // What's planned at an hour is seen, whatever lines there are.
    await shelf.putEntry(at(10, 'dentist'));
    expect(await hours(), ['0600', '0800', '1000', ...changed.skip(2)]);
    await shelf.dropEntry(at(10, 'dentist'));
    expect(await hours(), changed);
    // Like it from here on; a line that's taken off there comes back by hand.
    final alike = await shelf.arrangeLike(book, day);
    expect(await hours(next), changed);
    expect(await hours(), changed);
    expect(await hours(DateTime(2027, 1, 5)), usual);
    await shelf.setLines(book, next, {mark(PlanKind.plan, '1000', there: true)});
    expect(await hours(next), ['0600', '0800', '1000', ...changed.skip(2)]);
    await alike();
    await back();
    expect(await hours(), usual);
    // On every day.
    final every = await shelf.setHours(book, day, off: 600, on: 13 * 60);
    expect(await hours(), changed);
    expect(await hours(DateTime(2027, 2, 1)), changed);
    expect((await shelf.read(page)).paper.gone, isEmpty);
    await every();
    expect(await hours(DateTime(2027, 2, 1)), usual);

    // Tasks: one less, and the others close up; the one that's written stays what it was.
    await shelf.putEntry(task(3, 'water the plants'));
    final before = await boxes();
    final high = on(await shelf.read(page), 'plan.task.3').bounds.top;
    await shelf.setLines(book, day, {mark(PlanKind.task, '1')});
    expect(await boxes(), [...before]..remove('1'));
    expect(on(await shelf.read(page), 'plan.task.3').bounds.top, lessThan(high));
    expect(shelf.plans.on('b1', day).tasks[3]!.text, 'water the plants');
  });

  test('moods look as someone likes, everywhere or on one page', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final page = planPage('b1', day);
    final other = await shelf.openDay(book, DateTime(2027, 1, 7));
    Future<Thing> face(String page, String mood) async =>
        on(await shelf.read(page), 'plan.face.$mood');
    Future<Frame> ring(String page, String mood) async =>
        on(await shelf.read(page), 'plan.mood.$mood') as Frame;
    // To begin with five faces in the colour of the planner; one that's chosen is filled.
    expect((await ring(page, 'awful')).line, const PlanLook().main);
    await shelf.feel(book, day, DayMood.low);
    expect((await ring(page, 'low')).filled, Face.usual(DayMood.low).chosen);
    expect((await ring(page, 'great')).filled, isNull);
    expect((await ring(page, 'great')).line, isNot(const PlanLook().main));

    const snail = Face('emoji/🐌', chosen: Color(0xFF112233));
    const cat = Face('own_1', ratio: 2, chosen: Color(0xFF445566));
    final undo = await shelf.showFaces(book, {'great': snail});
    await shelf.renewStale();
    expect(await face(page, 'great'), isA<Sticker>().having((one) => one.pale, 'pale', isTrue));
    expect(await face(other, 'great'), isA<Sticker>().having((one) => one.pale, 'pale', isFalse));
    // On one page, whatever it is on the others.
    final back = await shelf.showFacesOn(book, day, {'great': cat});
    final (one, two) = (
      await face(page, 'great') as Sticker,
      await face(other, 'great') as Sticker,
    );
    expect((one.picture, two.picture), ('own_1', 'emoji/🐌'));
    expect(one.size.height, closeTo(one.size.width * 2, 0.01));
    expect(shelf.plans.facePictures, containsAll(['own_1', 'emoji/🐌']));
    expect(one.printed, isTrue);

    // Moved by hand it stays there, with whatever it shows; the face goes along with its ring.
    final leaf = await shelf.read(page);
    final was = await ring(page, 'great');
    await keep(shelf, page, but(but(leaf, 'plan.mood.great', down), 'plan.face.great', down));
    expect(((await ring(page, 'great')).pose.at - was.pose.at).dy, closeTo(60, 0.01));
    expect((await face(page, 'great')).printed, isTrue);
    await shelf.feel(book, day, DayMood.great);
    final felt = await ring(page, 'great');
    expect((felt.filled, felt.printed), (lighter(cat.chosen!), false));
    expect(felt.size.width, greaterThan(was.size.width));
    expect((await face(page, 'great') as Sticker).pose.at.dy, closeTo(felt.pose.at.dy, 0.1));

    // The same after it was put away, and on another phone.
    expect(await sync(shelf), isTrue);
    final again = await phone('a');
    final second = await phone('b');
    await sync(second);
    for (final one in [again, second]) {
      expect(one.plans.faceOf('b1', 'great').isLike(snail), isTrue);
      expect(one.plans.ownFace('great', 'b1', day)!.isLike(cat), isTrue);
    }
    expect(await shelf.renew(page), isFalse);

    // For all of them then; and all of it undone.
    final all = await shelf.styleAll(book, day, [on(await shelf.read(page), 'plan.mood.great')]);
    expect(shelf.plans.ownFace('great', 'b1', day), isNull);
    expect((await face(other, 'great') as Sticker).picture, 'own_1');
    await all();
    expect((await face(other, 'great') as Sticker).picture, 'emoji/🐌');
    await back();
    expect(shelf.plans.ownFace('great', 'b1', day), isNull);
    await undo();
    await shelf.renewStale();
    expect(await face(other, 'great'), isA<Ink>());

    // Those of a page go with their planner.
    await shelf.showFacesOn(book, day, {'great': cat});
    shelf.plans.forget('b1');
    expect(shelf.plans.ownFace('great', 'b1', day), isNull);
  });

  test('a habit has its own icon and colours, on one page or on all', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final page = await shelf.openDay(book, day);
    final other = await shelf.openDay(book, DateTime(2027, 1, 7));
    final main = const PlanLook().main;
    Future<Frame> ring(String page) async =>
        on(await shelf.read(page), 'plan.habit.habit_read') as Frame;
    Future<Thing> icon(String page) async => on(await shelf.read(page), 'plan.icon.habit_read');
    // To begin with as the planner: drawn with a line, and full once it's ticked.
    await shelf.keepHabit(book, day, 'habit_read', kept: false);
    expect(((await ring(page)).filled, (await ring(page)).line), (null, main));
    await shelf.keepHabit(book, day, 'habit_read', kept: true);
    expect((await ring(page)).filled, main);

    const books = Face('emoji/📚', chosen: Color(0xFF112233));
    const own = Face('line/leaf', color: Color(0xFF556677), chosen: Color(0xFF445566));
    final undo = await shelf.showFaces(book, {'habit_read': books});
    await shelf.renewStale();
    expect(await icon(page), isA<Sticker>().having((one) => one.pale, 'pale', isFalse));
    expect(await icon(other), isA<Sticker>().having((one) => one.pale, 'pale', isTrue));
    expect((await ring(page)).filled, lighter(books.chosen!));
    final back = await shelf.showFacesOn(book, day, {'habit_read': own});
    expect(await icon(page), isA<Ink>());
    expect((await ring(page)).filled, own.chosen);
    await shelf.keepHabit(book, day, 'habit_read', kept: false);
    expect(((await ring(page)).filled, (await ring(page)).line), (null, own.color));
    expect((await icon(page) as Ink).strokes.first.color, own.color);
    expect((await icon(other) as Sticker).picture, 'emoji/📚');

    // Moved by hand it's still ticked and shown anew there.
    final was = await ring(page);
    await keep(
      shelf,
      page,
      but(but(await shelf.read(page), 'plan.habit.habit_read', down), 'plan.icon.habit_read', down),
    );
    await shelf.keepHabit(book, day, 'habit_read', kept: true);
    final now = await ring(page);
    expect((now.pose.at - was.pose.at).dy, closeTo(60, 0.01));
    expect(now.filled, own.chosen);

    // On another phone too, and there after it was put away.
    expect(await sync(shelf), isTrue);
    final second = await phone('b');
    await sync(second);
    for (final one in [await phone('a'), second]) {
      expect(one.plans.faceOf('b1', 'habit_read').isLike(books), isTrue);
      expect(one.plans.ownFace('habit_read', 'b1', day)!.isLike(own), isTrue);
    }

    // For all pages; and all of it undone.
    final all = await shelf.styleAll(book, day, [await ring(page)]);
    expect(shelf.plans.ownFace('habit_read', 'b1', day), isNull);
    expect(shelf.plans.faceOf('b1', 'habit_read').isLike(own), isTrue);
    expect(await icon(other), isA<Ink>());
    await all();
    expect(await icon(other), isA<Sticker>());
    await back();
    expect(shelf.plans.ownFace('habit_read', 'b1', day), isNull);
    await undo();
    await shelf.renewStale();
    expect(await icon(other), isA<Ink>());
    expect(shelf.plans.faceOf('b1', 'habit_read').line, 'book');
  });

  test('every planner has habits and moods of its own', () async {
    final shelf = await phone('a');
    final hobby = await planner(shelf);
    final work = await planner(shelf, id: 'b2');
    // The first one has some to begin with, the next one is empty.
    expect(shelf.plans.habitsOn('b1', day), hasLength(4));
    expect(shelf.plans.habitsOn('b2', day), isEmpty);
    expect(shelf.habitsBefore('b2', day), hasLength(4));

    const snail = Face('emoji/🐌', chosen: Color(0xFF112233));
    await shelf.showFaces(hobby, {'habit_read': snail, 'great': snail});
    await shelf.keepHabit(hobby, day, 'habit_read', kept: true);
    final undo = await shelf.copyHabits(hobby, work, day);
    List<String> names(String planner) => [
      for (final one in shelf.plans.habitsOn(planner, day)) one.name,
    ];
    expect(names('b2'), names('b1'));
    expect(shelf.habitsElsewhere(work, day), isEmpty);
    // How it looks came along, that it was ticked didn't.
    final read = shelf.plans.habitsOn('b2', day)[1];
    expect(read.name, 'Read');
    expect(shelf.plans.faceOf('b2', read.id).isLike(snail), isTrue);
    expect(shelf.plans.faceOf('b2', 'great').isLike(snail), isFalse);
    expect(shelf.plans.isKept('b2', read.id, day), isFalse);

    await shelf.keepHabit(work, day, read.id, kept: true);
    await shelf.keepHabit(hobby, day, 'habit_read', kept: false);
    await shelf.feel(hobby, day, DayMood.happy);
    await shelf.feel(work, day, DayMood.low);
    expect(shelf.plans.isKept('b2', read.id, day), isTrue);
    expect(shelf.plans.isKept('b1', 'habit_read', day), isFalse);
    expect(shelf.plans.moodOf('b1', day), DayMood.happy);
    expect(shelf.plans.moodOf('b2', day), DayMood.low);
    final (first, second) = (
      await shelf.read(planPage('b1', day)),
      await shelf.read(planPage('b2', day)),
    );
    expect((on(first, 'plan.mood.happy') as Frame).filled, isNotNull);
    expect((on(second, 'plan.mood.happy') as Frame).filled, isNull);
    expect((on(second, 'plan.habit.${read.id}') as Frame).filled, isNotNull);

    // The same on another phone; and burning one leaves the other as it was.
    expect(await sync(shelf), isTrue);
    final other = await phone('b');
    await sync(other);
    expect(other.plans.told, shelf.plans.told);
    await shelf.throwBook(work);
    await shelf.burn([work]);
    expect(names('b2'), isEmpty);
    expect(shelf.plans.moodOf('b2', day), isNull);
    expect(names('b1'), hasLength(4));
    expect(shelf.plans.moodOf('b1', day), DayMood.happy);
    await undo().catchError((_) {});
  });

  test('copied habits: as many as there is room for, and all of them undone', () async {
    final shelf = await phone('a');
    final hobby = await planner(shelf);
    final work = await planner(shelf, id: 'b2');
    await shelf.plan({
      for (var n = 0; n < 10; n++)
        'habit b2_h$n': Habit(id: 'h$n', planner: 'b2', name: 'habit $n', place: n).toJson(),
      'habit b2_read': const Habit(id: 'read', planner: 'b2', name: 'READ', place: 10).toJson(),
    });
    expect([for (final one in shelf.habitsToCopy(hobby, work, day)) one.name], ['Drink water']);
    final undo = await shelf.copyHabits(hobby, work, day);
    expect(shelf.plans.habitsOn('b2', day), hasLength(Habit.most));
    expect(shelf.plans.habitsOn('b2', day).last.name, 'Drink water');
    await undo();
    expect(shelf.plans.habitsOn('b2', day), hasLength(11));
  });

  test('what was the same in all planners is given to each of them, once', () async {
    final shelf = await phone('a');
    // As an app from before kept it: without a planner, and so it's on the server.
    await shelf.plan({
      for (final (place, id) in ['water', 'read', 'move', 'sleep', 'g'].indexed)
        'habit habit_$id': Habit(id: 'habit_$id', name: id, place: place).toJson(),
      'habitday habit_g_20270106': {'habit': 'habit_g', 'day': '2027-01-06'},
      'mood 20270106': {'day': '2027-01-06', 'mood': 'happy'},
      'moodicon happy': {'mood': 'happy', 'picture': 'emoji/🐌'},
      'habiticon habit_g': {'habit': 'habit_g', 'picture': 'emoji/🎸'},
    });
    expect(await sync(shelf), isTrue);
    expect(server.kept['mood 20270106']!.$2, isNotNull);
    expect(server.kept['habit habit_g']!.$2, isNotNull);
    final hobby = await planner(shelf);
    final work = await planner(shelf, id: 'b2');
    final thrown = await planner(shelf, id: 'b3');
    await shelf.throwBook(thrown);
    await shelf.showFacesOn(hobby, day, {'habit_read': const Face('emoji/📚')});
    bool there(String name) => server.kept[name]?.$2 != null;
    void isShared(Shelf one) {
      for (final planner in ['b1', 'b2', 'b3']) {
        expect(one.plans.habitsOn(planner, day), hasLength(5), reason: planner);
        expect(one.plans.isKept(planner, 'habit_g', day), isTrue);
        expect(one.plans.moodOf(planner, day), DayMood.happy);
        expect(one.plans.faceOf(planner, 'happy').sign, '🐌');
        expect(one.plans.faceOf(planner, 'habit_g').sign, '🎸');
      }
      expect(one.plans.ownFace('habit_read', 'b1', day)!.sign, '📚');
      expect(one.plans.ownFace('habit_read', 'b2', day), isNull);
    }

    final newer = await phone('a');
    isShared(newer);
    expect(await sync(newer), isTrue);
    for (final old in [
      'habit habit_g',
      'habit habit_read',
      'habitday habit_g_20270106',
      'mood 20270106',
      'moodicon happy',
      'habiticon habit_g',
    ]) {
      expect(there(old), isFalse, reason: old);
    }
    expect(there('habit b2_habit_g'), isTrue);
    // Each goes its own way then, also after it was read again.
    await newer.feel(work, day, null);
    await newer.keepHabit(work, day, 'habit_g', kept: false);
    await sync(newer);
    final again = await phone('a');
    await sync(again);
    expect(again.plans.moodOf('b2', day), isNull);
    expect(again.plans.moodOf('b1', day), DayMood.happy);
    expect(again.plans.isKept('b2', 'habit_g', day), isFalse);
    final other = await phone('b');
    await sync(other);
    expect(other.plans.told, again.plans.told);
  });

  test('a new phone shares out what only the server has, with all planners there', () async {
    final shelf = await phone('a');
    await planner(shelf);
    await planner(shelf, id: 'b2');
    for (final one in shelf.plans.habits.toList()) {
      await shelf.plan({'habit ${one.key}': null});
    }
    await sync(shelf);
    for (final (name, data) in [
      ('habit habit_g', const Habit(id: 'habit_g', name: 'Guitar').toJson()),
      ('mood 20270106', {'day': '2027-01-06', 'mood': 'low'}),
    ]) {
      server.kept[name] = (++server.revision, data);
    }
    final other = await phone('b');
    expect(await sync(other), isTrue);
    await sync(other);
    for (final planner in ['b1', 'b2']) {
      expect(other.plans.habitsOn(planner, day).single.name, 'Guitar');
      expect(other.plans.moodOf(planner, day), DayMood.low);
      final leaf = await other.read(planPage(planner, day));
      expect((on(leaf, 'plan.mood.low') as Frame).filled, isNotNull);
      expect(has(leaf, 'plan.habit.habit_g'), isTrue);
    }
    expect(server.kept['mood 20270106']!.$2, isNull);
    expect(server.kept['mood b2_20270106']!.$2, isNotNull);
  });

  test('a page from before the moods were on top is set out anew', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final page = planPage('b1', day);
    final unit = book.size.page.width / 346;
    final high = book.size.page.height / unit;
    // Coloured by hand then, but never moved; and one that was.
    final leaf = await shelf.read(page);
    Thing own(Thing one, Offset at) => (one as Boxed).posed(Pose(at * unit)).marked(printed: false);
    var before = leaf;
    for (final (id, at) in [
      ('plan.date.0', const Offset(254, 40)),
      ('plan.mood.happy', Offset(328 - 89 + 13.5, high - 16 - 81 + 50)),
      ('plan.mood.low', const Offset(100, 300)),
      ('plan.habit.habit_read', Offset(181 + 16.5 + 38, high - 16 - 93 - 67 + 50.5)),
    ]) {
      before = but(before, id, (one) => own(one, at));
    }
    await shelf.write(page, before);
    await shelf.save();
    final kept = shelf.plansFile.readAsStringSync();
    expect(kept, startsWith('{"laid":'));
    shelf.plansFile.writeAsStringSync(kept.replaceFirst(RegExp('^{"laid":[0-9]+,'), '{'));

    final again = await phone('a');
    await again.renewStale();
    final now = await again.read(page);
    for (final id in ['plan.date.0', 'plan.mood.happy', 'plan.habit.habit_read']) {
      final (one, was) = (on(now, id) as Boxed, on(leaf, id) as Boxed);
      expect((one.pose.at - was.pose.at).distance, lessThan(0.05), reason: id);
    }
    final moved = on(now, 'plan.mood.low') as Boxed;
    expect((moved.pose.at - const Offset(100, 300) * unit).distance, lessThan(0.05));
  });

  test('habits are beside the notes, and nothing lies over something else', () async {
    final shelf = await phone('a');
    for (final (index, sections) in [
      const PlanLook().sections,
      const {PlanSection.habit, PlanSection.note},
      const {PlanSection.habit},
      const {PlanSection.task, PlanSection.habit},
      const {PlanSection.plan, PlanSection.habit, PlanSection.mood},
      const {PlanSection.task, PlanSection.note},
    ].indexed) {
      final book = await planner(
        shelf,
        id: 'p$index',
        look: const PlanLook().but(sections: {...sections}),
      );
      final leaf = await shelf.dayPage(book, day);
      Rect? of(Set<String> roles) => leaf.things
          .where((one) => isPlanned(one.id) && roles.contains(roleOf(one.id)))
          .map((one) => one.bounds)
          .fold(null, (all, one) => all?.expandToInclude(one) ?? one);
      final parts = [
        of({'day'}),
        of({'mood', 'face'}),
        of({'hour', 'rule', 'say'}),
        of({'box', 'line', 'task'}),
        of({'habit', 'icon'}),
        of({'under', 'note'}),
      ].nonNulls.toList();
      for (final (at, one) in parts.indexed) {
        expect((Offset.zero & book.size.page).contains(one.bottomRight), isTrue);
        for (final other in parts.skip(at + 1)) {
          expect(
            one.deflate(0.5).overlaps(other.deflate(0.5)),
            isFalse,
            reason: '$index $one $other',
          );
        }
      }
    }
  });

  test('what someone only coloured goes along with its row, what they moved stays', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    await shelf.putEntry(at(8, 'meeting'));
    await shelf.putEntry(at(16, 'swimming'));
    await shelf.putEntry(task(2, 'water the plants'));
    final page = planPage('b1', day);
    const red = Color(0xFFD9534A);
    Thing coloured(Thing one) => switch (one) {
      final Words one => one.changed(style: one.style.copyWith(color: red)),
      final Ink one => one.keeping([for (final stroke in one.strokes) stroke.coloured(red)]),
      final Frame one => one.coloured(line: () => red),
      _ => one,
    };
    var leaf = await shelf.read(page);
    const all = ['plan.say.0800', 'plan.hour.0800', 'plan.rule.0800', 'plan.box.2', 'plan.task.2'];
    for (final id in all) {
      leaf = but(leaf, id, coloured);
    }
    leaf = but(leaf, 'plan.say.1600', (one) => down(coloured(one)));
    // Larger letters stay that large.
    leaf = but(leaf, 'plan.hour.1000', (one) {
      final words = one as Words;
      final style = words.style.copyWith(size: words.style.size * 1.4);
      final size = Size(words.size.width, words.size.height * 1.4);
      return words.changed(
        style: style,
        size: size,
        pose: Pose(words.pose.at + Offset(0, (size.height - words.size.height) / 2)),
      );
    });
    await keep(shelf, page, leaf);
    final before = await shelf.read(page);
    // As it would be without a hand on it.
    Future<Leaf> plain() async => (await shelf.setOut(book, day)).over(null);
    final moved = (on(before, 'plan.say.1600') as Boxed).pose.at;

    for (final hours in [
      [5, 7],
      [9, 11, 13, 15, 17, 18, 20, 21, 22, 23, 0, 1, 2, 3, 4],
    ]) {
      for (final hour in hours) {
        await shelf.putEntry(at(hour, 'more', id: 'x$hour'));
      }
      await shelf.takeAlong(const [], book, day);
      final (now, fresh) = (await shelf.read(page), await plain());
      for (final id in all) {
        final (one, other) = (on(now, id) as Boxed, on(fresh, id) as Boxed);
        expect((one.pose.at - other.pose.at).distance, lessThan(0.05), reason: '$id $hours');
        expect((one.size.height - other.size.height).abs(), lessThan(0.05), reason: '$id $hours');
        expect(one.printed, isFalse);
      }
      expect((on(now, 'plan.say.0800') as Words).style.color, red);
      expect((on(now, 'plan.rule.0800') as Ink).strokes.first.color, red);
      expect((on(now, 'plan.box.2') as Frame).line, red);
      expect((on(now, 'plan.say.1600') as Boxed).pose.at, moved);
      // Kept once more it's the same.
      expect((await keep(shelf, page, now)).text, now.text);
    }
    final (ten, usual) = (
      on(await shelf.read(page), 'plan.hour.1000') as Words,
      on(await plain(), 'plan.hour.1000') as Words,
    );
    expect(ten.style.size, greaterThan(usual.style.size * 1.3));
    double top(Words one) => one.pose.at.dy - one.size.height / 2;
    expect(top(ten), closeTo(top(usual), 0.1));

    // The pages from here on have their colour, and their own rows.
    await shelf.arrangeLike(book, day);
    final next = await shelf.dayPage(book, DateTime(2027, 1, 7));
    final (hour, rule) = (on(next, 'plan.hour.0800') as Words, on(next, 'plan.rule.0800') as Ink);
    expect(hour.style.color, red);
    expect((rule.pose.at - (on(next, 'plan.rule.0600') as Ink).pose.at).dy, greaterThan(10));
    expect(hour.pose.at.dy, closeTo(rule.pose.at.dy - 32 * book.size.page.width / 346 / 2, 0.2));

    // Another phone sets it out alike.
    expect(await sync(shelf), isTrue);
    final second = await phone('b');
    await sync(second);
    expect((await second.read(page)).text, (await shelf.read(page)).text);
  });

  test('hundreds of days', () async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 300; i++) {
      final on = dayAfter(day, i);
      await shelf.plan(
        {
          for (var n = 0; n < 6; n++)
            'entry d${i}_$n': at(7 + n * 2, 'thing $n of $i', on: on).toJson(),
        },
        on: book,
        day: on,
      );
    }
    final filled = watch.elapsedMilliseconds;
    watch.reset();
    await shelf.restyle(book, const PlanLook().but(tick: PlanTick.heart, round: true));
    final asked = watch.elapsedMilliseconds;
    await shelf.renewStale();
    final styled = watch.elapsedMilliseconds;
    watch.reset();
    await phone('a');
    // ignore: avoid_print
    print(
      '300 days: filled $filled, restyle $asked, all of them $styled, opened '
      '${watch.elapsedMilliseconds} ms; ${shelf.plansFile.lengthSync() ~/ 1024} kB',
    );
    expect(book.pages, hasLength(300));
    expect(asked, lessThan(1500));
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('how it looks', (tester) async {
    if (shots.isEmpty) return;
    await tester.runAsync(() async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(at(6, 'jalan pagi', remind: 10));
      await shelf.putEntry(at(9, 'rapat dengan tim dari kantor cabang Surabaya'));
      await shelf.putEntry(at(12, 'makan siang'));
      await shelf.putEntry(task(0, 'beli kertas', done: true));
      await shelf.putEntry(task(1, 'telepon ibu'));
      await shelf.keepHabit(book, day, 'habit_read', kept: true);
      await shelf.feel(book, day, DayMood.happy);
      await shelf.putEntry(
        PlanEntry(
          id: 'n1',
          planner: 'b1',
          day: day,
          kind: PlanKind.note,
          place: 0,
          text: 'Pagi ini embunnya tebal sekali, difoto dulu sebelum hilang.',
        ),
      );
      Future<void> save(String name) async {
        final leaf = planPage('b1', day);
        final (image, whole: _) = await shelf.thumbs.draw(leaf, book.size, 520);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      }

      await save('plan1');
      final all = [...planIcons.keys];
      await shelf.write(
        planPage('b1', day),
        Leaf(
          things: [
            for (final (index, name) in all.indexed)
              Ink.drawn('i$index', [
                for (final line in planIcons[name]!)
                  Stroke(
                    nib: Nib.rule,
                    color: const Color(0xFF84492A),
                    size: 1,
                    points: [
                      for (var i = 0; i < line.length; i += 2)
                        Offset(line[i] / 11, line[i + 1] / 11) +
                            Offset(18.0 + index % 5 * 28, 22.0 + index ~/ 5 * 30),
                    ],
                  ),
              ]),
          ],
        ),
      );
      await save('icons');
      await shelf.write(planPage('b1', day), const Leaf());
      await shelf.putEntry(at(10, 'dokter gigi', id: 'q').but(begins: () => 630, ends: () => 700));
      for (var i = 3; i < 9; i++) {
        await shelf.putEntry(at(12 + i, 'acara $i', id: 'm$i'));
      }
      await shelf.restyle(
        book,
        const PlanLook().but(
          main: planColours[3].main,
          soft: planColours[3].soft,
          tick: PlanTick.heart,
          round: true,
          title: 'PlusJakartaSans',
          text: 'PlusJakartaSans',
        ),
      );
      await shelf.renewStale();
      await save('plan2');
      await shelf.restyle(
        book,
        const PlanLook().but(sections: {PlanSection.task}, main: planColours[1].main),
      );
      await shelf.renewStale();
      await save('plan3');
      final empty = await shelf.dayPage(book, DateTime(2027, 9, 29));
      await shelf.write(planPage('b1', day), empty);
      await save('plan4');
    });
  });
}
