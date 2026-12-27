import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'canvas_words.dart';
import 'paint.dart';
import 'things.dart' show smoothLine;

/// A sticker as cut: a PNG, and how high it is to its width.
typedef CutOut = ({List<int> png, double ratio});

/// Cutting a sticker out of a photo: go around the thing with a finger.
class CutPage extends StatefulWidget {
  const CutPage(this.photo, {super.key});

  final ui.Image photo;

  @override
  State<CutPage> createState() => _CutPageState();
}

class _CutPageState extends State<CutPage> {
  List<Offset> _line = [];
  ui.Image? _cut;
  double _edge = 14;
  bool _busy = false;

  Size get _photo => Size(widget.photo.width.toDouble(), widget.photo.height.toDouble());

  void _finish() {
    if (_line.length < 8) return setState(() => _line = []);
    var box = Rect.fromPoints(_line.first, _line.first);
    for (final point in _line) {
      box = box.expandToInclude(Rect.fromPoints(point, point));
    }
    box = box.intersect(Offset.zero & _photo);
    if (box.width < 30 || box.height < 30) return setState(() => _line = []);
    _make(box);
  }

  Rect? _box;
  void _make(Rect box) {
    _box = box;
    // As a sticker it's no larger than this many points.
    final scale = math.min(1.0, 520 / box.longestSide);
    final around = smoothLine([..._line, _line.first], step: box.longestSide / 90, rounds: 2);
    final outline = Path()..addPolygon([for (final point in around) point - box.topLeft], true);
    final old = _cut;
    setState(() {
      _cut = cutOut(
        (canvas) => canvas
          ..scale(scale)
          ..clipPath(outline)
          ..drawImage(widget.photo, -box.topLeft, Paint()..filterQuality = FilterQuality.medium),
        box.size * scale,
        edge: _edge,
      );
    });
    old?.dispose();
  }

  Future<void> _keep() async {
    setState(() => _busy = true);
    final cut = _cut!;
    final bytes = await cut.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted || bytes == null) return;
    Navigator.pop<CutOut>(context, (
      png: bytes.buffer.asUint8List(),
      ratio: cut.height / cut.width,
    ));
  }

  @override
  void dispose() {
    _cut?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(say('Foto jadi stiker', 'Photo to sticker'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _cut == null
                    ? LayoutBuilder(
                        builder: (context, box) {
                          final fit = math.min(
                            box.maxWidth / _photo.width,
                            box.maxHeight / _photo.height,
                          );
                          return Center(
                            child: GestureDetector(
                              onPanStart: (at) => setState(() => _line = [at.localPosition / fit]),
                              onPanUpdate: (at) =>
                                  setState(() => _line = [..._line, at.localPosition / fit]),
                              onPanEnd: (_) => _finish(),
                              child: CustomPaint(
                                size: _photo * fit,
                                painter: _PhotoPainter(widget.photo, _line, fit),
                              ),
                            ),
                          );
                        },
                      )
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 340, maxHeight: 420),
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              boxShadow: [BoxShadow(color: Color(0x00000000))],
                            ),
                            child: RawImage(image: _cut, fit: BoxFit.contain),
                          ),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                _cut == null
                    ? say(
                        'Lingkari bendanya dengan jari, sedekat mungkin.',
                        'Go around the thing with your finger, as close as you can.',
                      )
                    : say('Jadi! Mau setebal apa tepi putihnya?', 'Done! How wide a white edge?'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (_cut != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Slider(
                  value: _edge,
                  max: 30,
                  onChanged: (value) => setState(() => _edge = value),
                  onChangeEnd: (_) => _make(_box!),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _cut?.dispose();
                                _cut = null;
                                _line = [];
                              }),
                        child: Text(say('Ulangi', 'Again')),
                      ),
                    ),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _keep,
                        child: Text(say('Simpan stiker', 'Keep sticker')),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PhotoPainter extends CustomPainter {
  const _PhotoPainter(this.photo, this.line, this.fit);

  final ui.Image photo;
  final List<Offset> line;
  final double fit;

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(canvas: canvas, rect: Offset.zero & size, image: photo, fit: BoxFit.fill);
    if (line.length < 2) return;
    final path = Path()..addPolygon([for (final point in line) point * fit], false);
    for (final (color, width) in [(const Color(0x8C000000), 7.0), (const Color(0xFFFFBB2C), 4.0)]) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = width,
      );
    }
  }

  @override
  bool shouldRepaint(_PhotoPainter old) => !identical(old.line, line) || old.fit != fit;
}
