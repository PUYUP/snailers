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
import 'package:snailog_core/src/features/canvas/crop_page.dart';
import 'package:snailog_core/src/features/canvas/editor.dart';
import 'package:snailog_core/src/features/canvas/paint.dart';
import 'package:snailog_core/src/features/canvas/photo_cuts.dart';
import 'package:snailog_core/src/features/canvas/scissors_page.dart';
import 'package:snailog_core/src/features/canvas/shelf.dart';
import 'package:snailog_core/src/features/canvas/showing.dart' show layoutOf;
import 'package:snailog_core/src/features/canvas/things.dart';
import 'package:snailog_core/src/features/canvas/thumbs.dart' show picturesOn;
import 'package:snailog_core/src/features/canvas/used.dart';
import 'package:snailog_core/src/features/pro/pro_status.dart' show hasEverythingProvider;
import 'package:snailog_core/src/i18n/tr.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

const _red = Color(0xFFC8392B);

/// A poster: red with letters above, things on brown below.
ui.Image _poster() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFF8A6A54), BlendMode.src)
    ..drawRect(const Rect.fromLTWH(0, 0, 750, 460), Paint()..color = _red);
  TextPainter(
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      text: const TextSpan(
        text: 'HARI\nLIBUR',
        style: TextStyle(
          fontFamily: 'packages/snailog_core/PlusJakartaSans',
          fontWeight: FontWeight.w800,
          fontSize: 150,
          height: 1,
          color: Color(0xFFFFF6E6),
        ),
      ),
    )
    ..layout(minWidth: 750)
    ..paint(canvas, const Offset(0, 80))
    ..dispose();
  for (final (x, y, r) in [(150.0, 600.0, 70.0), (300.0, 650.0, 80.0), (180.0, 780.0, 80.0)]) {
    for (final (at, color) in [
      (1.0, const Color(0xFFE9C48F)),
      (0.6, const Color(0xFFB98B55)),
      (0.5, const Color(0xFFE9C48F)),
    ]) {
      canvas.drawCircle(Offset(x, y), r * at, Paint()..color = color);
    }
  }
  canvas.drawCircle(const Offset(560, 820), 70, Paint()..color = const Color(0xFFD9443A));
  return recorder.endRecording().toImageSync(750, 1000);
}

List<Offset> _around(Offset middle, double wide, double high, {int count = 60}) => [
  for (var i = 0; i < count; i++)
    middle +
        Offset(
          -math.cos(i / count * math.pi * 2) * wide,
          -math.sin(i / count * math.pi * 2) * high,
        ),
];

void main() {
  setUpAll(() async {
    for (final (family, file) in [
      ('packages/snailog_core/PlusJakartaSans', 'assets/fonts/PlusJakartaSans.ttf'),
      if (_shots.isNotEmpty)
        (
          'MaterialIcons',
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ),
    ]) {
      final bytes = File(file).readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  late Directory folder;
  final editors = <CanvasEditor>[];
  setUp(() => folder = Directory.systemTemp.createTempSync('scissors'));
  tearDown(() async {
    for (final editor in editors) {
      await editor.save();
      editor.dispose();
      await editor.shelf.keeping;
    }
    editors.clear();
    folder.deleteSync(recursive: true);
  });

  Future<CanvasEditor> open() async {
    final editor = CanvasEditor(await Shelf.open(folder), pro: false);
    editors.add(editor);
    editor.roomIs(const Size(360, 440));
    await editor.load();
    return editor;
  }

  Future<List<int>> png() async =>
      (await _poster().toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();

  /// An editor with the poster on its page, chosen.
  Future<(CanvasEditor, Photo)> withPhoto() async {
    final editor = await open();
    final id = await editor.shelf.addPhoto(await png());
    await editor.pictureOf(id);
    editor.addPhoto(id, 4 / 3);
    return (editor, editor.single! as Photo);
  }

  /// Around the letters, on the photo.
  final Cut letters = [_around(const Offset(0.5, 0.23), 0.4, 0.17)];

  var clock = Duration.zero;
  void tap(CanvasEditor editor, Offset at) {
    clock += const Duration(seconds: 1);
    editor
      ..down(1, editor.toScreen(at), clock, PointerDeviceKind.touch, 1)
      ..up(1, editor.toScreen(at), clock + const Duration(milliseconds: 60));
  }

  Photo named(CanvasEditor editor, String id) =>
      editor.things.firstWhere((one) => one.id == id) as Photo;

  test('a place on the photo and back, also when it’s cropped and turned', () {
    final photo = const Photo(
      id: 'a',
      picture: 'p',
      pose: Pose(Offset(50, 50)),
      size: Size(66, 86),
    ).dressed(part: const Rect.fromLTRB(0.2, 0.1, 0.9, 0.7), tilt: 0.3, ratio: 0.8);
    for (final spot in const [Offset(0.5, 0.4), Offset(0.3, 0.6), Offset(0.85, 0.2)]) {
      expect((photo.spotAt(photo.placeOf(spot)) - spot).distance, lessThan(1e-9));
    }
    expect(photo.placeOf(photo.part.center), photo.inner.center);
  });

  test('the hole and the piece together are the photo as it was', () async {
    final poster = _poster();
    for (final (part, tilt, ratio) in [
      (Photo.whole, 0.0, 4 / 3),
      (const Rect.fromLTRB(0.1, 0.02, 0.9, 0.62), 0.12, 1.0),
    ]) {
      final photo = Photo(
        id: 'a',
        picture: 'p',
        pose: const Pose(Offset(50, 50), turn: 0.1),
        size: PhotoLook.plain.around(Size(60, 60 * ratio)),
        look: PhotoLook.plain,
        part: part,
        tilt: tilt,
      );
      final (:left, :piece) = cutApart(photo, letters, id: 'b');
      Future<ByteData> draw(List<Photo> all) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..scale(5);
        for (final one in all) {
          canvas
            ..save()
            ..translate(one.pose.at.dx, one.pose.at.dy)
            ..rotate(one.pose.turn)
            ..scale(one.pose.scale);
          paintPhoto(canvas, one, poster);
          canvas.restore();
        }
        return (await recorder.endRecording().toImageSync(500, 500).toByteData())!;
      }

      final (whole, holed, both) = (
        await draw([photo]),
        await draw([left]),
        // As it's read again.
        await draw([left, Thing.fromJson(piece.toJson())! as Photo]),
      );
      int at(ByteData data, Offset spot) {
        final place = photo.pose.outside(photo.placeOf(spot)) * 5;
        return data.getUint32((place.dy.round() * 500 + place.dx.round()) * 4);
      }

      expect(at(holed, const Offset(0.5, 0.23)) & 0xFF, 0, reason: 'nothing there any more');
      expect(at(whole, const Offset(0.15, 0.4)), at(holed, const Offset(0.15, 0.4)));
      var other = 0;
      for (var x = 0.14; x < 0.86; x += 0.03) {
        for (var y = 0.08; y < 0.5; y += 0.03) {
          int off(int shift) =>
              ((at(whole, Offset(x, y)) >> shift & 0xFF) - (at(both, Offset(x, y)) >> shift & 0xFF))
                  .abs();
          if (off(24) + off(16) + off(8) > 60) other++;
        }
      }
      // Along the cut itself, and beside a letter that lies a hair further.
      expect(other, lessThan(18), reason: '$part');
    }
  });

  test('cut out, moved, sized and kept; what’s written is only lines', () async {
    final (editor, photo) = await withPhoto();
    editor.cutPhoto(photo, [letters]);
    expect(editor.things, hasLength(2));
    final piece = editor.single! as Photo;
    expect(piece.piece, isNotNull);
    expect(named(editor, photo.id).holes, hasLength(1));
    expect(editor.shelf.stickers, isEmpty, reason: 'not a sticker by itself');
    // The hole stays in its place on the photo, whatever is done with it.
    editor.choose([named(editor, photo.id)]);
    editor
      ..dressPhoto(look: PhotoLook.polaroid)
      ..dressPhoto(part: const Rect.fromLTRB(0, 0, 1, 0.75), ratio: 1)
      ..duplicate();
    final copy = editor.single! as Photo;
    expect(copy.id, isNot(photo.id));
    expect(copy.look, PhotoLook.polaroid);
    expect(sameCut(copy.holes.single.cut, letters), isTrue);
    await editor.save();
    final again = await open();
    expect(again.things, hasLength(3));
    final read = named(again, piece.id);
    expect(sameCut(read.piece!, named(again, photo.id).holes.single.cut), isTrue);
    expect(read.toJson(), piece.toJson());
    // One picture, for all three.
    expect(picturesOn(Leaf(paper: again.paper, things: again.things)), {photo.picture});
    // A photo without scissors is written as it always was.
    expect(photo.toJson().keys, isNot(anyOf(contains('holes'), contains('piece'))));
    expect(photo.toJson().containsKey('edge'), isFalse);
  });

  test('a finger goes through the hole, and past the corners of a piece', () async {
    final (editor, photo) = await withPhoto();
    final hole = photo.pose.outside(photo.placeOf(const Offset(0.5, 0.23)));
    editor.cutPhoto(photo, [letters]);
    final piece = editor.single! as Photo;
    expect(editor.under(hole).first.id, piece.id);
    // Elsewhere on the page; what's in the hole now is nothing.
    editor
      ..remove()
      ..choose(const []);
    expect(editor.under(hole), isEmpty);
    expect(editor.under(photo.pose.outside(photo.placeOf(const Offset(0.5, 0.8)))), hasLength(1));
    editor.undo();
    final corner = named(editor, piece.id).corners.first + const Offset(1, 1);
    expect(editor.under(corner).map((one) => one.id), isNot(contains(piece.id)));
    tap(editor, named(editor, piece.id).pose.at);
    expect(editor.single?.id, piece.id);
    expect(editor.tool, Tool.stickers);
  });

  test('back into its photo, whole again, and undone', () async {
    final (editor, photo) = await withPhoto();
    editor.cutPhoto(photo, [letters]);
    final piece = editor.single! as Photo;
    editor
      ..edgePiece(PieceEdge.torn)
      ..putBack();
    expect(editor.things.single.id, photo.id);
    expect(named(editor, photo.id).holes, isEmpty);
    expect(editor.single?.id, photo.id);
    editor.undo();
    expect(editor.things, hasLength(2));
    expect(named(editor, piece.id).edge, PieceEdge.torn);

    // Whole again, and the piece stays; going back it's only taken away.
    editor
      ..choose([named(editor, photo.id)])
      ..closeHoles();
    expect(named(editor, photo.id).holes, isEmpty);
    expect(editor.things, hasLength(2));
    editor
      ..choose([named(editor, piece.id)])
      ..putBack();
    expect(editor.things.single.id, photo.id);

    // With the photo thrown away: it comes back as well, whole, and where the piece was.
    editor
      ..undo()
      ..choose([named(editor, photo.id)])
      ..remove();
    final alone = editor.things.single as Photo;
    final place = alone.pose.at;
    editor
      ..choose([alone])
      ..putBack();
    final back = editor.things.single as Photo;
    expect(back.piece, isNull);
    expect(back.holes, isEmpty);
    expect(back.part, Photo.whole);
    expect(back.inner.height / back.inner.width, closeTo(4 / 3, 0.02));
    expect((back.pose.outside(back.placeOf(alone.part.center)) - place).distance, lessThan(0.1));
    editor.undo();
    expect((editor.things.single as Photo).piece, isNotNull);
  });

  test('the hole has the edge of its piece, and they fit', () async {
    final (editor, photo) = await withPhoto();
    editor.cutPhoto(photo, [letters]);
    final piece = editor.single! as Photo;
    expect(named(editor, photo.id).toJson().containsKey('rims'), isFalse);
    for (final edge in [PieceEdge.white, PieceEdge.torn]) {
      editor.edgePiece(edge);
      expect(named(editor, photo.id).holes.single.edge, edge);
      expect(named(editor, piece.id).edge, edge);
    }
    // One step, both of them.
    editor.undo();
    expect(named(editor, photo.id).holes.single.edge, PieceEdge.white);
    expect(named(editor, piece.id).edge, PieceEdge.white);
    editor.redo();
    // Also when the photo was made smaller and cropped, and after it was read again.
    editor
      ..choose([named(editor, photo.id)])
      ..dressPhoto(part: const Rect.fromLTRB(0, 0, 1, 0.6), ratio: 0.8);
    await editor.save();
    final again = await open();
    final (holed, torn) = (named(again, photo.id), named(again, piece.id));
    expect(holed.holes.single.edge, PieceEdge.torn);
    final (open_, shape) = (openIn(holed)!, tornShape(torn));
    var other = 0;
    var rim = 0;
    for (var x = 0.02; x < 0.98; x += 0.01) {
      for (var y = 0.02; y < 0.48; y += 0.01) {
        final spot = Offset(x, y);
        final gone = open_.contains(holed.placeOf(spot));
        if (gone != shape.contains(torn.placeOf(spot))) other++;
        if (gone && !pieceShape(torn)!.contains(torn.placeOf(spot))) rim++;
      }
    }
    expect(rim, greaterThan(50), reason: 'the paper goes on past the picture');
    expect(other, lessThan(12));
  });

  test('several times, and something larger around what was cut out already', () async {
    final (editor, photo) = await withPhoto();
    final Cut small = [_around(const Offset(0.5, 0.23), 0.1, 0.06)];
    editor.cutPhoto(photo, [small]);
    final first = editor.single! as Photo;
    editor.cutPhoto(named(editor, photo.id), [letters]);
    final second = editor.single! as Photo;
    expect(named(editor, photo.id).holes, hasLength(2));
    expect(pieceShape(second)!.contains(second.placeOf(const Offset(0.5, 0.23))), isFalse);
    // Nothing's left to cut there.
    final before = editor.things;
    editor.cutPhoto(named(editor, photo.id), [small]);
    expect(editor.things, same(before));
    // The small one goes back where it's missing: in the larger piece.
    editor
      ..choose([first])
      ..putBack();
    expect(named(editor, second.id).holes, isEmpty);
    expect(named(editor, photo.id).holes, hasLength(1));
    expect(
      openIn(named(editor, photo.id))!.contains(photo.placeOf(const Offset(0.5, 0.23))),
      isTrue,
    );
  });

  test('a piece isn’t one more photo, and no place in a layout', () async {
    final (editor, photo) = await withPhoto();
    editor.cutPhoto(photo, [letters]);
    Leaf leaf() => Leaf(paper: editor.paper, things: editor.things);
    Used photos() => usedOn(leaf()).singleWhere((one) => one.kind == UsedKind.photo);
    expect(photos().amount, 1);
    expect((layoutOf(leaf(), BookSize.a5)!['things']! as List).length, 1);
    editor
      ..choose([named(editor, photo.id)])
      ..remove();
    expect(photos().amount, 1, reason: 'it’s still made with that photo');
  });

  test('a finger that shakes, and goes on past where it began', () {
    final chance = math.Random(3);
    final line = [
      for (var i = 0; i <= 100; i++)
        Offset.fromDirection(i / 100 * math.pi * 2.15, 30) +
            Offset(chance.nextDouble(), chance.nextDouble()) * 0.6,
    ];
    final loop = tidyLoop(line);
    expect(loop.length, lessThan(150));
    final box = pathOf([loop]).getBounds();
    expect(box.width, closeTo(60, 3));
    expect(tidyLoop(const [Offset.zero, Offset(1, 1)]), isEmpty);
  });

  testWidgets('from the page: around it, off it comes, and what’s next', (tester) async {
    // In the language of the drawing it's made after.
    final before = appLanguage;
    if (_shots.isNotEmpty) appLanguage = AppLanguage.indonesian;
    addTearDown(() => appLanguage = before);
    tester.view
      ..physicalSize = const Size(720, 1560)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => folder.path,
      );
    // What the phone finds: something square, and a small one beside it.
    var finds = true;
    const channel = MethodChannel('snailog/things_in_photo');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (!finds) return const <Object?>[];
      Map<String, Object?> block(int x, int y, int side) => {
        'x': x,
        'y': y,
        'width': side,
        'height': side,
        'pixels': Uint8List.fromList(List.filled(side * side * 4, 255)),
      };
      return [block(80, 560, 260), block(560, 850, 120)];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final shot = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    /// A busy computer takes longer.
    Future<void> until(Finder what) async {
      for (var i = 0; i < 20 && what.evaluate().isEmpty; i++) {
        await settle();
      }
      expect(what, findsOneWidget);
    }

    Future<void> save(String name) async {
      if (_shots.isEmpty) return;
      await tester.runAsync(() async {
        final page = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await (await page.toImage(pixelRatio: 2))
            .toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [hasEverythingProvider.overrideWithValue(false)],
        child: RepaintBoundary(
          key: shot,
          child: MaterialApp(
            theme: AppTheme.light(),
            debugShowCheckedModeBanner: false,
            home: const CanvasPage(),
          ),
        ),
      ),
    );
    await settle();
    for (var i = 0; i < 100 && find.text('Washi').evaluate().isEmpty; i++) {
      await settle();
    }
    // ignore: avoid_dynamic_calls
    final editor = (tester.state(find.byType(CanvasPage)) as dynamic).editorForTest as CanvasEditor;
    await tester.runAsync(() async {
      final id = await editor.shelf.addPhoto(await png());
      await editor.pictureOf(id);
      editor.roll = '/1';
      editor.use(() => editor.tool = Tool.washi);
      clock += const Duration(seconds: 1);
      editor
        ..down(1, const Offset(0, 130), clock, PointerDeviceKind.touch, 1)
        ..move(1, const Offset(180, 110), 1)
        ..move(1, const Offset(358, 90), 1)
        ..up(1, const Offset(358, 90), clock + const Duration(milliseconds: 500))
        ..addPhoto(id, 4 / 3);
    });
    await settle();
    await save('g1');
    final photo = editor.single! as Photo;

    Future<void> scissors() async {
      await tester.tap(find.text(tr('Cut out')).last);
      await settle();
      await until(find.byType(ScissorsPage));
      // Until it has slid in.
      await settle();
    }

    FilledButton go() => tester.widget<FilledButton>(
      find.ancestor(
        of: find.text(tr('Cut out')).last,
        matching: find.byWidgetPredicate((one) => one is FilledButton),
      ),
    );
    final board = find.descendant(
      of: find.byType(ScissorsPage),
      matching: find.byWidgetPredicate((one) => one is Listener && one.onPointerCancel != null),
    );
    Future<void> around(Offset middle, double wide, double high) async {
      final box = tester.getRect(board.last);
      final way = [
        // Any shape: it goes in and out, as a finger does.
        for (final (index, point) in _around(Offset.zero, wide, high, count: 120).indexed)
          box.center + middle + point * (1 + 0.09 * math.sin(index / 120 * math.pi * 2 * 7)),
      ];
      final finger = await tester.startGesture(way.first);
      for (final point in way.skip(1)) {
        await finger.moveTo(point);
      }
      await tester.pump();
      await save('g2a');
      await finger.up();
      await settle();
    }

    await scissors();
    expect(go().onPressed, isNull);
    await around(const Offset(0, -110), 125, 72);
    await save('g2');
    expect(go().onPressed, isNotNull);
    await tester.tap(find.text(tr('Cut out')).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await save('g2b');
    await settle();
    await settle();
    expect(find.byType(ScissorsPage), findsNothing);
    expect(editor.things, hasLength(3));
    final piece = editor.single! as Photo;
    expect(piece.piece, isNotNull);
    await save('g3');

    // A white edge, a torn one; a sticker of it only once.
    await tester.tap(find.text(tr('White edge')));
    await settle();
    await save('g3w');
    final tray = find.ancestor(of: find.text(tr('White edge')), matching: find.byType(ListView));
    await tester.drag(tray.first, const Offset(-160, 0));
    await settle();
    await tester.tap(find.text(tr('Torn edge')));
    await settle();
    await save('g3t');
    await tester.drag(tray.first, const Offset(300, 0));
    await settle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text(tr('To sticker')));
      await until(find.text(tr('It’s with your stickers now')));
      await save('g4');
    }
    expect(editor.shelf.stickers, hasLength(1));
    if (_shots.isNotEmpty) {
      final file = editor.shelf.stickerFile(editor.shelf.stickers.single.id);
      file.copySync('$_shots/g4s.png');
    }

    // The photo with its hole.
    editor.use(() => editor.choose([named(editor, photo.id)]), keepChoice: true);
    await tester.pump();
    await settle();
    await save('g5');
    await tester.tap(find.text(tr('Whole again')));
    await settle();
    expect(named(editor, photo.id).holes, isEmpty);
    expect(find.text(tr('Whole again')), findsNothing);
    editor.undo();
    await settle();

    // Found by the phone: the large one is taken, the other with a tap.
    editor.use(() => editor.choose([named(editor, photo.id)]), keepChoice: true);
    await settle();
    await scissors();
    await tester.tap(find.text(tr('Find it for me')));
    await settle();
    await settle();
    await until(find.text(tr('Tap what should come along')));
    await save('g6');
    await tester.tapAt(tester.getRect(board.last).center + const Offset(75, 125));
    await tester.pump();
    await save('g6b');
    // Both, with one snip: two pieces.
    await tester.tap(find.text(tr('Cut out')).last);
    await settle();
    await settle();
    await settle();
    expect(find.byType(ScissorsPage), findsNothing);
    expect(editor.chosenThings, hasLength(2));
    expect(named(editor, photo.id).holes, hasLength(3));
    await save('g7');
    editor.undo();
    editor.use(() => editor.choose([named(editor, photo.id)]), keepChoice: true);
    await settle();
    await tester.tap(find.text(tr('Crop')));
    await until(find.byType(CropPage));
    await settle();
    await save('g8');
    await tester.tap(find.text(tr('Done')));
    await settle();
    expect(named(editor, photo.id).holes, hasLength(1));
    await scissors();
    await around(const Offset(0, 40), 60, 40);
    expect(go().onPressed, isNotNull);
    await tester.tap(find.text(tr('Again')));
    await tester.pump();
    expect(go().onPressed, isNull);
    finds = false;
    await tester.tap(find.text(tr('Find it for me')));
    await until(find.text(tr('Nothing found by itself. Go around it with your finger.')));
    await tester.tap(find.byTooltip(tr('Close')));
    await settle();
    expect(find.byType(ScissorsPage), findsNothing);
    expect(named(editor, photo.id).holes, hasLength(1));
    await settle();
    await tester.pumpWidget(const SizedBox());
    await settle();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
