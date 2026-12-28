import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'turned_frame.dart';

/// The part of a photo that's to be seen, from 0 to 1, how far it's turned on the photo, and its
/// height to its width.
typedef Crop = ({Rect part, double tilt, double ratio});

/// Choosing the part of a photo that's on the page: its shape, and by finger what's in it.
class CropPage extends StatefulWidget {
  const CropPage(this.photo, {required this.part, this.tilt = 0, super.key});

  final ui.Image photo;
  final Rect part;
  final double tilt;

  @override
  State<CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<CropPage> {
  late final Size _photo = Size(widget.photo.width.toDouble(), widget.photo.height.toDouble());

  /// Width to height; that of the whole photo when it's null.
  late final Map<String, double?> _shapes = {
    tr('Whole photo'): null,
    tr('Square'): 1,
    tr('Upright'): 3 / 4,
    tr('Lying down'): 4 / 3,
  };
  double? _chosen;
  late double _zoom;
  late Offset _middle = widget.part.center.scale(_photo.width, _photo.height);

  /// Of the frame on the photo; to the eye it's the photo that turns, the other way.
  late double _turn = widget.tilt;
  double _straight = 0;
  ({double zoom, Offset middle, double turn, Offset from}) _began = (
    zoom: 1,
    middle: Offset.zero,
    turn: 0,
    from: Offset.zero,
  );

  @override
  void initState() {
    super.initState();
    final part = Size(widget.part.width * _photo.width, widget.part.height * _photo.height);
    final now = part.width / part.height;
    _chosen = _shapes.values.reduce(
      (best, one) =>
          (_shapeOf(one) / now - 1).abs() < (_shapeOf(best) / now - 1).abs() - 0.001 ? one : best,
    );
    _zoom = (_widest / part.width).clamp(1.0, 6.0);
  }

  double _shapeOf(double? chosen) {
    if (chosen != null) return chosen;
    final lying = (_turn / quarterTurn).round().isOdd;
    return lying ? _photo.height / _photo.width : _photo.width / _photo.height;
  }

  double get _shape => _shapeOf(_chosen);

  /// Of the largest frame that's on the photo with all its corners.
  double get _widest {
    final (c, s) = (math.cos(_turn).abs(), math.sin(_turn).abs());
    return math.min(_photo.width / (c + s / _shape), _photo.height / (s + c / _shape));
  }

  TurnedFrame get _frame {
    final wide = _widest / _zoom;
    return TurnedFrame(
      Rect.fromCenter(center: _middle, width: wide, height: wide / _shape),
      _turn,
    ).inside(Offset.zero & _photo);
  }

  void _turnTo(double turn) {
    final to = nearlyStraight(turn);
    if (to != turn && _turn != to) unawaited(HapticFeedback.selectionClick());
    setState(() => _turn = to);
  }

  void _keep() {
    final TurnedFrame(:box, :turn) = _frame;
    final part = Rect.fromLTRB(
      box.left / _photo.width,
      box.top / _photo.height,
      box.right / _photo.width,
      box.bottom / _photo.height,
    );
    Navigator.pop<Crop>(context, (
      // A hair over the side can come from counting; what's turned can be further out.
      part: turn == 0 ? part.intersect(const Rect.fromLTRB(0, 0, 1, 1)) : part,
      tilt: math.atan2(math.sin(turn), math.cos(turn)),
      ratio: box.height / box.width,
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Crop the photo'))),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: AspectRatio(
                  aspectRatio: _shape,
                  child: LayoutBuilder(
                    builder: (context, box) => GestureDetector(
                      onScaleStart: (at) => _began = (
                        zoom: _zoom,
                        middle: _frame.center,
                        turn: _turn,
                        from: at.localFocalPoint,
                      ),
                      onScaleUpdate: (at) {
                        final (:zoom, :middle, :turn, :from) = _began;
                        _zoom = (zoom * at.scale).clamp(1.0, 6.0);
                        if (at.pointerCount > 1) _turnTo(turn - at.rotation);
                        final frame = _frame;
                        final dots = frame.box.width / box.maxWidth;
                        setState(
                          () => _middle = middle - frame.across((at.localFocalPoint - from) * dots),
                        );
                      },
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _PartPainter(widget.photo, _frame),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Text(
            tr('Drag or pinch to choose the part, and turn it if it’s crooked.'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          TurnRow(
            tilt: -tiltOf(_turn),
            onStart: () => _straight = _turn - tiltOf(_turn),
            onTilt: (tilt) => _turnTo(_straight - tilt),
            onQuarter: () => _turnTo(_turn - quarterTurn),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            child: Row(
              spacing: 8,
              children: [
                for (final MapEntry(key: label, value: shape) in _shapes.entries)
                  ChoiceChip(
                    label: Text(label),
                    selected: shape == _chosen,
                    onSelected: (_) => setState(() {
                      _chosen = shape;
                      _zoom = 1;
                    }),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _keep, child: Text(tr('Done'))),
            ),
          ),
        ],
      ),
    ),
  );
}

class _PartPainter extends CustomPainter {
  const _PartPainter(this.photo, this.frame);

  final ui.Image photo;
  final TurnedFrame frame;

  @override
  void paint(Canvas canvas, Size size) {
    paintTurned(canvas, photo, frame, Offset.zero & size);
    final line = Paint()
      ..color = const Color(0x73FFFFFF)
      ..strokeWidth = 1;
    for (final at in const [1 / 3, 2 / 3]) {
      canvas
        ..drawLine(Offset(size.width * at, 0), Offset(size.width * at, size.height), line)
        ..drawLine(Offset(0, size.height * at), Offset(size.width, size.height * at), line);
    }
  }

  @override
  bool shouldRepaint(_PartPainter old) =>
      old.frame.box != frame.box || old.frame.turn != frame.turn || !identical(old.photo, photo);
}
