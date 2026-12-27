import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/packs/moments.dart';
import '../../ui/packs/motif.dart';
import '../../ui/packs/pack.dart';
import '../../ui/washi.dart' show paperShadow;
import '../pro/pro_status.dart';
import 'pack_choice.dart';
import '../../i18n/tr.dart';

/// Something on a page dressed in [pack]: a [photo] if there is one, else a drawn sample.
class PackPreview extends StatelessWidget {
  const PackPreview({required this.pack, this.photo, this.caption, super.key});

  final WashiPack pack;
  final Widget? photo;

  /// The pack's own name without one.
  final String? caption;

  static const _size = Size(330, 270);

  @override
  Widget build(BuildContext context) {
    final tapes = pack.tapesOf(context);
    Widget strip(int index, double width, double turn) => Transform.rotate(
      angle: turn * math.pi / 180,
      child: PackStrip(tapes[index], width: width, height: 28),
    );
    return Semantics(
      label: tr('Preview of {label}', {'label': pack.label}),
      excludeSemantics: true,
      child: FittedBox(
        child: SizedBox.fromSize(
          size: _size,
          child: MediaQuery.withNoTextScaling(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  left: 20,
                  right: 20,
                  child: Transform.rotate(
                    angle: -0.02,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: paperShadow,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ColoredBox(
                          color: AppTheme.lit(context, pack.paperOf(context), dyed: false),
                          child: CustomPaint(painter: FaintMotif(pack, step: 60, strength: 0.14)),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 58,
                  right: 58,
                  top: 24,
                  child: Transform.rotate(
                    angle: 0.026,
                    child: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: const BoxDecoration(
                        color: AppTheme.print,
                        borderRadius: BorderRadius.all(Radius.circular(5)),
                        boxShadow: paperShadow,
                      ),
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: photo ?? CustomPaint(painter: _SamplePage(pack, tapes)),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(left: 112, top: 8, child: strip(0, 104, -4)),
                Positioned(left: -4, top: 54, child: strip(1, 104, -30)),
                Positioned(right: -6, top: 176, child: strip(2, 104, -24)),
                Positioned(
                  left: 44,
                  right: 44,
                  bottom: 15,
                  child: Text(
                    caption ?? pack.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: AppTheme.handwriting.copyWith(fontSize: 28, color: AppTheme.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A journal page someone made with the pack, on a table. Drawn, 320 × 240.
class _SamplePage extends CustomPainter {
  const _SamplePage(this.pack, this.tapes);

  final WashiPack pack;
  final List<PackTape> tapes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 320, size.height / 240)
      ..drawRect(const Rect.fromLTWH(0, 0, 320, 240), Paint()..color = const Color(0xFFC9A47C));
    final grain = Paint()
      ..color = const Color(0xFFBD956B)
      ..strokeWidth = 2;
    for (final y in [60.0, 150.0]) {
      canvas.drawLine(Offset(0, y), Offset(320, y), grain);
    }
    void turned(double degrees, Offset around, VoidCallback draw) {
      canvas
        ..save()
        ..translate(around.dx, around.dy)
        ..rotate(degrees * math.pi / 180)
        ..translate(-around.dx, -around.dy);
      draw();
      canvas.restore();
    }

    void sheet(Rect rect, Color color) => canvas.drawRect(rect, Paint()..color = color);
    void lines(List<(double, double, double)> all, double opacity) {
      final pen = Paint()
        ..color = const Color(0xFF6A5F56).withValues(alpha: opacity)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      for (final (x, y, width) in all) {
        canvas.drawLine(Offset(x, y), Offset(x + width, y), pen);
      }
    }

    void sticker((Motif, Color) one, Offset at, double scale, double degrees) {
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(degrees * math.pi / 180)
        ..scale(scale)
        ..drawCircle(const Offset(12, 12), 15.5, Paint()..color = Colors.white);
      one.$1.paint(canvas, one.$2);
      canvas.restore();
    }

    // A cream tape would not be seen on the page.
    final second = [
      tapes[1].color,
      tapes[2].color,
      const Color(0xFFE9BC58),
    ].firstWhere((color) => color.computeLuminance() < 0.85);
    turned(-2, const Offset(160, 120), () {
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(44, 12, 232, 218), const Radius.circular(5)),
        Paint()..color = const Color(0xFFFFFDF6),
      );
      sheet(const Rect.fromLTWH(60, 28, 104, 82), tapes.first.color);
      turned(5, const Offset(200, 98), () {
        sheet(const Rect.fromLTWH(150, 58, 108, 78), second);
      });
      turned(-4, const Offset(130, 138), () {
        sheet(const Rect.fromLTWH(74, 104, 112, 70), pack.paper);
        lines(const [(86, 124, 78), (86, 138, 86), (86, 152, 52)], 0.55);
      });
      lines(const [(66, 196, 120), (66, 210, 84)], 0.4);
      sticker(pack.stickers.first, const Offset(78, 38), 2.3, -8);
      sticker(pack.stickers.last, const Offset(204, 140), 2.4, 10);
      sticker(pack.stickers.first, const Offset(214, 30), 1.3, 14);
    });
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SamplePage old) => old.pack != pack || old.tapes.first != tapes.first;
}

/// "Free", or "Free now" on its days; nothing while everything is open anyway.
class FreeTag extends ConsumerWidget {
  const FreeTag(this.pack, {super.key});

  final WashiPack pack;

  static bool shown(WidgetRef ref, WashiPack pack) =>
      !ref.watch(hasEverythingProvider) && ref.watch(packOpenProvider)(pack);

  @override
  Widget build(BuildContext context, WidgetRef ref) => shown(ref, pack)
      ? Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: AppTheme.sage.of(context),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            pack.free ? tr('Free') : tr('Free now'),
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: AppTheme.ink, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        )
      : const SizedBox.shrink();
}

/// A pack to pick: some of its tapes on its paper.
class PackTile extends StatelessWidget {
  const PackTile({
    required this.pack,
    required this.chosen,
    required this.onTap,
    this.strips = 3,
    super.key,
  });

  final WashiPack pack;
  final bool chosen;
  final VoidCallback onTap;
  final int strips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: chosen,
      label: pack.label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: Key('pack-${pack.isEveryday ? 'everyday' : pack.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: chosen ? theme.colorScheme.onSurface : Colors.transparent,
                  width: 3,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: AppTheme.lit(context, pack.paperOf(context), dyed: false),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: LayoutBuilder(
                      builder: (context, box) => Column(
                        spacing: 6,
                        children: [
                          for (final (index, tape) in pack.tapesOf(context).take(strips).indexed)
                            Transform.translate(
                              offset: Offset(const [-5.0, 6.0, -3.0, 5.0][index], 0),
                              child: Transform.rotate(
                                angle: const [-0.03, 0.02, -0.02, 0.03][index],
                                child: PackStrip(tape, width: box.maxWidth, height: 19),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              pack.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 13,
                fontWeight: chosen ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
            Padding(padding: const EdgeInsets.only(top: 3), child: FreeTag(pack)),
          ],
        ),
      ),
    );
  }
}

/// "Jan 1", "around Feb 8", and on the days themselves how long they last.
String momentWords(BuildContext context, Moment moment, DateTime now) {
  final words = MaterialLocalizations.of(context);
  if (!moment.from.isAfter(now)) {
    return tr('until {formatShortMonthDay}', {
      'formatShortMonthDay': words.formatShortMonthDay(moment.until),
    });
  }
  return '${moment.around ? tr('around ') : ''}${words.formatShortMonthDay(moment.day)}';
}
