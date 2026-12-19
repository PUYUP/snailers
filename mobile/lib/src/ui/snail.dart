import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

const _snailSize = Size(58, 44);

/// The app's mascot, facing right, standing on its bottom edge.
class Snail extends StatelessWidget {
  const Snail({this.width = 58, super.key});

  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CustomPaint(
      size: _snailSize * (width / _snailSize.width),
      painter: _SnailPainter(outline: colors.onSurface, shell: colors.primary),
    );
  }
}

class _SnailPainter extends CustomPainter {
  const _SnailPainter({required this.outline, required this.shell});

  final Color outline;
  final Color shell;

  static const _skin = Color(0xFFF6C98B);
  static const _swirl = Color(0xFFFFE9CF);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _snailSize.width);
    final line = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final body = Path()
      ..moveTo(3, 41)
      ..relativeCubicTo(8, -1, 8, -7, 16, -7)
      ..relativeLineTo(18, 0)
      ..relativeCubicTo(5, 0, 6, -5, 6, -11)
      ..relativeCubicTo(0, -5, 10, -6, 11, 1)
      ..relativeCubicTo(1, 9, -4, 17, -13, 17)
      ..close();
    canvas
      ..drawPath(body, Paint()..color = _skin)
      ..drawPath(body, line)
      // Feelers, then a smile.
      ..drawLine(const Offset(45, 18), const Offset(43, 9), line)
      ..drawLine(const Offset(52, 18), const Offset(55, 9), line)
      ..drawCircle(const Offset(43, 7), 3.4, Paint()..color = outline)
      ..drawCircle(const Offset(55, 7), 3.4, Paint()..color = outline)
      ..drawPath(
        Path()
          ..moveTo(47, 27)
          ..relativeCubicTo(1, 2, 4, 2, 5, 0),
        Paint()
          ..color = const Color(0xFF1F2A44)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(const Offset(25, 21), 15, Paint()..color = shell)
      ..drawCircle(const Offset(25, 21), 15, line);

    final swirl = Path();
    for (var step = 0; step <= 60; step++) {
      final t = step / 60;
      final angle = 0.4 + t * 3.4 * math.pi;
      final point = Offset(25 + math.cos(angle) * 9.5 * t, 21.5 + math.sin(angle) * 9.5 * t);
      step == 0 ? swirl.moveTo(point.dx, point.dy) : swirl.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      swirl,
      Paint()
        ..color = _swirl
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SnailPainter old) => old.outline != outline || old.shell != shell;
}

/// A dotted path across the page. The snail crawls to [snailLeft] and leaves a solid trail.
class _Path extends StatelessWidget {
  const _Path({required this.snailLeft});

  final double snailLeft;

  static const height = 48.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 800);
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 2,
            height: 3,
            child: CustomPaint(painter: _DotsPainter(colors.onSurfaceVariant)),
          ),
          AnimatedPositioned(
            duration: duration,
            curve: Curves.easeInOut,
            left: 0,
            bottom: 1.5,
            width: math.max(0, snailLeft + 6),
            height: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: duration,
            curve: Curves.easeInOut,
            left: snailLeft,
            bottom: 3,
            child: const Snail(),
          ),
        ],
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: 0.45);
    for (var x = 2.0; x < size.width; x += 6) {
      canvas.drawCircle(Offset(x, size.height / 2), 1.5, paint);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

/// A filter: the snail walks to the chosen label. [trailing] sits at the end of the row.
class SnailFilter extends StatelessWidget {
  const SnailFilter({
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.trailing,
    super.key,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final Widget? trailing;

  static const _start = 14.0;
  static const _padding = 11.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge!.copyWith(fontSize: 17, height: 1.2);
    final bold = style.copyWith(fontWeight: FontWeight.w800);
    // Measured in bold, so labels don't shift when the choice changes.
    final widths = [
      for (final label in labels)
        (TextPainter(
              text: TextSpan(text: label, style: bold),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout()).width.ceilToDouble() +
            2 * _padding,
    ];
    final before = widths.take(selected).fold(_start, (sum, width) => sum + width);
    final options = Row(
      children: [
        const SizedBox(width: _start),
        for (final (index, label) in labels.indexed)
          SizedBox(
            width: widths[index],
            child: Semantics(
              selected: index == selected,
              child: TextButton(
                onPressed: () => onSelected(index),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 48),
                  foregroundColor: theme.colorScheme.onSurface,
                  textStyle: index == selected ? bold : style,
                ),
                child: Text(label, maxLines: 1, softWrap: false),
              ),
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Path(snailLeft: math.max(8, before + (widths[selected] - _snailSize.width) / 2)),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: options),
            ),
            if (trailing case final trailing?) ...[trailing, const SizedBox(width: 16)],
          ],
        ),
      ],
    );
  }
}

/// Progress through named steps: the snail stands above the current one.
class SnailSteps extends StatelessWidget {
  const SnailSteps({required this.steps, required this.current, super.key});

  final List<String> steps;
  final int current;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium!;
    return Semantics(
      label: 'Step ${current + 1} of ${steps.length}: ${steps[current]}',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          const margin = 16.0;
          final slot = (box.maxWidth - 2 * margin) / steps.length;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Path(snailLeft: margin + slot * current + (slot - _snailSize.width) / 2),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: margin),
                child: Row(
                  children: [
                    for (final (index, step) in steps.indexed)
                      SizedBox(
                        width: slot,
                        child: Text(
                          step,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: index == current
                              ? style.copyWith(fontWeight: FontWeight.w800)
                              : style,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// How much has been used up: the further the snail, the less is left.
class SnailMeter extends StatelessWidget {
  const SnailMeter({required this.used, super.key});

  /// 0 (untouched) to 1 (all gone).
  final double used;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) =>
          _Path(snailLeft: 8 + (box.maxWidth - _snailSize.width - 16) * used.clamp(0, 1)),
    ),
  );
}
