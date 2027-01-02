import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Ink;
import 'package:snailog_core/src/features/canvas/canvas_page.dart';
import 'package:snailog_core/src/features/canvas/colour_sheet.dart';
import 'package:snailog_core/src/features/canvas/crop_page.dart';
import 'package:snailog_core/src/features/canvas/cut_moves.dart';
import 'package:snailog_core/src/features/canvas/cut_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/page_painter.dart';
import 'package:snailog_core/src/features/canvas/page_sample.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/paper_photo.dart';
import 'package:snailog_core/src/features/canvas/rolls.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/skeletons.dart';
import 'package:snailog_core/src/features/canvas/stamp_page.dart';
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/tear.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  // The real letters: those of tests are all square.
  setUpAll(() async {
    for (final (family, file) in [
      ('packages/snailog_core/Caveat', 'Caveat'),
      ('packages/snailog_core/PlusJakartaSans', 'PlusJakartaSans'),
    ]) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  final editors = <CanvasEditor>[];
  setUp(() => folder = Directory.systemTemp.createTempSync('canvas'));
  tearDown(() async {
    for (final editor in editors) {
      await editor.save();
      editor.dispose();
      await editor.shelf.keeping;
    }
    editors.clear();
    folder.deleteSync(recursive: true);
  });

  Future<CanvasEditor> open({bool pro = false, Tool? tool = Tool.washi}) async {
    final editor = CanvasEditor(await Shelf.open(folder), pro: pro);
    editors.add(editor);
    editor.roomIs(const Size(360, 440));
    await editor.load();
    if (tool != null) editor.use(() => editor.tool = tool);
    return editor;
  }

  var finger = 0;
  var clock = Duration.zero;
  void drag(CanvasEditor editor, Offset from, Offset to, {int steps = 8}) {
    final id = ++finger;
    clock += const Duration(seconds: 1);
    editor.down(id, editor.toScreen(from), clock, PointerDeviceKind.touch, 1);
    for (var i = 1; i <= steps; i++) {
      editor.move(id, editor.toScreen(Offset.lerp(from, to, i / steps)!), 1);
    }
    editor.up(id, editor.toScreen(to), clock + const Duration(milliseconds: 300));
  }

  void tap(CanvasEditor editor, Offset at) => drag(editor, at, at, steps: 1);

  void fingers(CanvasEditor editor, int count) {
    clock += const Duration(seconds: 1);
    final ids = [for (var i = 0; i < count; i++) ++finger];
    for (final (index, id) in ids.indexed) {
      editor.down(id, Offset(100 + index * 60, 200), clock, PointerDeviceKind.touch, 1);
    }
    for (final (index, id) in ids.indexed) {
      editor.up(id, Offset(100 + index * 60, 200), clock + const Duration(milliseconds: 120));
    }
  }

  test('washi is pulled, runs out, and comes back with undo', () async {
    final editor = await open();
    String? empty;
    editor.onRollEmpty = (roll) => empty = roll;
    editor.roll = '/0';
    drag(editor, const Offset(10, 20), const Offset(130, 21));
    expect(editor.things, hasLength(1));
    // Nearly level is level.
    expect((editor.things.single as Tape).line.last.dy, 20);
    expect(editor.left(editor.roll), closeTo(1880, 1));
    fingers(editor, 2);
    expect(editor.things, isEmpty);
    expect(editor.left(editor.roll), 2000);
    fingers(editor, 3);
    expect(editor.things, hasLength(1));

    for (var i = 0; i < 16; i++) {
      drag(editor, Offset(10, 25.0 + i * 5), Offset(135, 25.0 + i * 5));
    }
    expect(editor.left(editor.roll), lessThan(5));
    drag(editor, const Offset(10, 190), const Offset(130, 190));
    expect(empty, editor.roll);
    // Another one still has everything; the plain ones and those of PRO have no end.
    expect(editor.left('/1'), 2000);
    expect(editor.left('/2'), double.infinity);
    editor.pro = true;
    expect(editor.left('/0'), double.infinity);
  });

  test('a page just opened is only looked at, until a tool is taken', () async {
    final editor = await open(tool: null);
    void untouched(int count) {
      expect(editor.things, hasLength(count));
      expect(editor.chosen, isEmpty);
    }

    expect(editor.looking, isTrue);
    final before = editor.origin;
    editor
      ..down(900, const Offset(100, 100), clock, PointerDeviceKind.touch, 1)
      ..move(900, const Offset(130, 120), 1)
      ..move(900, const Offset(150, 160), 1)
      ..up(900, const Offset(150, 160), clock + const Duration(seconds: 1));
    untouched(0);
    expect((editor.origin - before - const Offset(50, 60)).distance, lessThan(0.01));
    expect(editor.busy, isFalse);

    editor.use(() => editor.tool = Tool.washi);
    editor.fit();
    drag(editor, const Offset(10, 40), const Offset(120, 40));
    expect(editor.things, hasLength(1));

    // Over the washi: not taken, not peeled off, and no undo by a tap of two.
    editor.use(() => editor.tool = Tool.hand);
    final strip = editor.things.single;
    drag(editor, const Offset(60, 40), const Offset(70, 90));
    fingers(editor, 2);
    untouched(1);
    expect(identical(editor.things.single, strip), isTrue);

    // One finger of a pinch goes on moving the page.
    editor
      ..fit()
      ..down(901, const Offset(100, 200), clock, PointerDeviceKind.touch, 1)
      ..down(902, const Offset(200, 200), clock, PointerDeviceKind.touch, 1)
      ..move(902, const Offset(300, 200), 1);
    expect(editor.scale, closeTo(editor.fitScale * 2, 0.01));
    editor.up(902, const Offset(300, 200), clock + const Duration(seconds: 1));
    final near = editor.origin;
    editor
      ..move(901, const Offset(120, 215), 1)
      ..up(901, const Offset(120, 215), clock + const Duration(seconds: 2));
    expect((editor.origin - near - const Offset(20, 15)).distance, lessThan(0.01));
    untouched(1);

    // Tapped, it can be moved; beside it the page still is, and a tap there lets go.
    editor.fit();
    tap(editor, const Offset(60, 40));
    expect(editor.chosen, {strip.id});
    // Its tool comes out, but beside it nothing is pulled.
    expect(editor.tool, Tool.washi);
    drag(editor, const Offset(60, 40), const Offset(60, 80));
    expect(editor.things.single.bounds.center.dy, closeTo(80, 1));
    expect(editor.zoomed, isFalse);
    drag(editor, const Offset(60, 150), const Offset(80, 160));
    expect(editor.zoomed, isTrue);
    expect(editor.things.single.bounds.center.dy, closeTo(80, 1));
    expect(editor.chosen, {strip.id});
    tap(editor, const Offset(60, 150));
    untouched(1);
    expect(editor.tool, Tool.hand);

    // Something picked for it makes it the tool in hand.
    editor.fit();
    tap(editor, const Offset(60, 80));
    editor.use(() => editor.roll = '/1');
    expect((editor.tool, editor.looking), (Tool.washi, false));
    drag(editor, const Offset(10, 180), const Offset(120, 180));
    expect(editor.things, hasLength(2));
    editor
      ..undo()
      ..take(Tool.hand);
    untouched(1);
    // Taken off, its tool goes too.
    tap(editor, const Offset(60, 80));
    editor.remove();
    expect((editor.tool, editor.things.length), (Tool.hand, 0));
    editor
      ..undo()
      ..letGo();

    // Stickers and shapes go back to the hand by a tap beside them, however they came.
    editor
      ..take(Tool.frames)
      ..addFrame(FrameForm.stamp);
    tap(editor, const Offset(8, 8));
    expect(editor.tool, Tool.hand);
    editor.undo();
    untouched(1);

    // Words tapped once more are written on.
    editor
      ..fit()
      ..use(() => editor.tool = Tool.words)
      ..beginWords(const Offset(30, 150))
      ..type('Hujan lagi')
      ..endWords()
      ..use(() => editor.tool = Tool.hand);
    final words = editor.things.last as Words;
    Words? written;
    editor.onWrite = (one, {required fresh}) => written = one;
    tap(editor, words.pose.at);
    expect(editor.chosen, {words.id});
    expect(editor.tool, Tool.words);
    expect(written, isNull);
    tap(editor, words.pose.at);
    expect(written?.id, words.id);

    // They stay chosen for the tool that's for them, and for no other.
    editor.take(Tool.words);
    expect(editor.chosen, {words.id});
    editor.take(Tool.washi);
    expect(editor.chosen, isEmpty);
    editor.take(Tool.hand);

    // What's printed on the page stays out of it.
    editor.use(() => editor.things = Skeleton.week.build(editor.book.page, editor.lines));
    final box = editor.things.whereType<Frame>().first;
    tap(editor, box.pose.at);
    expect(editor.chosen, isEmpty);

    // Every page starts that way.
    editor.use(() => editor.tool = Tool.pens);
    await editor.turn(1);
    expect(editor.looking, isTrue);
    editor.use(() => editor.selecting = true);
    await editor.turn(-1);
    expect(editor.looking, isTrue);
  });

  test('pages keep what is on them, and a page torn out keeps its washi', () async {
    final editor = await open();
    editor.roll = '/0';
    drag(editor, const Offset(10, 20), const Offset(110, 20));
    editor
      ..use(() => editor.tool = Tool.pens)
      ..use(() => editor.nib = Nib.paint);
    drag(editor, const Offset(20, 60), const Offset(90, 70));
    await editor.turn(1);
    expect((editor.pageIndex, editor.pageCount, editor.things.length), (1, 2, 0));
    editor
      ..use(() => editor.tool = Tool.words)
      ..beginWords(const Offset(30, 40))
      ..type('Hujan sejak subuh.\nKopi pertama.')
      ..endWords();
    await editor.save();

    final again = await open();
    expect(again.pageIndex, 1);
    expect((again.things.single as Words).text, contains('\n'));
    await again.turn(-1);
    expect(again.things.map((thing) => thing.runtimeType), [Tape, Ink]);
    expect(again.left('/0'), closeTo(1900, 1));
    await again.shelf.tear(again.shelf.page);
    await again.load();
    expect(again.pageCount, 1);
    expect(again.left('/0'), closeTo(1900, 1));
  });

  test('a box that was drawn is chosen, to be moved and sized; no other comes by itself', () async {
    final editor = await open();
    editor
      ..use(() => editor.tool = Tool.frames)
      ..use(() => editor.boxing = true);
    drag(editor, const Offset(20, 20), const Offset(60, 60));
    final id = editor.things.single.id;
    expect(editor.chosen, {id});
    expect(editor.boxing, isFalse);
    // From its middle it's moved, from a corner it's sized.
    drag(editor, const Offset(40, 40), const Offset(60, 50));
    expect(editor.things.single.bounds.center, const Offset(60, 50));
    final wide = editor.things.single.bounds.width;
    drag(editor, editor.things.single.bounds.bottomRight, const Offset(100, 90));
    expect(editor.things.single.bounds.width, greaterThan(wide + 5));
    // Beside it, it's let go, and nothing is drawn.
    tap(editor, const Offset(130, 180));
    expect(editor.chosen, isEmpty);
    drag(editor, const Offset(110, 150), const Offset(140, 190));
    expect(editor.things, hasLength(1));
    // The hand is out again. The next box looks like the next shape would.
    expect(editor.tool, Tool.hand);
    editor
      ..take(Tool.frames)
      ..edge(color: const Color(0xFF123456), wide: 2.4)
      ..use(() => editor.boxing = true);
    drag(editor, const Offset(100, 140), const Offset(140, 190));
    final next = editor.things.last as Frame;
    expect((next.filled, next.line, next.wide), (null, const Color(0xFF123456), 2.4));
  });

  test('a shape is made longer or wider by its sides', () async {
    final editor = await open();
    editor
      ..use(() => editor.tool = Tool.frames)
      ..use(() => editor.boxing = true);
    drag(editor, const Offset(20, 20), const Offset(60, 60));
    Frame now() => editor.things.single as Frame;
    final before = now();
    expect(editor.sides, hasLength(4));

    // Wider to the right, with the left where it was; it stops on the dots of the paper.
    drag(editor, editor.sides[1], editor.sides[1] + const Offset(30.3, 7));
    expect(now().bounds, const Rect.fromLTRB(20, 20, 90, 60));
    expect((now().wide, now().corner, now().pose.scale), (before.wide, before.corner, 1));
    drag(editor, editor.sides[0], editor.sides[0] + const Offset(0, 15));
    expect(now().bounds, const Rect.fromLTRB(20, 35, 90, 60));
    drag(editor, editor.sides[3], editor.sides[3] + const Offset(10, 0));
    drag(editor, editor.sides[2], editor.sides[2] + const Offset(0, 50));
    expect(now().bounds, const Rect.fromLTRB(30, 35, 90, 110));
    editor.undo();
    expect(now().bounds, const Rect.fromLTRB(30, 35, 90, 60));
    // Not turned inside out.
    editor.choose([now()]);
    drag(editor, editor.sides[1], editor.sides[1] - const Offset(100, 0));
    expect(now().bounds, const Rect.fromLTRB(30, 35, 34, 60));
    editor.undo();

    // Turned and made larger: the side across from it stays where it is as well.
    editor
      ..things = [now().posed(const Pose(Offset(70, 90), turn: 0.5, scale: 1.5))]
      ..choose([now()]);
    Offset left() => now().pose.outside(Offset(-now().size.width / 2, 0));
    final (still, long) = (left(), now().size.width);
    drag(editor, editor.sides[1], editor.sides[1] + Offset.fromDirection(0.5, 15));
    expect(now().size.width, closeTo(long + 10, 0.1));
    expect((left() - still).distance, lessThan(0.01));

    // What's locked has none.
    editor.lock();
    expect(editor.sides, isEmpty);
  });

  test('the corners of a box are round or square, each of them', () async {
    final editor = await open();
    editor
      ..use(() => editor.tool = Tool.frames)
      ..addFrame(FrameForm.box);
    Frame now() => editor.things.last as Frame;
    List<bool> round() => [for (var at = 0; at < 4; at++) now().rounded(at)];
    expect(editor.roundNow, 1);
    expect(round(), everyElement(isTrue));
    expect(now().toJson().containsKey('square'), isFalse);

    // A tab: the two below are square.
    editor
      ..round(2)
      ..turnCorner(2)
      ..turnCorner(3);
    expect((editor.roundNow, now().corner, now().square), (2, 5, 12));
    expect(round(), [true, true, false, false]);
    final again = Thing.fromJson(now().toJson())! as Frame;
    expect((again.corner, again.square), (5, 12));
    final outline = frameOutline(
      FrameForm.box,
      const Rect.fromLTWH(0, 0, 40, 20),
      Frame.wholeCorner,
      square: 12,
    );
    expect(outline.contains(const Offset(1, 1)), isFalse);
    expect(outline.contains(const Offset(39, 1)), isFalse);
    expect(outline.contains(const Offset(0.2, 19.8)), isTrue);
    expect(outline.contains(const Offset(39.8, 19.8)), isTrue);
    // Never rounder than half of the shorter side.
    expect(outline.contains(const Offset(10, 0.2)), isTrue);

    // Another roundness is for the same corners; one step back for each.
    editor.round(3);
    expect((editor.roundNow, now().square), (3, 12));
    editor.undo();
    expect(now().corner, 5);
    editor.choose([now()]);

    // The last round one off: it's square, and any corner makes it round again.
    editor
      ..turnCorner(0)
      ..turnCorner(1);
    expect(editor.roundNow, 0);
    editor.turnCorner(1);
    expect(round(), [false, true, false, false]);
    editor.round(0);
    expect((round().contains(true), editor.roundNow), (false, 0));
    editor.turnCorner(2);
    expect(round(), [false, false, true, false]);
    editor
      ..round(0)
      ..round(1);
    expect(round(), everyElement(isTrue));

    // The next box is as round, with all of its corners; pulled wider it keeps them.
    editor
      ..round(2)
      ..turnCorner(0)
      ..addFrame(FrameForm.box);
    expect((now().corner, now().square), (5, 0));
    editor.turnCorner(0);
    expect(now().sized(const Size(90, 10), now().pose).square, 1);

    // Only a box has them, and not while it's locked.
    editor.cornering = true;
    expect(editor.cornering, isTrue);
    expect([...editor.handles, ...editor.sides], isEmpty);
    editor.addFrame(FrameForm.circle);
    expect((editor.boxes.length, editor.cornering), (0, false));
    editor.choose([editor.things.first]);
    expect((editor.boxes.length, editor.cornering), (1, false));
    expect(editor.handles, hasLength(4));
    editor.lock();
    expect(editor.boxes, isEmpty);
  });

  test('what is chosen comes from another roll, or shows another stamp', () async {
    final editor = await open();
    final [first, other, ...] = [for (final roll in allRolls.skip(4)) roll.id];
    editor
      ..use(() => editor.tool = Tool.washi)
      ..use(() => editor.roll = first);
    drag(editor, const Offset(20, 20), const Offset(120, 20));
    final strip = editor.things.single as Tape;
    final had = editor.left(first);
    editor
      ..choose([strip])
      ..pickRoll(other);
    final now = editor.things.single as Tape;
    expect((now.roll, now.id, now.line, now.width), (other, strip.id, strip.line, strip.width));
    expect(editor.chosen, {strip.id});
    // What it was made of is on its roll again.
    expect(editor.left(first), closeTo(had + strip.length, 0.1));
    editor.undo();
    expect((editor.things.single as Tape).roll, first);

    // Not from a roll that has less than that.
    editor
      ..letGo()
      ..use(() => editor.roll = other);
    while (editor.left(other) > 60) {
      final long = math.min(120.0, editor.left(other) - 30);
      if (long < 10) break;
      drag(editor, const Offset(10, 100), Offset(10 + long, 100));
    }
    final rest = editor.left(other);
    expect(rest, lessThan(strip.length));
    editor
      ..choose([editor.things.first])
      ..pickRoll(other);
    expect((editor.things.first as Tape).roll, first);
    expect(editor.message, contains('left'));

    editor
      ..letGo()
      ..use(() => editor.tool = Tool.pens)
      ..pickStamp('round');
    drag(editor, const Offset(70, 160), const Offset(71, 160));
    expect((editor.single! as Ink).strokes.single.print, startsWith('round:'));
    editor.pickStamp('bar');
    expect((editor.single! as Ink).strokes.single.print, startsWith('bar:'));
    editor.pickStamp(allStickers.first);
    expect((editor.single! as Ink).strokes.single.print, allStickers.first);
    expect(editor.stampNow, allStickers.first);
  });

  test('things are chosen, grouped, moved, locked and kept on the paper', () async {
    final editor = await open();
    editor
      ..use(() => editor.tool = Tool.frames)
      ..use(() => editor.boxing = true);
    drag(editor, const Offset(20, 20), const Offset(50, 50));
    editor.use(() => editor.boxing = true);
    drag(editor, const Offset(70, 21), const Offset(101, 49));
    expect(editor.things, hasLength(2));
    // Corners go to the dots.
    expect(editor.things.last.bounds, const Rect.fromLTRB(70, 20, 100, 50));

    editor.use(() => editor.selecting = true);
    drag(editor, const Offset(5, 5), const Offset(130, 80));
    expect(editor.chosen, hasLength(2));
    editor.groupOrPart();
    expect(editor.isGroup, isTrue);
    drag(editor, const Offset(60, 35), const Offset(60, 65));
    expect([for (final thing in editor.things) thing.bounds.top], [50, 50]);
    drag(editor, const Offset(60, 65), const Offset(-200, 65));
    expect(editor.chosenBounds!.right, greaterThan(5));
    editor.undo();

    editor.use(() => editor.selecting = false);
    editor.use(() => editor.boxing = false);
    tap(editor, const Offset(21, 60));
    expect(editor.chosen, hasLength(2), reason: 'one of a group is all of it');
    editor.duplicate();
    expect(editor.things, hasLength(4));
    editor.lock();
    expect(editor.things.where((thing) => thing.locked), hasLength(2));
    editor.remove();
    expect(editor.things, hasLength(2));
  });

  test('skeletons are laid out on as many pages as one likes', () async {
    final editor = await open();
    await editor.layOut(Skeleton.week, count: 7);
    expect(editor.pageCount, 7);
    expect(editor.pageIndex, 0);
    expect(editor.things, isNotEmpty);
    expect(editor.things.every((thing) => thing.locked), isTrue);
    // Filling it in doesn't move it.
    final before = editor.things;
    editor.use(() => editor.tool = Tool.stickers);
    drag(editor, const Offset(16, 50), const Offset(60, 90));
    expect(editor.things, before);
    for (final skeleton in Skeleton.values) {
      for (final size in BookSize.values) {
        for (final thing in skeleton.build(size.page, const Color(0xFF000000))) {
          expect(thing.bounds.left, greaterThan(0), reason: '$skeleton $size');
          expect(thing.bounds.right, lessThan(size.width), reason: '$skeleton $size');
          expect(thing.bounds.bottom, lessThan(size.height), reason: '$skeleton $size');
        }
      }
    }
    await editor.layOut(Skeleton.day, count: 7);
    expect(editor.shelf.pageCount, 14);
    await editor.layOut(Skeleton.day, count: 7);
    // Free as well: more than the twenty there once were.
    expect(editor.pro, isFalse);
    expect(editor.shelf.pageCount, 21);
  });

  test('a line is rubbed out, a sticker is sized with two fingers', () async {
    final editor = await open();
    editor.use(() => editor.tool = Tool.pens);
    drag(editor, const Offset(20, 60), const Offset(90, 60), steps: 30);
    editor.use(() => editor.erasing = true);
    drag(editor, const Offset(50, 50), const Offset(50, 70), steps: 20);
    expect(editor.things, isEmpty);
    editor.undo();
    expect(editor.things, hasLength(1));
    editor
      ..use(() => editor.tool = Tool.stickers)
      ..addSticker('/0', 1);
    final at = editor.chosenBounds!.center;
    final wide = (editor.single! as Sticker).pose.scale;
    final [a, b] = [++finger, ++finger];
    editor
      ..down(a, editor.toScreen(at), clock, PointerDeviceKind.touch, 1)
      ..down(b, editor.toScreen(at + const Offset(20, 0)), clock, PointerDeviceKind.touch, 1)
      ..move(b, editor.toScreen(at + const Offset(40, 0)), 1)
      ..up(b, editor.toScreen(at + const Offset(40, 0)), clock)
      ..up(a, editor.toScreen(at), clock);
    expect((editor.single! as Sticker).pose.scale, closeTo(wide * 2, 0.01));
  });

  test('washi and layouts of one own are kept, and have their limits', () async {
    final editor = await open();
    const made = OwnWashi(id: 'own_1', color: Color(0xFFFFE5A6), pictures: ['/0', '/1']);
    await editor.shelf.keepWashi(made);
    editor.roll = 'own_1';
    expect(editor.left('own_1'), 2000);
    drag(editor, const Offset(10, 20), const Offset(110, 20));
    editor
      ..use(() => editor.tool = Tool.frames)
      ..use(() => editor.boxing = true);
    drag(editor, const Offset(20, 40), const Offset(120, 180));
    await editor.keepLayout('Resep');
    await editor.save();

    final again = await open();
    expect(ownWashi['own_1']!.pictures, ['/0', '/1']);
    expect(again.left('own_1'), closeTo(1900, 1));
    final layout = again.shelf.layouts.single;
    expect(layout.name, 'Resep');
    // On a smaller page it's smaller, and all of it fits.
    for (final size in BookSize.values) {
      for (final thing in layout.on(size.page)) {
        expect(thing.locked, isTrue);
        expect((Offset.zero & size.page).expandToInclude(thing.bounds), Offset.zero & size.page);
      }
    }
    await again.layOutOwn(layout, count: 2);
    expect(again.pageCount, 3);
    expect(again.things, hasLength(2));
  });

  test('paper of any kind is few strokes for the graphics chip', () {
    // A thousand dots one by one, 24 times for the stages of a page, froze a phone.
    for (final ruling in Ruling.values) {
      final canvas = _Counting();
      paintPaper(canvas, BookSize.a5.page, Paper(ruling: ruling), (_) => null);
      expect(canvas.calls, lessThan(120), reason: ruling.name);
    }
  });

  test('a box of words is made another size by its sides, and the words run on in it', () async {
    final editor = await open();
    editor
      ..use(() => editor.tool = Tool.words)
      ..beginWords(const Offset(20, 60))
      ..type('Hujan sejak subuh dan kopi pertama')
      ..endWords();
    Words now() => editor.things.single as Words;
    final before = now();
    double left(Words one) => one.bounds.left;
    expect(before.fitted, isTrue);
    expect(editor.sides, hasLength(4));

    // The right one, to the left: narrower and higher, with the letters as they were.
    drag(editor, editor.sides[1], editor.sides[1] - Offset(before.size.width / 2, 0));
    final narrow = now();
    expect(narrow.size.width, closeTo(before.size.width / 2, 0.5));
    expect(narrow.size.height, greaterThan(before.size.height * 1.5));
    expect(left(narrow), closeTo(left(before), 0.01));
    expect(narrow.bounds.top, closeTo(before.bounds.top, 0.01));
    expect((narrow.pose.scale, narrow.style.size), (1, before.style.size));
    expect(narrow.fitted, isFalse);
    expect(editor.stretched, isTrue);

    // One tap back for all of it. Then the left one: what's across from it stays.
    editor.undo();
    expect(now().size, before.size);
    editor.choose([now()]);
    drag(editor, editor.sides[3], editor.sides[3] + const Offset(20, 0));
    expect(now().bounds.right, closeTo(before.bounds.right, 0.01));
    expect(left(now()), closeTo(left(before) + 20, 0.5));
    expect(now().bounds.top, closeTo(before.bounds.top, 0.01));

    // No narrower than its longest word, and wide again it's one row again.
    drag(editor, editor.sides[1], editor.sides[1] - const Offset(300, 0));
    expect(now().size.width, closeTo(narrowest(before.text, before.style), 0.01));
    expect(now().size.width, greaterThan(5));
    drag(editor, editor.sides[1], editor.sides[1] + const Offset(130, 0));
    expect(now().size.height, closeTo(before.size.height, 0.01));

    // Lower than the words it can't be; higher it can, and stays while there's room.
    drag(editor, editor.sides[2], editor.sides[2] - const Offset(0, 30));
    expect(now().size.height, closeTo(before.size.height, 0.01));
    drag(editor, editor.sides[2], editor.sides[2] + const Offset(0, 40));
    final high = now();
    expect(high.size.height, closeTo(before.size.height + 40, 0.5));
    expect(high.bounds.top, closeTo(before.bounds.top, 0.01));
    drag(editor, editor.sides[1], editor.sides[1] - const Offset(60, 0));
    expect(now().size.height, closeTo(high.size.height, 0.01));
    drag(editor, editor.sides[0], editor.sides[0] + const Offset(0, 10));
    expect(now().size.height, closeTo(high.size.height - 10, 0.5));
    expect(now().bounds.bottom, closeTo(high.bounds.bottom, 0.5));

    // Written on, it's as wide as it was made, also when it's opened again.
    final width = now().size.width;
    editor
      ..editWords(now())
      ..type('${before.text}, lalu menulis lagi sampai sore tanpa berhenti')
      ..endWords();
    expect(now().size.width, width);
    expect((Thing.fromJson(now().toJson())! as Words).fitted, isFalse);

    // Turned and larger, a side still moves as the finger does.
    editor.use(
      () =>
          editor.things = [now().posed(const Pose(Offset(74, 105), turn: math.pi / 2, scale: 1.5))],
    );
    final turned = now();
    editor.choose([turned]);
    drag(editor, editor.sides[1], editor.sides[1] + const Offset(0, 15));
    expect(now().bounds.bottom, closeTo(turned.bounds.bottom + 15, 0.5));
    expect(now().bounds.top, closeTo(turned.bounds.top, 0.5));
    expect(now().size.width, closeTo(turned.size.width + 10, 0.5));

    // Held in place, there's nothing to take it by.
    editor.use(() => editor.things = [for (final one in editor.things) one.marked(locked: true)]);
    editor.choose(editor.things);
    expect(editor.single, isNotNull);
    expect(editor.sides, isEmpty);
  });

  test('words keep how they look', () async {
    final editor = await open();
    editor
      ..use(() => editor.tool = Tool.words)
      ..beginWords(const Offset(30, 40))
      ..type('Hujan')
      ..endWords();
    final before = (editor.things.single as Words).size;
    editor.styleWords(
      (style) => style.copyWith(
        italic: true,
        underline: true,
        strike: true,
        spacing: 0.12,
        rows: 1.6,
        opacity: 0.7,
        edge: 0.07,
        edgeColor: const Color(0xFFD9574A),
        shadow: Shade.glow,
        shadowColor: const Color(0xFF4F7FA8),
        back: Backing.marker,
        backColor: const Color(0xFFF7CFDC),
      ),
    );
    final words = editor.things.single as Words;
    expect(words.size.width, greaterThan(before.width));
    expect(words.size.height, greaterThan(before.height));
    final read = Thing.fromJson(words.toJson())! as Words;
    expect(read.style.toJson(), words.style.toJson());
    // One tap back for all of it.
    editor.undo();
    expect((editor.things.single as Words).style.edge, 0);
  });

  /// Planks: grain, knots, and light from the left that leaves the right in the dark.
  Future<ui.Image> planks() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(const Color(0xFFA9754A), BlendMode.src);
    final dice = math.Random(3);
    for (var i = 0; i < 260; i++) {
      final y = dice.nextDouble() * 800;
      canvas.drawLine(
        Offset(0, y),
        Offset(600, y + dice.nextDouble() * 30 - 15),
        Paint()
          ..color = Color.lerp(
            const Color(0xFF5A351B),
            const Color(0xFFD9A877),
            dice.nextDouble(),
          )!.withValues(alpha: 0.5)
          ..strokeWidth = 1 + dice.nextDouble() * 3,
      );
    }
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 600, 800),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(600, 0), const [
          Color(0x00000000),
          Color(0xB0000000),
        ]),
    );
    return recorder.endRecording().toImage(600, 800);
  }

  test('light over a photo is evened out, its grain stays', () async {
    final photo = await planks();
    final before = (await photo.toByteData())!.buffer.asUint8List();
    final after = evened((pixels: before, width: 600, height: 800)).pixels;
    double mean(Uint8List pixels, int from) {
      var sum = 0.0;
      for (var y = 0; y < 800; y++) {
        for (var x = from; x < from + 60; x++) {
          sum += pixels[(y * 600 + x) * 4];
        }
      }
      return sum / 48000;
    }

    double grain(Uint8List pixels) {
      var sum = 0.0;
      for (var y = 1; y < 800; y++) {
        sum += (pixels[(y * 600 + 90) * 4] - pixels[((y - 1) * 600 + 90) * 4]).abs();
      }
      return sum / 799;
    }

    final dark = mean(before, 20) - mean(before, 520);
    expect(dark, greaterThan(60));
    expect(mean(after, 20) - mean(after, 520), lessThan(dark * 0.4));
    expect(grain(after), greaterThan(grain(before) * 0.8));
  });

  test('a part of a photo fills the page and stays within the photo', () {
    for (final size in BookSize.values) {
      for (final middle in const [Offset(-3, 9), Offset(0.5, 0.5), Offset(1, 0)]) {
        final part = paperPart(const Size(1300, 900), size.page, zoom: 2, middle: middle);
        expect(part.width / part.height, closeTo(size.width / size.height, 0.001));
        expect(part.left >= 0 && part.top >= 0, isTrue);
        expect(part.right <= 1300.01 && part.bottom <= 900.01, isTrue);
      }
    }
  });

  test('any photo fills any page, however the sums come out', () {
    for (final size in BookSize.values) {
      for (var short = 480.0; short <= 1300; short++) {
        for (final photo in [
          Size(1300, short),
          Size(short, 1300),
          Size(1300, 1300 * short / 480),
        ]) {
          for (final zoom in const [1.0, 1.7, 4.0]) {
            final part = paperPart(photo, size.page, zoom: zoom);
            expect(part.left >= 0 && part.top >= 0, isTrue);
            expect(part.right <= photo.width + 0.01, isTrue);
            expect(part.bottom <= photo.height + 0.01, isTrue);
          }
        }
      }
    }
  });

  test('paper from a photo is kept, and shows on the page', () async {
    final editor = await open();
    final made = await paperOf(await planks());
    final png = (await made.image.toByteData(format: ui.ImageByteFormat.png))!;
    await editor.shelf.keepPaper(
      PhotoPaper(id: 'paper_1', average: made.average, strength: 1),
      png: png.buffer.asUint8List(),
    );
    editor.usePaper(editor.paper.withPhoto('paper_1'));
    await editor.save();

    final again = await open();
    expect(again.paper.photo, 'paper_1');
    expect(again.paper.look, made.average);
    for (var i = 0; i < 100 && again.picture('paper_1') == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final recorder = ui.PictureRecorder();
    PagePainter(again, 2).paint(Canvas(recorder)..scale(2), const Size(360, 440));
    final image = await recorder.endRecording().toImage(720, 880);
    final dots = (await image.toByteData())!;
    // The middle of the page is wood.
    expect(dots.getUint8((440 * 720 + 360) * 4 + 2), lessThan(140));
    // A plain colour takes its place.
    again.usePaper(again.paper.withColor(const Color(0xFFDFE8D6)));
    expect(again.paper.photo, isNull);
    again.undo();
    expect(again.paper.photo, 'paper_1');
  });

  test('a whole photo keeps its place in another look, and its part', () async {
    final editor = await open(tool: null);
    final picture = (await planks());
    final png = (await picture.toByteData(format: ui.ImageByteFormat.png))!;
    final id = await editor.shelf.addPhoto(png.buffer.asUint8List());
    final read = (await editor.pictureOf(id))!;
    expect(read.width, lessThanOrEqualTo(1400));
    editor.addPhoto(id, read.height / read.width);
    final first = editor.single! as Photo;
    expect(editor.tool, Tool.stickers);
    expect(first.inner.height / first.inner.width, closeTo(read.height / read.width, 0.001));
    final middle = first.pose.outside(first.inner.center);
    for (final look in PhotoLook.values) {
      editor.dressPhoto(look: look);
      final now = editor.single! as Photo;
      expect((now.pose.outside(now.inner.center) - middle).distance, lessThan(0.001));
      expect(now.inner.width, closeTo(first.inner.width, 0.001));
    }
    editor
      ..dressPhoto(look: PhotoLook.polaroid)
      ..dressPhoto(part: const Rect.fromLTRB(0.25, 0, 0.75, 0.5), ratio: 1);
    await editor.save();
    final again = await open(tool: null);
    final kept = again.things.single as Photo;
    expect(kept.look, PhotoLook.polaroid);
    expect(kept.part, const Rect.fromLTRB(0.25, 0, 0.75, 0.5));
    expect(kept.inner.width, closeTo(kept.inner.height, 0.02));
    expect(again.picture(id), isNotNull, reason: 'there from the start');
    // A tap finds it, and brings the right drawer.
    tap(again, kept.pose.at);
    expect(again.single, isA<Photo>());
    expect(again.tool, Tool.stickers);
    // On another page it doesn't take up memory any more, and comes back with its own.
    await again.turn(1);
    expect(again.things, isEmpty);
    await again.turn(-1);
    expect(again.things.single, isA<Photo>());
    expect(again.picture(id), isNotNull);
  });

  test('stickers and washi keep their hashtags apart', () async {
    final editor = await open();
    await editor.shelf.tag('/0', '#Kucing Lucu');
    await editor.shelf.tag('washi:/0', 'biru');
    await editor.shelf.tag('washi:/0', 'pastel');
    await editor.shelf.tag('washi:/0', 'pastel');
    await editor.shelf.tag('/1', '  ');
    final again = await open();
    expect(again.shelf.tags, {
      '/0': {'kucinglucu'},
      'washi:/0': {'biru'},
    });
  });

  /// Paper with a shadow over it, and on it a red ring with a blue bar inside.
  Uint8List stamped(int side) {
    final out = Uint8List(side * side * 4);
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final light = 1 - 0.55 * x / side;
        final far = (Offset(x + 0.5, y + 0.5) - Offset(side / 2, side / 2)).distance;
        final ring = far > side * 0.27 && far < side * 0.31;
        final bar = (y - side / 2).abs() < side * 0.05 && (x - side / 2).abs() < side * 0.2;
        final [r, g, b] = ring
            ? [205, 60, 50]
            : bar
            ? [50, 70, 170]
            : [236, 230, 218];
        out.setAll((y * side + x) * 4, [
          (r * light).round(),
          (g * light).round(),
          (b * light).round(),
          255,
        ]);
      }
    }
    return out;
  }

  test('ink is told from paper, in any colour and with a shadow over it', () {
    const side = 300;
    final ink = inkOn((pixels: stamped(side), width: side, height: side));
    int at(double x, double y) => ink[((y * side).round() * side + (x * side).round()) * 4 + 3];
    // Paper, light and dark.
    for (final (x, y) in const [(0.05, 0.1), (0.95, 0.9), (0.5, 0.35), (0.97, 0.5)]) {
      expect(at(x, y), lessThan(40));
    }
    // The ring left and right, and the bar.
    for (final (x, y) in const [(0.21, 0.5), (0.79, 0.5), (0.5, 0.21), (0.5, 0.5)]) {
      expect(at(x, y), greaterThan(140));
    }
    final part = inkedPart(ink, side, side)!;
    expect(part.left, closeTo(side * 0.19, 3));
    expect(part.bottom, closeTo(side * 0.81, 3));
    expect(inkedPart(Uint8List(side * side * 4), side, side), isNull);
  });

  /// A coin: round, with a ring and a star raised on it, lit from the left.
  void coin(Canvas canvas, double side) {
    final middle = Offset(side / 2, side / 2);
    canvas.drawCircle(
      middle,
      side * 0.46,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(side, 0), const [
          Color(0xFFD8D4CC),
          Color(0xFFA39E94),
        ]),
    );
    final raised = Paint()
      ..color = const Color(0xFF6E6960)
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.018;
    final star = Path()
      ..addPolygon([
        for (var i = 0; i < 10; i++)
          middle +
              Offset.fromDirection(i * math.pi / 5 - math.pi / 2, side * (i.isEven ? 0.26 : 0.11)),
      ], true);
    canvas
      ..drawCircle(middle, side * 0.38, raised)
      ..drawPath(star, raised);
  }

  test('a coin becomes a round stamp, with what is on it', () async {
    const side = 400;
    final recorder = ui.PictureRecorder();
    coin(Canvas(recorder), side.toDouble());
    final image = recorder.endRecording().toImageSync(side, side);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    final ink = inkOf((pixels: data!.buffer.asUint8List(), width: side, height: side));
    int at(double x, double y) => ink[((y * side).round() * side + (x * side).round()) * 4 + 3];
    for (final (x, y) in const [(0.05, 0.05), (0.95, 0.05), (0.05, 0.95), (0.95, 0.95)]) {
      expect(at(x, y), 0, reason: 'nothing around it');
    }
    // Its edge, all around.
    for (var i = 0; i < 24; i++) {
      final spot = const Offset(0.5, 0.5) + Offset.fromDirection(i * math.pi / 12, 0.453);
      expect(at(spot.dx, spot.dy), 255);
    }
    // The ring on it has more ink than the metal beside it, on the light and on the dark side.
    for (final x in const [0.12, 0.88]) {
      expect(at(x, 0.5), greaterThan(at(x < 0.5 ? 0.2 : 0.8, 0.5) + 60));
    }
  });

  test('colours are read from their code, and kept the newest first', () async {
    expect(colourOf('#c0ffee'), const Color(0xFFC0FFEE));
    expect(colourOf('FA3'), const Color(0xFFFFAA33));
    expect(colourOf('12'), isNull);
    expect(codeOf(const Color(0xFF00102A)), '00102A');
    final editor = await open();
    ownColours
      ..add(const Color(0xFF112233))
      ..add(const Color(0xFF445566))
      ..add(const Color(0xFF112233));
    await editor.shelf.save();
    ownColours.value = const [];
    await open();
    expect(ownColours.value, const [Color(0xFF112233), Color(0xFF445566)]);
    ownColours.value = const [];
  });

  test('a stamp of ones own is kept, and stamped in any colour', () async {
    final editor = await open(tool: Tool.pens);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 80, 80), Paint());
    final square = recorder.endRecording().toImageSync(80, 80);
    final png = (await square.toByteData(format: ui.ImageByteFormat.png))!;
    final id = await editor.shelf.addStamp(png.buffer.asUint8List());
    editor
      ..use(
        () => editor
          ..nib = Nib.stamp
          ..stamp = id,
      )
      ..inkColour(const Color(0xFFD9574A));
    tap(editor, const Offset(74, 105));
    await editor.save();

    final again = await open(tool: null);
    expect(again.shelf.stamps, [id]);
    expect(again.picture(id), isNotNull, reason: 'read with the page');
    final paper = ui.PictureRecorder();
    PagePainter(again, 2).paint(Canvas(paper)..scale(2), const Size(360, 440));
    final image = await paper.endRecording().toImage(720, 880);
    final dots = (await image.toByteData())!;
    final spot = again.toScreen(const Offset(74, 105)) * 2;
    var red = 0;
    for (var y = -10; y < 10; y++) {
      for (var x = -10; x < 10; x++) {
        final at = ((spot.dy.round() + y) * 720 + spot.dx.round() + x) * 4;
        if (dots.getUint8(at) > dots.getUint8(at + 2) + 60) red++;
      }
    }
    expect(red, greaterThan(200));
    await again.shelf.dropStamp(id);
    expect(again.shelf.stamps, isEmpty);
    expect(again.shelf.stickerFile(id).existsSync(), isTrue, reason: 'for the page it is on');
  });

  test('scissors go once around all there is', () async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawCircle(const Offset(150, 150), 100, Paint())
      ..drawRect(const Rect.fromLTWH(290, 290, 6, 6), Paint());
    final picture = recorder.endRecording().toImageSync(300, 300);
    final loops = await outlinesOf(picture);
    expect(loops, hasLength(1), reason: 'no crumbs');
    for (final point in loops.single) {
      expect((point - const Offset(150, 150)).distance, closeTo(100, 5));
    }
    expect((loops.single.first - loops.single.last).distance, lessThan(1));
    expect(lengthOf(loops.single), closeTo(2 * math.pi * 100, 40));
  });

  test('stamps stand each on their own, dabs of a sponge belong together', () async {
    final editor = await open(tool: Tool.pens);
    editor.use(() => editor.nib = Nib.sponge);
    for (var i = 0; i < 3; i++) {
      tap(editor, Offset(40 + i * 5, 50));
    }
    expect((editor.things.single as Ink).strokes, hasLength(3));

    editor
      ..use(() => editor.nib = Nib.stamp)
      ..stamp = 'bar';
    // It's where the finger lets go.
    drag(editor, const Offset(40, 100), const Offset(70, 120));
    expect(editor.things, hasLength(2));
    // It has its box at once: the next touches size it, move it and let it go.
    final placed = editor.single! as Ink;
    final corner = placed.corners[2];
    drag(editor, corner, corner + (corner - placed.pose.at));
    expect(editor.things, hasLength(2));
    expect((editor.single! as Ink).pose.scale, closeTo(2, 0.05));
    editor.undo();
    tap(editor, const Offset(20, 200));
    expect(editor.things, hasLength(2));
    expect(editor.chosen, isEmpty);
    expect(editor.tool, Tool.hand);
    editor.take(Tool.pens);
    tap(editor, const Offset(75, 122));
    editor
      ..use(() => editor.stamp = allStickers[3])
      ..inkColour(const Color(0xFF112233));
    tap(editor, const Offset(30, 170));
    expect(editor.things, hasLength(4));
    // Another colour is for the one just stamped too.
    editor.inkColour(const Color(0xFF445566));
    expect((editor.single! as Ink).strokes.single.color, const Color(0xFF445566));
    expect((editor.things[2] as Ink).strokes.single.color, isNot(const Color(0xFF445566)));
    final first = editor.things[1] as Ink;
    expect((first.bounds.center - const Offset(70, 120)).distance, lessThan(0.1));
    expect(first.strokes.single.print, 'bar:${stampedDay(DateTime.now())}');
    await editor.save();
    final again = await open();
    // The day stays the one it was stamped on.
    expect((again.things[1] as Ink).strokes.single.print, first.strokes.single.print);
    expect((again.things[3] as Ink).strokes.single.print, allStickers[3]);
  });

  test('shapes are drawn by hand, made neat, and go from one colour to another', () async {
    final editor = await open(tool: Tool.frames);
    void draw(List<Offset> loop) {
      final id = ++finger;
      editor.use(() => editor.shaping = true);
      editor.down(id, editor.toScreen(loop.first), clock, PointerDeviceKind.touch, 1);
      for (final point in loop.skip(1)) {
        editor.move(id, editor.toScreen(point), 1);
      }
      editor.up(id, editor.toScreen(loop.last), clock + const Duration(seconds: 1));
    }

    final dice = math.Random(4);
    List<Offset> around(List<Offset> corners) => [
      for (var i = 0; i < corners.length; i++)
        for (var t = 0.0; t < 1; t += 0.08)
          Offset.lerp(corners[i], corners[(i + 1) % corners.length], t)! +
              Offset(dice.nextDouble() - 0.5, dice.nextDouble() - 0.5),
    ];
    final hill = around(const [Offset(30, 90), Offset(60, 40), Offset(100, 95)]);
    draw(hill);
    final frame = editor.things.single as Frame;
    expect(frame.bounds.center.dx, closeTo(65, 2));
    expect(frame.drawn, hasLength(72));
    // Chosen at once, and the next finger doesn't draw another one.
    expect((editor.chosen.single, editor.shaping), (frame.id, false));
    // It's taken by what it is, not by the box around it.
    expect(editor.under(const Offset(62, 80)), isNotEmpty);
    expect(editor.under(const Offset(36, 48)), isEmpty);

    editor.blendTo((to: const Color(0xFF8FC3D0), lean: Lean.slant));
    await editor.save();
    final again = await open();
    final read = again.things.single as Frame;
    expect(read.blend, (to: const Color(0xFF8FC3D0), lean: Lean.slant));
    expect(read.drawn, hasLength(72));
    expect((read.drawn!.first - frame.drawn!.first).distance, lessThan(0.02));
    editor.blendTo(null);
    expect((editor.things.single as Frame).blend, isNull);
    // Too small is a slip of the finger.
    draw(const [Offset(120, 150), Offset(121, 151), Offset(121, 150)]);
    expect(editor.things, hasLength(1));

    // Neat: three sides, a box, a circle.
    expect(neatLoop(hill), hasLength(3));
    final box = neatLoop(
      around(const [Offset(20, 20), Offset(70, 21), Offset(71, 60), Offset(19, 59)]),
    );
    expect(box, hasLength(4));
    expect(box[0].dy, box[1].dy);
    final circle = neatLoop([
      for (var i = 0; i < 40; i++)
        const Offset(60, 60) + Offset.fromDirection(i * math.pi / 20, 20 + dice.nextDouble()),
    ]);
    expect(circle, hasLength(72));
    for (final point in circle) {
      expect((point - const Offset(60, 60)).distance, closeTo(20.5, 1));
    }
  });

  test('the page kept as a picture is the page itself', () async {
    final editor = await open();
    Future<List<int>> seen({required bool fresh}) async {
      if (fresh) PagePainter.forget(editor);
      final recorder = ui.PictureRecorder();
      PagePainter(editor, 2).paint(Canvas(recorder)..scale(2), const Size(360, 440));
      final image = await recorder.endRecording().toImage(720, 880);
      return (await image.toByteData())!.buffer.asUint8List();
    }

    Future<void> same(String what) async {
      final kept = await seen(fresh: false);
      final anew = await seen(fresh: true);
      // Along the edge of the part that's painted again a dot can come out a shade otherwise.
      var (off, most) = (0, 0);
      for (var i = 0; i < kept.length; i++) {
        final by = (kept[i] - anew[i]).abs();
        if (by > 4) off++;
        most = math.max(most, by);
      }
      expect(off, lessThan(120), reason: what);
      expect(most, lessThan(64), reason: what);
    }

    await seen(fresh: true);
    drag(editor, const Offset(10, 20), const Offset(110, 24));
    await same('a strip more');
    editor.use(() => editor.tool = Tool.pens);
    for (final nib in Nib.values.where((nib) => nib != Nib.rule)) {
      editor.nib = nib;
      drag(editor, const Offset(20, 60), const Offset(90, 90));
      drag(editor, const Offset(20, 80), const Offset(90, 70));
      await same('$nib');
    }
    editor
      ..undo()
      ..addFrame(FrameForm.stamp);
    await same('one back, and a shape');
    editor.toBack();
    await same('to the back');
    // One of many is moved, held up, made smaller, taken off: only its part is painted again.
    editor.take(Tool.stickers);
    for (var i = 0; i < 12; i++) {
      editor.addSticker(motifStickers.keys.elementAt(i), 1);
    }
    await same('stickers');
    final many = editor.things.length;
    final one = editor.things[many - 6];
    editor.choose([one]);
    await seen(fresh: false);
    final id = ++finger;
    final from = one.bounds.center;
    editor
      ..down(id, editor.toScreen(from), clock, PointerDeviceKind.touch, 1)
      ..move(id, editor.toScreen(from + const Offset(8, 9)), 1);
    expect(editor.lifting, isTrue);
    await same('held up');
    editor
      ..move(id, editor.toScreen(const Offset(125, 190)), 1)
      ..up(id, editor.toScreen(const Offset(125, 190)), clock);
    await seen(fresh: false);
    expect(lastPainted, contains('part of '));
    expect(int.parse(lastPainted.split(' ').last), lessThan(many));
    await same('put down');
    editor.toBack();
    await same('one of many to the back');
    editor.remove();
    await same('taken off');
    editor.undo();
    await same('and back');
    editor.colour(const Color(0xFF336699));
    await same('colour');
    // From nearby.
    final (a, b) = (++finger, ++finger);
    editor
      ..use(() {})
      ..down(a, const Offset(100, 200), clock, PointerDeviceKind.touch, 1)
      ..down(b, const Offset(200, 200), clock, PointerDeviceKind.touch, 1)
      ..move(b, const Offset(320, 200), 1)
      ..up(b, const Offset(320, 200), clock)
      ..up(a, const Offset(100, 200), clock);
    expect(editor.zoomed, isTrue);
    await same('from nearby');
    drag(editor, const Offset(40, 80), const Offset(90, 85));
    await same('a line from nearby');
  });

  test('a page from a newer version keeps what this one knows', () async {
    expect(Thing.fromJson({'kind': 'hologram', 'id': 'x'}), isNull);
    final leaf = Leaf.fromJson({
      'things': [
        {'kind': 'hologram', 'id': 'x'},
      ],
    });
    expect(leaf.things, isEmpty);
  });

  testWidgets('the page and its drawers', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
    final shot = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> save(String name) async {
      if (_shots.isEmpty) return;
      await tester.runAsync(() async {
        final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await page.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(false)],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(theme: AppTheme.light(), home: const CanvasPage()),
        ),
      ),
    );
    await settle();
    Future<void> pull(Offset from, List<Offset> to) async {
      final gesture = await tester.startGesture(from);
      for (final point in to) {
        await gesture.moveTo(point);
      }
      await gesture.up();
      await tester.pump();
    }

    Future<void> take(String pen) async {
      final any = find.byWidgetPredicate((one) => '${one.runtimeType}' == '_PenPick');
      // How it's set is in place of the pens.
      if (any.evaluate().isEmpty) {
        await tester.tap(find.bySemanticsLabel('Done'));
        await tester.pump();
      }
      await tester.drag(any.at(1), const Offset(900, 0));
      await tester.pumpAndSettle();
      for (var i = 0; i < 12 && find.text(pen).evaluate().isEmpty; i++) {
        await tester.drag(any.at(1), const Offset(-90, 0));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text(pen));
      await tester.pumpAndSettle();
      await tester.tap(find.text(pen));
      await tester.pump();
    }

    // While something is chosen, what can be done with it is in place of the tools.
    Future<void> tool(String name) async {
      final done = find.bySemanticsLabel('Done');
      if (find.text(name).evaluate().isEmpty) {
        await tester.tap(done.last);
        await tester.pump();
      }
      await tester.tap(find.text(name));
    }

    List<Offset> way(Offset from, Offset to) => [
      for (var i = 1; i <= 12; i++) Offset.lerp(from, to, i / 12)!,
    ];
    // A busy computer takes longer to open the page.
    for (var i = 0; i < 100 && find.text('Washi').evaluate().isEmpty; i++) {
      await settle();
    }
    await save('h1');
    await tool('Washi');
    await tester.pump();
    await pull(const Offset(60, 110), way(const Offset(60, 110), const Offset(250, 112)));
    await tester.tap(find.text('Adjust'));
    await tester.pump();
    await tester.tap(find.text('Bends'));
    await save('a0');
    await tester.pump();
    await pull(const Offset(70, 180), [
      for (var i = 0; i < 40; i++) Offset(70 + i * 5, 180 + 30 * (i < 20 ? i / 20 : 2 - i / 20)),
    ]);
    await save('a1');
    // The strip just laid: one end like a ribbon, the other straight.
    expect(find.text('Both ends'), findsNothing); // it's away while a strip is pulled
    await tester.tapAt(const Offset(110, 190));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Cut the ends'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last end'));
    await tester.pump();
    await tester.ensureVisible(find.bySemanticsLabel('Like a ribbon'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Like a ribbon'));
    await tester.pump();
    await tester.tap(find.text('First end'));
    await tester.pump();
    await tester.drag(find.bySemanticsLabel('Like a ribbon'), const Offset(400, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Straight'));
    await tester.pump();
    await save('w1');
    await tester.tap(find.bySemanticsLabel('Done'));
    await tester.pumpAndSettle();
    await tool('Stickers');
    await settle();
    await save('a2');
    // Past the three ways to make one.
    await tester.drag(find.bySemanticsLabel('Sticker').first, const Offset(-200, 0));
    await settle();
    await tester.tap(find.bySemanticsLabel('Sticker').at(2));
    await settle();
    await tool('Pens');
    await tester.pump();
    await take('Paint');
    await pull(const Offset(90, 300), way(const Offset(90, 300), const Offset(270, 305)));
    await take('Pencil');
    await pull(const Offset(90, 350), way(const Offset(90, 350), const Offset(270, 380)));
    await take('Marker');
    await pull(const Offset(90, 400), way(const Offset(90, 400), const Offset(270, 402)));
    await save('a3');
    await tool('Text');
    await tester.pump();
    await tester.tap(find.text('Write'));
    await settle();
    await tester.enterText(find.byType(TextField), 'Minggu pagi\nhujan');
    await tester.pump();
    await save('a4');
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await settle();
    await save('a5');
    await tester.tap(find.text('Adjust'));
    await tester.pump();
    await tester.tap(find.text('Outline'));
    await tester.pump();
    await tester.tap(find.text('Medium'));
    await tester.pump();
    await tester.tap(find.text('Shadow'));
    await tester.pump();
    await tester.tap(find.text('Hard'));
    await tester.pump();
    await tester.tap(find.text('Behind'));
    await tester.pump();
    await tester.tap(find.text('Marker'));
    await tester.pumpAndSettle();
    await save('e1');
    await tester.tap(find.bySemanticsLabel('Done'));
    await tester.pumpAndSettle();
    await tool('Shapes');
    await tester.pump();
    await tester.ensureVisible(find.text('Heart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heart'));
    await settle();
    await tester.tap(find.text('Adjust'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Blend aslant'));
    await tester.pumpAndSettle();
    await save('g1');
    await tester.tap(find.bySemanticsLabel('Done'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Heart'), const Offset(900, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draw'));
    await tester.pump();
    final loop = [
      for (var i = 0; i <= 40; i++)
        const Offset(110, 480) +
            Offset.fromDirection(i * math.pi / 20, 45 + 14 * math.sin(i * math.pi / 20 * 5)),
    ];
    await pull(loop.first, loop.sublist(1));
    await settle();
    await save('g2');
    await save('a6');
    await tester.tap(find.byTooltip('Paper and layouts'));
    await settle();
    await save('a7');
    await tester.drag(find.text('Dots and lines'), const Offset(0, -250));
    await settle();
    await tester.ensureVisible(find.text('Week'));
    await tester.pump();
    await tester.tap(find.text('Week'));
    await settle();
    // Every file written is a wait of its own.
    for (var i = 0; i < 20 && find.text('2/2').evaluate().isEmpty; i++) {
      await settle();
    }
    await save('a8');
    await tester.tap(find.text('2/2'));
    await settle();
    await save('a9');
    await tester.tapAt(const Offset(180, 20));
    await settle();
    await tester.tap(find.byTooltip('Add a page'));
    await settle();
    await tester.tap(find.text('Private'));
    await settle();
    for (var i = 0; i < 20 && find.text('3/3').evaluate().isEmpty; i++) {
      await settle();
    }
    await tool('Pens');
    await tester.pump();
    const pens = [
      'Pencil',
      'Pen',
      'Fountain',
      'Brush',
      'Paint',
      'Marker',
      'Crayon',
      'Dashes',
      'Neon',
      'Blurry',
      '3D',
    ];
    for (final (index, pen) in pens.indexed) {
      await take(pen);
      final y = 90.0 + index * 36;
      final wave = [
        for (var i = 0; i <= 60; i++) Offset(60 + i * 3.8, y + 11 * math.sin(i / 60 * 12.6)),
      ];
      await pull(wave.first, wave.sublist(1));
      if (index == 2) await save('b1');
    }
    await save('b2');
    // Ink dabbed on, and stamps.
    await tester.tap(find.byTooltip('Add a page'));
    await settle();
    await tester.tap(find.text('Private'));
    await settle();
    for (var i = 0; i < 20 && find.text('4/4').evaluate().isEmpty; i++) {
      await settle();
    }
    await tool('Pens');
    await tester.pump();
    await take('Sponge');
    for (final at in const [Offset(80, 160), Offset(95, 170), Offset(84, 180), Offset(110, 158)]) {
      await pull(at, [at + const Offset(1, 0)]);
    }
    await pull(const Offset(180, 160), way(const Offset(180, 160), const Offset(320, 200)));
    await take('Ink stamp');
    await save('s1');
    await pull(const Offset(80, 290), const [Offset(82, 292)]);
    await take('Ink stamp');
    await tester.tap(find.bySemanticsLabel('Date stamp').at(1));
    await tester.pump();
    await pull(const Offset(180, 290), const [Offset(182, 292)]);
    for (final (index, x) in const [(0, 280.0), (2, 90.0), (5, 190.0), (8, 290.0)]) {
      await take('Ink stamp');
      if (find.bySemanticsLabel('Date stamp').evaluate().isEmpty) await take('Ink stamp');
      final stamp = find.bySemanticsLabel('Ink stamp').at(index % 2);
      await tester.ensureVisible(stamp);
      await tester.pumpAndSettle();
      await tester.tap(stamp);
      await tester.pump();
      final y = index == 0 ? 290.0 : 400.0;
      await pull(Offset(x, y), [Offset(x + 1, y)]);
    }
    await save('s2');
    // A colour of one's own: for the stamp just made, and in front from then on.
    await tester.tap(find.text('Adjust'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Mix a colour'));
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getTopLeft(find.byKey(const Key('colour-square'))) + const Offset(250, 40),
    );
    await tester.tapAt(
      tester.getTopLeft(find.byKey(const Key('colour-hue'))) + const Offset(240, 16),
    );
    await tester.pump();
    await save('p1');
    await tester.tap(find.byTooltip('Use this colour'));
    await tester.pumpAndSettle();
    await save('p2');
    final mixed = ownColours.value.single;
    final screen = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    final stamped = (screen.editorForTest as CanvasEditor).single! as Ink;
    expect(stamped.strokes.single.color, mixed);
    // Hundreds of them: by kind, behind the first ten.
    await take('Ink stamp');
    await save('s3');
    await tester.drag(find.bySemanticsLabel('Ink stamp').at(0), const Offset(-1200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See more').hitTestable());
    await settle();
    await save('s4');
    await tester.tap(find.text('Botanical').first);
    await settle();
    await tester.tap(find.bySemanticsLabel('Ink stamp').hitTestable().first);
    await settle();
    await save('s5');

    // Two stamps of one's own are free; then it's told what PRO adds, before any photo is taken.
    final state = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    final mine = (state.editorForTest as CanvasEditor).shelf;
    mine.stamps.addAll(['stamp_a', 'stamp_b']);
    await take('Ink stamp');
    if (find.text('Make').evaluate().isEmpty) await take('Ink stamp');
    await tester.drag(find.bySemanticsLabel('Ink stamp').at(0), const Offset(1200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make'));
    await settle();
    expect(find.text('You made your 2 stamps'), findsOneWidget);
    await save('s6');
    await tester.tapAt(const Offset(180, 20));
    await settle();
    mine.stamps.clear();

    // All there is, behind the first ten.
    await tool('Shapes');
    await tester.pump();
    await tester.drag(find.text('Draw'), const Offset(-1200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See more'));
    await settle();
    await save('d1');
    await tester.tap(find.text('Leaf'));
    await settle();
    await tool('Stickers');
    await tester.pump();
    await tester.drag(find.bySemanticsLabel('Sticker').first, const Offset(-1500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See more'));
    await settle();
    await save('d2');
    // One gets a hashtag, and is found by it.
    await tester.longPress(find.bySemanticsLabel('Sticker').hitTestable().at(1));
    await settle();
    await tester.enterText(find.byType(TextField), 'Kucing');
    await tester.tap(find.byTooltip('Add'));
    await tester.pump();
    await save('d6');
    await tester.tap(find.text('Done').last);
    await settle();
    await tester.tap(find.text('#kucing'));
    await settle();
    await save('d7');
    expect(find.bySemanticsLabel('Sticker').hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(180, 20));
    await settle();

    // A whole photo, and the looks it can have.
    final canvas = tester.state(find.byType(CanvasPage)) as dynamic;
    await tester.runAsync(() async {
      // ignore: avoid_dynamic_calls
      final editor = canvas.editorForTest as CanvasEditor;
      final png = (await (await planks()).toByteData(format: ui.ImageByteFormat.png))!;
      final id = await editor.shelf.addPhoto(png.buffer.asUint8List());
      final photo = (await editor.pictureOf(id))!;
      editor.addPhoto(id, photo.height / photo.width);
    });
    await settle();
    await tester.tap(find.text('Polaroid'));
    await settle();
    await save('d8');
    await tester.tap(find.text('Crop'));
    // The photo is read first: on a busy computer that takes longer.
    for (var i = 0; i < 20 && find.text('Upright').evaluate().isEmpty; i++) {
      await settle();
    }
    await tester.tap(find.text('Upright'));
    await tester.pump();
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await save('d9');

    // Paper from a photo: held, it can be changed.
    late Color average;
    await tester.runAsync(() async {
      final made = await paperOf(await planks());
      final png = (await made.image.toByteData(format: ui.ImageByteFormat.png))!;
      File('${folder.path}/journal_canvas/sticker_paper_2.png')
          .writeAsBytesSync(png.buffer.asUint8List());
      average = made.average;
    });
    final page = tester.state(find.byType(CanvasPage)) as dynamic;
    // ignore: avoid_dynamic_calls
    final shelf = (page.editorForTest as CanvasEditor).shelf;
    unawaited(shelf.keepPaper(PhotoPaper(id: 'paper_2', average: average, strength: 0.35)));
    unawaited(
      shelf.keepLayout(
        Layout(
          id: 'mine',
          name: 'Mine',
          size: BookSize.a5.page,
          things: Skeleton.day.build(BookSize.a5.page, const Color(0xFF6B5443)),
        ),
      ),
    );
    await settle();
    await tester.tap(find.byTooltip('Paper and layouts'));
    await settle();
    await tester.tap(find.text('Photo 1'));
    await settle();
    await tester.drag(find.text('Dots and lines'), const Offset(0, -250));
    await settle();
    // Every layout shows on the paper just chosen, those of one's own too.
    final leaves = tester.widgetList<LeafThumb>(find.byType(LeafThumb)).map((one) => one.leaf);
    expect(leaves.where((leaf) => leaf.things.isNotEmpty), isNotEmpty);
    expect(leaves.every((leaf) => leaf.paper.photo == 'paper_2'), isTrue);
    await tester.tap(find.text('7 pages'));
    await tester.pump();
    await save('f1');
    await tester.drag(find.text('Dots and lines'), const Offset(0, 250));
    await settle();
    await tester.longPress(find.text('Photo 1'));
    await settle();
    await tester.drag(find.byType(Slider).last, const Offset(60, 0));
    // Turned, then stronger.
    await tester.drag(find.byType(Slider).first, const Offset(40, 0));
    await tester.pump();
    expect(find.text('0°'), findsNothing);
    await save('f2');
    await tester.pump();
    await tester.tap(find.text('Keep'));
    for (var i = 0; i < 20 && find.text('Pens').evaluate().isEmpty; i++) {
      await settle();
    }
    await save('f3');

    // Washi of one's own.
    await tool('Washi');
    await tester.pump();
    await tester.tap(find.text('Make'));
    await settle();
    for (final index in [0, 1, 4]) {
      await tester.tap(find.text('Stickers').last);
      await settle();
      await tester.tap(find.bySemanticsLabel('Sticker').at(index));
      await tester.pump();
    }
    await tester.tap(find.text('Up and down'));
    await settle();
    await save('d3');
    await tester.tap(find.text('Keep this washi'));
    for (var i = 0; i < 20 && find.text('Text').evaluate().isEmpty; i++) {
      await settle();
    }
    await pull(const Offset(30, 520), way(const Offset(30, 520), const Offset(330, 522)));
    await settle();
    await save('d4');
    await tool('Text');
    await tester.pump();
    await tester.tap(find.text('All fonts'));
    await settle();
    await save('d5');
    await tester.tapAt(const Offset(180, 20));
    await settle();
    expect(tester.takeException(), isNull);

    // Hearts, all of it: the drawer tells, and there's a way on.
    await tool('Washi');
    await tester.pump();
    await tester.drag(find.text('∞').first, const Offset(900, 0));
    await tester.pumpAndSettle();
    final hearts = find.bySemanticsLabel(RegExp('Everyday, 2')).first;
    await tester.ensureVisible(hearts);
    await tester.pumpAndSettle();
    await tester.tap(hearts);
    await tester.pump();
    for (var i = 0; i < 18 && find.text('Used up').evaluate().isEmpty; i++) {
      final y = 90.0 + i * 24;
      await pull(Offset(20, y), way(Offset(20, y), Offset(340, y)));
      if (i == 0) await save('c1');
    }
    await save('c2');
    await tester.tap(find.text('Used up'));
    await settle();
    await save('c3');
    expect(find.textContaining('is finished!'), findsOneWidget);
    await tester.tap(find.text('∞').last);
    await settle();
    expect(find.textContaining('is finished!'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await settle();
  });

  testWidgets('the pages on the PRO page', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: const SizedBox(width: 320, height: 220, child: PageSample()),
          ),
        ),
      ),
    );
    expect(find.byType(LeafThumb), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    if (_shots.isEmpty) return;
    await tester.runAsync(() async {
      final around = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await around.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/pro.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });

  testWidgets('a photo: cropped, dressed; and what the scissors look like', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    Future<void> save(String name) async {
      if (_shots.isEmpty) return;
      await tester.runAsync(() async {
        final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await page.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    ui.Image draw(void Function(Canvas canvas) paint, int w, int h) {
      final recorder = ui.PictureRecorder();
      paint(Canvas(recorder));
      return recorder.endRecording().toImageSync(w, h);
    }

    final leaf = Path()
      ..moveTo(150, 10)
      ..cubicTo(330, 60, 280, 240, 190, 290)
      ..lineTo(200, 390)
      ..lineTo(165, 390)
      ..lineTo(160, 300)
      ..cubicTo(20, 270, -20, 120, 150, 10);
    void thing(Canvas canvas) => canvas.drawPath(leaf, Paint()..color = const Color(0xFF4F9A5B));
    final photo = draw(
      (canvas) {
        canvas
          ..drawColor(const Color(0xFFCFB08A), BlendMode.src)
          ..drawRect(
            const Rect.fromLTWH(0, 600, 800, 400),
            Paint()..color = const Color(0xFF9C7A55),
          )
          ..translate(260, 280);
        thing(canvas);
      },
      800,
      1000,
    );
    final found = draw(thing, 300, 400);
    final loops = (await tester.runAsync(() => outlinesOf(found)))!;
    final cut = cutOut(thing, const Size(300, 400));
    Widget over(CustomPainter painter) => MaterialApp(
      theme: AppTheme.light(),
      home: RepaintBoundary(
        key: shot,
        child: Scaffold(
          body: CustomPaint(size: Size.infinite, painter: painter),
        ),
      ),
    );
    for (final at in [0.1, 0.35, 0.6, 0.8]) {
      await tester.pumpWidget(
        over(
          CuttingPainter(
            time: AlwaysStoppedAnimation(at),
            photo: photo,
            at: const Rect.fromLTWH(20, 150, 320, 400),
            loops: [
              for (final loop in loops)
                [for (final point in loop) const Offset(124, 262) + point * 0.4],
            ],
            cut: cut,
            from: const Rect.fromLTWH(117.6, 255.6, 132.8, 172.8),
            to: const Rect.fromLTWH(14, 174, 332, 432),
          ),
        ),
      );
      await save('t${(at * 100).round()}');
    }
    await tester.pumpWidget(over(LookingPainter(const AlwaysStoppedAnimation(0.3))));
    await save('t0');

    Crop? crop;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => crop = await Navigator.push<Crop>(
              context,
              MaterialPageRoute(
                builder: (_) => RepaintBoundary(
                  key: shot,
                  child: CropPage(photo, part: Photo.whole),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Square'));
    await tester.pump();
    await tester.drag(find.byType(AspectRatio), const Offset(0, 900));
    await tester.pumpAndSettle();
    await save('t1');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(crop!.ratio, closeTo(1, 0.001));
    expect(crop!.part.top, 0);
    expect(crop!.part.bottom, closeTo(0.8, 0.001));

    // A photo of a stamp: only its ink stays.
    late ui.Image print;
    await tester.runAsync(() async {
      final read = Completer<ui.Image>();
      ui.decodeImageFromPixels(stamped(300), 300, 300, ui.PixelFormat.rgba8888, read.complete);
      print = await read.future;
    });
    MadeStamp? stamp;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => stamp = await Navigator.push<MadeStamp>(
              context,
              MaterialPageRoute(
                builder: (_) => RepaintBoundary(
                  key: shot,
                  child: StampPage(
                    print,
                    color: const Color(0xFF4F7FA8),
                    known: const ['coin', 'travel'],
                    onPhoto: () async => null,
                  ),
                ),
              ),
            ),
            child: const Text('make'),
          ),
        ),
      ),
    );
    // The phone finds the coin in it.
    const channel = MethodChannel('snailog/things_in_photo');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late Uint8List pixels;
    await tester.runAsync(() async {
      final data = await draw((canvas) => coin(canvas, 240), 240, 240).toByteData();
      pixels = data!.buffer.asUint8List();
    });
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => [
        {'x': 30, 'y': 30, 'width': 240, 'height': 240, 'pixels': pixels},
      ],
    );
    await tester.tap(find.text('make'));
    Future<void> wait(bool Function() done) async {
      for (var i = 0; i < 60 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await wait(
      () =>
          find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.text('Keep').evaluate().isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await save('t3');
    await tester.tap(find.text('Cut out the thing'));
    await wait(() => find.text('Done').evaluate().isNotEmpty);
    expect(find.byType(Slider), findsNothing, reason: 'no white edge on a stamp');
    await tester.tap(find.text('Done'));
    await wait(() => find.text('It keeps the shape of the thing.').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    // Its hashtags right away: one used before, and one still being typed.
    await tester.tap(find.text('#coin'));
    await tester.pump();
    await tester.tap(find.text('Hashtag'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Old Money');
    await save('t4');
    await tester.tap(find.text('Keep'));
    await wait(() => stamp != null);
    expect(stamp!.tags, ['coin', 'old', 'money']);
    await tester.pumpAndSettle();

    await tester.pumpWidget(over(_LooksPainter(photo)));
    await save('t2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('things in a photo are found, taken together, or cut out by hand', (tester) async {
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('snailog/things_in_photo');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Map<String, Object> thing(int x, int y, int side, int color) => {
      'x': x,
      'y': y,
      'width': side,
      'height': side,
      'pixels': Uint8List.fromList([
        for (var i = 0; i < side * side; i++) ...[color, 120, 60, 255],
      ]),
    };
    List<Object>? answer = [thing(300, 40, 60, 90), thing(20, 30, 100, 200)];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (answer == null) throw PlatformException(code: 'failed');
      return answer;
    });
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFFBBCCDD), BlendMode.src);
    final photo = recorder.endRecording().toImageSync(400, 400);
    CutOut? kept;
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => kept = await Navigator.push<CutOut>(
                context,
                MaterialPageRoute(builder: (_) => CutPage(photo)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
    }

    double wide() =>
        tester.widgetList<RawImage>(find.byType(RawImage)).first.image!.width.toDouble();
    await open();
    expect(find.text('By hand'), findsOneWidget);
    expect(wide(), 132, reason: 'the largest, with its edge');
    await tester.tap(find.bySemanticsLabel('Thing 2'));
    await tester.pump();
    expect(wide(), 372, reason: 'both, as far apart as they were');
    await tester.tap(find.text('Hashtag'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '#cat');
    // The keyboard is there: what's made and the button have to fit all the same.
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    await tester.pump();
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pump();
    await tester.tap(find.text('Keep sticker'));
    for (var i = 0; i < 8 && kept == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(kept!.tags, ['cat']);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // A phone that can't: a finger can.
    answer = null;
    await tester.pumpWidget(const SizedBox());
    await open();
    expect(find.textContaining('Go around the thing'), findsOneWidget);
    final middle = tester.getCenter(find.byType(CutPage));
    final finger = await tester.startGesture(middle + const Offset(60, 0));
    for (var i = 1; i <= 20; i++) {
      await finger.moveTo(middle + Offset.fromDirection(i / 20 * 6.2, 60));
    }
    await finger.up();
    await tester.pump();
    expect(find.text('Snip, snip…'), findsOneWidget);
    // Who doesn't want to see it taps.
    await tester.tapAt(middle);
    await tester.pump();
    expect(find.text('Again'), findsOneWidget);
  });
}

class _LooksPainter extends CustomPainter {
  const _LooksPainter(this.photo);

  final ui.Image photo;

  @override
  void paint(Canvas canvas, Size size) {
    const inner = Size(56, 70);
    canvas.drawColor(const Color(0xFFF4E8D2), BlendMode.src);
    for (final (index, look) in PhotoLook.values.indexed) {
      canvas
        ..save()
        ..translate(95 + index % 2 * 170, 130 + index ~/ 2 * 230)
        ..scale(2);
      paintPhoto(
        canvas,
        Photo(
          id: '',
          picture: '',
          pose: const Pose(Offset.zero),
          size: look.around(inner),
          look: look,
        ),
        photo,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_LooksPainter old) => false;
}

/// Draws nothing, and counts what it's asked to.
class _Counting implements Canvas {
  int calls = 0;

  @override
  void noSuchMethod(Invocation invocation) => calls++;
}
