import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/surely.dart';

/// The colours someone mixed, the newest first: in front of every row of colours.
class OwnColours extends ValueNotifier<List<Color>> {
  OwnColours() : super(const []);

  static const most = 30;

  /// Keeps them with the journals that are open.
  Future<void> Function()? onChange;

  void add(Color color) => _set([color, ...value.where((one) => one != color)].take(most).toList());

  void drop(Color color) => _set([...value.where((one) => one != color)]);

  void _set(List<Color> colours) {
    value = colours;
    // On a full phone it's written down with the next thing.
    onChange?.call().ignore();
  }
}

/// Those of the shelf that's open.
final ownColours = OwnColours();

/// A page that's open, drawn so many dots across.
typedef PageDrawer = Future<ui.Image> Function(double wide);

/// The pages that are open, the last one on top: a colour can be taken from it.
final openPages = <PageDrawer>[];

/// `C0FFEE` or `#c0ffee`, also `fa3`; null for anything else.
Color? colourOf(String text) {
  var code = text.trim().replaceFirst('#', '');
  if (code.length == 3) code = [for (final one in code.split('')) '$one$one'].join();
  if (code.length != 6) return null;
  final value = int.tryParse(code, radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

String codeOf(Color color) =>
    (color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

/// Mixing a colour, from [start]. It's among one's own from then on. Null when it was closed.
/// With [own] it's one of those that's changed, and can be thrown away.
Future<Color?> mixColour(BuildContext context, Color start, {bool own = false}) =>
    showModalBottomSheet<Color>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      // A finger that goes down in the square picks a darker colour.
      enableDrag: false,
      builder: (_) => _ColourSheet(start, own: own),
    );

typedef MixColour = void Function(
  Color start, {
  required bool own,
  required ValueChanged<Color> onColor,
});

/// Around a row of colours that has a page above it: there a colour is mixed in the bar the
/// row is in ([ColourMixer]), with nothing over the page.
class MixesHere extends InheritedWidget {
  const MixesHere({required this.mix, required super.child, super.key});

  final MixColour mix;

  @override
  bool updateShouldNotify(MixesHere old) => false;
}

/// Colours to pick from: a way to mix one, then those someone mixed, then [colors].
class ColourRow extends StatelessWidget {
  const ColourRow({
    required this.chosen,
    required this.onColor,
    required this.colors,
    this.height = 50,
    this.inset = 12,
    this.from,
    super.key,
  });

  final double height;

  /// What's free left of it.
  final double inset;

  /// What mixing one begins with when none of these is the chosen one.
  final Color? from;

  final Color? chosen;
  final List<Color> colors;
  final ValueChanged<Color> onColor;

  Future<void> _mix(BuildContext context, Color start, {bool own = false}) async {
    if (context.getInheritedWidgetOfExactType<MixesHere>() case final here?) {
      return here.mix(start, own: own, onColor: onColor);
    }
    final color = await mixColour(context, start, own: own);
    if (color != null) onColor(color);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: ownColours,
    builder: (context, own, _) {
      final all = [...own, ...colors.where((one) => !own.contains(one))];
      // One from before, that's nowhere in the row any more.
      if (chosen case final chosen? when !all.contains(chosen)) all.insert(0, chosen);
      final row = [
        Semantics(
          // On its own, not one with the row it's in.
          container: true,
          button: true,
          label: tr('Mix a colour'),
          excludeSemantics: true,
          onTap: () => _mix(context, chosen ?? from ?? all.first),
          child: GestureDetector(
            onTap: () => _mix(context, chosen ?? from ?? all.first),
            child: Container(
              width: 44,
              height: 44,
              padding: const EdgeInsets.all(4),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(
                    colors: [
                      Color(0xFFF2766B),
                      Color(0xFFF5C93F),
                      Color(0xFF8CC474),
                      Color(0xFF62B6CB),
                      Color(0xFFA08BE0),
                      Color(0xFFF2766B),
                    ],
                  ),
                ),
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle),
                    child: Icon(Icons.add_rounded, size: 22, color: Color(0xFF3C230F)),
                  ),
                ),
              ),
            ),
          ),
        ),
        for (final (index, color) in all.indexed)
          Semantics(
            button: true,
            selected: color == chosen,
            label: tr('Colour {number}', {'number': index + 1}),
            child: GestureDetector(
              onTap: () => onColor(color),
              onLongPress: own.contains(color) ? () => _mix(context, color, own: true) : null,
              child: Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: color == chosen
                      ? Border.all(color: Theme.of(context).colorScheme.primary, width: 3)
                      : null,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0x383C230F)),
                  ),
                ),
              ),
            ),
          ),
      ];
      return SizedBox(
        height: height,
        child: Row(
          children: [
            // Mixing one is always at hand; the colours go along beside it.
            SizedBox(width: inset),
            row.first,
            const SizedBox(width: 6),
            Expanded(
              child: _FromChosen(
                at: chosen == null ? 0 : all.indexOf(chosen!),
                count: all.length,
                child: (index) => Center(child: row[index + 1]),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// A row that opens with the colour that's chosen in sight, however far along it is.
class _FromChosen extends StatefulWidget {
  const _FromChosen({required this.at, required this.count, required this.child});

  final int at;
  final int count;
  final Widget Function(int index) child;

  @override
  State<_FromChosen> createState() => _FromChosenState();
}

class _FromChosenState extends State<_FromChosen> {
  static const _each = 50.0;
  static const _edge = 12.0;
  ScrollController? _along;

  @override
  void dispose() {
    _along?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final end = (widget.at + 1) * _each;
      final last = math.max(0.0, _edge + widget.count * _each - 6 - box.maxWidth);
      return ListView.separated(
        controller: _along ??= ScrollController(
          initialScrollOffset: end <= box.maxWidth
              ? 0
              : (end - box.maxWidth / 2 - _each / 2).clamp(0.0, last),
        ),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: _edge),
        itemCount: widget.count,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, index) => widget.child(index),
      );
    },
  );
}

class _ColourSheet extends StatefulWidget {
  const _ColourSheet(this.start, {required this.own});

  final Color start;
  final bool own;

  @override
  State<_ColourSheet> createState() => _ColourSheetState();
}

class _ColourSheetState extends State<_ColourSheet> {
  late HSVColor _now = HSVColor.fromColor(widget.start);
  late final _code = TextEditingController(text: codeOf(widget.start));

  Color get _color => _now.toColor();

  late final PageDrawer? _page = openPages.lastOrNull;

  /// The page to take a colour from, instead of mixing one.
  bool _taking = false;
  ({ui.Image image, ByteData dots})? _seen;

  /// Where on it, in its dots.
  Offset? _spot;

  Future<void> _take() async {
    setState(() => _taking = !_taking);
    if (!_taking || _seen != null) return;
    try {
      final image = await _page!(_dotsAcross);
      final dots = await image.toByteData();
      if (!mounted || dots == null || _seen != null) return image.dispose();
      setState(() => _seen = (image: image, dots: dots));
    } on Object catch (error) {
      debugPrint('The page can’t be seen: $error');
      if (mounted) setState(() => _taking = false);
    }
  }

  void _takeAt(Offset spot) {
    final (:image, :dots) = _seen!;
    final color = _colourAt(image, dots, spot);
    if (color == null) return;
    _spot = spot;
    _mix(HSVColor.fromColor(color));
  }

  void _mix(HSVColor next) {
    setState(() => _now = next);
    _code.text = codeOf(_color);
  }

  void _typed(String text) {
    // The hue of a grey is nowhere: it stays where it was.
    if (colourOf(text) case final color?) {
      final next = HSVColor.fromColor(color);
      setState(() => _now = next.saturation == 0 ? next.withHue(_now.hue) : next);
    }
  }

  void _use() {
    final color = _color;
    if (widget.own) ownColours.drop(widget.start);
    ownColours.add(color);
    Navigator.pop(context, color);
  }

  @override
  void dispose() {
    _code.dispose();
    _seen?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hue = HSVColor.fromAHSV(1, _now.hue, 1, 1).toColor();
    final edge = Border.all(color: const Color(0x383C230F));
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Your own colour'),
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (_page != null)
                IconButton(
                  tooltip: _taking ? tr('Mix a colour') : tr('Take a colour from the page'),
                  isSelected: _taking,
                  icon: const Icon(Icons.colorize_rounded),
                  selectedIcon: const Icon(Icons.palette_outlined),
                  onPressed: _take,
                ),
              if (widget.own)
                IconButton(
                  tooltip: tr('Delete'),
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => unawaited(() async {
                    if (!await _surelyDrop(context) || !context.mounted) return;
                    ownColours.drop(widget.start);
                    Navigator.pop(context);
                  }()),
                ),
            ],
          ),
          if (_taking)
            SizedBox(
              height: math.max(260, MediaQuery.sizeOf(context).height * 0.5),
              child: switch (_seen) {
                null => const Center(child: CircularProgressIndicator()),
                (:final image, dots: _) => Center(
                  child: AspectRatio(
                    aspectRatio: image.width / image.height,
                    child: LayoutBuilder(
                      builder: (context, box) => _Field(
                        key: const Key('colour-page'),
                        height: box.maxHeight,
                        label: tr('Take a colour from the page'),
                        onAt: (at) =>
                            _takeAt(Offset(at.dx * (image.width - 1), at.dy * (image.height - 1))),
                        painter: _PagePainter(image, _spot, _color),
                      ),
                    ),
                  ),
                ),
              },
            )
          else ...[
            _Field(
              key: const Key('colour-square'),
              height: 200,
              label: tr('Light and strength'),
              onAt: (at) => _mix(_now.withSaturation(at.dx).withValue(1 - at.dy)),
              painter: _SquarePainter(hue, Offset(_now.saturation, 1 - _now.value), _color),
            ),
            _Field(
              key: const Key('colour-hue'),
              height: 40,
              label: tr('Hue'),
              onAt: (at) => _mix(_now.withHue(math.min(359.9, at.dx * 360))),
              painter: _HuePainter(_now.hue / 360, hue),
            ),
          ],
          Row(
            spacing: 12,
            children: [
              // As it was, beside what it becomes.
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 96,
                  height: 48,
                  foregroundDecoration: BoxDecoration(
                    border: edge,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: ColoredBox(color: widget.start, child: const SizedBox.expand()),
                      ),
                      Expanded(
                        flex: 2,
                        child: ColoredBox(color: _color, child: const SizedBox.expand()),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _code,
                  onChanged: _typed,
                  maxLength: 7,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]'))],
                  decoration: InputDecoration(labelText: tr('Colour code'), counterText: ''),
                ),
              ),
            ],
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: _use, child: Text(tr('Use this colour'))),
          ),
        ],
      ),
    );
  }
}

/// Whether this colour of one's own is to go; what has it keeps it.
Future<bool> _surelyDrop(BuildContext context) => surely(
  context,
  grave: true,
  title: tr('Delete this colour?'),
  action: tr('Delete'),
  points: [(Icons.palette_outlined, tr('What has this colour keeps it.')), forGood],
);

/// Mixing a colour in the bar below a page: what it's for has it at once.
class ColourMixer extends StatefulWidget {
  const ColourMixer({
    required this.start,
    required this.own,
    required this.onChanged,
    required this.onDone,
    this.taking = false,
    this.onTake,
    super.key,
  });

  static const height = 212.0;

  final Color start;

  /// It's one of those someone mixed: it's changed, and can be thrown away.
  final bool own;
  final ValueChanged<Color> onChanged;

  /// Null when it's to be as it was.
  final ValueChanged<Color?> onDone;

  /// A colour is taken from the page: see [ColourMixerState.take].
  final bool taking;

  /// Null where there's no page to take one from.
  final VoidCallback? onTake;

  @override
  State<ColourMixer> createState() => ColourMixerState();
}

class ColourMixerState extends State<ColourMixer> {
  late HSVColor _now = HSVColor.fromColor(widget.start);
  late final _code = TextEditingController(text: codeOf(widget.start));

  Color get _color => _now.toColor();

  void take(Color color) => _mix(HSVColor.fromColor(color));

  void _mix(HSVColor next) {
    setState(() => _now = next.saturation == 0 ? next.withHue(_now.hue) : next);
    _code.text = codeOf(_color);
    widget.onChanged(_color);
  }

  void _typed(String text) {
    if (colourOf(text) case final color?) {
      final next = HSVColor.fromColor(color);
      // The hue of a grey is nowhere: it stays where it was.
      setState(() => _now = next.saturation == 0 ? next.withHue(_now.hue) : next);
      widget.onChanged(_color);
    }
  }

  /// It's among one's own from now on.
  void keep() {
    if (widget.own) ownColours.drop(widget.start);
    ownColours.add(_color);
    widget.onDone(_color);
  }

  Future<void> _drop() async {
    if (!await _surelyDrop(context) || !mounted) return;
    ownColours.drop(widget.start);
    widget.onDone(null);
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hue = HSVColor.fromAHSV(1, _now.hue, 1, 1).toColor();
    final dark = _color.computeLuminance() < 0.45;
    final on = dark ? const Color(0xFFFFFFFF) : const Color(0xFF2B211B);
    const size = BoxConstraints.tightFor(width: 46, height: 46);
    // Beside the bin there's just room for the code then.
    final narrow = MediaQuery.sizeOf(context).width < 350;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: narrow ? 1 : 1.2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          children: [
            _Field(
              key: const Key('colour-square'),
              height: 104,
              label: tr('Light and strength'),
              onAt: (at) => _mix(_now.withSaturation(at.dx).withValue(1 - at.dy)),
              painter: _SquarePainter(hue, Offset(_now.saturation, 1 - _now.value), _color),
            ),
            const SizedBox(height: 5),
            _Field(
              key: const Key('colour-hue'),
              height: 32,
              label: tr('Hue'),
              onAt: (at) => _mix(_now.withHue(math.min(359.9, at.dx * 360))),
              painter: _HuePainter(_now.hue / 360, hue),
            ),
            const SizedBox(height: 5),
            Row(
              spacing: narrow ? 2 : 6,
              children: [
                IconButton(
                  tooltip: tr('As it was'),
                  constraints: size,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => widget.onDone(null),
                ),
                if (widget.onTake != null)
                  IconButton(
                    tooltip: tr('Take a colour from the page'),
                    constraints: size,
                    isSelected: widget.taking,
                    style: widget.taking
                        ? IconButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                          )
                        : null,
                    icon: const Icon(Icons.colorize_rounded),
                    onPressed: widget.onTake,
                  ),
                // The colour as it is now, with its code to read and to type.
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: TextField(
                      controller: _code,
                      onChanged: _typed,
                      maxLength: 7,
                      textAlign: TextAlign.center,
                      textAlignVertical: TextAlignVertical.center,
                      expands: true,
                      maxLines: null,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => keep(),
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      enableSuggestions: false,
                      cursorColor: on,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]'))],
                      style: TextStyle(
                        color: on,
                        fontSize: narrow ? 14 : 16,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: InputDecoration(
                        semanticCounterText: '',
                        counterText: '',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        filled: true,
                        fillColor: _color,
                        border: _edge,
                        enabledBorder: _edge,
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: colors.onSurface, width: 2),
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.own)
                  IconButton(
                    tooltip: tr('Delete'),
                    constraints: size,
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => unawaited(_drop()),
                  ),
                IconButton(
                  tooltip: tr('Use this colour'),
                  constraints: BoxConstraints.tightFor(width: narrow ? 54 : 62, height: 46),
                  style: IconButton.styleFrom(
                    backgroundColor: colors.tertiary,
                    foregroundColor: colors.onTertiary,
                  ),
                  icon: const Icon(Icons.check_rounded),
                  onPressed: keep,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static final _edge = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: const BorderSide(color: Color(0x383C230F)),
  );
}

/// Over the page while a colour is taken from it: the finger is on the page itself, and what's
/// under it is seen larger beside it.
class ColourFromPage extends StatefulWidget {
  const ColourFromPage({
    required this.draw,
    required this.toPage,
    required this.wide,
    required this.onColor,
    required this.onDone,
    super.key,
  });

  final PageDrawer draw;

  /// Where on the page, [wide] across, a place on the screen is.
  final Offset Function(Offset screen) toPage;
  final double wide;
  final ValueChanged<Color> onColor;

  /// The finger is up again.
  final VoidCallback onDone;

  @override
  State<ColourFromPage> createState() => _ColourFromPageState();
}

class _ColourFromPageState extends State<ColourFromPage> {
  ui.Image? _image;
  ByteData? _dots;

  /// Of the finger on the screen, and of what's under it in the dots of the page.
  (Offset, Offset)? _at;
  Color _color = const Color(0xFFFFFFFF);

  @override
  void initState() {
    super.initState();
    unawaited(_see());
  }

  Future<void> _see() async {
    try {
      final image = await widget.draw(_dotsAcross);
      final dots = await image.toByteData();
      if (!mounted || dots == null) return image.dispose();
      setState(() {
        _image = image;
        _dots = dots;
      });
    } on Object catch (error) {
      debugPrint('The page can’t be seen: $error');
      if (mounted) widget.onDone();
    }
  }

  void _to(Offset screen) {
    final (image, dots) = (_image, _dots);
    if (image == null || dots == null) return;
    final spot = widget.toPage(screen) * (image.width / widget.wide);
    final color = _colourAt(image, dots, spot);
    if (color == null) return; // beside the page
    setState(() {
      _at = (screen, spot);
      _color = color;
    });
    widget.onColor(color);
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Take a colour from the page'),
    child: RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
          EagerGestureRecognizer.new,
          (_) {},
        ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => _to(event.localPosition),
        onPointerMove: (event) => _to(event.localPosition),
        onPointerUp: (_) {
          if (_at != null) widget.onDone();
        },
        child: CustomPaint(
          size: Size.infinite,
          painter: switch ((_image, _at)) {
            (final image?, (final screen, final spot)) => _GlassPainter(
              image,
              screen,
              spot,
              _color,
            ),
            _ => null,
          },
        ),
      ),
    ),
  );
}

class _GlassPainter extends CustomPainter {
  const _GlassPainter(this.page, this.at, this.spot, this.color);

  final ui.Image page;
  final Offset at;
  final Offset spot;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => _glassOver(canvas, size, page, at, spot, 0.5, color);

  @override
  bool shouldRepaint(_GlassPainter old) => old.at != at || old.color != color || old.page != page;
}

const _dotsAcross = 720.0;

/// The colour at [spot], of a few dots together: a photo is made of all kinds of them. Null
/// beside the page.
Color? _colourAt(ui.Image image, ByteData dots, Offset spot) {
  var (r, g, b, n) = (0, 0, 0, 0);
  for (var y = spot.dy.round() - 1; y <= spot.dy.round() + 1; y++) {
    for (var x = spot.dx.round() - 1; x <= spot.dx.round() + 1; x++) {
      if (x < 0 || y < 0 || x >= image.width || y >= image.height) continue;
      final at = (y * image.width + x) * 4;
      r += dots.getUint8(at);
      g += dots.getUint8(at + 1);
      b += dots.getUint8(at + 2);
      n++;
    }
  }
  return n == 0 ? null : Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
}

/// What's under the finger [at], larger, in a ring of its [color]: above the finger, or under it
/// where there's no room. [scale] is how large a dot of the [page] is.
void _glassOver(
  Canvas canvas,
  Size size,
  ui.Image page,
  Offset at,
  Offset spot,
  double scale,
  Color color,
) {
  const glass = 40.0, closer = 4.0;
  final up = at.dy > glass * 2.4;
  final middle = Offset(
    at.dx.clamp(glass, math.max(glass, size.width - glass)),
    at.dy + (up ? -glass * 1.7 : glass * 1.7),
  );
  final round = Rect.fromCircle(center: middle, radius: glass);
  Paint ring(double width, Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;
  canvas
    ..drawCircle(at, 5, ring(3, const Color(0xFFFFFFFF)))
    ..drawCircle(at, 5, ring(1.2, const Color(0xFF3C230F)))
    ..drawCircle(middle.translate(0, 2), glass + 2, Paint()..color = const Color(0x40000000))
    ..save()
    ..clipPath(Path()..addOval(round))
    ..drawRect(round, Paint()..color = const Color(0xFFFFFFFF))
    ..drawImageRect(
      page,
      Rect.fromCircle(center: spot, radius: glass / scale / closer),
      round,
      Paint()..filterQuality = FilterQuality.low,
    )
    ..restore()
    ..drawCircle(middle, glass - 4, ring(9, color))
    ..drawCircle(middle, glass, ring(2, const Color(0xFFFFFFFF)))
    ..drawCircle(middle, 3, ring(1.4, const Color(0xFFFFFFFF)));
}

/// Something to put a finger in anywhere: it tells where, from 0 to 1.
class _Field extends StatelessWidget {
  const _Field({
    required this.height,
    required this.label,
    required this.onAt,
    required this.painter,
    super.key,
  });

  final double height;
  final String label;
  final ValueChanged<Offset> onAt;
  final CustomPainter painter;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void to(Offset at) =>
          onAt(Offset((at.dx / box.maxWidth).clamp(0.0, 1.0), (at.dy / height).clamp(0.0, 1.0)));
      return Semantics(
        label: label,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) => to(event.localPosition),
            onPointerMove: (event) => to(event.localPosition),
            child: CustomPaint(size: Size(box.maxWidth, height), painter: painter),
          ),
        ),
      );
    },
  );
}

void _knob(Canvas canvas, Offset at, Color color) => canvas
  ..drawCircle(at.translate(0, 1), 15, Paint()..color = const Color(0x40000000))
  ..drawCircle(at, 14, Paint()..color = const Color(0xFFFFFFFF))
  ..drawCircle(at, 10.5, Paint()..color = color);

class _SquarePainter extends CustomPainter {
  const _SquarePainter(this.hue, this.at, this.color);

  final Color hue;
  final Offset at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    final box = RRect.fromRectAndRadius(all, const Radius.circular(18));
    canvas
      ..drawRRect(
        box,
        Paint()..shader = LinearGradient(colors: [const Color(0xFFFFFFFF), hue]).createShader(all),
      )
      ..drawRRect(
        box,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xFF000000)],
          ).createShader(all),
      );
    // In the corners it's still whole.
    _knob(
      canvas,
      Offset(
        (at.dx * size.width).clamp(14, size.width - 14),
        (at.dy * size.height).clamp(14, size.height - 14),
      ),
      color,
    );
  }

  @override
  bool shouldRepaint(_SquarePainter old) => old.hue != hue || old.at != at || old.color != color;
}

/// The page, and what's under the finger seen larger, above it.
class _PagePainter extends CustomPainter {
  const _PagePainter(this.page, this.spot, this.color);

  final ui.Image page;
  final Offset? spot;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Rect.fromLTWH(0, 0, page.width.toDouble(), page.height.toDouble());
    canvas.drawImageRect(
      page,
      all,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final spot = this.spot;
    if (spot == null) return;
    final scale = size.width / page.width;
    final at = spot * scale;
    _glassOver(canvas, size, page, at, spot, scale, color);
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      old.page != page || old.spot != spot || old.color != color;
}

class _HuePainter extends CustomPainter {
  const _HuePainter(this.at, this.color);

  final double at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = Rect.fromLTWH(0, size.height / 2 - 10, size.width, 20);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bar, const Radius.circular(10)),
      Paint()
        ..shader = LinearGradient(
          colors: [
            for (var hue = 0; hue <= 360; hue += 60)
              HSVColor.fromAHSV(1, hue % 360, 1, 1).toColor(),
          ],
        ).createShader(bar),
    );
    _knob(canvas, Offset((at * size.width).clamp(14, size.width - 14), size.height / 2), color);
  }

  @override
  bool shouldRepaint(_HuePainter old) => old.at != at || old.color != color;
}
