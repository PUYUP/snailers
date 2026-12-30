import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/page_painter.dart' show paintPaper;
import 'package:snailog_core/src/features/canvas/paint.dart' show paintThing;
import 'package:snailog_core/src/features/canvas/recording.dart';
import 'package:snailog_core/src/features/canvas/recording_player.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

import 'support/tear.dart';

/// Where to leave pictures, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  var now = DateTime(2026, 12, 28);
  setUp(() {
    folder = Directory.systemTemp.createTempSync('recording');
    Recorder.clock = () => now;
  });
  tearDown(() {
    Recorder.clock = DateTime.now;
    folder.deleteSync(recursive: true);
  });

  void wait(int milliseconds) => now = now.add(Duration(milliseconds: milliseconds));

  var finger = 0;
  var time = Duration.zero;

  /// A finger from [from] to [to] and on, 40 ms for each step.
  void drag(CanvasEditor editor, List<Offset> way) {
    final id = ++finger;
    time += const Duration(seconds: 1);
    editor.down(id, editor.toScreen(way.first), time, PointerDeviceKind.touch, 1);
    for (var i = 1; i < way.length; i++) {
      for (var step = 1; step <= 6; step++) {
        wait(40);
        editor.move(id, editor.toScreen(Offset.lerp(way[i - 1], way[i], step / 6)!), 1);
      }
    }
    editor.up(id, editor.toScreen(way.last), time + const Duration(milliseconds: 300));
    wait(700);
  }

  Future<CanvasEditor> open(Shelf shelf) async {
    final editor = CanvasEditor(shelf, pro: true)..roomIs(const Size(360, 440));
    await editor.load();
    return editor;
  }

  Future<Recording?> left(CanvasEditor editor) async {
    final CanvasEditor(:shelf) = editor;
    await editor.save();
    editor.dispose();
    await shelf.keeping;
    return Recording.of([
      for (final key in shelf.recordedPieces(shelf.page))
        shelf.recordingFile(key).readAsBytesSync(),
    ]);
  }

  List<Object?> told(List<Thing> things) =>
      jsonDecode(jsonEncode([for (final one in things) one.toJson()])) as List<Object?>;

  test('the clock runs while something changes, and stands still in a pause', () async {
    final shelf = await Shelf.open(folder);
    var editor = await open(shelf);
    wait(10 * 60 * 1000); // only looking at it
    expect((editor.spent, editor.counting), (Duration.zero, false));
    editor.addSticker(allStickers[3], 1);
    wait(20 * 1000);
    expect((editor.spent, editor.counting), (const Duration(seconds: 20), true));
    editor.addSticker(allStickers[4], 1);
    wait(30 * 60 * 1000); // some tea
    expect((editor.spent, editor.counting), (const Duration(seconds: 80), false));
    editor.addSticker(allStickers[5], 1);
    expect((editor.spent, editor.counting), (const Duration(seconds: 80), true));
    wait(5 * 1000);
    final page = shelf.page;
    final played = await left(editor);
    // Leaving the page takes nothing off, and it adds up the next time.
    expect(shelf.secondsOn(page), 85);
    expect(played, isNotNull);
    editor = await open(shelf);
    expect((editor.spent, editor.counting), (const Duration(seconds: 85), false));
    editor.addSticker(allStickers[6], 1);
    wait(15 * 1000);
    expect(editor.spent, const Duration(seconds: 100));
    editor.dispose();
    await shelf.keeping;
    expect((await Shelf.open(folder)).secondsOn(page), 100);
    await shelf.learnTimes({'${page}_other': 60});
    expect(shelf.secondsOn(page), 160);
  });

  test('all of it is played again: pulled, moved, thrown away, undone', () async {
    final shelf = await Shelf.open(folder);
    final editor = await open(shelf);
    editor.use(() => editor.tool = Tool.washi);
    drag(editor, [const Offset(10, 20), const Offset(120, 20)]);
    editor.addSticker(allStickers[3], 1);
    final sticker = editor.things.last.id;
    final from = (editor.things.last as Boxed).pose.at;
    wait(5 * 60 * 1000); // some tea
    drag(editor, [from, from + const Offset(30, 40)]);
    editor.undo();
    wait(900);
    editor.redo();
    wait(900);
    editor
      ..choose([editor.things.first])
      ..remove();
    wait(900);
    final end = told(editor.things);
    final recording = (await left(editor))!;

    expect(told(recording.at(1).things), end);
    expect(recording.at(0).things, isEmpty);
    // By the clock it's the same, with the tea.
    final (began, ended) = (recording.moments.first, recording.moments.last);
    expect(ended - began, greaterThan(5 * 60 * 1000));
    expect(told(recording.atTime(ended.toDouble()).things), end);
    expect(recording.atTime(began - 1).things, isEmpty);
    expect(recording.atTime(began + 120).things.whereType<Tape>(), hasLength(1));
    expect(
      told(recording.atTime(began + 60 * 1000).things),
      told(recording.atTime(began + 4 * 60 * 1000).things),
    );
    // Two things came: those are its steps.
    expect([for (final step in recording.steps) step.kind], [Tape, Sticker]);
    // The tea is left out.
    expect(recording.length, lessThan(const Duration(seconds: 12)));
    final seen = [for (var i = 0; i <= 400; i++) recording.at(i / 400).things];
    // The strip grows while it's pulled.
    final lengths = {
      for (final things in seen)
        for (final tape in things.whereType<Tape>()) tape.length.round(),
    };
    expect(lengths.length, greaterThan(8));
    // The sticker goes there, is back where it was, and there again.
    final way = <double>[];
    for (final things in seen) {
      if (things.where((one) => one.id == sticker).firstOrNull case final Boxed one) {
        if (way.isEmpty || (way.last - one.pose.at.dx).abs() > 0.01) way.add(one.pose.at.dx);
      }
    }
    expect(way.length, greaterThan(12), reason: 'not in one jump');
    final far = way.indexWhere((x) => (x - way.last).abs() < 0.01);
    expect(way.skip(far).any((x) => (x - way.first).abs() < 0.01), isTrue, reason: 'undone');
    expect(seen.last.whereType<Tape>(), isEmpty, reason: 'thrown away');
  });

  test('the paper is there from the start, and another one when it was taken', () async {
    final shelf = await Shelf.open(folder);
    const first = Paper(color: Color(0xFFDDE8C8), ruling: Ruling.grid);
    const second = Paper(color: Color(0xFFFFE5A6), ruling: Ruling.lines);
    shelf.page = await shelf.append(shelf.current, const Leaf(paper: first));
    final editor = await open(shelf);
    editor.use(() => editor.tool = Tool.washi);
    drag(editor, [const Offset(10, 20), const Offset(120, 20)]);
    editor.usePaper(second);
    wait(900);
    drag(editor, [const Offset(10, 60), const Offset(120, 60)]);
    final recording = (await left(editor))!;
    final seen = [for (var i = 0; i <= 200; i++) recording.at(i / 200).paper.ruling];
    expect(seen.first, Ruling.grid);
    expect(seen.last, Ruling.lines);
    final change = seen.indexOf(Ruling.lines);
    expect(change, inExclusiveRange(20, 180));
    expect(seen.skip(change).toSet(), {Ruling.lines});
  });

  test('a piece that doesn’t say what paper it began on', () {
    List<int> piece(List<Map<String, Object?>> events) => gzip.encode(
      utf8.encode(
        jsonEncode({
          'v': 1,
          'began': 1000,
          'size': [148, 210],
          'papers': [
            {'id': 'paper_x'},
          ],
          'events': events,
        }),
      ),
    );
    const line = {
      't': 900,
      'r': ['a'],
    };
    expect(
      Recording.of([
        piece([line]),
      ])!.at(0).paper.photo,
      'paper_x',
    );
    // Taken later on: then it wasn't there from the start.
    final taken = {'t': 2000, 'paper': const Paper(photo: 'paper_x').toJson()};
    final other = Recording.of([
      piece([line, taken]),
    ])!;
    expect(other.at(0).paper.photo, isNull);
    expect(other.at(1).paper.photo, 'paper_x');
  });

  test('what lies still is one picture, and it looks the same', () async {
    Frame box(int i, {double y = 40}) => Frame(
      id: 'f$i',
      pose: Pose(Offset(20.0 + i * 5, y)),
      size: const Size(30, 30),
      filled: const Color(0xFFD9574A),
    );
    const page = Size(148, 210);
    const paper = Paper();
    final all = [for (var i = 0; i < 20; i++) box(i)];
    final still = StillThings();
    addTearDown(still.dispose);
    Future<List<int>> seen(void Function(Canvas canvas) paint) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(2);
      paint(canvas);
      final image = await recorder.endRecording().toImage(296, 420);
      return (await image.toByteData())!.buffer.asUint8List();
    }

    Future<void> same(List<Thing> things) async {
      final now = await seen((canvas) => still.paint(canvas, page, paper, things, (_) => null));
      final plain = await seen((canvas) {
        canvas.drawRect(Offset.zero & page, Paint()..color = const Color(0xFFFFFDF6));
        paintPaper(canvas, page, paper, (_) => null);
        for (final thing in things) {
          paintThing(canvas, thing, (_) => null);
        }
      });
      var off = 0;
      for (var i = 0; i < now.length; i++) {
        if ((now[i] - plain[i]).abs() > 40) off++;
      }
      expect(off / now.length, lessThan(0.01));
    }

    for (var i = 0; i <= all.length; i++) {
      await same(all.sublist(0, i));
    }
    await same(all);
    expect(still.count, greaterThan(12));
    // One in the middle moves: only those below it are still.
    for (var y = 50.0; y < 90; y += 10) {
      await same([...all.take(5), box(5, y: y), ...all.skip(6)]);
      expect(still.count, 5);
    }
    // Back to an earlier moment.
    await same(all.sublist(0, 2));
    expect(still.count, 2);
  });

  test('lines come as they were drawn, and only the new one is written', () async {
    final shelf = await Shelf.open(folder);
    final editor = await open(shelf);
    editor.use(() => editor.tool = Tool.pens);
    for (var i = 0; i < 5; i++) {
      drag(editor, [Offset(20, 40.0 + i * 3), Offset(40, 44.0 + i * 3), Offset(70, 40.0 + i * 3)]);
    }
    final end = told(editor.things);
    final recording = (await left(editor))!;
    _near(told(recording.at(1).things), end, 'at the end');
    final longest = [
      for (var i = 0; i <= 300; i++)
        recording
            .at(i / 300)
            .things
            .whereType<Ink>()
            .expand((ink) => ink.strokes)
            .fold(0, (sum, stroke) => sum + stroke.points.length),
    ];
    for (var i = 1; i < longest.length; i++) {
      expect(longest[i], greaterThanOrEqualTo(longest[i - 1]));
    }
    expect(longest.toSet().length, greaterThan(20), reason: 'point by point');
  });

  test('whatever is done, it ends as the page is', () async {
    final random = math.Random(7);
    final shelf = await Shelf.open(folder);
    for (var visit = 0; visit < 4; visit++) {
      final editor = await open(shelf);
      Offset spot() => Offset(15 + random.nextDouble() * 110, 20 + random.nextDouble() * 160);
      for (var i = 0; i < 40; i++) {
        final things = editor.things;
        switch (random.nextInt(10)) {
          case 0:
            editor.addSticker(allStickers[random.nextInt(30)], 1);
          case 1 || 2:
            editor.use(() => editor.tool = Tool.washi);
            drag(editor, [spot(), spot()]);
          case 3 || 4:
            editor.use(() => editor.tool = Tool.pens);
            drag(editor, [spot(), spot(), spot()]);
          case 5:
            editor.undo();
          case 6:
            editor.redo();
          case 7 when things.isNotEmpty:
            editor
              ..use(() => editor.tool = Tool.hand)
              ..choose([things[random.nextInt(things.length)]]);
            drag(editor, [editor.chosenBounds!.center, spot()]);
          case 8 when things.length > 3:
            editor
              ..choose([things[random.nextInt(things.length)]])
              ..remove();
          case 9:
            editor.usePaper(editor.paper.withRuling(Ruling.values[random.nextInt(3)]));
          default:
        }
        wait(random.nextInt(1500));
      }
      final (end, paper) = (told(editor.things), editor.paper.toJson());
      final recording = (await left(editor))!;
      final last = recording.at(1);
      _near(told(last.things), end, 'visit $visit');
      expect(last.paper.toJson(), paper);
      expect(shelf.recordedPieces(shelf.page), hasLength(visit + 1));
      wait(60000);
    }
    // What was there needn't be told again.
    final second = shelf.recordingFile(shelf.recordedPieces()[1]).readAsBytesSync();
    expect(utf8.decode(gzip.decode(second)), isNot(contains('"all"')));
  });

  test('a page from before begins with what was on it, and goes with the page', () async {
    final shelf = await Shelf.open(folder);
    final page = await shelf.append(
      shelf.current,
      Leaf(
        things: [
          for (var i = 0; i < 5; i++)
            Sticker(
              id: 's$i',
              picture: allStickers[i],
              pose: Pose(Offset(20.0 + i * 15, 60)),
              size: const Size(12, 12),
            ),
        ],
      ),
    );
    shelf.page = page;
    var editor = await open(shelf);
    expect(await left(editor), isNull, reason: 'only looked at');
    editor = await open(shelf);
    wait(500);
    editor.addSticker(allStickers[9], 1);
    final recording = (await left(editor))!;
    expect(recording.at(0).things, isEmpty);
    expect(
      {for (var i = 0; i <= 200; i++) recording.at(i / 200).things.length},
      {0, 1, 2, 3, 4, 5, 6},
    );
    // Changed by another phone: said anew.
    await shelf.write(page, const Leaf());
    wait(1000);
    editor = await open(shelf);
    editor.addSticker(allStickers[8], 1);
    expect((await left(editor))!.at(1).things, hasLength(1));
    await shelf.tear(page);
    expect(shelf.recordedPieces(), isEmpty);
    expect(shelf.recordedUntil(page), isNull);
  });

  test('what can’t be read doesn’t spoil the rest', () {
    List<int> piece(int began, List<Object?> events) => gzip.encode(
      utf8.encode(
        jsonEncode({
          'began': began,
          'size': [148, 210],
          'events': events,
        }),
      ),
    );
    final tape = Tape(
      id: 't',
      roll: allRolls.first.id,
      width: 15,
      seed: 1,
      line: const [Offset(1, 1), Offset(50, 1)],
    ).toJson();
    final recording = Recording.of([
      [1, 2, 3],
      piece(5000, [
        {
          't': 1,
          's': [
            {'kind': 'hologram', 'id': 'h'},
          ],
        },
        {'t': 2, 's': 'no'},
        {
          't': 'no',
          's': [tape],
        },
        7,
        {
          't': 9,
          's': [tape],
        },
        {
          't': 12,
          'p': {
            'gone': [1, 2, 3, 4],
          },
          'l': {
            't': [1],
          },
        },
      ]),
    ])!;
    expect(recording.at(1).things.single.id, 't');
    expect(Recording.of([]), isNull);
    expect(Recording.of([piece(1, [])]), isNull);
  });

  testWidgets('paper that got another picture is still there when it’s played', (tester) async {
    await tester.runAsync(() async {
      Future<Uint8List> plain(Color color) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        final image = await recorder.endRecording().toImage(30, 40);
        return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      }

      Future<Color> dot(ui.Image picture) async {
        final bytes = (await picture.toByteData())!;
        return Color.fromARGB(255, bytes.getUint8(0), bytes.getUint8(1), bytes.getUint8(2));
      }

      const red = Color(0xFFDD2200), blue = Color(0xFF0022DD);
      final shelf = await Shelf.open(folder);
      const paper = PhotoPaper(id: 'paper_a', average: red, strength: 1);
      await shelf.keepPaper(paper, png: await plain(red));
      shelf.page = await shelf.append(shelf.current, const Leaf(paper: Paper(photo: 'paper_a')));
      final editor = await open(shelf);
      editor.use(() => editor.tool = Tool.washi);
      drag(editor, [const Offset(15, 25), const Offset(130, 25)]);
      await left(editor);
      Future<Color> played() async {
        final playable = (await Playable.own(shelf, null, shelf.page))!;
        addTearDown(playable.dispose);
        expect(playable.recording.at(1).paper.photo, 'paper_a');
        return dot(playable.picture(photoPaperOf('paper_a')!.picture)!);
      }

      expect(await played(), red);
      await shelf.keepPaper(
        const PhotoPaper(id: 'paper_a', picture: 'paper_b', average: blue, strength: 1),
        png: await plain(blue),
      );
      expect(await played(), red, reason: 'as it was then');
      // That one goes from the phone some day; without the server there's only the new one.
      await shelf.dropPicture('paper_a');
      expect(await played(), blue);
    });
  });

  testWidgets('it’s painted at any moment', (tester) async {
    late Shelf shelf;
    late Playable playable;
    await tester.runAsync(() async {
      shelf = await Shelf.open(folder);
      final editor = await open(shelf);
      editor.use(() => editor.tool = Tool.washi);
      drag(editor, [const Offset(15, 25), const Offset(130, 25)]);
      editor.addSticker(allStickers[5], 1);
      final from = (editor.things.last as Boxed).pose.at;
      drag(editor, [from, const Offset(40, 150)]);
      editor.use(() => editor.tool = Tool.pens);
      drag(editor, [const Offset(60, 160), const Offset(80, 140), const Offset(120, 165)]);
      await left(editor);
      playable = (await Playable.own(shelf, null, shelf.page))!;
    });
    final key = GlobalKey();
    final time = AnimationController(vsync: tester);
    addTearDown(time.dispose);
    Duration? length;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 296,
            height: 420,
            child: RepaintBoundary(
              key: key,
              child: RecordingPlayer(
                load: () async => playable,
                time: time,
                over: false,
                onReady: (long) => length = long,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(length, isNotNull);
    for (final (index, at) in [0.1, 0.35, 0.6, 0.93, 1.0].indexed) {
      time.value = at;
      await tester.pump();
      expect(tester.takeException(), isNull);
      if (_shots.isEmpty) continue;
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/r$index.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });
}

/// The same, but for the last digit of a number, which was rounded once more.
void _near(Object? one, Object? other, String where) {
  switch ((one, other)) {
    case (final List<Object?> a, final List<Object?> b):
      expect(a.length, b.length, reason: where);
      for (var i = 0; i < a.length; i++) {
        _near(a[i], b[i], '$where, $i');
      }
    case (final Map<String, Object?> a, final Map<String, Object?> b):
      expect(a.keys.toSet(), b.keys.toSet(), reason: where);
      for (final key in a.keys) {
        _near(a[key], b[key], '$where, $key');
      }
    case (final num a, final num b):
      expect(a, closeTo(b, 0.051), reason: where);
    default:
      expect(one, other, reason: where);
  }
}
