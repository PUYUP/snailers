import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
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

/// [part] of [photo] as a stamp, its picture lying in [picture].
void paintPostage(Canvas canvas, ui.Image photo, Rect part, Rect picture, Color paper) {
  final whole = picture.inflate(_paperAround(picture.size));
  final fine = picture.shortestSide / 180;
  canvas
    ..drawPath(postageOutline(whole.size).shift(whole.topLeft), Paint()..color = paper)
    ..drawImageRect(photo, part, picture, Paint()..filterQuality = FilterQuality.medium)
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
  const PostagePage(this.photo, {this.known = const [], super.key});

  final ui.Image photo;

  /// Hashtags used before.
  final List<String> known;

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
  late List<Rect> _frames = [_fresh(_photo.center)];

  /// Where the phone found something.
  List<Rect> _things = const [];
  bool _touched = false;

  /// The photo on the screen to the photo itself.
  double _fit = 1;

  _Grip? _grip;
  Rect _before = Rect.zero;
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

  Rect _around(Rect thing) {
    final box = thing.inflate(thing.shortestSide * 0.08).intersect(_photo.deflate(_edge));
    return box.width < _least || box.height < _least ? _fresh(thing.center) : box;
  }

  /// Room for the paper of the stamp, so that its holes are to be seen at the side as well.
  double get _edge => _photo.shortestSide * 0.02;

  Rect _fresh(Offset middle) {
    final wide = _photo.shortestSide * 0.5;
    return _inside(Rect.fromCenter(center: middle, width: wide, height: wide * 1.25));
  }

  Rect _inside(Rect frame) {
    final room = _photo.deflate(_edge);
    return frame.shift(
      Offset(
        math.max(0, room.left - frame.left) - math.max(0, frame.right - room.right),
        math.max(0, room.top - frame.top) - math.max(0, frame.bottom - room.bottom),
      ),
    );
  }

  void _add() {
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
      final small = _fresh(spots.first);
      _frames = [
        ..._frames,
        free == null
            ? _inside(
                Rect.fromCenter(
                  center: spots.first,
                  width: small.width * 0.7,
                  height: small.height * 0.7,
                ),
              )
            : _around(free),
      ];
    });
  }

  double _nearest(Offset spot) =>
      _frames.map((frame) => (frame.center - spot).distance).reduce(math.min);

  void _remove() => setState(() => _frames = [..._frames]..removeLast());

  void _down(Offset at) {
    _touched = true;
    final chosen = _frames.last;
    _grip = null;
    // The sides and corners of the one that's chosen; near enough for a finger.
    const near = 26.0;
    final box = Rect.fromLTRB(
      chosen.left * _fit,
      chosen.top * _fit,
      chosen.right * _fit,
      chosen.bottom * _fit,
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

    if (box.inflate(near).contains(at)) {
      final grip = (x: side(at.dx, box.left, box.right), y: side(at.dy, box.top, box.bottom));
      if (grip.x != 0 || grip.y != 0) _grip = grip;
    }
    if (_grip == null) {
      final index = _frames.lastIndexWhere((frame) => frame.contains(at / _fit));
      if (index < 0) return;
      setState(() => _frames = [..._frames..insert(_frames.length - 1, _frames.removeAt(index))]);
      _grip = (x: 0, y: 0);
    }
    _before = _frames.last;
    _from = at;
  }

  void _move(ScaleUpdateDetails at) {
    final grip = _grip;
    if (grip == null) return;
    final Rect next;
    if (at.pointerCount > 1) {
      final scale = at.scale.clamp(
        _least / _before.shortestSide,
        math.min(
          (_photo.width - _edge * 2) / _before.width,
          (_photo.height - _edge * 2) / _before.height,
        ),
      );
      next = _inside(
        Rect.fromCenter(
          center: _before.center + (at.localFocalPoint - _from) / _fit,
          width: _before.width * scale,
          height: _before.height * scale,
        ),
      );
    } else {
      final by = (at.localFocalPoint - _from) / _fit;
      final room = _photo.deflate(_edge);
      next = grip.x == 0 && grip.y == 0
          ? _inside(_before.shift(by))
          : Rect.fromLTRB(
              grip.x < 0
                  ? (_before.left + by.dx).clamp(room.left, _before.right - _least)
                  : _before.left,
              grip.y < 0
                  ? (_before.top + by.dy).clamp(room.top, _before.bottom - _least)
                  : _before.top,
              grip.x > 0
                  ? (_before.right + by.dx).clamp(_before.left + _least, room.right)
                  : _before.right,
              grip.y > 0
                  ? (_before.bottom + by.dy).clamp(_before.top + _least, room.bottom)
                  : _before.bottom,
            );
    }
    setState(() => _frames = [..._frames.take(_frames.length - 1), next]);
  }

  void _make() {
    final old = _made;
    // From left to right and down, as they lie on the photo.
    final frames = [..._frames]
      ..sort((a, b) {
        final row = (a.center.dy - b.center.dy).abs() < math.min(a.height, b.height) / 2;
        return row ? a.left.compareTo(b.left) : a.top.compareTo(b.top);
      });
    setState(
      () => _made = [
        for (final frame in frames)
          () {
            final scale = (560 / frame.longestSide).clamp(0.2, 2.0);
            final picture = Offset.zero & frame.size * scale;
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
                onScaleStart: (at) => _down(at.localFocalPoint),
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
        tr('Drag a frame to what you like, and its corners to make it fit.'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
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
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Wrap(
        children: [
          for (final (index, color) in PostagePage.papers.indexed)
            Semantics(
              button: true,
              selected: color == _paper,
              label: tr('Paper {number}', {'number': index + 1}),
              child: InkResponse(
                radius: 26,
                onTap: () {
                  _paper = color;
                  _make();
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: color == _paper
                          ? Border.all(color: Theme.of(context).colorScheme.primary, width: 3)
                          : Border.all(color: const Color(0x383C230F)),
                    ),
                  ),
                ),
              ),
            ),
        ],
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
  final List<Rect> frames;
  final double fit;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(canvas: canvas, rect: Offset.zero & size, image: photo, fit: BoxFit.fill);
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x73000000));
    for (final (index, frame) in frames.indexed) {
      final box = Rect.fromPoints(frame.topLeft * fit, frame.bottomRight * fit);
      paintPostage(canvas, photo, frame, box, paper);
      if (index < frames.length - 1) continue;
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
    }
  }

  @override
  bool shouldRepaint(_FramesPainter old) =>
      !identical(old.frames, frames) || old.fit != fit || old.paper != paper;
}
