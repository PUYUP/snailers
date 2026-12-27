import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../theme/palette_choice.dart';
import '../../../routing/router.dart';
import '../../../ui/snail.dart';
import '../../pro/pro_status.dart';
import 'color_preview.dart' show wheelShader;
import 'colors_page.dart' show PaletteStudio;
import '../../../i18n/tr.dart';

/// Someone's own colours: they turn the wheel to one, and a shape points out what goes
/// with it.
class MixColorsPage extends ConsumerStatefulWidget {
  const MixColorsPage({super.key});

  @override
  ConsumerState<MixColorsPage> createState() => _MixColorsPageState();
}

class _MixColorsPageState extends ConsumerState<MixColorsPage> {
  late var _mix = ref.read(paletteProvider.notifier).lastMix;

  void _change(ColorMix mix) => setState(() => _mix = mix);

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.mixed(_mix);
    final everything = ref.watch(hasEverythingProvider);
    return PaletteStudio(
      title: tr('Mix your own'),
      palette: palette,
      action: everything ? tr('Use my mix') : tr('Use my mix with PRO'),
      onAction: () {
        if (!everything) {
          context.push(Routes.pro);
          return;
        }
        ref.read(paletteProvider.notifier).choose(palette);
        context.pop(true);
      },
      child: Builder(
        builder: (context) {
          final text = Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 14);
          return Column(
            children: [
              Row(
                spacing: 16,
                children: [
                  Expanded(
                    flex: 11,
                    child: _Wheel(
                      mix: _mix,
                      onTurn: (hue) => _change(_mix.copyWith(hue: hue)),
                    ),
                  ),
                  Expanded(
                    flex: 9,
                    child: Column(
                      spacing: 6,
                      children: [
                        for (final harmony in Harmony.values)
                          _Shape(
                            harmony,
                            chosen: harmony == _mix.harmony,
                            onTap: () => _change(_mix.copyWith(harmony: harmony)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(tr('Soft'), style: text),
                  Expanded(
                    child: Slider(
                      key: const Key('mix-strength'),
                      value: _mix.strength,
                      min: ColorMix.weakest,
                      max: ColorMix.strongest,
                      semanticFormatterCallback: (value) => tr('{round}% bright', {
                        'round':
                            ((value - ColorMix.weakest) /
                                    (ColorMix.strongest - ColorMix.weakest) *
                                    100)
                                .round(),
                      }),
                      onChanged: (value) => _change(_mix.copyWith(strength: value)),
                    ),
                  ),
                  Text(tr('Bright'), style: text),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The colour wheel. Drag anywhere on it, also inside a page that scrolls.
class _Wheel extends StatefulWidget {
  const _Wheel({required this.mix, required this.onTurn});

  final ColorMix mix;
  final ValueChanged<double> onTurn;

  @override
  State<_Wheel> createState() => _WheelState();
}

class _WheelState extends State<_Wheel> {
  void _to(Offset at, double size) {
    final from = at - Offset(size / 2, size / 2);
    // The snail in the middle is too close to say which way.
    if (from.distance < size * 0.12) return;
    final hue = (math.atan2(from.dx, -from.dy) * 180 / math.pi + 360) % 360;
    // A tick now and then, like a dial.
    if ((hue / 15).floor() != (widget.mix.hue / 15).floor()) HapticFeedback.selectionClick();
    widget.onTurn(hue);
  }

  /// What to call a colour, for who can't see the wheel.
  static String _name(double hue) => tr(
    const [
      'pink', 'red', 'orange', 'yellow', 'lime', 'green', //
      'teal', 'cyan', 'blue', 'indigo', 'purple', 'magenta',
    ][(hue / 30).round() % 12],
  );

  @override
  Widget build(BuildContext context) {
    final hue = widget.mix.hue;
    return Semantics(
      slider: true,
      label: tr('Main color'),
      value: _name(hue),
      increasedValue: _name(hue + 15),
      decreasedValue: _name(hue + 345),
      onIncrease: () => widget.onTurn((hue + 15) % 360),
      onDecrease: () => widget.onTurn((hue + 345) % 360),
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.maxWidth;
          return RawGestureDetector(
            key: const Key('color-wheel'),
            behavior: HitTestBehavior.opaque,
            gestures: {
              EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) => _to(event.localPosition, size),
              onPointerMove: (event) => _to(event.localPosition, size),
              child: SizedBox.square(
                dimension: size,
                child: CustomPaint(
                  painter: _WheelPainter(
                    widget.mix,
                    ink: Theme.of(context).colorScheme.onSurface,
                    middle: Theme.of(context).colorScheme.surfaceContainerLow,
                  ),
                  child: Center(child: Snail(width: size * 0.3)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter(this.mix, {required this.ink, required this.middle});

  final ColorMix mix;
  final Color ink;
  final Color middle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.width / 2;
    final ring = outer * 0.84;
    canvas
      ..drawCircle(center, outer, Paint()..shader = wheelShader(Offset.zero & size))
      ..drawCircle(center, outer * 0.68, Paint()..color = middle);
    Offset at(double turn) {
      final angle = (mix.hue + turn) * math.pi / 180;
      return center + Offset(math.sin(angle), -math.cos(angle)) * ring;
    }

    final corners = mix.harmony.corners;
    final closed = corners.length > 2 && mix.harmony != Harmony.neighbors;
    final shape = Path()..addPolygon([for (final turn in corners) at(turn)], closed);
    if (closed) canvas.drawPath(shape, Paint()..color = ink.withValues(alpha: 0.06));
    canvas.drawPath(
      shape,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2,
    );
    void dot(double turn, double radius, Color edge) {
      canvas
        ..drawCircle(at(turn), radius, Paint()..color = edge)
        ..drawCircle(at(turn), radius - 3, Paint()..color = AppPalette.wheel(mix.hue + turn));
    }

    for (final turn in mix.harmony.turns) {
      dot(turn, outer * 0.105, AppTheme.print);
    }
    dot(0, outer * 0.17, AppTheme.ink);
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.mix != mix || old.ink != ink || old.middle != middle;
}

class _Shape extends StatelessWidget {
  const _Shape(this.harmony, {required this.chosen, required this.onTap});

  final Harmony harmony;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = chosen ? AppTheme.ink : colors.onSurface;
    return Semantics(
      selected: chosen,
      child: TextButton(
        key: Key('harmony-${harmony.name}'),
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: chosen ? AppTheme.butter.of(context) : colors.surface,
          foregroundColor: ink,
          minimumSize: const Size(double.infinity, 44),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: const StadiumBorder(),
          textStyle: theme.textTheme.titleSmall?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Row(
          spacing: 8,
          children: [
            CustomPaint(size: const Size.square(24), painter: _ShapePainter(harmony, ink)),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(harmony.label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter(this.harmony, this.ink);

  final Harmony harmony;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 3;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round;
    canvas.drawCircle(center, radius, line..color = ink.withValues(alpha: 0.28));
    final points = [
      for (final turn in harmony.corners)
        center + Offset(math.sin(turn * math.pi / 180), -math.cos(turn * math.pi / 180)) * radius,
    ];
    final closed = points.length > 2 && harmony != Harmony.neighbors;
    canvas.drawPath(Path()..addPolygon(points, closed), line..color = ink);
    for (final point in points) {
      canvas.drawCircle(point, 2.6, Paint()..color = ink);
    }
  }

  @override
  bool shouldRepaint(_ShapePainter old) => old.harmony != harmony || old.ink != ink;
}
