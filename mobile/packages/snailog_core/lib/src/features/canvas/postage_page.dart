import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'colour_sheet.dart';
import 'cut_page.dart' show CutOut;
import 'tag_spot.dart';
import 'things_in_photo.dart';

/// The outline of a postage stamp of [size], with half round holes along its sides.
Path postageOutline(Size size) {
  final step = math.max(size.shortestSide / 13, size.longestSide / 26);
  final path = Path()..moveTo(0, 0);
  var at = Offset.zero;
  for (final (way, length) in [
    (const Offset(1, 0), size.width),
    (const Offset(0, 1), size.height),
    (const Offset(-1, 0), size.width),
    (const Offset(0, -1), size.height),
  ]) {
    final count = math.max(3, (length / step).round());
    final each = length / count;
    final hole = each * 0.3;
    for (var i = 0; i < count; i++) {
      final middle = at + way * (each * (i + 0.5));
      final (from, to) = (middle - way * hole, middle + way * hole);
      path
        ..lineTo(from.dx, from.dy)
        ..arcToPoint(to, radius: Radius.circular(hole), clockwise: false);
    }
    at += way * length;
    path.lineTo(at.dx, at.dy);
  }
  return path..close();
}

/// The paper around the picture of a stamp.
double _paperAround(Size picture) => picture.shortestSide * 0.09 + picture.longestSide * 0.01;

/// A frame on the photo, in its dots: [box] as it would lie straight, turned around its middle.
@immutable
class PostageFrame {
  const PostageFrame(this.box, [this.turn = 0]);

  final Rect box;
  final double turn;

  Offset get center => box.center;

  Offset _turned(Offset from, double by) => Offset(
    from.dx * math.cos(by) - from.dy * math.sin(by),
    from.dx * math.sin(by) + from.dy * math.cos(by),
  );

  /// A spot of the photo as seen from the frame: there it's straight.
  Offset inward(Offset spot) => center + _turned(spot - center, -turn);

  /// The way [by] on the photo, along the sides of the frame.
  Offset along(Offset by) => _turned(by, -turn);

  bool contains(Offset spot) => box.contains(inward(spot));

  /// What it takes of the photo, with all its corners.
  Rect get bounds {
    final (c, s) = (math.cos(turn).abs(), math.sin(turn).abs());
    return Rect.fromCenter(
      center: center,
      width: box.width * c + box.height * s,
      height: box.width * s + box.height * c,
    );
  }

  /// With other sides, as seen from the frame; the side across stays where it is on the photo.
  PostageFrame sized(Rect sides) => PostageFrame(
    Rect.fromCenter(
      center: center + _turned(sides.center - center, turn),
      width: sides.width,
      height: sides.height,
    ),
    turn,
  );

  /// Not outside [room]: smaller when it has to be, and moved.
  PostageFrame inside(Rect room) {
    final around = bounds;
    final scale = math.min(1.0, math.min(room.width / around.width, room.height / around.height));
    final small = PostageFrame(
      Rect.fromCenter(center: center, width: box.width * scale, height: box.height * scale),
      turn,
    );
    final it = small.bounds;
    return PostageFrame(
      small.box.shift(
        Offset(
          math.max(0, room.left - it.left) - math.max(0, it.right - room.right),
          math.max(0, room.top - it.top) - math.max(0, it.bottom - room.bottom),
        ),
      ),
      turn,
    );
  }
}

/// What [frame] has of [photo] as a stamp, its picture lying straight in [picture].
void paintPostage(Canvas canvas, ui.Image photo, PostageFrame frame, Rect picture, Color paper) {
  final whole = picture.inflate(_paperAround(picture.size));
  final fine = picture.shortestSide / 180;
  canvas
    ..drawPath(postageOutline(whole.size).shift(whole.topLeft), Paint()..color = paper)
    ..save()
    ..clipRect(picture)
    ..translate(picture.center.dx, picture.center.dy)
    ..scale(picture.width / frame.box.width, picture.height / frame.box.height)
    ..rotate(-frame.turn)
    ..drawImage(photo, -frame.center, Paint()..filterQuality = FilterQuality.medium)
    ..restore()
    ..drawRect(
      picture,
      Paint()
        ..color = const Color(0x40321E0A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, fine),
    );
}

/// Photos of a letter, a ticket or a flower: every frame put on one becomes a postage stamp.
class PostagePage extends StatefulWidget {
  const PostagePage(this.photo, {this.known = const [], this.room, this.onFull, super.key});

  final ui.Image photo;

  /// Hashtags used before.
  final List<String> known;

  /// How many can still be made, and what to say when there are as many frames.
  final int Function()? room;
  final VoidCallback? onFull;

  static const most = 12;

  static const papers = [
    Color(0xFFFFFDF7),
    Color(0xFFFFE5A6),
    Color(0xFFFFD0CC),
    Color(0xFFDCE6BC),
    Color(0xFFCFE3EC),
    Color(0xFFE0D8FF),
  ];

  @override
  State<PostagePage> createState() => _PostagePageState();
}

/// Which part of a frame the finger has: its middle, or a side and a corner of it.
typedef _Grip = ({int x, int y});

class _PostagePageState extends State<PostagePage> {
  late final Rect _photo =
      Offset.zero & Size(widget.photo.width.toDouble(), widget.photo.height.toDouble());

  /// On the photo, in its dots; the one last touched is the last.
  late List<PostageFrame> _frames = [_fresh(_photo.center)];

  /// Where the phone found something.
  List<Rect> _things = const [];
  bool _touched = false;

  /// The photo on the screen to the photo itself.
  double _fit = 1;

  _Grip? _grip;
  PostageFrame _before = const PostageFrame(Rect.zero);
  Offset _from = Offset.zero;

  List<ui.Image>? _made;
  Color _paper = PostagePage.papers.first;
  List<String> _tags = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  /// The first frame goes around the thing in the photo by itself, unless a finger was first.
  Future<void> _look() async {
    final found = await thingsIn(widget.photo);
    final places = [
      for (final one in found)
        one.at & Size(one.picture.width.toDouble(), one.picture.height.toDouble()),
    ];
    for (final one in found) {
      one.picture.dispose();
    }
    if (!mounted || places.isEmpty) return;
    setState(() {
      _things = places;
      if (!_touched) _frames = [_around(places.first)];
    });
  }

  double get _least => _photo.shortestSide * 0.08;

  PostageFrame _around(Rect thing) {
    final box = thing.inflate(thing.shortestSide * 0.08).intersect(_photo.deflate(_edge));
    return box.width < _least || box.height < _least ? _fresh(thing.center) : PostageFrame(box);
  }

  /// Room for the paper of the stamp, so that its holes are to be seen at the side as well.
  double get _edge => _photo.shortestSide * 0.02;

  Rect get _room => _photo.deflate(_edge);

  PostageFrame _fresh(Offset middle) {
    final wide = _photo.shortestSide * 0.5;
    return PostageFrame(Rect.fromCenter(center: middle, width: wide, height: wide * 1.25))
        .inside(_room);
  }

  void _add() {
    if (_frames.length >= (widget.room?.call() ?? PostagePage.most)) return widget.onFull?.call();
    // Around the next thing without one, else beside the last.
    final free = _things
        .where((thing) => !_frames.any((frame) => frame.contains(thing.center)))
        .firstOrNull;
    final spots = [
      for (final y in const [0.3, 0.7])
        for (final x in const [0.3, 0.7]) Offset(_photo.width * x, _photo.height * y),
    ]..sort((a, b) => _nearest(b).compareTo(_nearest(a)));
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _touched = true;
      final small = _fresh(spots.first).box;
      _frames = [
        ..._frames,
        free == null
            ? PostageFrame(
                Rect.fromCenter(
                  center: spots.first,
                  width: small.width * 0.7,
                  height: small.height * 0.7,
                ),
              ).inside(_room)
            : _around(free),
      ];
    });
  }

  double _nearest(Offset spot) =>
      _frames.map((frame) => (frame.center - spot).distance).reduce(math.min);

  void _remove() => setState(() => _frames = [..._frames]..removeLast());

  static const _quarter = math.pi / 2;

  /// Turned from the nearest quarter: what the slider is for.
  double get _tilt => _frames.last.turn - (_frames.last.turn / _quarter).round() * _quarter;

  void _turnTo(double turn) {
    _touched = true;
    // Straight is easy to find.
    final straight = (turn / _quarter).round() * _quarter;
    final to = (turn - straight).abs() < 0.02 ? straight : turn;
    if (to == straight && _frames.last.turn != to) unawaited(HapticFeedback.selectionClick());
    setState(() => _put(PostageFrame(_turnedFrom.box, to).inside(_room)));
  }

  /// While it's turned, as large as it was before: it only gets smaller where there's no room.
  late PostageFrame _turnedFrom = _frames.last;

  /// The quarter the slider turns away from.
  double _straight = 0;

  void _put(PostageFrame frame) => _frames = [..._frames.take(_frames.length - 1), frame];

  void _down(Offset at, [int fingers = 1]) {
    _touched = true;
    final chosen = _frames.last;
    _before = chosen;
    _from = at;
    if (fingers > 1) {
      _grip = (x: 0, y: 0);
      return;
    }
    _grip = null;
    final here = chosen.inward(at / _fit) * _fit;
    // The sides and corners of the one that's chosen; near enough for a finger.
    const near = 26.0;
    final box = Rect.fromLTRB(
      chosen.box.left * _fit,
      chosen.box.top * _fit,
      chosen.box.right * _fit,
      chosen.box.bottom * _fit,
    );
    int side(double at, double low, double high) {
      final (a, b) = ((at - low).abs(), (at - high).abs());
      // In a small one the middle third still moves it.
      final reach = math.min(near, (high - low) / 3);
      final outside = at < low ? a < near : at > high && b < near;
      if (outside) return at < low ? -1 : 1;
      return a < reach
          ? -1
          : b < reach
          ? 1
          : 0;
    }

    if (box.inflate(near).contains(here)) {
      final grip = (x: side(here.dx, box.left, box.right), y: side(here.dy, box.top, box.bottom));
      if (grip.x != 0 || grip.y != 0) _grip = grip;
    }
    if (_grip == null) {
      final index = _frames.lastIndexWhere((frame) => frame.contains(at / _fit));
      if (index < 0) return;
      setState(() => _frames = [..._frames..insert(_frames.length - 1, _frames.removeAt(index))]);
      _grip = (x: 0, y: 0);
    }
    _before = _frames.last;
  }

  void _move(ScaleUpdateDetails at) {
    final grip = _grip;
    if (grip == null) return;
    final by = (at.localFocalPoint - _from) / _fit;
    final box = _before.box;
    if (at.pointerCount > 1) {
      final scale = math.max(at.scale, _least / box.shortestSide);
      final next = Rect.fromCenter(
        center: box.center + by,
        width: box.width * scale,
        height: box.height * scale,
      );
      _turnedFrom = PostageFrame(next);
      return _turnTo(_before.turn + at.rotation);
    }
    if (grip.x == 0 && grip.y == 0) {
      return setState(() => _put(PostageFrame(box.shift(by), _before.turn).inside(_room)));
    }
    final way = _before.along(by);
    var next = _before;
    // Each side on its own: one that can't go further doesn't hold the other.
    if (grip.x != 0) {
      next = _pulled(
        next,
        way.dx,
        (sides, by) => grip.x < 0
            ? Rect.fromLTRB(
                math.min(sides.left + by, sides.right - _least),
                sides.top,
                sides.right,
                sides.bottom,
              )
            : Rect.fromLTRB(
                sides.left,
                sides.top,
                math.max(sides.right + by, sides.left + _least),
                sides.bottom,
              ),
      );
    }
    if (grip.y != 0) {
      next = _pulled(
        next,
        way.dy,
        (sides, by) => grip.y < 0
            ? Rect.fromLTRB(
                sides.left,
                math.min(sides.top + by, sides.bottom - _least),
                sides.right,
                sides.bottom,
              )
            : Rect.fromLTRB(
                sides.left,
                sides.top,
                sides.right,
                math.max(sides.bottom + by, sides.top + _least),
              ),
      );
    }
    setState(() => _put(next));
  }

  /// As far as [by], or to where a corner would leave the photo.
  PostageFrame _pulled(PostageFrame from, double by, Rect Function(Rect sides, double by) pull) {
    final room = _room.inflate(0.01);
    PostageFrame at(double part) => from.sized(pull(from.box, by * part));
    bool fits(PostageFrame frame) {
      final it = frame.bounds;
      return it.left >= room.left &&
          it.top >= room.top &&
          it.right <= room.right &&
          it.bottom <= room.bottom;
    }

    if (fits(at(1))) return at(1);
    var (low, high) = (0.0, 1.0);
    for (var i = 0; i < 20; i++) {
      final middle = (low + high) / 2;
      fits(at(middle)) ? low = middle : high = middle;
    }
    return at(low);
  }

  void _make() {
    final old = _made;
    // From left to right and down, as they lie on the photo.
    final frames = [..._frames]
      ..sort((a, b) {
        final row = (a.center.dy - b.center.dy).abs() < math.min(a.box.height, b.box.height) / 2;
        return row ? a.center.dx.compareTo(b.center.dx) : a.center.dy.compareTo(b.center.dy);
      });
    setState(
      () => _made = [
        for (final frame in frames)
          () {
            final scale = (560 / frame.box.longestSide).clamp(0.2, 2.0);
            final picture = Offset.zero & frame.box.size * scale;
            final around = _paperAround(picture.size) + 2;
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder)..translate(around, around);
            paintPostage(canvas, widget.photo, frame, picture, _paper);
            final drawn = recorder.endRecording();
            final image = drawn.toImageSync(
              (picture.width + around * 2).ceil(),
              (picture.height + around * 2).ceil(),
            );
            drawn.dispose();
            return image;
          }(),
      ],
    );
    _drop(old);
  }

  static void _drop(List<ui.Image>? all) {
    for (final one in all ?? const <ui.Image>[]) {
      one.dispose();
    }
  }

  void _back() {
    final old = _made;
    setState(() => _made = null);
    _drop(old);
  }

  Future<void> _keep() async {
    setState(() => _busy = true);
    await tagsTyped(context);
    final all = <CutOut>[];
    for (final one in _made!) {
      final bytes = await one.toByteData(format: ui.ImageByteFormat.png);
      if (!mounted) return;
      if (bytes == null) continue;
      all.add((png: bytes.buffer.asUint8List(), ratio: one.height / one.width, tags: _tags));
    }
    if (mounted) Navigator.pop<List<CutOut>>(context, all);
  }

  @override
  void dispose() {
    _drop(_made);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _made == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) _back();
    },
    child: Scaffold(
      appBar: AppBar(title: Text(tr('Photo to postage stamps'))),
      body: SafeArea(
        child: Column(
          children: switch (_made) {
            final made? => _result(context, made),
            null => _framing(context),
          },
        ),
      ),
    ),
  );

  List<Widget> _framing(BuildContext context) => [
    Expanded(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, box) {
            _fit = math.min(box.maxWidth / _photo.width, box.maxHeight / _photo.height);
            return Center(
              child: GestureDetector(
                dragStartBehavior: DragStartBehavior.down,
                onTapDown: (at) => _down(at.localPosition),
                onScaleStart: (at) => _down(at.localFocalPoint, at.pointerCount),
                onScaleUpdate: _move,
                child: Semantics(
                  label: tr('{count} frames', {'count': _frames.length}),
                  child: CustomPaint(
                    size: _photo.size * _fit,
                    painter: _FramesPainter(widget.photo, _frames, _fit, _paper),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Text(
        tr(
          'Drag the frame and its corners to fit. Turn it if the picture is crooked: the stamp comes out straight.',
        ),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 20, 0),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            IconButton(
              tooltip: tr('Turn'),
              onPressed: () {
                _turnedFrom = _frames.last;
                _turnTo(_frames.last.turn + _quarter);
              },
              icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
            ),
            Expanded(
              child: Slider(
                // Just short of where the next quarter begins.
                min: -44,
                max: 44,
                value: (_tilt * 180 / math.pi).clamp(-44, 44),
                semanticFormatterCallback: (value) => '${value.round()}°',
                onChangeStart: (_) {
                  _turnedFrom = _frames.last;
                  _straight = _frames.last.turn - _tilt;
                },
                onChanged: (value) => _turnTo(_straight + value * math.pi / 180),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '${(_tilt * 180 / math.pi).round()}°',
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      ),
    ),
    _buttons(
      OutlinedButton.icon(
        onPressed: _frames.length < PostagePage.most ? _add : null,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Another frame'), textAlign: TextAlign.center),
      ),
      OutlinedButton.icon(
        onPressed: _frames.length > 1 ? _remove : null,
        icon: const Icon(Icons.delete_outline_rounded),
        label: Text(tr('Remove frame'), textAlign: TextAlign.center),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: _make,
          child: Text(
            _frames.length == 1
                ? tr('Make the stamp')
                : tr('Make {count} stamps', {'count': _frames.length}),
          ),
        ),
      ),
    ),
  ];

  List<Widget> _result(BuildContext context, List<ui.Image> made) => [
    Expanded(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, box) {
            // As large as they all fit.
            final across = made.length == 1
                ? 1
                : made.length < 5
                ? 2
                : 3;
            final down = (made.length / across).ceil();
            final room = Size(
              math.max(0, math.min(300, box.maxWidth / across - 16)),
              math.max(0, math.min(340, box.maxHeight / down - 16)),
            );
            final still = MediaQuery.disableAnimationsOf(context);
            return Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (final (index, one) in made.indexed)
                    TweenAnimationBuilder<double>(
                      key: ValueKey(index),
                      tween: Tween(begin: still ? 1 : 0, end: 1),
                      duration: Duration(milliseconds: 260 + 90 * index),
                      curve: Curves.easeOutBack,
                      builder: (_, t, child) => Transform.rotate(
                        angle: (index.isEven ? -0.035 : 0.03) * t,
                        child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
                      ),
                      child: SizedBox.fromSize(
                        size: room,
                        child: RawImage(image: one, filterQuality: FilterQuality.medium),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: ColourRow(
        chosen: _paper,
        colors: PostagePage.papers,
        onColor: (color) {
          _paper = color;
          _make();
        },
      ),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TagSpot(
        tags: _tags,
        known: widget.known,
        onChanged: (tags) => setState(() => _tags = tags),
      ),
    ),
    _buttons(
      OutlinedButton(
        onPressed: _busy ? null : _back,
        child: Text(tr('Change the frames'), textAlign: TextAlign.center),
      ),
      FilledButton(
        onPressed: _busy ? null : _keep,
        child: Text(tr('Keep them'), textAlign: TextAlign.center),
      ),
    ),
  ];

  Widget _buttons(Widget first, Widget second) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
    child: Row(
      spacing: 12,
      children: [
        Expanded(child: first),
        Expanded(child: second),
      ],
    ),
  );
}

/// The photo, darker where nothing is taken, and every frame as the stamp it will be.
class _FramesPainter extends CustomPainter {
  const _FramesPainter(this.photo, this.frames, this.fit, this.paper);

  final ui.Image photo;
  final List<PostageFrame> frames;
  final double fit;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(canvas: canvas, rect: Offset.zero & size, image: photo, fit: BoxFit.fill);
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x73000000));
    for (final (index, frame) in frames.indexed) {
      final box = Rect.fromPoints(frame.box.topLeft * fit, frame.box.bottomRight * fit);
      canvas
        ..save()
        ..translate(box.center.dx, box.center.dy)
        ..rotate(frame.turn)
        ..translate(-box.center.dx, -box.center.dy);
      paintPostage(canvas, photo, frame, box, paper);
      if (index < frames.length - 1) {
        canvas.restore();
        continue;
      }
      final line = Paint()
        ..color = const Color(0xFFFFBB2C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawRect(box, line);
      void grip(Offset at, Size size) {
        final shape = RRect.fromRectAndRadius(
          Rect.fromCenter(center: at, width: size.width, height: size.height),
          const Radius.circular(8),
        );
        canvas
          ..drawRRect(shape, Paint()..color = const Color(0xFFFFBB2C))
          ..drawRRect(
            shape,
            Paint()
              ..color = const Color(0xFF2B211B)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.8,
          );
      }

      for (final corner in [box.topLeft, box.topRight, box.bottomLeft, box.bottomRight]) {
        grip(corner, const Size(16, 16));
      }
      if (box.width > 90) {
        grip(box.topCenter, const Size(24, 9));
        grip(box.bottomCenter, const Size(24, 9));
      }
      if (box.height > 90) {
        grip(box.centerLeft, const Size(9, 24));
        grip(box.centerRight, const Size(9, 24));
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FramesPainter old) =>
      !identical(old.frames, frames) || old.fit != fit || old.paper != paper;
}
