import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/brand.dart';
import '../../../ui/snail.dart';
import '../../../ui/washi.dart';
import '../../modules/presentation/module_scope.dart';
import '../../../i18n/tr.dart';

/// A small home page in [palette], to see it before it's chosen. By day or in the dark,
/// as the app is now.
class ColorPreview extends StatelessWidget {
  const ColorPreview(this.palette, {super.key});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: ExcludeFocus(
          child: FittedBox(
            child: SizedBox(
              width: 330,
              child: MediaQuery.withNoTextScaling(
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.circular(26)),
                    boxShadow: paperShadow,
                  ),
                  child: Theme(
                    data: dark ? AppTheme.dark(palette) : AppTheme.light(palette),
                    child: const _TinyHome(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TinyHome extends StatelessWidget {
  const _TinyHome();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = theme.textTheme.titleMedium!.copyWith(
      fontSize: 19,
      fontWeight: FontWeight.w800,
      color: AppTheme.ink,
    );
    Widget box(Color color, Color tape, String count, String label, IconData icon, double tilt) =>
        TapedPaper(
          color: color,
          tape: tape,
          pattern: tilt > 0 ? WashiPattern.gingham : WashiPattern.dots,
          print: tilt > 0 ? PaperPrint.grid : PaperPrint.lines,
          tilt: tilt,
          label: label,
          onTap: () {},
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(count, style: title.copyWith(fontSize: 26)),
                    Icon(icon, size: 22, color: AppTheme.ink),
                  ],
                ),
                Text(label, style: title.copyWith(fontSize: 14)),
              ],
            ),
          ),
        );
    return Material(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: theme.colorScheme.surfaceContainerLow, width: 6),
      ),
      color: theme.colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      child: DottedPage(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: Brand(ModuleScope.maybeOf(context)?.appName ?? 'snailog', size: 24),
                  ),
                  const Snail(width: 44),
                ],
              ),
              const WashiTape(
                color: Color(0xFFF5B63F),
                pattern: WashiPattern.stripes,
                width: 286,
                height: 12,
              ),
              const SizedBox(height: 10),
              TapedPaper(
                color: AppTheme.butter,
                tape: const Color(0xFFF2937E),
                pattern: WashiPattern.stripes,
                print: PaperPrint.dots,
                tilt: -0.6,
                tapeAt: const Alignment(-0.8, 0),
                label: tr('Feed'),
                onTap: () {},
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 12, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('Feed'), style: title),
                            Text(
                              tr('Fresh pages from everyone'),
                              style: title.copyWith(fontSize: 14, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                      for (final (index, color) in const [AppTheme.sage, AppTheme.lilac].indexed)
                        Transform.rotate(
                          angle: (index == 0 ? -7 : 6) * math.pi / 180,
                          child: Container(
                            width: 46,
                            height: 58,
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                            decoration: const BoxDecoration(
                              color: AppTheme.print,
                              boxShadow: paperShadow,
                            ),
                            child: ColoredBox(color: color.of(context)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                spacing: 14,
                children: [
                  Expanded(
                    child: box(
                      AppTheme.sage,
                      const Color(0xFF8DB36B),
                      '30',
                      tr('Materials'),
                      Icons.inventory_2_outlined,
                      0.6,
                    ),
                  ),
                  Expanded(
                    child: box(
                      AppTheme.lilac,
                      const Color(0xFFA08BE0),
                      '11',
                      tr('Tools'),
                      Icons.handyman_outlined,
                      -0.6,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TapedPaper(
                color: AppTheme.rose,
                tape: const Color(0xFFE5766F),
                pattern: WashiPattern.hearts,
                tapeAt: const Alignment(0.7, 0),
                label: tr('Your year'),
                onTap: () {},
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    tr('Your year'),
                    style: AppTheme.handwriting.copyWith(color: AppTheme.ink, fontSize: 25),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: theme.colorScheme.tertiary,
                        shape: const StadiumBorder(),
                      ),
                      child: Text(tr('Go live'), style: title.copyWith(fontSize: 15)),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      tr('New creation'),
                      textAlign: TextAlign.center,
                      style: title.copyWith(fontSize: 15, color: theme.colorScheme.primary),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A roll of washi tape seen from the front.
class WashiRoll extends StatelessWidget {
  const WashiRoll(this.color, {this.size = 60, super.key}) : _wheel = false;

  /// Every colour there is, with a plus in the middle.
  const WashiRoll.wheel({this.size = 60, super.key}) : _wheel = true, color = AppTheme.print;

  final Color color;
  final double size;
  final bool _wheel;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _RollPainter(color, wheel: _wheel),
    child: SizedBox.square(
      dimension: size,
      child: _wheel
          ? Icon(Icons.add_rounded, size: size * 0.32, color: AppTheme.ink, weight: 800)
          : null,
    ),
  );
}

/// Once around the colour wheel, red at the top as in the wheel to mix with.
Shader wheelShader(Rect rect) => SweepGradient(
  transform: const GradientRotation(-math.pi / 2),
  colors: _around,
).createShader(rect);

final _around = [for (var hue = 0; hue <= 360; hue += 15) AppPalette.wheel(hue.toDouble())];

class _RollPainter extends CustomPainter {
  const _RollPainter(this.color, {required this.wheel});

  final Color color;
  final bool wheel;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;
    final fill = Paint()..color = color;
    if (wheel) fill.shader = wheelShader(Offset.zero & size);
    canvas.drawCircle(center, r, fill);
    if (!wheel) {
      final dot = Paint()..color = Colors.white.withValues(alpha: 0.6);
      for (var i = 0; i < 12; i++) {
        final angle = i * math.pi / 6;
        canvas.drawCircle(
          center + Offset(math.cos(angle), math.sin(angle)) * r * 0.76,
          r * 0.08,
          dot,
        );
      }
      canvas.drawCircle(center, r * 0.5, Paint()..color = const Color(0xFFC9A27A));
    }
    canvas.drawCircle(center, r * (wheel ? 0.46 : 0.39), Paint()..color = AppTheme.print);
  }

  @override
  bool shouldRepaint(_RollPainter old) => old.color != color || old.wheel != wheel;
}
