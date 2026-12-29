import 'dart:ui' as ui;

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
  /// Of its own: whoever gave it can let go of it as soon as this page is on its way out.
  late final ui.Image _whole = widget.photo.clone();
  late final Size _photo = Size(_whole.width.toDouble(), _whole.height.toDouble());

  /// Width to height; that of the whole photo when it's null.
  late final Map<String, double?> _shapes = {
    tr('Whole photo'): null,
    tr('Square'): 1,
    tr('Upright'): 3 / 4,
    tr('Lying down'): 4 / 3,
  };
  double? _chosen;
  late final _framing = Framing(
    _photo,
    middle: widget.part.center.scale(_photo.width, _photo.height),
    turn: widget.tilt,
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
    _framing.near(part.width, _shape);
  }

  @override
  void dispose() {
    _whole.dispose();
    super.dispose();
  }

  double _shapeOf(double? chosen) {
    if (chosen != null) return chosen;
    final lying = (_framing.turn / quarterTurn).round().isOdd;
    return lying ? _photo.height / _photo.width : _photo.width / _photo.height;
  }

  double get _shape => _shapeOf(_chosen);
  TurnedFrame get _frame => _framing.frame(_shape);

  void _keep() {
    final frame = _frame;
    final (:part, :tilt) = partOf(frame, _photo);
    Navigator.pop<Crop>(context, (
      part: part,
      tilt: tilt,
      ratio: frame.box.height / frame.box.width,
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
                      onScaleStart: (at) => _framing.start(at, _shape),
                      onScaleUpdate: (at) =>
                          setState(() => _framing.update(at, _shape, box.maxWidth)),
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _PartPainter(_whole, _frame),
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
          _framing.row(() => setState(() {})),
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
                      _framing.zoom = 1;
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
