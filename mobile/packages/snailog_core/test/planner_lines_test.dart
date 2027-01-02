import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/plan_page.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/handwriting.dart';
import 'support/shots.dart';

/// What's written in a planner has as many lines as it takes: short ones stay short, and what
/// comes after a long one begins below it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLetters);

  final day = DateTime(2027, 1, 6);
  PlanEntry at(int hour, String text, {bool pen = false, int? remind, int minute = 0}) => PlanEntry(
    id: 'e$hour$minute',
    planner: 'b1',
    day: day,
    kind: PlanKind.plan,
    text: text,
    begins: hour * 60 + minute,
    remind: remind,
    hand: pen ? written(text, seed: hour) : null,
  );
  PlanEntry task(int place, String text, {bool pen = false, bool done = false}) => PlanEntry(
    id: 't$place',
    planner: 'b1',
    day: day,
    kind: PlanKind.task,
    text: text,
    place: place,
    done: done,
    hand: pen ? written(text, seed: place + 1) : null,
  );
  PlanPage page({
    List<PlanEntry> plans = const [],
    List<PlanEntry> tasks = const [],
    PlanLook look = const PlanLook(),
    Leaf pattern = const Leaf(),
    PlanDraft? draft,
  }) => PlanPage(
    size: BookSize.a5.page,
    look: look,
    days: [
      DayPlan(
        day,
        plans: [...plans]..sort((a, b) => a.begins! - b.begins!),
        tasks: {for (final one in tasks) one.place!: one},
      ),
    ],
    pattern: pattern,
    draft: draft,
  );

  Future<void> draw(WidgetTester tester, String name, PlanPage page) async {
    if (shots.isEmpty) return;
    await tester.runAsync(() async {
      const wide = 760.0;
      final scale = wide / page.size.width;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawColor(page.look.paper, BlendMode.srcOver)
        ..scale(scale);
      for (final one in page.over(null).things) {
        paintThing(canvas, one, (_) => null);
      }
      final image = await recorder.endRecording().toImage(
        wide.round(),
        (page.size.height * scale).round(),
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  const long = 'panjang sekali sampai turun ke bawah karena banyak yang harus dibicarakan';

  double topOf(Words one) => one.pose.at.dy - one.size.height * one.pose.scale / 2;
  double bottomOf(Words one) => one.pose.at.dy + one.size.height * one.pose.scale / 2;
  Words on(PlanPage page, String slot) => page.written[slot]!;

  /// The middle of the first line that [slot] has.
  double lineOf(PlanPage page, String slot) => page.lineAt(slot)!.pose.at.dy;

  for (final pen in [false, true]) {
    final how = pen ? 'by hand' : 'typed';
    test('$how: short ones stay short, and what comes after a long one begins below it', () {
      final few = page(
        plans: [
          for (final hour in [11, 12, 13, 14]) at(hour, 'pendek', pen: pen),
        ],
      );
      final all = page(
        plans: [
          for (final hour in [11, 12, 14]) at(hour, 'pendek', pen: pen),
          at(13, long, pen: pen),
        ],
      );
      final lines = all.linesOf('plan.say.1300');
      expect(lines, greaterThan(3));
      for (final hour in [11, 12, 14]) {
        expect(all.linesOf('plan.say.${hour}00'), 1);
      }
      // All of it is there, as large as the short ones.
      final said = on(all, 'plan.say.1300');
      expect(said.text, long);
      if (pen) {
        expect(
          said.hand!.rows.fold(0, (sum, row) => sum + row.length),
          written(long, seed: 13).strokes.length,
        );
        expect(said.hand!.rows, hasLength(lines));
      }
      final short = on(all, 'plan.say.1200');
      expect(said.style.size, closeTo(short.style.size, short.style.size * 0.03));
      // The next one begins below it, and what's above it isn't further away.
      expect(topOf(on(all, 'plan.say.1400')), greaterThan(bottomOf(said) - 1));
      double apart(PlanPage page, int a, int b) =>
          lineOf(page, 'plan.say.${b}00') - lineOf(page, 'plan.say.${a}00');
      expect(apart(all, 13, 14), greaterThan(apart(all, 11, 12) * 2.5));
      expect(apart(all, 12, 13), closeTo(apart(all, 11, 12), 1.5));
      expect(apart(few, 13, 14), closeTo(apart(few, 11, 12), 0.1));
      // Its hour is at its first line, and the rule below it at its last.
      final hours = all.over(null).things.whereType<Words>();
      final hour = hours.firstWhere((one) => one.id == 'plan.hour.1300');
      expect(hour.pose.at.dy, closeTo(lineOf(all, 'plan.say.1300'), 2));
      // All of the page is as it was, but for the hours.
      for (final id in ['plan.title.note', 'plan.title.task']) {
        double of(PlanPage page) =>
            page.over(null).things.whereType<Words>().firstWhere((one) => one.id == id).pose.at.dy;
        expect(of(all), closeTo(of(few), 0.01), reason: id);
      }
    });

    test('$how: whatever a day is like, nothing is over something else', () {
      final dice = math.Random(pen ? 3 : 4);
      String some() {
        final words = long.split(' ');
        final count = dice.nextInt(3) == 0 ? dice.nextInt(40) : 1 + dice.nextInt(2);
        return [for (var i = 0; i <= count; i++) words[dice.nextInt(words.length)]].join(' ');
      }

      for (var run = 0; run < (pen ? 12 : 60); run++) {
        final plans = [
          for (var hour = 5; hour < 23; hour++)
            if (dice.nextInt(3) == 0) at(hour, some(), pen: pen, minute: dice.nextInt(4) * 15),
        ];
        final tasks = [
          for (var place = 0; place < 10; place++)
            if (dice.nextBool()) task(place, some(), pen: pen),
        ];
        final made = page(plans: plans, tasks: tasks);
        for (final kind in ['plan.say.', 'plan.task.']) {
          final all = [
            for (final MapEntry(:key, :value) in made.written.entries)
              if (key.startsWith(kind) && (value.text.isNotEmpty || value.hand != null)) value,
          ]..sort((a, b) => topOf(a).compareTo(topOf(b)));
          expect(all, isNotEmpty);
          for (final (index, one) in all.indexed.skip(1)) {
            // Lines of handwriting have room for tails that go into the one below.
            final over = bottomOf(all[index - 1]) - topOf(one);
            expect(over, lessThan(one.style.size * (pen ? 0.5 : 0.25)), reason: '$run ${one.id}');
          }
        }
        for (final one in made.written.values) {
          expect(bottomOf(one), lessThan(made.size.height), reason: '$run ${one.id}');
        }
        // Everything is there.
        for (final one in tasks) {
          expect(made.written['plan.task.${one.place}']?.text, one.text);
        }
        for (final one in plans) {
          expect(made.written.values.map((it) => it.text), contains(one.text));
        }
      }
    });
  }

  test('what nothing is written on makes room for what is', () {
    final plans = [
      for (final hour in [8, 10, 12]) at(hour, long),
    ];
    final made = page(plans: plans);
    double high(int a, int b) =>
        lineOf(made, 'plan.say.${'$b'.padLeft(2, '0')}00') -
        lineOf(made, 'plan.say.${'$a'.padLeft(2, '0')}00');
    final bare = high(14, 16);
    expect(bare, lessThan(high(8, 10) / 3));
    // But not so much that nobody could write on it.
    expect(bare / made.size.width, greaterThan(0.045));
  });

  test('a word without an end, and much more than a page has room for', () {
    final made = page(
      plans: [at(9, 'panjang' * 40), at(10, 'pendek'), at(11, '$long ' * 12)],
      tasks: [task(0, 'a' * 300), task(1, 'pendek')],
    );
    for (final one in made.written.values) {
      expect(bottomOf(one), lessThan(made.size.height));
    }
    expect(on(made, 'plan.say.1000').text, 'pendek');
    expect(topOf(on(made, 'plan.say.1000')), greaterThan(topOf(on(made, 'plan.say.0900'))));
    expect(topOf(on(made, 'plan.say.1100')), greaterThan(topOf(on(made, 'plan.say.1000'))));
  });

  test('while it’s written there’s room for it already', () {
    final plans = [at(12, 'pendek'), at(14, 'pendek')];
    final before = page(plans: plans);
    PlanDraft say(String text) => (slot: 'plan.say.1200', text: text, hand: null, lines: null);
    // Nothing is set out again for a letter more.
    expect(identical(before.drafting(say('pendek sekali')), before), isTrue);
    final now = before.drafting(say(long));
    expect(identical(now, before), isFalse);
    expect(now.linesOf('plan.say.1200'), greaterThan(3));
    expect(lineOf(now, 'plan.say.1200'), closeTo(lineOf(before, 'plan.say.1200'), 12));
    expect(lineOf(now, 'plan.say.1400'), greaterThan(lineOf(before, 'plan.say.1400') + 20));
    // As it will be when it's kept.
    final kept = page(plans: [at(12, long), at(14, 'pendek')]);
    expect(lineOf(kept, 'plan.say.1400'), closeTo(lineOf(now, 'plan.say.1400'), 0.01));
    expect(identical(now.drafting(say('$long.')), now), isTrue);
    // And back.
    final back = now.drafting(null);
    expect(lineOf(back, 'plan.say.1400'), closeTo(lineOf(before, 'plan.say.1400'), 0.01));
    // A pen on a tablet: as many as there were, whatever is added.
    final held = before.drafting((slot: 'plan.say.1200', text: long, hand: null, lines: 1));
    expect(held.linesOf('plan.say.1200'), 1);
  });

  test('ink on more lines than one is where its line is', () {
    final made = page(plans: [at(12, long, pen: true), at(14, 'pendek')]);
    final hand = written(long, seed: 12);
    final line = made.lineAt('plan.say.1200')!;
    final ink = made.inkAt('plan.say.1200', hand)!;
    final kept = on(made, 'plan.say.1200');
    expect(ink.pose.at.dx, closeTo(kept.pose.at.dx, 0.2));
    expect(ink.pose.at.dy, closeTo(kept.pose.at.dy, 0.5));
    expect(ink.size.height, closeTo(kept.size.height, 0.5));
    expect(ink.hand!.rows, hasLength(made.linesOf('plan.say.1200')));
    expect(topOf(ink), lessThan(line.pose.at.dy));
    expect(bottomOf(ink), greaterThan(line.pose.at.dy + line.size.height));
  });

  test('moved, larger or in other letters: what’s long still goes on below', () {
    final plans = [at(12, long), at(14, 'pendek')];
    final plain = page(plans: plans);
    final leaf = plain.over(null);
    // Somebody moved it: it's there, with as many lines.
    final moved = Leaf(
      things: [
        for (final one in leaf.things)
          one.id == 'plan.say.1200' ? one.moved(Offset.zero, const Offset(40, 60)) : one,
      ],
    );
    final again = plain.over(plain.changedOn(moved).leaf);
    final words = again.things.whereType<Words>().firstWhere((one) => one.id == 'plan.say.1200');
    expect(words.text, long);
    expect(words.pose.at.dx, closeTo(on(plain, 'plan.say.1200').pose.at.dx + 40, 1));
    // All of them in larger letters: on more lines, and still one below the other.
    final said = on(plain, 'plan.say.1200');
    final large = Leaf(
      things: [
        Words(
          id: everyOne(said.id),
          text: '',
          style: said.style.copyWith(size: said.style.size * 1.3),
          size: said.size,
          pose: said.pose,
        ),
      ],
    );
    final all = page(plans: plans, pattern: large);
    expect(all.linesOf('plan.say.1200'), greaterThanOrEqualTo(plain.linesOf('plan.say.1200')));
    expect(topOf(on(all, 'plan.say.1400')), greaterThan(bottomOf(on(all, 'plan.say.1200')) - 2));
  });

  testWidgets('pictures', (tester) async {
    for (final pen in [false, true]) {
      final how = pen ? 'pen' : 'typed';
      final plans = [
        at(11, 'pendek', pen: pen),
        at(12, 'pendek', pen: pen),
        at(13, long, pen: pen, remind: 10),
        at(14, 'pendek', pen: pen),
      ];
      await draw(tester, 'lines_$how', page(plans: plans));
      await draw(
        tester,
        'lines_${how}_both',
        page(
          plans: plans,
          tasks: [
            task(0, 'Beli pakan', pen: pen),
            task(1, 'Kirim paket ke kantor pos lalu ambil pesanan kue', pen: pen, done: true),
            task(2, 'Telepon ibu', pen: pen),
          ],
        ),
      );
      await draw(
        tester,
        'lines_${how}_full',
        page(
          plans: [
            for (var hour = 8; hour < 18; hour++)
              at(hour, hour.isEven ? 'pendek' : long, pen: pen, remind: hour == 9 ? 5 : null),
          ],
          tasks: [
            for (var place = 0; place < 7; place++)
              task(place, place == 3 ? long : 'Beli pakan', pen: pen),
          ],
        ),
      );
      await draw(
        tester,
        'lines_${how}_night',
        page(
          look: PlanLook(hours: [for (var hour = 0; hour < 24; hour++) hour * 60]),
          plans: plans,
          tasks: [task(0, long, pen: pen)],
        ),
      );
    }
  });

  testWidgets('pictures of a week and a year', (tester) async {
    for (final pen in [false, true]) {
      for (final each in [PlanEach.week, PlanEach.year]) {
        final start = each.startOf(day);
        DayPlan on(int index, List<(int, String)> plans, List<String> tasks) {
          final day = each == PlanEach.week
              ? start.add(Duration(days: index))
              : DateTime(start.year, index + 1);
          PlanEntry make(PlanKind kind, int at, String text) => PlanEntry(
            id: '${kind.name}$index$at',
            planner: 'b1',
            day: day,
            kind: kind,
            text: text,
            begins: kind == PlanKind.plan ? at * 60 : null,
            place: kind == PlanKind.plan ? null : at,
            hand: pen ? written(text, seed: index + at) : null,
          );
          return DayPlan(
            day,
            plans: [for (final (hour, text) in plans) make(PlanKind.plan, hour, text)],
            tasks: {
              for (final (place, text) in tasks.indexed) place: make(PlanKind.task, place, text),
            },
          );
        }

        final days = [
          on(0, [(9, 'rapat'), (13, long)], ['Beli pakan']),
          on(1, [(8, 'lari pagi')], []),
          on(
            2,
            [(8, long), (11, 'makan siang bersama tim desain'), (15, long)],
            ['Kirim paket ke kantor pos', 'Telepon ibu'],
          ),
          on(3, [], ['Beli pakan']),
          on(4, [(10, 'dokter gigi di klinik dekat stasiun')], []),
          on(5, [], [long]),
          on(6, [for (var hour = 7; hour < 17; hour++) (hour, 'pendek')], []),
          if (each == PlanEach.year)
            for (var index = 7; index < 12; index++) on(index, [], index.isEven ? [long] : []),
        ];
        await draw(
          tester,
          'lines_${pen ? 'pen' : 'typed'}_${each.name}',
          PlanPage(
            size: BookSize.a5.page,
            look: PlanLook(each: each),
            days: days,
          ),
        );
      }
    }
  });
}
