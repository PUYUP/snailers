import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../theme/palette.dart';
import 'cut_moves.dart';
import 'paint.dart';
import 'tag_spot.dart';
import 'things.dart' show smoothLine;
import 'things_in_photo.dart';

/// A sticker as cut: a PNG, how high it is to its width, and the hashtags it got.
typedef CutOut = ({List<int> png, double ratio, List<String> tags});

/// Cutting a sticker out of a photo: the phone finds the things in it, or else a finger goes
/// around one.
class CutPage extends StatefulWidget {
  const CutPage(this.photo, {this.bare = false, this.known = const [], super.key});

  final ui.Image photo;

  /// Only the thing itself, without a white edge: not to be a sticker.
  final bool bare;

  /// Hashtags used before.
  final List<String> known;

  @override
  State<CutPage> createState() => _CutPageState();
}

class _CutPageState extends State<CutPage> with TickerProviderStateMixin {
  /// Of its own: whoever gave it can let go of it as soon as this page is on its way out.
  late final ui.Image _whole = widget.photo.clone();
  List<Offset> _line = [];
  ui.Image? _cut;
  List<String> _tags = const [];
  late double _edge = widget.bare ? 0 : 14;
  bool _busy = false;

  bool _looking = true;
  bool _downloading = false;
  List<Found> _found = const [];
  final Set<int> _taken = {};

  late final _sweep = AnimationController(vsync: this, duration: const Duration(seconds: 2));
  late final _snip = AnimationController(vsync: this);

  /// What the scissors go along, on the photo; none when they're not at work.
  List<List<Offset>>? _snipping;

  @override
  void initState() {
    super.initState();
    unawaited(_sweep.repeat());
    unawaited(_look());
  }

  Future<void> _look() async {
    final found = await thingsIn(
      _whole,
      onDownloading: () {
        if (mounted) setState(() => _downloading = true);
      },
    );
    final loops = found.isEmpty ? const <List<Offset>>[] : await outlinesOf(found.first.picture);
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
    _sweep.stop();
    if (found.isEmpty) return;
    _take({0});
    _cutAlong([
      for (final loop in loops) [for (final point in loop) point + found.first.at],
    ]);
  }

  /// The sticker is made already; this shows it being cut out.
  void _cutAlong(List<List<Offset>> loops) {
    if (loops.isEmpty || _cut == null || MediaQuery.disableAnimationsOf(context)) return;
    setState(() => _snipping = loops);
    _snip.duration = cuttingTime(loops, _fit);
    unawaited(_snip.forward(from: 0).whenComplete(_cutOff));
  }

  void _cutOff() {
    if (!mounted || _snipping == null) return;
    _snip.stop();
    setState(() => _snipping = null);
    unawaited(HapticFeedback.mediumImpact());
  }

  /// The photo on the screen to the photo itself.
  double _fit = 1;

  Widget _cutting(BoxConstraints box, List<List<Offset>> loops) {
    final photo = Alignment.center.inscribe(_photo * _fit, Offset.zero & box.biggest);
    final cut = _cut!;
    // As the finished one is shown further on.
    final size = Size(cut.width.toDouble(), cut.height.toDouble());
    final small = [
      1.0,
      340 / size.width,
      420 / size.height,
      box.maxWidth / size.width,
    ].followedBy([box.maxHeight / size.height]).reduce(math.min);
    final scale = math.min(1.0, 520 / _box!.longestSide);
    final piece = _box!.topLeft - Offset(_edge + 2, _edge + 2) / scale & size / scale;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _cutOff,
      child: CustomPaint(
        size: Size.infinite,
        painter: CuttingPainter(
          grip: AppPalette.on(context).button,
          time: _snip,
          photo: _whole,
          at: photo,
          loops: [
            for (final loop in loops) [for (final point in loop) photo.topLeft + point * _fit],
          ],
          cut: cut,
          from: Rect.fromLTWH(
            photo.left + piece.left * _fit,
            photo.top + piece.top * _fit,
            piece.width * _fit,
            piece.height * _fit,
          ),
          to: Alignment.center.inscribe(size * small, Offset.zero & box.biggest),
        ),
      ),
    );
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
    _sweep.stop();
    _cut?.dispose();
    _cut = null;
    _taken.clear();
    _line = [];
  });

  late final _photo = Size(_whole.width.toDouble(), _whole.height.toDouble());

  void _finish() {
    if (_line.length < 8) return setState(() => _line = []);
    var box = Rect.fromPoints(_line.first, _line.first);
    for (final point in _line) {
      box = box.expandToInclude(Rect.fromPoints(point, point));
    }
    box = box.intersect(Offset.zero & _photo);
    if (box.width < 30 || box.height < 30) return setState(() => _line = []);
    _make(box);
    _cutAlong([_around(box)]);
  }

  /// The line of the finger without its shaking.
  List<Offset> _around(Rect box) =>
      smoothLine([..._line, _line.first], step: box.longestSide / 90, rounds: 2);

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
      final around = _around(box);
      canvas
        ..clipPath(Path()..addPolygon([for (final point in around) point - box.topLeft], true))
        ..drawImage(_whole, -box.topLeft, smooth);
    }

    final old = _cut;
    setState(() {
      _cut = cutOut(draw, box.size * scale, edge: _edge);
    });
    old?.dispose();
  }

  Future<void> _keep() async {
    setState(() => _busy = true);
    await tagsTyped(context);
    final cut = _cut!;
    final bytes = await cut.toByteData(format: ui.ImageByteFormat.png);
    if (!mounted) return;
    if (bytes == null) return setState(() => _busy = false);
    Navigator.pop<CutOut>(context, (
      png: bytes.buffer.asUint8List(),
      ratio: cut.height / cut.width,
      tags: _tags,
    ));
  }

  @override
  void dispose() {
    _sweep.dispose();
    _snip.dispose();
    _cut?.dispose();
    for (final one in _found) {
      one.picture.dispose();
    }
    _whole.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.bare ? tr('Cut out the thing') : tr('Photo to sticker'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _cut == null || _snipping != null
                    ? LayoutBuilder(
                        builder: (context, box) {
                          final fit = _fit = math.min(
                            box.maxWidth / _photo.width,
                            box.maxHeight / _photo.height,
                          );
                          if (_snipping case final loops?) return _cutting(box, loops);
                          return Center(
                            child: GestureDetector(
                              onPanStart: (at) => setState(() {
                                _looking = false;
                                _sweep.stop();
                                _line = [at.localPosition / fit];
                              }),
                              onPanUpdate: (at) =>
                                  setState(() => _line = [..._line, at.localPosition / fit]),
                              onPanEnd: (_) => _finish(),
                              child: CustomPaint(
                                size: _photo * fit,
                                painter: _PhotoPainter(
                                  _whole,
                                  _line,
                                  fit,
                                  AppPalette.on(context).button,
                                ),
                                child: _looking
                                    ? RepaintBoundary(
                                        child: CustomPaint(painter: LookingPainter(_sweep)),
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
                          ? tr('Getting the automatic scissors ready. Only this once.')
                          : tr('Looking for the thing…')
                    : _snipping != null
                    ? tr('Snip, snip…')
                    : _cut == null
                    ? tr('Go around the thing with your finger, as close as you can.')
                    : widget.bare
                    ? tr('That’s cut out.')
                    : tr('Done! How wide a white edge?'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (_looking)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextButton(onPressed: _byHand, child: Text(tr('Go around it myself'))),
              ),
            if (_cut != null && _snipping == null && _taken.isNotEmpty && _found.length > 1)
              SizedBox(
                height: 76,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                  children: [
                    for (final (index, one) in _found.indexed)
                      _FoundPick(
                        one.picture,
                        label: tr('Thing {number}', {'number': index + 1}),
                        on: _taken.contains(index),
                        onTap: () => _take(
                          _taken.contains(index) ? _taken.difference({index}) : {..._taken, index},
                        ),
                      ),
                  ],
                ),
              ),
            if (_cut != null && _snipping == null) ...[
              if (!widget.bare)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Slider(
                    value: _edge,
                    max: 30,
                    onChanged: (value) => setState(() => _edge = value),
                    onChangeEnd: (_) => _make(_box!),
                  ),
                ),
              if (!widget.bare)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TagSpot(
                    tags: _tags,
                    known: widget.known,
                    onChanged: (tags) => setState(() => _tags = tags),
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
                          _taken.isEmpty ? tr('Again') : tr('By hand'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _keep,
                        child: Text(widget.bare ? tr('Done') : tr('Keep sticker')),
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
  const _PhotoPainter(this.photo, this.line, this.fit, this.color);

  final ui.Image photo;
  final List<Offset> line;
  final double fit;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(canvas: canvas, rect: Offset.zero & size, image: photo, fit: BoxFit.fill);
    if (line.length < 2) return;
    final path = Path()..addPolygon([for (final point in line) point * fit], false);
    for (final (color, width) in [(const Color(0x8C000000), 7.0), (this.color, 4.0)]) {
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
