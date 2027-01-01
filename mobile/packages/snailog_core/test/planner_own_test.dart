import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/plan_page.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/journal_server.dart';
import 'support/shots.dart';

/// What someone can make of a planner: a sign for a single task, any colour, and other names for
/// its parts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2027, 1, 6), next = DateTime(2027, 1, 7);
  final page = planPage('b1', day), other = planPage('b1', next);
  const red = Color(0xFFD9534A), blue = Color(0xFF14607C);
  const night = Color(0xFF23262B), kraft = Color(0xFFC9A77C);
  const cart = {emptyBox: Face('emoji/🛒')};
  const pill = {emptyBox: Face('emoji/💊'), tickedBox: Face('emoji/✅', alone: true)};
  late Directory root;
  late PretendServer server;
  setUp(() async {
    root = Directory.systemTemp.createTempSync('own');
    server = PretendServer();
    await loadLetters(always: true);
  });
  tearDown(() async {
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
  PlanEntry task(
    int place, {
    bool done = false,
    DateTime? on,
    String planner = 'b1',
    Map<Faced, Face> boxes = const {},
  }) => PlanEntry(
    id: '$planner-t$place-${(on ?? day).day}',
    planner: planner,
    day: on ?? day,
    kind: PlanKind.task,
    text: 'task $place',
    place: place,
    done: done,
    boxes: boxes,
  );

  Future<Book> planner(
    Shelf shelf, {
    PlanLook look = const PlanLook(),
    String id = 'b1',
    Map<Faced, Face> boxes = const {},
  }) async {
    final start = look.each.startOf(day);
    final book = Book(
      id: id,
      name: id,
      size: BookSize.a5,
      cover: const Cover(color: Color(0xFFC9654F)),
      pages: [planPage(id, start)],
    );
    await shelf.addPlanner(book, look, start, boxes);
    return book;
  }

  Future<Map<String, Thing>> on(Shelf shelf, [String? name]) async {
    await shelf.renewStale();
    return {for (final one in (await shelf.read(name ?? page)).things) one.id: one};
  }

  /// As the editor does it: [change] what's called [id] and keep the page; or put [paper] on it.
  Future<void> by(
    Shelf shelf,
    String id,
    Thing Function(Thing one) change, {
    String? name,
    Color? paper,
  }) async {
    final on = name ?? page;
    final leaf = await shelf.read(on);
    final settled = await shelf.settled(
      on,
      Leaf(
        paper: paper == null ? leaf.paper : leaf.paper.withColor(paper),
        things: [for (final one in leaf.things) one.id == id ? change(one) : one],
      ),
    );
    await shelf.write(on, settled.leaf);
    await shelf.save();
  }

  /// What's on a page, all of it, to see that nothing changed.
  List<String> told(Map<String, Thing> all) => [
    for (final MapEntry(:key, :value) in all.entries) '$key ${textOf(value)}',
  ];
  Color ink(Thing? one) => (one! as Words).style.color;
  double contrast(Color one, Color other) {
    final (a, b) = (one.computeLuminance(), other.computeLuminance());
    return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
  }

  group('the sign of a task', () {
    test('only for that one, until it is done and after', () async {
      final shelf = await phone('a');
      await planner(shelf);
      await shelf.putEntry(task(0, boxes: cart));
      await shelf.putEntry(task(1));
      await shelf.putEntry(task(2, boxes: pill));
      var all = await on(shelf);
      expect((all['plan.box.0']! as Sticker).picture, 'emoji/🛒');
      expect((all['plan.box.0']! as Sticker).pale, isFalse);
      expect(all['plan.box.1'], isA<Frame>());
      expect((all['plan.box.2']! as Sticker).picture, 'emoji/💊');

      // Done: the tick of the planner over it, or its own.
      await shelf.putEntry(task(0, boxes: cart, done: true));
      await shelf.putEntry(task(2, boxes: pill, done: true));
      all = await on(shelf);
      expect((all['plan.box.0']! as Sticker).pale, isTrue);
      expect(PlanPage.isSign(all['plan.tick.0']! as Ink), isTrue);
      expect((all['plan.box.2']! as Sticker).picture, 'emoji/✅');
      expect(all.containsKey('plan.tick.2'), isFalse);

      // What the planner has for all of them doesn't touch it, nor what this page has.
      final book = shelf.bookById('b1')!;
      await shelf.showFaces(book, {emptyBox: const Face('emoji/🌱')});
      await shelf.showFacesOn(book, day, {emptyBox: const Face('emoji/🍄')});
      all = await on(shelf);
      expect(
        [for (final slot in '012'.split('')) (all['plan.box.$slot']! as Sticker).picture],
        ['emoji/🛒', 'emoji/🍄', 'emoji/✅'],
      );
      expect(shelf.plans.facePictures, containsAll(<String>['emoji/🛒', 'emoji/💊', 'emoji/✅']));
    });

    test('kept, and the same on another phone', () async {
      final shelf = await phone('a');
      await planner(shelf);
      await shelf.putEntry(task(0, boxes: pill));
      expect(await sync(shelf), isTrue);
      final second = await phone('b');
      await sync(second);
      for (final one in [await phone('a'), second]) {
        final its = one.plans.on('b1', day).tasks[0]!.boxes;
        expect(its.keys, unorderedEquals(ofBoxes));
        expect(its[emptyBox]!.isLike(pill[emptyBox]!), isTrue);
        expect(its[tickedBox]!.isLike(pill[tickedBox]!), isTrue);
        expect(await one.renew(page), isFalse);
      }
      // Taken away there, and then here.
      await second.putEntry(task(0));
      await sync(second);
      await sync(shelf);
      expect(shelf.plans.on('b1', day).tasks[0]!.boxes, isEmpty);
      expect((await on(shelf))['plan.box.0'], isA<Frame>());
    });

    test('something that comes back has it every time, or on one day', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      final routine = Routine(
        id: 'r1',
        planner: 'b1',
        kind: PlanKind.task,
        since: day,
        text: 'vitamins',
        place: 0,
        boxes: pill,
      );
      await shelf.plan({'routine r1': routine.toJson()}, on: book, day: day);
      Future<Map<String, Thing>> later() async => {
        for (final one in (await shelf.dayPage(book, next)).things) one.id: one,
      };
      String sign(Map<String, Thing> all) => switch (all['plan.box.0']) {
        Sticker(:final picture) => picture,
        final one => '${one.runtimeType}',
      };
      expect((sign(await on(shelf)), sign(await later())), ('emoji/💊', 'emoji/💊'));
      // Ticked, it still has it; and on that day alone it can be plain again.
      final today = shelf.plans.on('b1', day).tasks[0]!;
      await shelf.putEntry(today.but(done: true));
      expect(sign(await on(shelf)), 'emoji/✅');
      await shelf.putEntry(today.but(boxes: const {}));
      expect(sign(await on(shelf)), 'Frame');
      expect(sign(await later()), 'emoji/💊');
      expect(Routine.fromJson('r1', routine.endingOn(next).toJson()).boxes.keys, pill.keys);
    });

    test('in a week and a year; where it is gathered it looks the same', () async {
      final shelf = await phone('a');
      await planner(shelf);
      await shelf.putEntry(task(0, boxes: cart));
      await shelf.putEntry(task(1, boxes: pill, done: true));
      for (final each in [PlanEach.week, PlanEach.year]) {
        final id = 'w${each.name}';
        await planner(
          shelf,
          id: id,
          look: PlanLook(each: each, gathers: [if (each == PlanEach.week) 'b1']),
        );
        await shelf.putEntry(task(0, planner: id, boxes: cart));
        final all = await on(shelf, planPage(id, each.startOf(day)));
        List<String> signs(String start) => [
          for (final MapEntry(:key, :value) in all.entries)
            if (key.startsWith(start) && value is Sticker) value.picture,
        ];
        expect(signs('plan.box.'), ['emoji/🛒'], reason: each.name);
        final box = all.keys.singleWhere(
          (key) => key.startsWith('plan.box.') && all[key] is Sticker,
        );
        expect(
          PlanPage.taskAt(box, shelf.plans, id, each.startOf(day))?.id,
          '$id-t0-6',
          reason: each.name,
        );
        if (each == PlanEach.week) {
          expect(signs('plan.gotbox.'), unorderedEquals(['emoji/🛒', 'emoji/✅']));
        }
      }
    });

    test('a box that was moved or turned stays so, whatever is in it', () async {
      final shelf = await phone('a');
      await planner(shelf);
      await shelf.putEntry(task(0));
      final was = ((await on(shelf))['plan.box.0']! as Boxed).pose.at;
      await by(shelf, 'plan.box.0', (one) => one.moved(Offset.zero, const Offset(0, 30)));
      for (final boxes in [cart, pill, const <Faced, Face>{}]) {
        for (final done in [false, true]) {
          await shelf.putEntry(task(0, done: done, boxes: boxes));
          final at = ((await on(shelf))['plan.box.0']! as Boxed).pose.at;
          expect((at - was - const Offset(0, 30)).distance, lessThan(0.05));
        }
      }
    });

    test('for the whole planner when someone wants that, and undone', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(task(0, boxes: cart));
      await shelf.putEntry(task(1));
      await shelf.putEntry(task(0, on: next));
      final before = (told(await on(shelf)), told(await on(shelf, other)));
      final undo = await shelf.styleAll(book, day, [(await on(shelf))['plan.box.0']!]);
      String? sign(Map<String, Thing> all, int slot) => switch (all['plan.box.$slot']) {
        Sticker(:final picture) => picture,
        _ => null,
      };
      expect(sign(await on(shelf), 1), 'emoji/🛒');
      expect(sign(await on(shelf, other), 0), 'emoji/🛒');
      expect(shelf.plans.faceOf('b1', emptyBox).sign, '🛒');
      await undo();
      expect(told(await on(shelf)), before.$1);
      expect(told(await on(shelf, other)), before.$2);
    });

    test('those picked last are at hand, each once, as many as fit', () async {
      final shelf = await phone('a');
      await planner(shelf);
      await planner(shelf, id: 'b2');
      for (var i = 0; i < 300; i++) {
        final sign = {emptyBox: Face('emoji/${String.fromCharCode(0x1F400 + i % 40)}')};
        shelf.plans.take(
          'entry',
          't$i',
          task(i % 12, on: dayAfter(day, i ~/ 12), boxes: sign).toJson(),
        );
      }
      final clock = Stopwatch()..start();
      final all = shelf.plans.boxesBefore('b1');
      expect(clock.elapsedMilliseconds, lessThan(200));
      expect(all, hasLength(8));
      expect({for (final one in all) one[emptyBox]!.picture}, hasLength(8));
      expect(shelf.plans.boxesBefore('b2'), isEmpty);
    });

    test('what a newer app says about one is no reason to lose the task', () {
      final plans = Plans()..take('planner', 'b1', const PlanLook().toJson());
      plans.take('entry', 't0', {
        ...task(0).toJson(),
        'boxes': {
          'box': {'picture': 'emoji/🛒'},
          'lid': {'picture': 'emoji/🎩'},
          'tick': {'picture': 'tick/rocket'},
        },
      });
      final its = plans.on('b1', day).tasks[0]!;
      expect(its.boxes[emptyBox]!.sign, '🛒');
      expect(its.boxes[tickedBox]!.tick, PlanTick.check);
      for (final odd in [null, 'x', 3, <Object?>[], <String, Object?>{}]) {
        plans.take('entry', 't0', {...task(0).toJson(), 'boxes': odd});
        expect(plans.on('b1', day).tasks[0]!.boxes, isEmpty, reason: '$odd');
      }
    });
  });

  group('any colour', () {
    /// Everything that's written there, or drawn with lines.
    void isSeen(Map<String, Thing> all, Color paper, String reason) {
      for (final one in all.values) {
        // By hand, in a colour someone chose.
        if (one is Words && one.style.color == red) continue;
        switch (one) {
          case Words(:final style):
            final behind = style.back == Backing.none ? paper : style.backColor;
            expect(contrast(style.color, behind), greaterThan(2.4), reason: '$reason ${one.id}');
          case Ink(:final strokes):
            final rule = one.id.contains('line');
            expect(
              contrast(strokes.first.color, paper),
              greaterThan(rule ? 1.15 : 1.3),
              reason: '$reason ${one.id}',
            );
          case Frame(:final line?):
            expect(contrast(line, paper), greaterThan(1.3), reason: '$reason ${one.id}');
          default:
        }
      }
    }

    test('what is written can be read on any paper, in any colour', () async {
      final shelf = await phone('a');
      await planner(shelf);
      await shelf.putEntry(task(0, done: true));
      await shelf.putEntry(task(1));
      final colours = [
        ...Colors.primaries,
        Colors.black,
        Colors.white,
        night,
        kraft,
        const Color(0xFFFFFF00),
        const Color(0xFF808080),
      ];
      for (final each in PlanEach.values) {
        final start = each.startOf(day);
        for (final paper in colours) {
          for (final main in colours) {
            final made = PlanPage(
              size: BookSize.a5.page,
              look: PlanLook(each: each, main: main, soft: PlanPage.softOf(main), paper: paper),
              days: shelf.plans.onPage('b1', start),
            ).made;
            isSeen(made, paper, '${each.name} $main on $paper');
          }
        }
      }
    });

    test('the colours there were look as they always did', () async {
      final shelf = await phone('a');
      await planner(shelf);
      await shelf.putEntry(task(0));
      for (final one in planColours) {
        for (final paper in [
          const Color(0xFFFFFDF7),
          const Color(0xFFFBF1DC),
          const Color(0xFFFDEFF1),
          const Color(0xFFEAF4F8),
          const Color(0xFFF0F5E6),
        ]) {
          final made = PlanPage(
            size: BookSize.a5.page,
            look: PlanLook(main: one.main, soft: one.soft, paper: paper),
            days: shelf.plans.onPage('b1', day),
          ).made;
          expect(ink(made['plan.hour.0600']), one.main);
          expect(ink(made['plan.task.0']), const Color(0xFF2B211B));
          final heading = (made['plan.title.task']! as Words).style;
          expect((heading.color, heading.backColor), (const Color(0xFF2B211B), one.soft));
          expect((made['plan.line.0']! as Ink).strokes.first.color, const Color(0xFFC9BDAE));
          expect((made['plan.washi.0']! as Tape).roll, one.roll);
        }
      }
    });

    test('a washi that goes with it', () {
      for (final one in planColours) {
        expect(PlanPage.rollFor(one.main), one.roll);
      }
      // Nearly the same colour: the same washi. Without any colour: that of the grey.
      expect(PlanPage.rollFor(const Color(0xFF16627E)), PlanPage.rollFor(blue));
      for (final grey in [Colors.black, Colors.white, const Color(0xFF777777)]) {
        expect(PlanPage.rollFor(grey), planColours.last.roll);
      }
    });

    test('a dark paper for the whole planner, and back', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(task(0));
      final before = await on(shelf);
      await by(shelf, 'plan.task.0', (one) => one.moved(Offset.zero, const Offset(0, 14)));
      await by(shelf, 'plan.hour.1000', (one) => one.moved(Offset.zero, const Offset(0, 14)));
      await by(shelf, 'plan.box.0', (one) => one.moved(Offset.zero, const Offset(0, 14)));
      await by(shelf, 'plan.line.0', (one) => one.moved(Offset.zero, const Offset(0, 14)));
      await by(
        shelf,
        'plan.hour.0600',
        (one) => (one as Words).changed(style: one.style.copyWith(color: red)),
      );
      final undo = await shelf.restyle(book, const PlanLook().but(paper: night), day);
      var all = await on(shelf);
      // What was only moved goes along; what someone coloured stays theirs.
      isSeen(all, night, 'night');
      expect(ink(all['plan.task.0']), PlanPage.inkOn(night));
      expect(ink(all['plan.hour.0600']), red);
      // And once more, in another colour as well.
      await shelf.restyle(
        book,
        const PlanLook().but(main: blue, soft: PlanPage.softOf(blue), paper: kraft),
        day,
      );
      all = await on(shelf);
      isSeen(all, kraft, 'kraft');
      expect(ink(all['plan.hour.1000']), ink(all['plan.hour.0800']));
      expect(ink(all['plan.hour.0600']), red);
      await undo();
      all = await on(shelf);
      for (final id in ['plan.task.0', 'plan.hour.1000']) {
        expect(ink(all[id]), ink(before[id]), reason: id);
      }
      expect((all['plan.box.0']! as Frame).line, (before['plan.box.0']! as Frame).line);
    });

    test('pages that are set out like one, in other colours', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(task(0));
      await shelf.putEntry(task(0, on: next));
      for (final id in ['plan.task.0', 'plan.hour.1000', 'plan.title.task']) {
        await by(shelf, id, (one) => one.moved(Offset.zero, const Offset(0, 14)));
      }
      await by(
        shelf,
        'plan.hour.0600',
        (one) => (one as Words).changed(style: one.style.copyWith(color: red)),
      );
      await shelf.arrangeLike(book, day);
      final low = ((await on(shelf))['plan.hour.1000']! as Words).pose.at.dy;
      final look = const PlanLook().but(main: kraft, soft: PlanPage.softOf(kraft), paper: night);
      for (final now in [look, const PlanLook(), look]) {
        final undo = await shelf.restyle(book, now, day);
        for (final name in [page, other]) {
          final all = await on(shelf, name);
          isSeen(all, now.paper, name);
          expect((all['plan.hour.1000']! as Words).pose.at.dy, closeTo(low, 0.02));
          expect(ink(all['plan.hour.1000']), ink(all['plan.hour.0800']));
          expect(ink(all['plan.hour.0600']), red);
          expect((all['plan.title.task']! as Words).style.backColor, now.soft);
        }
        await undo();
        await shelf.restyle(book, now, day);
      }
      // All alike: what one of them has is said for the colours there are.
      await shelf.styleAll(book, day, [(await on(shelf))['plan.hour.0800']!]);
      await shelf.restyle(book, const PlanLook(), day);
      expect(ink((await on(shelf, other))['plan.hour.0800']), const PlanLook().main);
      expect(ink((await on(shelf, other))['plan.hour.0600']), isNot(kraft));
    });

    test('one page on another paper: readable, again and again, and its own', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(task(0));
      await shelf.putEntry(task(0, on: next));
      await shelf.dayPage(book, next);
      final before = told(await on(shelf));
      for (final paper in [night, kraft, Colors.black, const Color(0xFFFFFDF7), night]) {
        await by(shelf, '', (one) => one, paper: paper);
        final all = await on(shelf);
        isSeen(all, paper, '$paper');
        expect([
          for (final one in all.values)
            if (isPlanned(one.id) && !one.printed) one.id,
        ], isEmpty);
        // Kept again without a change, it is the same.
        final now = told(all);
        await by(shelf, '', (one) => one);
        expect(told(await on(shelf)), now);
      }
      // The pages after it like this one.
      await shelf.arrangeLike(book, day);
      expect((await shelf.read(other)).paper.color, night);
      expect(ink((await on(shelf, other))['plan.task.0']), PlanPage.inkOn(night));
      await by(shelf, '', (one) => one, paper: const PlanLook().paper);
      expect(told(await on(shelf)), before);
    });

    test('a planner that is gathered is told apart in any colour', () async {
      final shelf = await phone('a');
      const main = Color(0xFF7B1FA2);
      for (final (id, color) in [('b1', main), ('b2', main), ('b3', const Color(0xFF7D21A4))]) {
        await planner(
          shelf,
          id: id,
          look: PlanLook(main: color, soft: PlanPage.softOf(color)),
        );
        await shelf.putEntry(task(0, planner: id));
      }
      await planner(
        shelf,
        id: 'w',
        look: const PlanLook(each: PlanEach.week, gathers: ['b1', 'b2', 'b3'], paper: night),
      );
      final its = shelf.plans.gathered(shelf.plans.looks['w']!, day, (id) => id);
      expect({for (final one in its) one.color}, hasLength(3));
      isSeen(await on(shelf, planPage('w', PlanEach.week.startOf(day))), night, 'gathered');
    });
  });

  group('other names for the parts', () {
    const mine = {PlanSection.task: 'To-do', PlanSection.note: 'Ideas'};
    const parts = [PlanSection.plan, PlanSection.task, PlanSection.habit, PlanSection.note];
    String text(Map<String, Thing> all, PlanSection part) =>
        (all[PlanPage.titleOf(part)]! as Words).text;

    test('on all pages, and as it was again', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(task(0));
      await shelf.putEntry(task(0, on: next));
      final before = (told(await on(shelf)), told(await on(shelf, other)));
      final undo = await shelf.restyle(book, const PlanLook().but(names: mine), day);
      for (final name in [page, other]) {
        final all = await on(shelf, name);
        expect(
          [for (final part in parts) text(all, part)],
          [for (final part in parts) mine[part] ?? sectionName(part)],
        );
      }
      expect(await sync(shelf), isTrue);
      final second = await phone('b');
      await sync(second);
      expect(second.plans.looks['b1']!.names, mine);
      await undo();
      expect(told(await on(shelf)), before.$1);
      expect(told(await on(shelf, other)), before.$2);
    });

    test('a heading that was moved or coloured is called so too; one written over stays', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(task(0));
      String id(PlanSection part) => PlanPage.titleOf(part);
      await by(
        shelf,
        id(PlanSection.task),
        (one) => (one.moved(Offset.zero, const Offset(20, 10)) as Words).changed(
          style: (one as Words).style.copyWith(color: red),
        ),
      );
      await by(shelf, id(PlanSection.note), (one) => (one as Words).changed(text: 'My own'));
      final was = (await on(shelf))[id(PlanSection.task)]! as Words;
      double left(Words one) => one.pose.at.dx - one.size.width / 2 * one.pose.scale;
      final undo = await shelf.restyle(book, const PlanLook().but(names: mine), day);
      final all = await on(shelf);
      final now = all[id(PlanSection.task)]! as Words;
      expect((now.text, now.style.color), ('To-do', red));
      expect(left(now), closeTo(left(was), 0.5));
      expect(now.pose.at.dy, closeTo(was.pose.at.dy, 0.5));
      expect(text(all, PlanSection.note), 'My own');
      await undo();
      final again = (await on(shelf))[id(PlanSection.task)]! as Words;
      expect((again.text, again.style.color), ('Tasks', red));
      expect((again.pose.at - was.pose.at).distance, lessThan(0.5));
      // What they wrote is theirs, also when it's what the planner calls it later.
      await shelf.restyle(book, const PlanLook().but(names: {PlanSection.note: 'My own'}), day);
      expect(text(await on(shelf), PlanSection.note), 'My own');
    });

    test('in the pages that are set out like one', () async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      await shelf.putEntry(task(0));
      await shelf.putEntry(task(0, on: next));
      await shelf.dayPage(book, next);
      await by(
        shelf,
        PlanPage.titleOf(PlanSection.task),
        (one) => one.moved(Offset.zero, const Offset(20, 10)),
      );
      await shelf.arrangeLike(book, day);
      await shelf.restyle(book, const PlanLook().but(names: mine), day);
      for (final name in [page, other]) {
        expect(text(await on(shelf, name), PlanSection.task), 'To-do', reason: name);
      }
      expect(text(await on(shelf, planPage('b1', next)), PlanSection.note), 'Ideas');
    });

    test('in a week, a month and a year', () async {
      for (final each in PlanEach.values) {
        // The first planner has habits to begin with, and the others gather those.
        final shelf = await phone(each.name);
        if (each != PlanEach.day) await planner(shelf);
        final id = 'w${each.name}';
        await planner(
          shelf,
          id: id,
          look: PlanLook(
            each: each,
            gathers: [if (each != PlanEach.day) 'b1'],
            names: {for (final part in PlanSection.values) part: 'My ${part.name}'},
          ),
        );
        final all = await on(shelf, planPage(id, each.startOf(day)));
        // Those that can be given another name are those that have one on the page.
        expect(
          [
            for (final part in PlanSection.values)
              if (all.containsKey(PlanPage.titleOf(part))) part,
          ],
          unorderedEquals(PlanPage.headedOn(each)),
          reason: each.name,
        );
        for (final part in PlanPage.headedOn(each)) {
          expect(text(all, part), 'My ${part.name}', reason: each.name);
        }
      }
    });

    test('kept as short as it can be read, whatever was sent', () {
      PlanLook look(Object? names) =>
          PlanLook.fromJson({...const PlanLook().toJson(), 'names': names});
      expect(look({'task': 'x' * 90}).names[PlanSection.task], hasLength(PlanLook.longestName));
      expect(look({'task': '  ', 'sleep': 'Zzz', 'note': 4}).names, isEmpty);
      for (final odd in [null, 'x', 3, <Object?>[]]) {
        expect(look(odd).names, isEmpty, reason: '$odd');
      }
      expect(const PlanLook().toJson().containsKey('names'), isFalse);
    });
  });

  testWidgets('how it looks', (tester) async {
    if (shots.isEmpty) return;
    await tester.runAsync(() async {
      final shelf = await phone('a');
      const signs = ['🛒', '💊', '📞', '💧', '🎁'];
      const texts = ['belanja mingguan', 'vitamin', 'telepon ibu', 'siram tanaman', 'beli kado'];
      Future<void> fill(String id, DateTime start, int days) async {
        final book = shelf.bookById(id)!;
        for (var index = 0; index < days; index++) {
          final on = dayAfter(start, index);
          for (var n = 0; n < (days == 1 ? 5 : 1 + index % 3); n++) {
            final which = (n + index) % 5;
            await shelf.putEntry(
              task(
                n,
                on: on,
                planner: id,
                done: (n + index).isEven,
                boxes: n == 3 ? const {} : {emptyBox: Face(Face.emoji(signs[which]))},
              ).but(text: texts[which]),
            );
          }
          await shelf.feel(book, on, DayMood.values[(index * 2 + 3) % 5]);
          await shelf.keepHabit(book, on, 'habit_read', kept: true);
        }
      }

      const plum = Color(0xFF7B1FA2);
      const sun = Color(0xFFF5C93F);
      for (final (id, look) in [
        ('kraft', const PlanLook(main: Color(0xFF3B2A1A), soft: Color(0xFFE9D3B0), paper: kraft)),
        ('night', PlanLook(main: sun, soft: PlanPage.softOf(sun), paper: night)),
        ('plum', PlanLook(main: plum, soft: PlanPage.softOf(plum), paper: const Color(0xFFFFE3EC))),
        (
          'week',
          PlanLook(
            each: PlanEach.week,
            main: sun,
            soft: PlanPage.softOf(sun),
            paper: night,
            gathers: const ['plum', 'kraft'],
          ),
        ),
        (
          'month',
          PlanLook(
            each: PlanEach.month,
            main: sun,
            soft: PlanPage.softOf(sun),
            paper: night,
            gathers: const ['week'],
          ),
        ),
        (
          'year',
          PlanLook(
            each: PlanEach.year,
            main: sun,
            soft: PlanPage.softOf(sun),
            paper: night,
            gathers: const ['month'],
          ),
        ),
      ]) {
        final book = await planner(shelf, id: id, look: look);
        final start = look.each.startOf(day);
        await fill(id, look.each == PlanEach.day ? day : start, look.each == PlanEach.week ? 7 : 1);
        await shelf.renewStale();
        final (image, whole: _) = await shelf.thumbs.draw(shelf.pageOf(id, day), book.size, 1100);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/own_$id.png').writeAsBytesSync(png!.buffer.asUint8List());
      }
    });
  });
}
