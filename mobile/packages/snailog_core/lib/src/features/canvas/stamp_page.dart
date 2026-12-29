import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'cut_page.dart';
import 'paper_photo.dart';
import 'tag_spot.dart';

/// How much ink there is on every dot of a photo of something printed or drawn: black that is
/// the less see-through the darker it is than the paper around it. A shadow over the paper
/// doesn't count, coloured ink does.
@visibleForTesting
Uint8List inkOn(({Uint8List pixels, int width, int height}) photo) {
  final (:pixels, :width, :height) = photo;
  // Red ink is as light as paper in its red: the darkest of the three tells.
  int light(int x, int y) {
    final at = (y * width + x) * 4;
    return math.min(pixels[at], math.min(pixels[at + 1], pixels[at + 2]));
  }

  // The paper on a coarse grid: nearly the lightest of each part.
  final cell = math.max(4, math.max(width, height) ~/ 12);
  final (across, down) = ((width / cell).ceil(), (height / cell).ceil());
  int nearlyMost(Iterable<int> values) {
    final counts = Int32List(256);
    var all = 0;
    for (final one in values) {
      counts[one]++;
      all++;
    }
    var seen = 0;
    for (var i = 255; i > 0; i--) {
      seen += counts[i];
      if (seen > all * 0.12) return i;
    }
    return 0;
  }

  final whole = nearlyMost([
    for (var y = 0; y < height; y += 3)
      for (var x = 0; x < width; x += 3) light(x, y),
  ]);
  final parts = [
    for (var row = 0; row < down; row++)
      for (var column = 0; column < across; column++)
        nearlyMost([
          for (var y = row * cell; y < math.min(height, (row + 1) * cell); y += 2)
            for (var x = column * cell; x < math.min(width, (column + 1) * cell); x += 2)
              light(x, y),
        ]),
  ];
  // In the middle of a large black part there's no paper to see: that of beside it, then.
  final paper = [
    for (var row = 0; row < down; row++)
      for (var column = 0; column < across; column++)
        [
          whole * 0.55,
          for (var y = math.max(0, row - 1); y <= math.min(down - 1, row + 1); y++)
            for (var x = math.max(0, column - 1); x <= math.min(across - 1, column + 1); x++)
              parts[y * across + x].toDouble(),
        ].reduce(math.max),
  ];
  final out = Uint8List(pixels.length);
  for (var y = 0; y < height; y++) {
    final v = (y / cell - 0.5).clamp(0.0, down - 1.0);
    final (y0, fy) = (v.floor(), v - v.floor());
    final y1 = math.min(down - 1, y0 + 1);
    for (var x = 0; x < width; x++) {
      final u = (x / cell - 0.5).clamp(0.0, across - 1.0);
      final (x0, fx) = (u.floor(), u - u.floor());
      final x1 = math.min(across - 1, x0 + 1);
      final top = paper[y0 * across + x0] * (1 - fx) + paper[y0 * across + x1] * fx;
      final low = paper[y1 * across + x0] * (1 - fx) + paper[y1 * across + x1] * fx;
      final here = math.max(1, top * (1 - fy) + low * fy);
      out[(y * width + x) * 4 + 3] = ((1 - light(x, y) / here) * 255).round().clamp(0, 255);
    }
  }
  return out;
}

/// How much ink there would be on every dot of a thing that was cut out of a photo, were it a
/// stamp: where it's darker than what's around it on the thing, and all along its edge, so that
/// a coin is round. What's see-through stays so.
@visibleForTesting
Uint8List inkOf(({Uint8List pixels, int width, int height}) thing) {
  final (:pixels, :width, :height) = thing;
  final count = width * height;
  final light = Float64List(count);
  final counts = Int32List(256);
  var there = 0;
  bool on(int i) => pixels[i * 4 + 3] > 127;
  for (var i = 0; i < count; i++) {
    if (!on(i)) continue;
    light[i] = pixels[i * 4] * 0.3 + pixels[i * 4 + 1] * 0.59 + pixels[i * 4 + 2] * 0.11;
    counts[light[i].round().clamp(0, 255)]++;
    there++;
  }
  final out = Uint8List(pixels.length);
  if (there == 0) return out;
  double lightest(double part) {
    var seen = 0;
    for (var i = 0; i < 256; i++) {
      seen += counts[i];
      if (seen >= there * part) return i.toDouble();
    }
    return 255;
  }

  final (dark, bright) = (lightest(0.04), lightest(0.96));
  final range = math.max(24, bright - dark);
  // Sums of all above and left of each dot: the light around any of them is four of these.
  final row = width + 1;
  final sums = Float64List(row * (height + 1));
  final dots = Int32List(row * (height + 1));
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final (at, i) = ((y + 1) * row + x + 1, y * width + x);
      sums[at] = sums[at - 1] + sums[at - row] - sums[at - row - 1] + light[i];
      dots[at] = dots[at - 1] + dots[at - row] - dots[at - row - 1] + (on(i) ? 1 : 0);
    }
  }
  (double, int) around(int x, int y, int reach) {
    final (left, right) = (math.max(0, x - reach), math.min(width, x + reach + 1));
    final (top, bottom) = (math.max(0, y - reach), math.min(height, y + reach + 1));
    final (a, b, c, d) = (
      top * row + left,
      top * row + right,
      bottom * row + left,
      bottom * row + right,
    );
    return (sums[d] - sums[b] - sums[c] + sums[a], dots[d] - dots[b] - dots[c] + dots[a]);
  }

  final side = math.max(width, height);
  final near = math.max(3, side ~/ 22);
  final edge = math.max(1, side ~/ 60);
  final whole = (edge * 2 + 1) * (edge * 2 + 1);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = y * width + x;
      if (!on(i)) continue;
      final (_, full) = around(x, y, edge);
      if (full < whole) {
        out[i * 4 + 3] = 255;
        continue;
      }
      final (sum, all) = around(x, y, near);
      final relief = (0.5 - (light[i] - sum / all) / (range * 0.5)).clamp(0.0, 1.0);
      final tone = (1 - (light[i] - dark) / range).clamp(0.0, 1.0);
      out[i * 4 + 3] = ((tone * 0.4 + relief * 0.6 - 0.22) * 255).round().clamp(0, 255);
    }
  }
  return out;
}

/// Where the ink is in [dots] (RGBA), leaving out a speck here and there; null if there's none.
@visibleForTesting
ui.Rect? inkedPart(Uint8List dots, int width, int height) {
  final rows = Int32List(height);
  final columns = Int32List(width);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (dots[(y * width + x) * 4 + 3] < 90) continue;
      rows[y]++;
      columns[x]++;
    }
  }
  final few = math.max(1, math.max(width, height) ~/ 170);
  final (top, bottom) = (rows.indexWhere((one) => one > few), rows.lastIndexWhere((n) => n > few));
  final (left, right) = (
    columns.indexWhere((one) => one > few),
    columns.lastIndexWhere((one) => one > few),
  );
  if (top < 0 || left < 0) return null;
  return ui.Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1.0, bottom + 1.0);
}

/// From how much ink on it is stamped: only what's above a limit, [more] of it or less, in
/// [color].
ColorFilter inkFilter(double more, Color color) {
  // Between these a dot goes from nothing to all.
  final from = 0.42 - 0.36 * more;
  final gain = 1 / (0.1 + 0.12 * (1 - more));
  return ColorFilter.matrix([
    0, 0, 0, 0, color.r * 255, //
    0, 0, 0, 0, color.g * 255, //
    0, 0, 0, 0, color.b * 255, //
    0, 0, 0, gain, -from * gain * 255, //
  ]);
}

/// The PNG of a stamp, black where there's ink, and the hashtags it got.
typedef MadeStamp = ({List<int> png, List<String> tags});

/// A photo of something stamped, printed or drawn, made into a stamp.
class StampPage extends StatefulWidget {
  const StampPage(
    this.photo, {
    required this.color,
    required this.onPhoto,
    this.known = const [],
    super.key,
  });

  final ui.Image photo;

  /// Of the ink that's on the pad now.
  final Color color;
  final Future<ui.Image?> Function() onPhoto;

  /// Hashtags used before.
  final List<String> known;

  @override
  State<StampPage> createState() => _StampPageState();
}

class _StampPageState extends State<StampPage> {
  ui.Image? _ink;

  /// The photo it came from, to go back to or to cut from.
  late ui.Image _photo = widget.photo;

  /// A thing cut out of the photo, instead of ink on paper.
  bool _thing = false;
  List<String> _tags = const [];
  double _more = 0.55;
  double _zoom = 1;
  Offset _middle = const Offset(0.5, 0.5);
  bool _busy = false;
  bool _empty = false;
  (double, Offset, Offset) _began = (1, Offset.zero, Offset.zero);

  Size get _size => Size(_ink!.width.toDouble(), _ink!.height.toDouble());
  Rect get _part => paperPart(_size, const Size(1, 1), zoom: _zoom, middle: _middle);

  @override
  void initState() {
    super.initState();
    unawaited(_use(_photo));
  }

  /// Another one can be chosen before this one is ready.
  int _turn = 0;

  Future<void> _use(ui.Image photo, {bool thing = false}) async {
    final turn = ++_turn;
    final size = (width: photo.width, height: photo.height);
    final data = await photo.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    final bytes = data!.buffer.asUint8List();
    final dots = await compute(thing ? inkOf : inkOn, (
      pixels: bytes,
      width: size.width,
      height: size.height,
    ));
    final read = Completer<ui.Image>();
    ui.decodeImageFromPixels(dots, size.width, size.height, ui.PixelFormat.rgba8888, read.complete);
    final ink = await read.future;
    if (!mounted || turn != _turn) return ink.dispose();
    final old = _ink;
    setState(() {
      _ink = ink;
      _thing = thing;
      _zoom = 1;
      _middle = const Offset(0.5, 0.5);
      _busy = false;
      _empty = false;
    });
    old?.dispose();
  }

  Future<void> _another() async {
    final photo = await widget.onPhoto();
    if (photo == null) return;
    if (!mounted) return photo.dispose();
    final old = _photo;
    setState(() {
      _photo = photo;
      _busy = true;
    });
    old.dispose();
    await _use(photo);
  }

  Future<void> _paper() async {
    setState(() => _busy = true);
    await _use(_photo);
  }

  Future<void> _cutOut() async {
    final cut = await Navigator.push<CutOut>(
      context,
      MaterialPageRoute(builder: (_) => CutPage(_photo, bare: true)),
    );
    if (cut == null || !mounted) return;
    setState(() => _busy = true);
    final codec = await ui.instantiateImageCodec(Uint8List.fromList(cut.png));
    final thing = (await codec.getNextFrame()).image;
    codec.dispose();
    // All of it in a square, whatever its shape.
    final side = math.max(thing.width, thing.height) + 8;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
        .drawImage(thing, Offset((side - thing.width) / 2, (side - thing.height) / 2), Paint());
    final drawn = recorder.endRecording();
    final square = await drawn.toImage(side, side);
    drawn.dispose();
    thing.dispose();
    await _use(square, thing: true);
    square.dispose();
  }

  Future<ui.Image> _draw(Rect part, int width, int height) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      _ink!,
      part,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = inkFilter(_more, const Color(0xFF000000)),
    );
    final drawn = recorder.endRecording();
    final image = await drawn.toImage(width, height);
    drawn.dispose();
    return image;
  }

  Future<void> _keep() async {
    setState(() => _busy = true);
    await tagsTyped(context);
    // Small first, to see where the ink is: the empty edge isn't part of the stamp.
    const side = 340;
    final part = _part;
    final small = await _draw(part, side, side);
    final dots = (await small.toByteData())!.buffer.asUint8List();
    small.dispose();
    final inked = inkedPart(dots, side, side);
    if (inked == null || inked.longestSide < 12) {
      if (mounted) {
        setState(() {
          _busy = false;
          _empty = true;
        });
      }
      return;
    }
    final step = part.width / side;
    final ink = Rect.fromLTRB(
      part.left + inked.left * step,
      part.top + inked.top * step,
      part.left + inked.right * step,
      part.top + inked.bottom * step,
    );
    final scale = math.min(1.0, 480 / ink.longestSide);
    final image = await _draw(
      ink,
      math.max(1, (ink.width * scale).round()),
      math.max(1, (ink.height * scale).round()),
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (!mounted) return;
    if (png == null) return setState(() => _busy = false);
    Navigator.pop<MadeStamp>(context, (png: png.buffer.asUint8List(), tags: _tags));
  }

  @override
  void dispose() {
    _ink?.dispose();
    _photo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = _ink;
    // The keyboard takes half the page.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    const bold = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Photo to stamp'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Material(
                      color: const Color(0xFFFFFDF8),
                      borderRadius: BorderRadius.circular(18),
                      clipBehavior: Clip.antiAlias,
                      child: ink == null
                          ? const Center(child: CircularProgressIndicator())
                          : LayoutBuilder(
                              builder: (context, box) => GestureDetector(
                                onScaleStart: (at) =>
                                    _began = (_zoom, _part.center, at.localFocalPoint),
                                onScaleUpdate: (at) => setState(() {
                                  final (zoom, middle, from) = _began;
                                  _empty = false;
                                  _zoom = (zoom * at.scale).clamp(1.0, 8.0);
                                  final dots = _part.width / box.maxWidth;
                                  final to = middle - (at.localFocalPoint - from) * dots;
                                  _middle = Offset(to.dx / _size.width, to.dy / _size.height);
                                }),
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _InkPainter(ink, _part, _more, widget.color),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            if (!typing)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    ChoiceChip(
                      label: Text(tr('Ink on paper')),
                      selected: !_thing,
                      onSelected: (_) {
                        if (!_busy && _thing) unawaited(_paper());
                      },
                    ),
                    ChoiceChip(
                      label: Text(tr('Cut out the thing')),
                      selected: _thing,
                      onSelected: (_) {
                        if (!_busy && ink != null) unawaited(_cutOut());
                      },
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _empty
                    ? tr('No ink to be seen here. Move closer, or slide to more ink.')
                    : _thing
                    ? tr('It keeps the shape of the thing.')
                    : tr('Pinch until only the stamp is in view.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            if (!typing)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Text(tr('Less ink'), style: bold),
                    Expanded(
                      child: Slider(
                        value: _more,
                        onChanged: (value) => setState(() {
                          _more = value;
                          _empty = false;
                        }),
                      ),
                    ),
                    Text(tr('More ink'), style: bold),
                  ],
                ),
              ),
            Align(
              key: const ValueKey('tags'),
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
                      onPressed: _busy ? null : _another,
                      child: Text(tr('Other photo')),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy || ink == null ? null : _keep,
                      child: Text(tr('Keep')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  const _InkPainter(this.ink, this.part, this.more, this.color);

  final ui.Image ink;
  final Rect part;
  final double more;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    ink,
    part,
    Offset.zero & size,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = inkFilter(more, color),
  );

  @override
  bool shouldRepaint(_InkPainter old) =>
      !identical(old.ink, ink) || old.part != part || old.more != more || old.color != color;
}
