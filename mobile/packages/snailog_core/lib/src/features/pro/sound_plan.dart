import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/brand.dart';
import '../../ui/washi.dart';
import '../sound/sound_widgets.dart' show WavePainter;
import '../video/video_controls.dart' show videoIsThereProvider;
import 'journal_drawing.dart';

TextStyle? _bold(TextStyle? style) => style?.copyWith(fontWeight: FontWeight.w800);

/// A page, and the shell that heard it being made.
class SoundCollage extends StatelessWidget {
  const SoundCollage({super.key});

  static final _heard = [for (var i = 0; i < 13; i++) 0.25 + 0.7 * math.sin(i * 1.9).abs()];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      child: FittedBox(
        child: SizedBox(
          width: 340,
          height: 232,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 18,
                top: 12,
                child: Transform.rotate(
                  angle: -0.12,
                  child: Container(
                    width: 146,
                    height: 200,
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
                    decoration: const BoxDecoration(color: AppTheme.print, boxShadow: paperShadow),
                    child: const JournalDrawing(),
                  ),
                ),
              ),
              for (final (size, opacity) in const [(172.0, 0.22), (140.0, 0.32)])
                Positioned(
                  left: 188 - size / 2,
                  top: 116 - size / 2,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFFF5B63F).of(context).withValues(alpha: opacity),
                    ),
                  ),
                ),
              const Positioned(left: 136, top: 64, child: Shell(size: 104)),
              Positioned(
                left: 272,
                top: 88,
                width: 62,
                height: 56,
                child: CustomPaint(
                  painter: WavePainter(_heard, color: Theme.of(context).colorScheme.primary),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// What PRO + Recording adds to PRO, one by one, and beside each other.
class SoundAdds extends ConsumerWidget {
  const SoundAdds({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('What you get with PRO + Recording'), style: _bold(theme.textTheme.titleLarge)),
        const SizedBox(height: 16),
        for (final (icon, color, title, words) in [
          (
            Icons.cloud_outlined,
            AppTheme.lilac,
            tr('Still there when your phone is lost or replaced'),
            tr('Your full recordings are kept in the cloud.'),
          ),
          (
            Icons.play_arrow_rounded,
            AppTheme.butter,
            tr('From beginning to end'),
            tr('Listen on any phone you’re signed in on.'),
          ),
          (
            Icons.group_outlined,
            AppTheme.rose,
            tr('Share a full session'),
            tr('If you want to. At first only you can hear it.'),
          ),
          (
            Icons.timer_outlined,
            AppTheme.sage,
            tr('Room for 500 hours'),
            tr('Enough for an hour a day, for more than a year.'),
          ),
          if (ref.watch(videoIsThereProvider))
            (
              Icons.videocam_outlined,
              AppTheme.lilac,
              tr('And 100 hours of your videos'),
              tr('Sent over Wi-Fi by themselves, so they needn’t fill your phone.'),
            ),
          (
            Icons.check_rounded,
            AppTheme.butter,
            tr('All of PRO'),
            tr('Washi that never runs out, 30 videos a month, PDF and the rest.'),
          ),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppTheme.lit(context, color),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, size: 24, color: AppTheme.ink),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: _bold(theme.textTheme.titleMedium)),
                        Text(
                          words,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        Text(tr('Sound in every plan'), style: _bold(theme.textTheme.titleLarge)),
        const SizedBox(height: 14),
        const _Beside(),
      ],
    );
  }
}

class _Beside extends StatelessWidget {
  const _Beside();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.bodyMedium?.copyWith(fontSize: 14.5, height: 1.3);
    Widget cell(String text, {bool bold = false, bool ours = false}) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Text(
        text,
        style: (bold ? _bold(small) : small)?.copyWith(color: ours ? AppTheme.ink : null),
      ),
    );
    TableRow row(String what, List<String> plans, {bool head = false}) => TableRow(
      decoration: head
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: colors.outlineVariant)),
            ),
      children: [
        cell(what, bold: true),
        for (final (at, plan) in plans.indexed) cell(plan, bold: head || at == 2, ours: at == 2),
      ],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: colors.surfaceContainerLow,
        child: Stack(
          children: [
            // Behind the last column, as high as all of it.
            Positioned.fill(
              child: Row(
                children: [
                  const Spacer(flex: 325),
                  Expanded(
                    flex: 105,
                    child: ColoredBox(color: AppTheme.lit(context, AppTheme.butter)),
                  ),
                ],
              ),
            ),
            _table(row),
          ],
        ),
      ),
    );
  }

  Widget _table(TableRow Function(String what, List<String> plans, {bool head}) row) => Table(
    columnWidths: const {
      0: FlexColumnWidth(1.25),
      1: FlexColumnWidth(),
      2: FlexColumnWidth(),
      3: FlexColumnWidth(1.05),
    },
    children: [
      row('', [tr('Free'), 'PRO', tr('PRO + Recording')], head: true),
      row(tr('Record a full session'), [tr('yes'), tr('yes'), tr('yes')]),
      row(tr('Full recordings are'), [
        tr('on this phone'),
        tr('on this phone'),
        tr('on the phone and in the cloud'),
      ]),
      row(tr('Can be shared'), [
        tr('excerpts, 2 creations a month'),
        tr('excerpts of everything'),
        tr('excerpts or the full session'),
      ]),
    ],
  );
}
