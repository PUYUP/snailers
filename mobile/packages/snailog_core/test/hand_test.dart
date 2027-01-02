import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/hand.dart';
import 'package:snailog_core/src/features/canvas/journal_keeper.dart';
import 'package:snailog_core/src/features/canvas/page_painter.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/planner.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/handwriting.dart';
import 'support/journal_server.dart' hide Json;
import 'support/shots.dart';

/// What's written by hand in a planner.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLetters);

  final day = DateTime(2027, 1, 6);
  late Directory root;
  late PretendServer server;
  setUp(() {
    root = Directory.systemTemp.createTempSync('hand');
    server = PretendServer();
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
  Future<Book> planner(Shelf shelf, {PlanLook look = const PlanLook(), String id = 'b1'}) async {
    final book = Book(
      id: id,
      name: 'Planner',
      size: BookSize.a5,
      cover: const Cover(color: Color(0xFFC9654F)),
      pages: [planPage(id, look.each.startOf(day))],
    );
    await shelf.addPlanner(book, look, day);
    return book;
  }

  PlanEntry one(
    PlanKind kind,
    int at,
    String text, {
    DateTime? on,
    bool done = false,
    bool read = true,
    bool typed = false,
    String planner = 'b1',
  }) => PlanEntry(
    id: '${kind.name}_${(on ?? day).day}_$at$planner',
    planner: planner,
    day: on ?? day,
    kind: kind,
    text: read || typed ? text : '',
    hand: typed ? null : written(text, seed: at + 3),
    begins: kind == PlanKind.plan ? at * 60 : null,
    place: kind == PlanKind.plan ? null : at,
    done: done,
  );

  Words words(Leaf leaf, String id) => leaf.things.firstWhere((one) => one.id == id) as Words;
  Leaf but(Leaf leaf, String id, Thing? Function(Thing one) change) => Leaf(
    paper: leaf.paper,
    things: [for (final one in leaf.things) ?(one.id == id ? change(one) : one)],
  );
  Future<Leaf> keep(Shelf shelf, String page, Leaf leaf) async {
    final settled = await shelf.settled(page, leaf);
    await shelf.write(page, settled.leaf);
    await shelf.save();
    return settled.leaf;
  }

  Future<void> picture(WidgetTester tester, String name, Leaf leaf) async {
    if (shots.isEmpty) return;
    await tester.runAsync(() async {
      const size = Size(148, 210), scale = 7.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(scale);
      paintPaper(canvas, size, leaf.paper, (_) => null);
      for (final one in leaf.things) {
        paintThing(canvas, one, (_) => null);
      }
      final image = await recorder.endRecording().toImage(
        (size.width * scale).round(),
        (size.height * scale).round(),
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  test('ink stays the same when it’s written down, and takes little room', () {
    final hand = written('Beli pakan siput', pressed: true);
    final text = jsonEncode(hand.json);
    final again = Hand.read(jsonDecode(text))!;
    expect(jsonEncode(again.json), text);
    expect(again.mark, hand.mark);
    expect(again.width, closeTo(hand.width, 0.1));
    expect(again.rows.single.first.pressures, hasLength(again.rows.single.first.points.length));
    expect(text.length, lessThan(4000));
    expect(Hand.read(const {'rows': <Object?>[]}), isNull);
    expect(Hand.read(const {'rows': 3}), isNull);
    expect(Hand.read('nothing'), isNull);
  });

  test('a line of many points keeps its shape with few', () {
    final round = Stroke(
      nib: Nib.pen,
      color: Hand.ink,
      size: 1,
      points: [for (var i = 0; i < 200; i++) Offset.fromDirection(i / 32, 3) + const Offset(5, 6)],
    );
    final thin = Hand.thinned(round);
    expect(thin.points.length, lessThan(40));
    for (final point in Hand.full(thin).points) {
      expect((point - const Offset(5, 6)).distance, closeTo(3, 0.12));
    }
  });

  testWidgets('a day written by hand', (tester) async {
    await tester.runAsync(() async {
      final shelf = await phone('a');
      await planner(shelf);
      for (final entry in [
        one(PlanKind.plan, 8, 'Rapat tim di kantor'),
        one(PlanKind.plan, 12, 'Makan siang Dina', read: false),
        one(PlanKind.plan, 14, 'Typed in between', typed: true),
        one(PlanKind.task, 0, 'Siram bonsai', done: true),
        one(PlanKind.task, 1, 'Beli pakan siput'),
        one(PlanKind.task, 2, 'Kirim foto yang terakhir ke klien di Bandung'),
        one(PlanKind.note, 0, 'Ide: kolam kecil\ndekat jendela\ndengan batu'),
      ]) {
        await shelf.putEntry(entry);
      }
      final page = planPage('b1', day);
      var leaf = await shelf.read(page);
      final said = words(leaf, 'plan.say.0800');
      expect(said.text, 'Rapat tim di kantor');
      expect(said.hand, isNotNull);
      expect(words(leaf, 'plan.say.1200').text, '');
      expect(words(leaf, 'plan.say.1200').hand, isNotNull);
      expect(words(leaf, 'plan.say.1400').hand, isNull);
      // Nothing is another one when it's set out again.
      expect(await shelf.renew(page), isFalse);
      expect((await shelf.settled(page, leaf)).other, isFalse);

      // Moved, larger and red: it's still what was written, and the plan is as it was.
      leaf = await keep(
        shelf,
        page,
        but(leaf, 'plan.task.1', (one) {
          final words = one as Words;
          return words.changed(
            style: words.style.copyWith(color: const Color(0xFFB3261E), solid: true),
            pose: Pose(words.pose.at + const Offset(-4, 3), turn: -0.06, scale: 1.2),
          );
        }),
      );
      expect(shelf.plans.entries['task_6_1b1']!.hand, isNotNull);
      final now = one(PlanKind.task, 1, 'Beli pakan ikan');
      await shelf.putEntry(now);
      leaf = await shelf.read(page);
      expect(words(leaf, 'plan.task.1').pose.scale, 1.2);
      // So much larger it's on two lines there: every stroke of it.
      expect(words(leaf, 'plan.task.1').hand!.strokes, hasLength(now.hand!.strokes.length));

      // Typed over on the page: no handwriting any more.
      final typed = await keep(
        shelf,
        page,
        but(
          leaf,
          'plan.task.2',
          (one) => (one as Words).changed(text: 'Send the picture', hand: () => null),
        ),
      );
      expect(shelf.plans.entries['task_6_2b1']!.text, 'Send the picture');
      expect(shelf.plans.entries['task_6_2b1']!.hand, isNull);
      expect(words(typed, 'plan.task.2').hand, isNull);
      // Taken off: the entry is gone. Put back: it's there again, with its ink.
      await keep(shelf, page, but(leaf, 'plan.task.0', (_) => null));
      expect(shelf.plans.entries['task_6_0b1'], isNull);
      final back = await keep(shelf, page, leaf);
      expect(words(back, 'plan.task.2').hand, isNotNull);
      expect(shelf.plans.entries['task_6_0b1']!.hand, isNotNull);
      expect(shelf.plans.entries['task_6_2b1']!.hand, isNotNull);
    });
    final shelf = (await tester.runAsync(() => phone('a')))!;
    final leaf = (await tester.runAsync(() => shelf.read(planPage('b1', day))))!;
    expect(shelf.plans.entries['task_6_0b1']!.hand!.rows, isNotEmpty);
    await picture(tester, 'hand_day', leaf);
  });

  testWidgets('words written once are on every page', (tester) async {
    await tester.runAsync(() async {
      final shelf = await phone('a');
      final book = await planner(shelf);
      final page = planPage('b1', day);
      Future<void> pen(Iterable<String> all) => shelf.plan({
        for (final word in all) 'penned ${Penned.idOf(word)}': Penned(word, written(word)).toJson(),
      });
      await shelf.putEntry(one(PlanKind.task, 0, 'Siram bonsai'));
      await pen(['Wednesday', 'January', 'Tasks', for (var i = 0; i < 6; i++) '$i']);
      await shelf.renewStale();
      var leaf = await shelf.read(page);
      expect(words(leaf, 'plan.day.0').hand, isNotNull);
      // All of it or nothing: there's no 6 and no 7 yet.
      expect(words(leaf, 'plan.date.0').hand, isNull);
      expect(words(leaf, 'plan.title.task').hand, isNotNull);
      expect(words(leaf, 'plan.title.plan').hand, isNull);
      await pen(['6', '7', '8', '9', 'Schedule', 'Notes', 'Habits']);
      await shelf.renewStale();
      leaf = await shelf.read(page);
      expect(words(leaf, 'plan.date.0').hand, isNotNull);
      expect(words(leaf, 'plan.hour.0800').hand, isNotNull);
      expect(await shelf.renew(page), isFalse);
      // A heading that was moved takes the new one, one that says something else doesn't.
      leaf = await keep(
        shelf,
        page,
        but(leaf, 'plan.title.task', (one) => one.moved(Offset.zero, const Offset(0, -20))),
      );
      leaf = await keep(
        shelf,
        page,
        but(
          leaf,
          'plan.title.note',
          (one) => (one as Words).changed(text: 'Ideas', hand: () => null),
        ),
      );
      final other = written('Tasks', seed: 9);
      await shelf.plan({'penned ${Penned.idOf('Tasks')}': Penned('Tasks', other).toJson()});
      await shelf.renewStale();
      leaf = await shelf.read(page);
      expect(Hand.same(words(leaf, 'plan.title.task').hand, other), isTrue);
      expect(words(leaf, 'plan.title.note').text, 'Ideas');
      expect(words(leaf, 'plan.title.note').hand, isNull);
      // Or not in this planner.
      await shelf.restyle(book, shelf.plans.looks['b1']!.but(penned: false), day);
      expect(words(await shelf.read(page), 'plan.day.0').hand, isNull);
      await shelf.restyle(book, const PlanLook(), day);
    });
    final shelf = (await tester.runAsync(() => phone('a')))!;
    await picture(
      tester,
      'hand_penned',
      (await tester.runAsync(() => shelf.read(planPage('b1', day))))!,
    );
  });

  testWidgets('a week has the ink of its days, a month what was read in it', (tester) async {
    await tester.runAsync(() async {
      final shelf = await phone('a');
      await planner(shelf);
      for (var i = 0; i < 5; i++) {
        final on = DateTime(2027, 1, 4 + i);
        await shelf.putEntry(one(PlanKind.plan, 9 + i, 'Rapat tim', on: on));
        await shelf.putEntry(one(PlanKind.task, 0, 'Siram bonsai', on: on, done: i < 2));
        await shelf.putEntry(one(PlanKind.task, 1, 'Ambil paket', on: on, read: i != 2));
      }
      await planner(
        shelf,
        id: 'w1',
        look: const PlanLook(each: PlanEach.week, gathers: ['b1']),
      );
      await planner(
        shelf,
        id: 'm1',
        look: const PlanLook(each: PlanEach.month, gathers: ['b1']),
      );
      await shelf.putEntry(
        one(PlanKind.task, 0, 'Bayar listrik', on: DateTime(2027, 1, 4), planner: 'w1'),
      );
      await shelf.renewStale();
      final week = await shelf.dayPage(shelf.bookById('w1')!, day);
      final got = week.things.whereType<Words>().where((one) => one.id.startsWith('plan.gotsay'));
      expect(got, hasLength(5));
      expect(got.every((one) => one.hand != null && one.style.solid), isTrue);
      expect(words(week, 'plan.task.d0-0').hand, isNotNull);
      final month = await shelf.dayPage(shelf.bookById('m1')!, day);
      final tasks = month.things.whereType<Words>().where(
        (one) => one.id.startsWith('plan.gottask'),
      );
      // The one nobody could read yet is there as it was written.
      expect(tasks.where((one) => one.hand != null), hasLength(1));
      expect(tasks.where((one) => one.hand == null && one.text.isNotEmpty), isNotEmpty);
      await File('${root.path}/week').writeAsString(week.text);
      await File('${root.path}/month').writeAsString(month.text);
    });
    for (final name in ['week', 'month']) {
      final json = jsonDecode(File('${root.path}/$name').readAsStringSync()) as Json;
      await picture(tester, 'hand_$name', Leaf.fromJson(json));
    }
  });

  test('another phone gets the ink itself, and each keeps what the other wrote', () async {
    final a = await phone('a');
    await planner(a);
    await a.putEntry(one(PlanKind.task, 0, 'Siram bonsai'));
    await a.plan({'penned ${Penned.idOf('Senin')}': Penned('Senin', written('Senin')).toJson()});
    expect(await sync(a), isTrue);
    // In the plan itself there's only what it's called.
    expect(a.plansFile.readAsStringSync(), isNot(contains('points')));
    expect((server.kept['entry task_6_0b1']!.$2!)['hand'], isA<Json>());
    final b = await phone('b');
    await sync(b);
    await sync(b);
    final there = b.plans.entries['task_6_0b1']!;
    expect(Hand.same(there.hand, a.plans.entries['task_6_0b1']!.hand), isTrue);
    expect(b.plans.pens, contains('senin'));
    expect(
      File('${root.path}/b/hand_${there.hand!.mark}.json').existsSync(),
      isTrue,
      reason: 'kept there as well',
    );
    // Read on one while it's written on the other: the ink goes with its own text.
    await b.putEntry(there.but(text: 'Siram bonsai!'));
    await a.putEntry(one(PlanKind.task, 0, 'Siram anggrek', read: false));
    await sync(a);
    await sync(b);
    await sync(a);
    for (final shelf in [a, b]) {
      final now = shelf.plans.entries['task_6_0b1']!;
      expect(now.text, '');
      expect(Hand.same(now.hand, written('Siram anggrek', seed: 3)), isTrue);
    }
    expect(await sync(b), isTrue);
  });

  test('ink nobody uses is thrown away the next time', () async {
    final shelf = await phone('a');
    await planner(shelf);
    final entry = one(PlanKind.task, 0, 'Siram bonsai');
    await shelf.putEntry(entry);
    final file = File('${root.path}/a/hand_${entry.hand!.mark}.json');
    expect(file.existsSync(), isTrue);
    final undo = await shelf.dropEntry(entry);
    expect(file.existsSync(), isTrue);
    await undo();
    expect((await phone('a')).plans.entries['task_6_0b1']!.hand!.rows, isNotEmpty);
    await shelf.dropEntry(entry);
    await phone('a');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(file.existsSync(), isFalse);
  });
}
