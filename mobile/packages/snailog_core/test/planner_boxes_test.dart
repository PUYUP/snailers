import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/plan_icons.dart';
import 'package:snailog_core/src/features/canvas/plan_page.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/journal_server.dart';
import 'support/shots.dart';

/// The box before a task, and its tick: as someone likes them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2027, 1, 6);
  final page = planPage('b1', day);
  const red = Color(0xFFD9534A), blue = Color(0xFF14607C);
  const flower = Face('emoji/🌸'), only = Face('emoji/🌸', alone: true);
  late Directory root;
  late PretendServer server;
  setUp(() async {
    root = Directory.systemTemp.createTempSync('boxes');
    server = PretendServer();
    await loadLetters();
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
  PlanEntry task(int place, {bool done = false, DateTime? on, String planner = 'b1'}) => PlanEntry(
    id: '$planner-t$place-${(on ?? day).day}',
    planner: planner,
    day: on ?? day,
    kind: PlanKind.task,
    text: 'task $place',
    place: place,
    done: done,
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

  Future<(Shelf, Book)> begin() async {
    final shelf = await phone('a');
    final book = await planner(shelf);
    await shelf.putEntry(task(0, done: true));
    await shelf.putEntry(task(1));
    return (shelf, book);
  }

  Future<Map<String, Thing>> on(Shelf shelf, [String? name]) async {
    await shelf.renewStale();
    return {for (final one in (await shelf.read(name ?? page)).things) one.id: one};
  }

  /// As the editor does it: [change] what's called [id], or also [more], and keep the page.
  Future<void> by(Shelf shelf, String id, Thing Function(Thing one) change, [String? more]) async {
    final leaf = await shelf.read(page);
    final settled = await shelf.settled(
      page,
      Leaf(
        paper: leaf.paper,
        things: [for (final one in leaf.things) one.id == id || one.id == more ? change(one) : one],
      ),
    );
    await shelf.write(page, settled.leaf);
    await shelf.save();
  }

  Thing down(Thing one) => one.moved(Offset.zero, const Offset(0, 30));
  const first = 'plan.box.0', ticked = 'plan.tick.0', second = 'plan.box.1';

  test('the signs of the planner are told from all other icons', () {
    for (final name in planIcons.keys) {
      final ink = Ink.drawn('a', [
        for (final line in planIcons[name]!)
          Stroke(
            nib: Nib.rule,
            color: red,
            size: 1,
            points: [
              for (var i = 0; i < line.length; i += 2)
                Offset(line[i].toDouble(), line[i + 1].toDouble()),
            ],
          ),
      ]);
      expect(PlanPage.isSign(ink), const {'check', 'cross', 'shell'}.contains(name), reason: name);
    }
  });

  test('a tick of any kind, in its box or in place of it', () async {
    final (shelf, book) = await begin();
    final before = await on(shelf);
    final box = before[first]! as Frame;
    expect(before[ticked], isA<Ink>());

    final undo = await shelf.showFaces(book, {tickedBox: flower});
    final within = await on(shelf);
    expect(within[first], isA<Frame>());
    final tick = within[ticked]! as Sticker;
    expect((tick.picture, tick.pale, tick.printed), ('emoji/🌸', false, true));
    expect(tick.size.width, lessThan(box.size.width));
    expect((tick.pose.at - box.pose.at).distance, lessThan(0.01));
    expect(within[second], isA<Frame>());

    await shelf.showFaces(book, {tickedBox: only});
    final instead = await on(shelf);
    expect(instead.containsKey(ticked), isFalse);
    expect((instead[first]! as Sticker).picture, 'emoji/🌸');
    expect((instead[first]! as Sticker).size.width, greaterThan(box.size.width));
    expect(instead[second], isA<Frame>());
    // Not done after all: the box is there again.
    await shelf.putEntry(task(0));
    expect((await on(shelf))[first], isA<Frame>());
    await shelf.putEntry(task(0, done: true));

    await undo();
    final again = await on(shelf);
    expect(
      [for (final id in again.keys) '$id ${textOf(again[id]!)}'],
      [for (final id in before.keys) '$id ${textOf(before[id]!)}'],
    );
    expect(shelf.plans.boxesOf('b1'), isEmpty);
  });

  test('an empty box of any kind: in grey when it becomes the same', () async {
    final (shelf, book) = await begin();
    await shelf.showFaces(book, {emptyBox: const Face('emoji/🌱'), tickedBox: flower});
    var all = await on(shelf);
    expect((all[first]! as Sticker).picture, 'emoji/🌸');
    expect((all[second]! as Sticker).picture, 'emoji/🌱');
    expect((all[second]! as Sticker).pale, isFalse);
    expect(all.containsKey(ticked), isFalse);

    await shelf.showFaces(book, {emptyBox: flower});
    all = await on(shelf);
    expect((all[first]! as Sticker).pale, isFalse);
    expect((all[second]! as Sticker).pale, isTrue);

    // What the planner ticks with itself goes over a picture, which makes room for it.
    await shelf.showFaces(book, {tickedBox: Face.ticked(PlanTick.heart, color: red)});
    all = await on(shelf);
    expect((all[first]! as Sticker).pale, isTrue);
    expect((all[second]! as Sticker).pale, isFalse);
    expect((all[ticked]! as Frame).form, FrameForm.heart);
    expect((all[ticked]! as Frame).filled, red);

    // Drawn with lines: in a colour of its own, or in that of the planner.
    await shelf.showFaces(book, {
      emptyBox: const Face('line/leaf', color: blue),
      tickedBox: const Face('line/sun', chosen: red),
    });
    all = await on(shelf);
    expect((all[first]! as Ink).strokes.first.color, red);
    expect((all[second]! as Ink).strokes.first.color, blue);
    await shelf.showFaces(book, {emptyBox: const Face('line/leaf')});
    all = await on(shelf);
    expect((all[second]! as Ink).strokes.first.color, const PlanLook().main);
  });

  test('a box that was moved stays there, whatever is in it', () async {
    final (shelf, book) = await begin();
    final was = ((await on(shelf))[first]! as Boxed).pose.at;
    await by(shelf, first, down, ticked);
    void isThere(Map<String, Thing> all) {
      final box = all[first]! as Boxed;
      expect((box.pose.at - was - const Offset(0, 30)).distance, lessThan(0.05));
      if (all[ticked] case final Boxed tick?) {
        expect((tick.pose.at - box.pose.at).distance, lessThan(0.3));
      }
    }

    isThere(await on(shelf));
    final sizes = <double>[];
    for (final boxes in <Map<Faced, Face?>>[
      {tickedBox: only},
      {tickedBox: flower},
      {emptyBox: const Face('line/leaf')},
      {emptyBox: null},
      {tickedBox: const Face('line/sun')},
      {tickedBox: null},
    ]) {
      await shelf.showFaces(book, boxes);
      for (final done in [false, true]) {
        await shelf.putEntry(task(0, done: done));
        isThere(await on(shelf));
      }
      if ((await on(shelf))[first] case final Frame box) sizes.add(box.size.width * box.pose.scale);
    }
    // Nothing of what was there stays behind, and nothing grew on the way.
    final end = await on(shelf);
    expect(end[first], isA<Frame>());
    expect(PlanPage.isSign(end[ticked]! as Ink), isTrue);
    expect(sizes, everyElement(closeTo((end[second]! as Frame).size.width, 0.01)));
    // A picture that was moved by hand out of its box goes as well.
    await shelf.showFaces(book, {tickedBox: const Face('line/sun')});
    await on(shelf);
    await by(shelf, ticked, down);
    await shelf.showFaces(book, {tickedBox: null});
    expect(PlanPage.isSign((await on(shelf))[ticked]! as Ink), isTrue);
  });

  test('on one page only, on all of them, and on another phone', () async {
    final (shelf, book) = await begin();
    final next = DateTime(2027, 1, 7);
    await shelf.putEntry(task(0, done: true, on: next));
    final other = planPage('b1', next);
    final back = await shelf.showFacesOn(book, day, {tickedBox: only});
    expect((await on(shelf))[first], isA<Sticker>());
    expect((await on(shelf, other))[first], isA<Frame>());
    expect(shelf.plans.boxesOf('b1', day).keys, [tickedBox]);
    expect(shelf.plans.boxesOf('b1'), isEmpty);

    expect(await sync(shelf), isTrue);
    final again = await phone('a');
    final second = await phone('b');
    await sync(second);
    for (final one in [again, second]) {
      expect(one.plans.ownFace(tickedBox, 'b1', day)!.isLike(only), isTrue);
      expect(one.plans.faceOf('b1', tickedBox).tick, PlanTick.check);
    }
    expect(await shelf.renew(page), isFalse);

    // For all of them, turned as well: then only how it's turned is said by the one that's there.
    await by(shelf, first, (one) => (one as Boxed).posed(Pose(one.pose.at, turn: 0.3, scale: 1.2)));
    final all = await shelf.styleAll(book, day, [(await on(shelf))[first]!]);
    expect(shelf.plans.ownFace(tickedBox, 'b1', day), isNull);
    expect(shelf.plans.faceOf('b1', tickedBox).isLike(only), isTrue);
    final there = (await on(shelf, other))[first]! as Sticker;
    expect((there.picture, there.pose.turn, there.pose.scale), ('emoji/🌸', 0.3, 1.2));
    await all();
    expect((await on(shelf, other))[first], isA<Frame>());
    await back();
    expect(shelf.plans.ownFace(tickedBox, 'b1', day), isNull);

    // All of it goes with its planner.
    await shelf.showFaces(book, {tickedBox: only});
    shelf.plans.forget('b1');
    expect(shelf.plans.boxesOf('b1'), isEmpty);
  });

  test('what was coloured last is how all of them are', () async {
    final (shelf, book) = await begin();
    Color? line(Map<String, Thing> all, String id) => (all[id]! as Frame).line;
    Color tick(Map<String, Thing> all) => (all[ticked]! as Ink).strokes.first.color;
    await shelf.showFaces(book, {
      emptyBox: Face.box(round: false, color: red),
      tickedBox: Face.ticked(PlanTick.check, color: red),
    });
    var all = await on(shelf);
    expect((line(all, first), line(all, second), tick(all)), (red, red, red));
    // One of them by hand, which is then how all are.
    await by(shelf, first, (one) => (one as Frame).coloured(line: () => blue));
    all = await on(shelf);
    expect((line(all, first), line(all, second)), (blue, red));
    final undo = await shelf.styleAll(book, day, [all[first]!]);
    all = await on(shelf);
    expect((line(all, first), line(all, second), tick(all)), (blue, blue, red));
    expect(shelf.plans.boxesOf('b1').keys, [tickedBox]);
    // And picked for all of them after that.
    await shelf.showFaces(book, {emptyBox: Face.box(round: true, color: red)});
    all = await on(shelf);
    expect((line(all, first), line(all, second)), (red, red));
    expect((all[second]! as Frame).corner, Frame.wholeCorner);
    await shelf.showFaces(book, {emptyBox: null});
    await undo();
    all = await on(shelf);
    expect((line(all, second), tick(all)), (red, red));
  });

  test('another style: what was picked goes along, or makes room for it', () async {
    final (shelf, book) = await begin();
    const look = PlanLook(tick: PlanTick.star, round: true);
    final undo = await shelf.restyle(book, look, day, {tickedBox: only});
    var all = await on(shelf);
    expect(all[first], isA<Sticker>());
    expect((all[second]! as Frame).corner, Frame.wholeCorner);
    // As the planner has it itself: that's nothing to remember.
    await shelf.restyle(book, look, day, {
      tickedBox: Face.ticked(PlanTick.star),
      emptyBox: Face.box(round: true),
    });
    expect(shelf.plans.boxesOf('b1'), isEmpty);
    all = await on(shelf);
    expect((all[ticked]! as Frame).form, FrameForm.star);
    // Without a word about boxes they stay.
    await shelf.restyle(book, look, day, {tickedBox: only});
    await shelf.restyle(book, look.but(main: blue), day);
    expect(shelf.plans.faceOf('b1', tickedBox).isLike(only), isTrue);
    await undo();
    expect(shelf.plans.boxesOf('b1'), isEmpty);
    expect(shelf.plans.looks['b1']!.tick, PlanTick.check);

    await planner(shelf, id: 'b2', boxes: {emptyBox: const Face('emoji/🌱')});
    final fresh = await on(shelf, planPage('b2', day));
    expect((fresh['plan.box.0']! as Sticker).picture, 'emoji/🌱');
  });

  test('in a week, a month and a year; and as in the planner it is gathered from', () async {
    final (shelf, _) = await begin();
    final hobby = await planner(
      shelf,
      id: 'b2',
      look: const PlanLook(tick: PlanTick.heart),
    );
    await shelf.putEntry(task(0, done: true, planner: 'b2'));
    await shelf.showFaces(hobby, {emptyBox: const Face('emoji/🌱')});
    for (final each in [PlanEach.week, PlanEach.month, PlanEach.year]) {
      final id = 'w${each.name}';
      final book = await planner(
        shelf,
        id: id,
        look: PlanLook(each: each, gathers: const ['b1', 'b2']),
        boxes: {tickedBox: only},
      );
      await shelf.putEntry(task(0, done: true, planner: id));
      final all = await on(shelf, planPage(id, each.startOf(day)));
      List<Thing> those(String start) => [
        for (final MapEntry(:key, :value) in all.entries)
          if (key.startsWith(start)) value,
      ];
      // The days of a month have no room for boxes.
      if (each == PlanEach.month) {
        expect(all.keys.where((id) => id.contains('box')), isEmpty);
        continue;
      }
      final own = those('plan.box.').whereType<Sticker>();
      expect(own.single.picture, 'emoji/🌸', reason: each.name);
      // A year only tells how many there are.
      if (each == PlanEach.year) continue;
      expect(those('plan.gotbox.').whereType<Frame>(), isNotEmpty, reason: each.name);
      expect(those('plan.gotbox.').whereType<Sticker>().single.picture, 'emoji/🌱');
      final ticks = those('plan.gottick.');
      expect(ticks.whereType<Ink>(), hasLength(1));
      expect(ticks.whereType<Frame>().single.form, FrameForm.heart);
      expect(book.pages, hasLength(1));
    }
  });

  test('what a newer app says is still a box', () {
    final plans = Plans()..take('planner', 'b1', const PlanLook().toJson());
    plans.take('boxicon', 'b1_tick', {'planner': 'b1', 'part': 'tick', 'picture': 'tick/rocket'});
    expect(plans.faceOf('b1', tickedBox).tick, PlanTick.check);
    plans.take('boxicon', 'b1_lid', {'planner': 'b1', 'part': 'lid', 'picture': 'emoji/🎩'});
    expect(plans.tell('boxicon', 'b1_lid'), isNotNull);
    expect(plans.boxesOf('b1').keys, [tickedBox]);
  });
}
