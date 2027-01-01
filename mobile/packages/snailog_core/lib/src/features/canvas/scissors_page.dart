import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'canvas_page.dart' show journalTable;
import 'cut_moves.dart';
import 'page_painter.dart' show paintPaper;
import 'paint.dart';
import 'photo_cuts.dart';
import 'shelf.dart' show Paper;
import 'things.dart';
import 'things_in_photo.dart';

/// Cutting something out of a photo that's on the page: a finger goes around it, or the phone
/// finds it. What it gives back is only the lines, those of each thing by themselves; the photo
/// stays as it is.
class ScissorsPage extends StatefulWidget {
  const ScissorsPage(
    this.picture, {
    required this.photo,
    required this.paper,
    required this.page,
    required this.pictures,
    super.key,
  });

  final ui.Image picture;
  final Photo photo;

  /// What it lies on, seen around it and through the holes it has already.
  final Paper paper;
  final Size page;
  final Pictures pictures;

  @override
  State<ScissorsPage> createState() => _ScissorsPageState();
}

class _ScissorsPageState extends State<ScissorsPage> with TickerProviderStateMixin {
  /// Of its own: whoever gave it can let go of it as soon as this page is on its way out.
  late final ui.Image _picture = widget.picture.clone();

  /// All lines are in the photo's own measure, its middle being zero.
  late final Photo _photo = widget.photo.posed(const Pose(Offset.zero)) as Photo;

  /// Of the finger, as long as it's on its way.
  List<Offset> _line = const [];
  bool _drawing = false;

  /// What can be cut out: one that was drawn, or all that was found; and which of them will.
  List<List<List<Offset>>> _things = const [];
  Set<int> _taken = {};

  bool _looking = false;
  bool _downloading = false;
  String? _note;

  late final _sweep = AnimationController(vsync: this, duration: const Duration(seconds: 2));
  late final _snip = AnimationController(vsync: this);
  List<Cut>? _cut;

  double _zoom = 1;
  Offset _shift = Offset.zero;

  List<List<Offset>> get _chosen => [for (final index in _taken) ..._things[index]];

  @override
  void dispose() {
    _sweep.dispose();
    _snip.dispose();
    _picture.dispose();
    super.dispose();
  }

  // ---- the finger; two of them come closer

  /// Where the photo lies on the board, before it was brought closer.
  Pose _lying = const Pose(Offset.zero);
  Pose get _pose => Pose(_lying.at + _shift, turn: _lying.turn, scale: _lying.scale * _zoom);

  void _lay(Size board) {
    // As it lies on the page, unless it's on its side there.
    final turn = widget.photo.pose.turn;
    final slant = turn.abs() < 0.2 ? turn : 0.0;
    final size = _photo.size;
    final (cos, sin) = (math.cos(slant).abs(), math.sin(slant).abs());
    final (wide, high) = (
      size.width * cos + size.height * sin,
      size.width * sin + size.height * cos,
    );
    _lying = Pose(
      board.center(Offset.zero),
      turn: slant,
      scale: math.min((board.width - 20) / wide, (board.height - 24) / high),
    );
  }

  final Map<int, Offset> _fingers = {};
  bool _pinched = false;
  Offset _from = Offset.zero;
  ({double apart, Offset middle, double zoom, Offset shift})? _pinch;

  Offset _onPhoto(Offset point) {
    final (spot, inner) = (_pose.inside(point), _photo.inner);
    return Offset(spot.dx.clamp(inner.left, inner.right), spot.dy.clamp(inner.top, inner.bottom));
  }

  void _down(PointerDownEvent at) {
    if (_cut != null) return _done();
    _fingers[at.pointer] = at.localPosition;
    if (_fingers.length == 1) {
      _from = at.localPosition;
      _pinched = false;
      _line = [_onPhoto(at.localPosition)];
    } else if (_fingers.length == 2) {
      final [a, b] = [..._fingers.values];
      _pinch = (
        apart: math.max(20, (a - b).distance),
        middle: (a + b) / 2,
        zoom: _zoom,
        shift: _shift,
      );
      setState(() {
        _pinched = true;
        _drawing = false;
        _line = const [];
      });
    }
  }

  void _move(PointerMoveEvent at) {
    if (!_fingers.containsKey(at.pointer)) return;
    _fingers[at.pointer] = at.localPosition;
    if (_pinch case final pinch? when _fingers.length > 1) {
      final [a, b, ...] = [..._fingers.values];
      setState(() {
        _zoom = (pinch.zoom * (a - b).distance / pinch.apart).clamp(1, 6);
        // What was between the fingers stays there.
        final middle = _lying.at;
        final shift =
            (a + b) / 2 - middle - (pinch.middle - middle - pinch.shift) * (_zoom / pinch.zoom);
        final room = _photo.size.longestSide * _lying.scale * (_zoom - 1) / 2;
        _shift = Offset(shift.dx.clamp(-room, room), shift.dy.clamp(-room, room));
      });
      return;
    }
    if (_pinched) return;
    if (!_drawing) {
      if ((at.localPosition - _from).distance < 6) return;
      _stopLooking();
      _drawing = true;
      _note = null;
      _things = const [];
      _taken = {};
    }
    setState(() => _line = [..._line, _onPhoto(at.localPosition)]);
  }

  void _up(PointerEvent at) {
    if (_fingers.remove(at.pointer) == null) return;
    if (_fingers.length < 2) _pinch = null;
    if (_fingers.isNotEmpty || _pinched) return;
    if (!_drawing) {
      if (at is PointerUpEvent) _tapped(_onPhoto(at.localPosition));
      return;
    }
    _drawing = false;
    final loop = tidyLoop(_line);
    final box = loop.isEmpty ? Rect.zero : pathOf([loop]).getBounds();
    final least = _photo.inner.longestSide * 0.025;
    setState(() {
      _line = const [];
      if (box.width < least || box.height < least) return;
      if (!hasSome(_photo, keptCut(_photo, [loop]))) {
        _note = tr('There’s nothing left to cut there.');
        return;
      }
      _things = [
        [loop],
      ];
      _taken = {0};
    });
  }

  /// Of what was found, something can be left out or taken along.
  void _tapped(Offset spot) {
    if (_things.length < 2) return;
    for (final (index, loops) in _things.indexed) {
      if (!pathOf(loops).contains(spot)) continue;
      setState(
        () => _taken = _taken.contains(index) ? _taken.difference({index}) : {..._taken, index},
      );
      return;
    }
  }

  void _again() => setState(() {
    _stopLooking();
    _things = const [];
    _taken = {};
    _note = null;
    _zoom = 1;
    _shift = Offset.zero;
  });

  // ---- the phone looks by itself

  int _search = 0;

  void _stopLooking() {
    _search++;
    _looking = false;
    _sweep.stop();
  }

  Future<void> _look() async {
    final search = ++_search;
    setState(() {
      _looking = true;
      _downloading = false;
      _note = null;
      _things = const [];
      _taken = {};
      _zoom = 1;
      _shift = Offset.zero;
    });
    unawaited(_sweep.repeat());
    final (:image, :scale) = seenOf(_photo, _picture);
    final things = <List<List<Offset>>>[];
    try {
      final found = await thingsIn(
        image,
        onDownloading: () {
          if (mounted && search == _search) setState(() => _downloading = true);
        },
      );
      final corner = _photo.inner.topLeft;
      for (final one in found) {
        if (mounted && search == _search && things.length < 8) {
          final loops = [
            for (final loop in (await outlinesOf(one.picture)).take(10))
              [for (final point in loop) corner + (point + one.at) / scale],
          ];
          if (loops.isNotEmpty && hasSome(_photo, keptCut(_photo, loops))) things.add(loops);
        }
        one.picture.dispose();
      }
    } finally {
      image.dispose();
    }
    if (!mounted || search != _search) return;
    setState(() {
      _stopLooking();
      _things = things;
      _taken = {if (things.isNotEmpty) 0};
      if (things.isEmpty) _note = tr('Nothing found by itself. Go around it with your finger.');
    });
    if (things.isNotEmpty) unawaited(HapticFeedback.selectionClick());
  }

  // ---- and then it's cut

  void _go() {
    if (_taken.isEmpty || _cut != null) return;
    final loops = _chosen;
    // Each thing comes off by itself.
    setState(() => _cut = [for (final index in _taken) keptCut(_photo, _things[index])]);
    if (MediaQuery.disableAnimationsOf(context)) return _done();
    _snip.duration = cuttingTime(loops, _pose.scale) * 0.7;
    unawaited(_snip.forward(from: 0).whenComplete(_done));
  }

  bool _gone = false;

  void _done() {
    if (_gone || !mounted) return;
    _gone = true;
    unawaited(HapticFeedback.mediumImpact());
    Navigator.pop<List<Cut>>(context, _cut);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ready = _taken.isNotEmpty && _cut == null;
    return Scaffold(
      backgroundColor: journalTable(context),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Close'),
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                  Expanded(
                    child: Text(
                      tr('Cut out'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: colors.surfaceContainerLowest,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _looking || _cut != null ? null : _look,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            const Icon(Icons.auto_awesome_outlined, size: 20),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 170),
                              child: Text(
                                tr('Find it for me'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: LayoutBuilder(
                  builder: (context, box) {
                    _lay(box.biggest);
                    final pose = _pose;
                    final start = _things.isEmpty || _cut != null || _taken.isEmpty
                        ? null
                        : _start(pose);
                    return Semantics(
                      label: tr('Go around it with your finger'),
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: _down,
                        onPointerMove: _move,
                        onPointerUp: _up,
                        onPointerCancel: _up,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: CustomPaint(
                                  painter: _BoardPainter(
                                    photo: _photo,
                                    picture: _picture,
                                    pose: pose,
                                    paper: widget.paper,
                                    page: widget.page,
                                    pictures: widget.pictures,
                                  ),
                                ),
                              ),
                              RepaintBoundary(
                                child: CustomPaint(
                                  painter: _LinesPainter(
                                    photo: _photo,
                                    pose: pose,
                                    line: _line,
                                    things: _things,
                                    taken: _taken,
                                    snip: _cut == null ? null : _snip,
                                    dashes: colors.primary,
                                    grip: colors.tertiary,
                                  ),
                                ),
                              ),
                              if (_looking)
                                RepaintBoundary(
                                  child: CustomPaint(painter: LookingPainter(_sweep)),
                                ),
                              if (start != null)
                                Positioned(
                                  left: start.dx - 22,
                                  top: start.dy - 22,
                                  child: IgnorePointer(
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: colors.surfaceContainerLowest,
                                        shape: BoxShape.circle,
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Color(0x40321E0A),
                                            blurRadius: 6,
                                            offset: Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Icon(Icons.content_cut_rounded, color: colors.primary),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Material(
              color: colors.surfaceContainerLowest,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _cut != null
                            ? tr('Snip, snip…')
                            : _looking
                            ? _downloading
                                  ? tr('Getting the automatic scissors ready. Only this once.')
                                  : tr('Looking for the thing…')
                            : _note ??
                                  (_things.length > 1
                                      ? tr('Tap what should come along')
                                      : tr('Go around it with your finger')),
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr(
                          'The piece comes off, and the photo has a hole on this page. The photo itself is kept whole.',
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            flex: 9,
                            child: FilledButton.tonalIcon(
                              onPressed: ready || _looking ? _again : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: colors.surfaceContainerHighest,
                                foregroundColor: colors.onSurface,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                              ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(tr('Again'), maxLines: 1),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 16,
                            child: FilledButton.icon(
                              onPressed: ready ? _go : null,
                              icon: const Icon(Icons.content_cut_rounded),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(tr('Cut out'), maxLines: 1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The scissors wait where the line begins, on its left.
  Offset? _start(Pose pose) {
    final loops = _chosen;
    if (loops.isEmpty) return null;
    return [for (final point in loops.first) pose.outside(point)]
        .reduce((a, b) => b.dx < a.dx ? b : a);
  }
}

/// The photo as it is on the page, on a bit of its paper.
class _BoardPainter extends CustomPainter {
  _BoardPainter({
    required this.photo,
    required this.picture,
    required this.pose,
    required this.paper,
    required this.page,
    required this.pictures,
  });

  final Photo photo;
  final ui.Image picture;
  final Pose pose;
  final Paper paper;
  final Size page;
  final Pictures pictures;

  @override
  void paint(Canvas canvas, Size size) {
    final measure = math.max(size.width / page.width, size.height / page.height);
    canvas
      ..save()
      ..scale(measure);
    paintPaper(canvas, page, paper, pictures);
    canvas
      ..restore()
      ..translate(pose.at.dx, pose.at.dy)
      ..rotate(pose.turn)
      ..scale(pose.scale);
    paintPhoto(canvas, photo, picture);
  }

  @override
  bool shouldRepaint(_BoardPainter old) =>
      old.pose.at != pose.at || old.pose.scale != pose.scale || !identical(old.picture, picture);
}

class _LinesPainter extends CustomPainter {
  _LinesPainter({
    required this.photo,
    required this.pose,
    required this.line,
    required this.things,
    required this.taken,
    required this.snip,
    required this.dashes,
    required this.grip,
  }) : super(repaint: snip);

  final Photo photo;
  final Pose pose;
  final List<Offset> line;
  final List<List<List<Offset>>> things;
  final Set<int> taken;

  /// How far the scissors are, once they're at work.
  final Animation<double>? snip;
  final Color dashes;
  final Color grip;

  Path _onScreen(List<Offset> points, {bool closed = true}) =>
      Path()..addPolygon([for (final point in points) pose.outside(point)], closed);

  void _sew(Canvas canvas, Path path, {double strength = 1}) {
    canvas.drawPath(
      path,
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, strength)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 6,
    );
    final sewn = Path();
    for (final way in path.computeMetrics()) {
      for (var at = 0.0; at < way.length; at += 17) {
        sewn.addPath(way.extractPath(at, math.min(way.length, at + 10)), Offset.zero);
      }
    }
    canvas.drawPath(
      sewn,
      Paint()
        ..color = dashes.withValues(alpha: strength)
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (line.length > 1) _sew(canvas, _onScreen(line, closed: false));
    if (things.isEmpty) return;
    final chosen = [for (final index in taken) ...things[index]];
    // All but what will be cut out is darker; through its holes the page is as light as it was.
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: photo.size.width,
      height: photo.size.height,
    );
    var rest = Path()..addRect(box);
    if (openIn(photo) case final open?) rest = combined(PathOperation.difference, rest, open);
    if (chosen.isNotEmpty) rest = combined(PathOperation.difference, rest, pathOf(chosen));
    canvas
      ..save()
      ..translate(pose.at.dx, pose.at.dy)
      ..rotate(pose.turn)
      ..scale(pose.scale)
      ..drawPath(rest, Paint()..color = const Color(0x732B1D10))
      ..restore();
    for (final (index, loops) in things.indexed) {
      if (taken.contains(index)) continue;
      for (final loop in loops) {
        _sew(canvas, _onScreen(loop), strength: 0.45);
      }
    }
    final done = snip == null ? 0.0 : Curves.easeInOutSine.transform(snip!.value);
    for (final (index, loop) in chosen.indexed) {
      final path = _onScreen(loop);
      _sew(canvas, path);
      if (snip == null) continue;
      final way = path.computeMetrics().first;
      canvas.drawPath(
        way.extractPath(0, way.length * done),
        Paint()
          ..color = const Color(0xFFFFFDF8)
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 7,
      );
      if (index > 0 || done >= 1) continue;
      final at = way.length * done;
      final tip = way.getTangentForOffset(at)!.position;
      // They turn with the line as a hand would, not with every little bend of it.
      final behind = way.getTangentForOffset(math.max(0, at - 14))!.position;
      final ahead = way.getTangentForOffset(math.min(way.length, at + 14))!.position;
      canvas
        ..save()
        ..translate(tip.dx, tip.dy)
        ..rotate((ahead - behind).direction)
        ..scale(1.5);
      paintScissors(canvas, 0.2 + 0.24 * math.sin(snip!.value * 60).abs(), grip);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) =>
      !identical(old.line, line) ||
      !identical(old.things, things) ||
      !identical(old.taken, taken) ||
      old.snip != snip ||
      old.pose.at != pose.at ||
      old.pose.scale != pose.scale;
}
