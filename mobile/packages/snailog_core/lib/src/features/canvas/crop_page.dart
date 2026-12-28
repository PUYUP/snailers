import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'paper_photo.dart';

/// The part of a photo that's to be seen, from 0 to 1, and its height to its width.
typedef Crop = ({Rect part, double ratio});

/// Choosing the part of a photo that's on the page: its shape, and by finger what's in it.
class CropPage extends StatefulWidget {
  const CropPage(this.photo, {required this.part, super.key});

  final ui.Image photo;
  final Rect part;

  @override
  State<CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<CropPage> {
  late final Size _photo = Size(widget.photo.width.toDouble(), widget.photo.height.toDouble());

  /// Width to height.
  late final Map<String, double> _shapes = {
    tr('Whole photo'): _photo.width / _photo.height,
    tr('Square'): 1,
    tr('Upright'): 3 / 4,
    tr('Lying down'): 4 / 3,
  };
  late double _shape;
  late double _zoom;
  late Offset _middle = widget.part.center;
  (double, Offset, Offset) _began = (1, Offset.zero, Offset.zero);

  @override
  void initState() {
    super.initState();
    final part = Size(widget.part.width * _photo.width, widget.part.height * _photo.height);
    final now = part.width / part.height;
    _shape = _shapes.values.reduce(
      (best, one) => (one / now - 1).abs() < (best / now - 1).abs() - 0.001 ? one : best,
    );
    _zoom = 1;
    _zoom = (_part.width / part.width).clamp(1.0, 6.0);
  }

  Rect get _part => paperPart(_photo, Size(_shape, 1), zoom: _zoom, middle: _middle);

  void _keep() {
    final part = _part;
    Navigator.pop<Crop>(context, (
      part: Rect.fromLTRB(
        part.left / _photo.width,
        part.top / _photo.height,
        math.min(1, part.right / _photo.width),
        math.min(1, part.bottom / _photo.height),
      ),
      ratio: part.height / part.width,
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
                      onScaleStart: (at) => _began = (_zoom, _part.center, at.localFocalPoint),
                      onScaleUpdate: (at) => setState(() {
                        final (zoom, middle, from) = _began;
                        _zoom = (zoom * at.scale).clamp(1.0, 6.0);
                        final dots = _part.width / box.maxWidth;
                        final to = middle - (at.localFocalPoint - from) * dots;
                        _middle = Offset(to.dx / _photo.width, to.dy / _photo.height);
                      }),
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _PartPainter(widget.photo, _part),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Text(
            tr('Drag or pinch to choose the part.'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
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
                    selected: shape == _shape,
                    onSelected: (_) => setState(() {
                      _shape = shape;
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
  const _PartPainter(this.photo, this.part);

  final ui.Image photo;
  final Rect part;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawImageRect(photo, part, all, Paint()..filterQuality = FilterQuality.medium);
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
  bool shouldRepaint(_PartPainter old) => old.part != part || !identical(old.photo, photo);
}
