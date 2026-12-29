import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/page_painter.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/things.dart';

/// Pages with a great deal on them, and hands that are quick or lie on the paper.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  final editors = <CanvasEditor>[];
  setUp(() => folder = Directory.systemTemp.createTempSync('heavy'));
  tearDown(() async {
    for (final editor in editors) {
      await editor.save();
      editor.dispose();
      await editor.shelf.keeping;
    }
    editors.clear();
    folder.deleteSync(recursive: true);
  });

  Future<CanvasEditor> open({bool pro = true}) async {
    final editor = CanvasEditor(await Shelf.open(folder), pro: pro);
    editors.add(editor);
    editor.roomIs(const Size(360, 440));
    await editor.load();
    return editor;
  }

  Tape tape(int n) => Tape(
    id: 't$n',
    roll: allRolls[n % allRolls.length].id,
    width: 5 + n % 20,
    seed: n,
    line: [Offset(n % 90, (n * 7) % 190), Offset(30.0 + n % 110, (n * 11) % 200)],
  );

  Stroke stroke(int n, Nib nib) => Stroke(
    nib: nib,
    color: Color(0xFF000000 | (n * 98765) & 0xFFFFFF),
    size: 1.2,
    seed: n,
    points: [
      for (var i = 0; i < 12; i++)
        Offset((n * 13) % 120 + i * 1.8, (n * 5) % 190 + math.sin(i / 2) * 3),
    ],
  );

  Sticker sticker(int n) => Sticker(
    id: 's$n',
    picture: motifStickers.keys.elementAt(n % motifStickers.length),
    pose: Pose(Offset((n * 17) % 140, (n * 23) % 200)),
    size: const Size(14, 14),
  );

  /// More than anyone puts on a page.
  final many = <Thing>[
    for (var n = 0; n < 120; n++) tape(n),
    for (var n = 0; n < 150; n++) sticker(n),
    // Hundreds of lines in one: written before they were kept in groups.
    Ink.drawn('ink', [for (var n = 0; n < 400; n++) stroke(n, n.isEven ? Nib.pen : Nib.crayon)]),
    for (var n = 150; n < 200; n++) sticker(n),
  ];

  test('all of it is in the goes, in its order, and none is too much', () {
    final goes = inGoes(many);
    expect(goes.length, greaterThan(5));
    final (order, lines) = (<String>[], <Stroke>[]);
    for (final thing in goes.expand((go) => go)) {
      if (order.isEmpty || order.last != thing.id) order.add(thing.id);
      if (thing is Ink) lines.addAll(thing.strokes);
    }
    expect(order, [for (final thing in many) thing.id]);
    expect(lines, many.whereType<Ink>().single.strokes);
    for (final go in goes) {
      final weight = go.fold(0, (sum, thing) => sum + weightOf(thing));
      expect(weight <= 160 || go.length == 1, isTrue, reason: '$weight in one of ${go.length}');
    }
    // An empty page is painted as well.
    expect(inGoes(const []), hasLength(1));
  });

  test('a page painted in goes looks as it does in one', () async {
    final editor = await open();
    editor.use(() => editor.things = many);
    // How it's painted on the screen.
    final recorder = ui.PictureRecorder();
    PagePainter(editor, 1).paint(Canvas(recorder), const Size(360, 440));
    recorder.endRecording().dispose();
    expect(lastPainted, matches(RegExp(r'^\d+ goes for the whole of \d+$')));

    final page = editor.book.page;
    Future<List<int>> dots(List<List<Thing>> goes) async {
      final image = paintedInGoes(
        720,
        1000,
        goes,
        (canvas, some) {
          canvas
            ..save()
            ..scale(4.7);
          for (final thing in some) {
            paintThing(canvas, thing, editor.picture);
          }
          canvas.restore();
        },
        first: (canvas) {
          canvas.scale(4.7);
          paintPaper(canvas, page, editor.paper, editor.picture);
        },
      );
      return (await image.toByteData())!.buffer.asUint8List();
    }

    final (inMany, inOne) = (await dots(inGoes(many)), await dots([many]));
    var (far, most) = (0, 0);
    for (var i = 0; i < inOne.length; i++) {
      final by = (inOne[i] - inMany[i]).abs();
      most = math.max(most, by);
      if (by > 6) far++;
    }
    expect(far, lessThan(400));
    expect(most, lessThan(40));
  });

  test('turned faster than pages open: each stays itself, the last one is there', () async {
    final editor = await open();
    final shelf = editor.shelf;
    final pages = [shelf.page];
    for (var n = 0; n < 6; n++) {
      pages.add(await shelf.append(shelf.current, Leaf(things: [sticker(n), tape(n)])));
    }
    editor.addSticker(motifStickers.keys.first, 1);
    final first = editor.things.single.id;
    // Without waiting for any of them.
    final all = [for (final page in pages.skip(1)) editor.open(shelf.book, page)];
    await Future.wait(all);
    expect(shelf.page, pages.last);
    expect([for (final thing in editor.things) thing.id], ['s5', 't5']);
    await editor.save();
    // By tapping: three pages back is three pages back, and at the end none is made.
    await Future.wait([for (var n = 0; n < 3; n++) editor.turn(-1, more: false)]);
    expect(shelf.page, pages[3]);
    await Future.wait([for (var n = 0; n < 5; n++) editor.turn(1, more: false)]);
    expect(shelf.page, pages.last);
    expect(shelf.current.pages, pages);
    expect((await shelf.read(pages.first)).things.single.id, first);
    for (final (n, page) in pages.skip(1).indexed) {
      expect([for (final one in (await shelf.read(page)).things) one.id], ['s$n', 't$n']);
    }
  });

  group('with a pen in a hand that lies on the paper', () {
    var clock = Duration.zero;
    const pen = PointerDeviceKind.stylus;
    const hand = PointerDeviceKind.touch;

    Future<CanvasEditor> writing() async {
      final editor = await open();
      editor.use(() => editor.tool = Tool.pens);
      return editor;
    }

    void line(CanvasEditor editor, int id, PointerDeviceKind kind, double y) {
      clock += const Duration(seconds: 1);
      editor.down(id, Offset(80, y), clock, kind, 0.5);
      for (var i = 1; i <= 8; i++) {
        editor.move(id, Offset(80 + i * 12, y + i), 0.5);
      }
    }

    test('only the pen writes, and the page stays where it is', () async {
      final editor = await writing();
      final (origin, scale) = (editor.origin, editor.scale);
      line(editor, 1, pen, 120);
      // The hand comes down beside it, and slides.
      editor
        ..down(2, const Offset(250, 330), clock, hand, 1)
        ..move(2, const Offset(270, 360), 1)
        ..down(3, const Offset(290, 380), clock, hand, 1)
        ..move(3, const Offset(200, 300), 1)
        ..move(1, const Offset(190, 140), 0.5)
        ..up(2, const Offset(270, 360), clock)
        ..up(1, const Offset(190, 140), clock + const Duration(milliseconds: 400))
        ..up(3, const Offset(200, 300), clock + const Duration(milliseconds: 500));
      expect(editor.things.single, isA<Ink>());
      expect((editor.things.single as Ink).strokes, hasLength(1));
      expect((editor.origin, editor.scale), (origin, scale));
      expect(editor.busy, isFalse);
    });

    test('a hand that was there first leaves nothing', () async {
      final editor = await writing();
      line(editor, 1, hand, 330);
      line(editor, 2, pen, 120);
      editor
        ..up(1, const Offset(180, 340), clock)
        ..up(2, const Offset(180, 130), clock + const Duration(milliseconds: 400));
      final ink = editor.things.single as Ink;
      expect(ink.strokes, hasLength(1));
      expect(ink.bounds.center.dy, lessThan(editor.toPage(const Offset(0, 200)).dy));
    });

    test('its other end rubs out', () async {
      final editor = await writing();
      line(editor, 1, pen, 120);
      editor.up(1, const Offset(180, 130), clock + const Duration(milliseconds: 400));
      expect(editor.things, hasLength(1));
      line(editor, 2, PointerDeviceKind.invertedStylus, 120);
      editor.up(2, const Offset(180, 130), clock + const Duration(milliseconds: 400));
      expect(editor.things, isEmpty);
      expect(editor.erasing, isFalse); // turned round again it writes
      editor.undo();
      expect(editor.things, hasLength(1));
    });

    test('a long text stays quick: it is kept in small bits that belong together', () async {
      final editor = await writing();
      for (var n = 0; n < 60; n++) {
        line(editor, 100 + n, pen, 100 + n % 3 * 4);
        editor.up(100 + n, const Offset(180, 110), clock + const Duration(milliseconds: 200));
      }
      final inks = editor.things.cast<Ink>();
      expect(inks.fold(0, (sum, one) => sum + one.strokes.length), 60);
      expect(inks.length, greaterThan(1));
      expect(inks.every((one) => one.strokes.length <= 24), isTrue);
      expect({for (final one in inks) one.group}, hasLength(1));
      expect(inks.first.group, isNotNull);
      // One undo takes one line back.
      editor.undo();
      expect(editor.things.cast<Ink>().fold(0, (sum, one) => sum + one.strokes.length), 59);
    });
  });
}
