import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/palette.dart';
import 'packs/pack.dart';

/// What's printed on a strip of washi tape.
enum WashiPattern { stripes, dots, gingham, hearts, zigzag }

/// Which roll of [pack] is used where [pattern] would be.
PackTape _tapeOf(WashiPack pack, WashiPattern pattern) =>
    pack.tapes[pattern.index % pack.tapes.length];

/// A strip of washi tape: see-through, printed, its ends torn. Where another pack than the
/// everyday one is in use (`PackScope`) it's a strip of that.
class WashiTape extends StatelessWidget {
  const WashiTape({
    required this.color,
    required this.pattern,
    this.width = 84,
    this.height = 24,
    super.key,
  });

  final Color color;
  final WashiPattern pattern;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final pack = PackScope.of(context);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, height),
        painter: pack.isEveryday
            ? _WashiPainter(color.of(context), pattern)
            : PackTapePainter(_tapeOf(pack, pattern)),
      ),
    );
  }
}

/// A strip of tape as long as the words on it.
class WashiLabel extends StatelessWidget {
  const WashiLabel(this.text, {required this.color, required this.pattern, super.key});

  final String text;
  final Color color;
  final WashiPattern pattern;

  @override
  Widget build(BuildContext context) {
    final pack = PackScope.of(context);
    final words = Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: const Color(0xFF2B211B), fontWeight: FontWeight.w800),
    );
    if (pack.isEveryday) {
      return CustomPaint(
        painter: _WashiPainter(color.of(context), pattern),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: words,
        ),
      );
    }
    // Some are dark, all are busy: the words are on a slip of paper.
    return CustomPaint(
      painter: PackTapePainter(_tapeOf(pack, pattern)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 5),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xF2FFFFFF),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
            child: words,
          ),
        ),
      ),
    );
  }
}

/// Words stamped on paper: "PUBLIC".
class InkStamp extends StatelessWidget {
  const InkStamp(this.text, {required this.ink, super.key});

  final String text;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.55),
      border: Border.all(color: ink, width: 2.4),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      text.toUpperCase(),
      semanticsLabel: text,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: ink, fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 1.4),
    ),
  );
}

class _WashiPainter extends CustomPainter {
  const _WashiPainter(this.color, this.pattern);

  final Color color;
  final WashiPattern pattern;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    canvas
      ..save()
      ..clipPath(tornStrip(size))
      ..drawRect(Offset.zero & size, Paint()..color = color.withValues(alpha: 0.88));

    final light = Paint()..color = Colors.white.withValues(alpha: 0.6);
    switch (pattern) {
      case WashiPattern.stripes:
        final line = Paint()
          ..color = light.color
          ..strokeWidth = 4;
        for (var x = -h; x < w; x += 11) {
          canvas.drawLine(Offset(x, h), Offset(x + h, 0), line);
        }
      case WashiPattern.dots:
        _dots(canvas, 2, light, [
          for (var row = 0; row * 8 < h; row++)
            for (var x = row.isEven ? 5.0 : 10.0; x < w; x += 10) Offset(x, 4 + row * 8),
        ]);
      case WashiPattern.gingham:
        final band = Paint()..color = Colors.white.withValues(alpha: 0.38);
        for (var x = 0.0; x < w; x += 12) {
          canvas.drawRect(Rect.fromLTWH(x, 0, 6, h), band);
        }
        for (var y = 0.0; y < h; y += 12) {
          canvas.drawRect(Rect.fromLTWH(0, y, w, 6), band);
        }
      case WashiPattern.hearts:
        for (var x = 9.0; x < w; x += 16) {
          canvas.drawPath(_heart(Offset(x, h / 2), 5), light);
        }
      case WashiPattern.zigzag:
        final line = Paint()
          ..color = light.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5;
        for (final y in [h * 0.3, h * 0.7]) {
          final path = Path()..moveTo(0, y);
          for (var x = 5.0, up = true; x <= w + 5; x += 5, up = !up) {
            path.lineTo(x, up ? y - 3 : y + 3);
          }
          canvas.drawPath(path, line);
        }
    }
    canvas.restore();
  }

  static Path _heart(Offset c, double r) => Path()
    ..moveTo(c.dx, c.dy + r)
    ..cubicTo(c.dx - r * 2, c.dy - r * 0.2, c.dx - r * 0.8, c.dy - r * 1.6, c.dx, c.dy - r * 0.4)
    ..cubicTo(c.dx + r * 0.8, c.dy - r * 1.6, c.dx + r * 2, c.dy - r * 0.2, c.dx, c.dy + r);

  @override
  bool shouldRepaint(_WashiPainter old) => old.color != color || old.pattern != pattern;
}

/// All of [at] in one go: a page has over a thousand, and one by one they take the phone's
/// time on every frame that's scrolled.
void _dots(Canvas canvas, double radius, Paint paint, List<Offset> at) => canvas.drawPoints(
  PointMode.points,
  at,
  Paint()
    ..color = paint.color
    ..strokeWidth = radius * 2
    ..strokeCap = StrokeCap.round,
);

/// What's printed on a sheet of paper.
enum PaperPrint { plain, dots, lines, grid }

/// A sheet of paper held by a strip of washi tape, a little askew; it straightens under
/// the finger. [label] is read out in place of what's on it.
class TapedPaper extends StatefulWidget {
  const TapedPaper({
    required this.color,
    required this.tape,
    required this.pattern,
    required this.label,
    required this.onTap,
    required this.child,
    this.print = PaperPrint.plain,
    this.tilt = 0,
    this.tapeAt = Alignment.topCenter,
    this.pack,
    this.holdsButton = false,
    super.key,
  });

  final Color color;
  final Color tape;
  final WashiPattern pattern;
  final PaperPrint print;

  /// There's something else to press on it, which is read out besides [label].
  final bool holdsButton;

  /// Whose paper it is, in place of [color] and [print].
  final WashiPack? pack;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  /// In degrees.
  final double tilt;

  /// Where along the top edge the tape sits.
  final Alignment tapeAt;

  /// How far the tape sticks out above the paper.
  static const tapeOut = 11.0;

  @override
  State<TapedPaper> createState() => _TapedPaperState();
}

class _TapedPaperState extends State<TapedPaper> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: !widget.holdsButton,
      explicitChildNodes: widget.holdsButton,
      onTap: widget.onTap,
      child: AnimatedRotation(
        turns: _pressed ? 0 : widget.tilt / 360,
        duration: duration,
        curve: Curves.easeOutBack,
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1,
          duration: duration,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: TapedPaper.tapeOut),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: const [
                      BoxShadow(color: Color(0x1F4A3420), blurRadius: 12, offset: Offset(0, 5)),
                    ],
                  ),
                  child: Material(
                    color: switch (widget.pack) {
                      final pack? => AppTheme.lit(context, pack.paper, dyed: false),
                      null => AppTheme.lit(context, widget.color),
                    },
                    borderRadius: radius,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.onTap,
                      onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
                      child: CustomPaint(
                        painter: switch (widget.pack) {
                          final pack? => FaintMotif(pack, step: 60, strength: 0.13),
                          null => PaperPrintPainter(widget.print),
                        },
                        child: SizedBox(width: double.infinity, child: widget.child),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                top: 0,
                child: IgnorePointer(
                  child: Align(
                    alignment: widget.tapeAt,
                    child: Transform.rotate(
                      angle: (widget.tapeAt.x * 5 - widget.tilt) * math.pi / 180,
                      child: WashiTape(color: widget.tape, pattern: widget.pattern),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws a [PaperPrint], on a sheet of paper or behind a whole page.
class PaperPrintPainter extends CustomPainter {
  const PaperPrintPainter(this.print, {this.ink = const Color(0xFF2B211B)});

  final PaperPrint print;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 16.0;
    final line = Paint()
      ..color = ink.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    if (print == PaperPrint.dots) {
      _dots(canvas, 1, Paint()..color = ink.withValues(alpha: 0.14), [
        for (var y = step / 2; y < size.height; y += step)
          for (var x = step / 2; x < size.width; x += step) Offset(x, y),
      ]);
    }
    if (print case PaperPrint.lines || PaperPrint.grid) {
      for (var y = step; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      }
    }
    if (print == PaperPrint.grid) {
      for (var x = step; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      }
    }
  }

  @override
  bool shouldRepaint(PaperPrintPainter old) => old.print != print || old.ink != ink;
}

/// A page of dotted paper, as in a journal, dark paper in the dark theme. On the paper of a
/// pack its motif takes the place of the dots.
class DottedPage extends StatelessWidget {
  const DottedPage({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => PackScope.paperAt(context) != null
      ? PackGround(child: child)
      : CustomPaint(
          painter: PaperPrintPainter(PaperPrint.dots, ink: Theme.of(context).colorScheme.onSurface),
          // The paper isn't printed again when only what's on it moves.
          child: RepaintBoundary(child: child),
        );
}

/// A sheet of paper that's written on rather than pressed: straight, with a strip of tape.
class TapedSheet extends StatelessWidget {
  const TapedSheet({
    required this.tape,
    required this.pattern,
    required this.child,
    this.tapeAt = Alignment.topLeft,
    this.padding = const EdgeInsets.fromLTRB(18, 28, 18, 20),
    this.color,
    super.key,
  });

  final Color tape;
  final WashiPattern pattern;
  final Alignment tapeAt;
  final EdgeInsets padding;

  /// White paper unless given.
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: switch (color) {
            final color? => AppTheme.lit(context, color),
            null => Theme.of(context).colorScheme.surfaceContainerLow,
          },
          borderRadius: BorderRadius.circular(18),
          boxShadow: paperShadow,
        ),
        child: child,
      ),
      Positioned(
        left: 22,
        right: 22,
        top: -13,
        child: IgnorePointer(
          child: Align(
            alignment: tapeAt,
            child: Transform.rotate(
              angle: (tapeAt.x > 0 ? 4 : -4) * math.pi / 180,
              child: WashiTape(color: tape, pattern: pattern, width: 92, height: 26),
            ),
          ),
        ),
      ),
    ],
  );
}

/// The soft shadow under paper, cards and stickers.
const paperShadow = [BoxShadow(color: Color(0x1A4A3420), blurRadius: 16, offset: Offset(0, 6))];

/// An empty place to fill, its edge dashed: "Add photo", "Add material".
class DashedButton extends StatelessWidget {
  const DashedButton({required this.onTap, required this.child, this.radius = 18, super.key});

  final VoidCallback? onTap;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: CustomPaint(
        foregroundPainter: _DashedEdge(colors.primary.withValues(alpha: 0.5), radius),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(radius),
            child: IconTheme.merge(
              data: IconThemeData(color: colors.primary, size: 22),
              child: DefaultTextStyle.merge(
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: colors.primary, fontWeight: FontWeight.w700),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedEdge extends CustomPainter {
  const _DashedEdge(this.color, this.radius);

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = Path()
      ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(1), Radius.circular(radius)));
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.8;
    final dashes = Path();
    for (final metric in edge.computeMetrics()) {
      // A whole number of dashes, so the last one doesn't run into the first.
      final count = math.max(1, (metric.length / 11).round());
      final step = metric.length / count;
      for (var i = 0; i < count; i++) {
        dashes.addPath(metric.extractPath(i * step, i * step + step * 0.5), Offset.zero);
      }
    }
    canvas.drawPath(dashes, line);
  }

  @override
  bool shouldRepaint(_DashedEdge old) => old.color != color || old.radius != radius;
}

/// A dashed line across, as on a receipt.
class DashedRule extends StatelessWidget {
  const DashedRule({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 2),
    painter: _RulePainter(Theme.of(context).colorScheme.outline),
  );
}

class _RulePainter extends CustomPainter {
  const _RulePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var x = 1.0; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, 1), Offset(math.min(x + 5, size.width), 1), line);
    }
  }

  @override
  bool shouldRepaint(_RulePainter old) => old.color != color;
}

/// A till receipt: straight sides, torn off at the top and bottom.
class ReceiptPaper extends StatelessWidget {
  const ReceiptPaper({
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.fromLTRB(22, 32, 22, 34),
    super.key,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => PhysicalShape(
    clipper: const _TornClipper(),
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    elevation: 5,
    shadowColor: const Color(0x664A3420),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class _TornClipper extends CustomClipper<Path> {
  const _TornClipper();

  @override
  Path getClip(Size size) {
    const depth = 7.0;
    final teeth = (size.width / 14).round();
    final step = size.width / teeth;
    final path = Path()..moveTo(0, depth);
    for (var i = 0; i < teeth; i++) {
      path
        ..lineTo(step * (i + 0.5), 0)
        ..lineTo(step * (i + 1), depth);
    }
    path.lineTo(size.width, size.height - depth);
    for (var i = teeth; i > 0; i--) {
      path
        ..lineTo(step * (i - 0.5), size.height)
        ..lineTo(step * (i - 1), size.height - depth);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_TornClipper old) => false;
}
