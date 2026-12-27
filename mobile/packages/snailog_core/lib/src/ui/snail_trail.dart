import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'snail.dart';
import '../i18n/tr.dart';

/// Named steps along a dashed trail, and a snail that walks to the current one. A step
/// already passed can be tapped to go back to it.
class SnailTrail extends StatelessWidget {
  const SnailTrail({
    required this.steps,
    required this.current,
    required this.onGoTo,
    this.anyOrder = false,
    this.onBack,
    this.onNext,
    super.key,
  });

  final List<({String name, IconData icon})> steps;
  final int current;
  final ValueChanged<int>? onGoTo;

  /// Every step is filled in already: none has to come first, and any can be tapped.
  final bool anyOrder;

  /// The steps a swipe leads to, pointed out next to the snail.
  final VoidCallback? onBack;
  final VoidCallback? onNext;

  static const _stop = 40.0;
  static const _names = 22.0;

  /// From the line down to the bottom, past the names.
  static const underLine = _stop / 2 + _names;
  static const _snail = 46.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      label: tr('Step {x} of {length}: {name}', {
        'x': current + 1,
        'length': steps.length,
        'name': steps[current].name,
      }),
      child: SizedBox(
        height: 84 + _names,
        child: LayoutBuilder(
          builder: (context, box) {
            final gap = (box.maxWidth - _stop) / math.max(1, steps.length - 1);
            double at(num step) => _stop / 2 + gap * step;
            return TweenAnimationBuilder<double>(
              tween: Tween(end: current.toDouble()),
              duration: still ? Duration.zero : const Duration(milliseconds: 850),
              curve: Curves.easeInOutCubic,
              builder: (context, step, stops) {
                final away = current - step;
                // It bobs while it walks, and looks where it's going.
                final bob = still ? 0.0 : math.sin(step * math.pi * 6).abs() * 3;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _TrailPainter(
                          from: at(0),
                          to: at(steps.length - 1),
                          walked: at(anyOrder ? 0 : step),
                          y: 84 - _stop / 2,
                          done: colors.tertiary,
                          ahead: colors.outline,
                        ),
                      ),
                    ),
                    stops!,
                    if (onBack case final back?)
                      Positioned(
                        right: box.maxWidth - at(step) + _snail / 2,
                        bottom: _names + _stop,
                        child: _SwipeHint(
                          key: ValueKey('back $current'),
                          back: true,
                          // Said once, on the side where there's always room for it.
                          words: onNext == null,
                          onTap: back,
                        ),
                      ),
                    if (onNext case final next?)
                      Positioned(
                        left: at(step) + _snail / 2,
                        bottom: _names + _stop,
                        child: _SwipeHint(
                          key: ValueKey('on $current'),
                          back: false,
                          words: true,
                          onTap: next,
                        ),
                      ),
                    Positioned(
                      left: at(step) - _snail / 2,
                      bottom: _names + _stop + 1 + bob,
                      child: Transform.flip(
                        flipX: away < -0.01,
                        child: const ExcludeSemantics(child: Snail(width: _snail)),
                      ),
                    ),
                  ],
                );
              },
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final (index, step) in steps.indexed)
                    Positioned(
                      left: at(index) - 40,
                      width: 80,
                      bottom: 0,
                      child: _Stop(
                        name: step.name,
                        icon: step.icon,
                        passed: !anyOrder && index < current,
                        here: index == current,
                        tip: anyOrder
                            ? step.name
                            : tr('Back to {toLowerCase}', {'toLowerCase': step.name.toLowerCase()}),
                        onTap: (anyOrder ? index != current : index < current) && onGoTo != null
                            ? () => onGoTo!(index)
                            : null,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Stop extends StatelessWidget {
  const _Stop({
    required this.name,
    required this.tip,
    required this.icon,
    required this.passed,
    required this.here,
    required this.onTap,
  });

  final String name;
  final String tip;
  final IconData icon;
  final bool passed;
  final bool here;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (fill, ink) = here
        ? (colors.onSurface, colors.surface)
        : passed
        ? (colors.tertiary, colors.onTertiary)
        : (colors.surfaceContainerLow, colors.onSurfaceVariant);
    final stop = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: SnailTrail._stop,
      height: SnailTrail._stop,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: passed || here ? fill : colors.outline, width: 1.5),
      ),
      child: Icon(passed ? Icons.check_rounded : icon, size: 20, color: ink),
    );
    final named = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        stop,
        SizedBox(
          height: SnailTrail._names,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                name,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 12.5,
                  fontWeight: here ? FontWeight.w800 : FontWeight.w600,
                  color: here
                      ? colors.onSurface
                      : onTap == null
                      ? colors.onSurfaceVariant
                      : colors.primary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
    if (onTap == null) return ExcludeSemantics(child: named);
    return Semantics(
      button: true,
      label: tip,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: tip,
        child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(20), child: named),
      ),
    );
  }
}

/// "swipe ›" next to the snail: it nudges the way that's open, a few times on each step.
class _SwipeHint extends StatelessWidget {
  const _SwipeHint({required this.back, required this.words, required this.onTap, super.key});

  final bool back;
  final bool words;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final arrow = Icon(
      back ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: 26,
      color: color,
    );
    final text = Text(
      tr('swipe'),
      style: AppTheme.handwriting.copyWith(fontSize: 21, color: color),
    );
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 2800),
          builder: (_, t, hint) => Transform.translate(
            offset: Offset((back ? -1 : 1) * 6 * math.sin(t * math.pi * 4).abs() * (1 - t), 0),
            child: hint,
          ),
          child: SizedBox(
            height: 40,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [if (back) arrow, if (words) text, if (!back) arrow],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrailPainter extends CustomPainter {
  const _TrailPainter({
    required this.from,
    required this.to,
    required this.walked,
    required this.y,
    required this.done,
    required this.ahead,
  });

  final double from;
  final double to;
  final double walked;
  final double y;
  final Color done;
  final Color ahead;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3
      ..color = ahead;
    for (var x = from; x < to; x += 11) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, to), y), line);
    }
    canvas.drawLine(
      Offset(from, y),
      Offset(walked, y),
      line
        ..color = done
        ..strokeWidth = 5,
    );
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.walked != walked || old.to != to || old.done != done || old.ahead != ahead;
}
