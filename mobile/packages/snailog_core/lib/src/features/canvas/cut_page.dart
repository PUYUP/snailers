import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'canvas_words.dart';
import 'paint.dart';
import 'things.dart' show smoothLine;
import 'things_in_photo.dart';

/// A sticker as cut: a PNG, and how high it is to its width.
typedef CutOut = ({List<int> png, double ratio});

/// Cutting a sticker out of a photo: the phone finds the things in it, or else a finger goes
/// around one.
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

  bool _looking = true;
  bool _downloading = false;
  List<Found> _found = const [];
  final Set<int> _taken = {};

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    final found = await thingsIn(
      widget.photo,
      onDownloading: () {
        if (mounted) setState(() => _downloading = true);
      },
    );
    if (!mounted || !_looking) {
      for (final one in found) {
        one.picture.dispose();
      }
      return;
    }
    setState(() {
      _looking = false;
      _found = found;
    });
    if (found.isNotEmpty) _take({0});
  }

  /// The found things that are on the sticker together.
  void _take(Set<int> taken) {
    if (taken.isEmpty) return;
    _taken
      ..clear()
      ..addAll(taken);
    _make(
      [for (final index in taken) _place(_found[index])]
          .reduce((box, other) => box.expandToInclude(other)),
    );
  }

  Rect _place(Found one) =>
      one.at & Size(one.picture.width.toDouble(), one.picture.height.toDouble());

  /// By finger, from the start.
  void _byHand() => setState(() {
    _looking = false;
    _cut?.dispose();
    _cut = null;
    _taken.clear();
    _line = [];
  });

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
    final smooth = Paint()..filterQuality = FilterQuality.medium;
    void draw(Canvas canvas) {
      canvas.scale(scale);
      if (_taken.isNotEmpty) {
        for (final index in _taken) {
          final one = _found[index];
          canvas.drawImage(one.picture, one.at - box.topLeft, smooth);
        }
        return;
      }
      final around = smoothLine([..._line, _line.first], step: box.longestSide / 90, rounds: 2);
      canvas
        ..clipPath(Path()..addPolygon([for (final point in around) point - box.topLeft], true))
        ..drawImage(widget.photo, -box.topLeft, smooth);
    }

    final old = _cut;
    setState(() {
      _cut = cutOut(draw, box.size * scale, edge: _edge);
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
    for (final one in _found) {
      one.picture.dispose();
    }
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
                              onPanStart: (at) => setState(() {
                                _looking = false;
                                _line = [at.localPosition / fit];
                              }),
                              onPanUpdate: (at) =>
                                  setState(() => _line = [..._line, at.localPosition / fit]),
                              onPanEnd: (_) => _finish(),
                              child: CustomPaint(
                                size: _photo * fit,
                                painter: _PhotoPainter(widget.photo, _line, fit),
                                child: _looking
                                    ? const ColoredBox(
                                        color: Color(0x59000000),
                                        child: Center(
                                          child: CircularProgressIndicator(color: Colors.white),
                                        ),
                                      )
                                    : null,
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
                _looking
                    ? _downloading
                          ? say(
                              'Menyiapkan gunting otomatis. Hanya sekali ini.',
                              'Getting the automatic scissors ready. Only this once.',
                            )
                          : say('Mencari bendanya…', 'Looking for the thing…')
                    : _cut == null
                    ? say(
                        'Lingkari bendanya dengan jari, sedekat mungkin.',
                        'Go around the thing with your finger, as close as you can.',
                      )
                    : say('Jadi! Mau setebal apa tepi putihnya?', 'Done! How wide a white edge?'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (_looking)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextButton(
                  onPressed: _byHand,
                  child: Text(say('Lingkari sendiri', 'Go around it myself')),
                ),
              ),
            if (_cut != null && _taken.isNotEmpty && _found.length > 1)
              SizedBox(
                height: 76,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                  children: [
                    for (final (index, one) in _found.indexed)
                      _FoundPick(
                        one.picture,
                        label: say('Benda ${index + 1}', 'Thing ${index + 1}'),
                        on: _taken.contains(index),
                        onTap: () => _take(
                          _taken.contains(index) ? _taken.difference({index}) : {..._taken, index},
                        ),
                      ),
                  ],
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
                        onPressed: _busy ? null : _byHand,
                        child: Text(
                          _taken.isEmpty
                              ? say('Ulangi', 'Again')
                              : say('Lingkari sendiri', 'By hand'),
                          textAlign: TextAlign.center,
                        ),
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

/// One of the things found, to have on the sticker or not.
class _FoundPick extends StatelessWidget {
  const _FoundPick(this.picture, {required this.label, required this.on, required this.onTap});

  final ui.Image picture;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: on,
        label: label,
        child: Material(
          color: colors.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: on ? BorderSide(color: colors.primary, width: 3) : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox.square(
              dimension: 68,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: RawImage(image: picture),
              ),
            ),
          ),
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
