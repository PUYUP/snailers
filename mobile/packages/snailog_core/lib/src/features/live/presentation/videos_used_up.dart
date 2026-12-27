import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/dates.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/snail.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../../pro/pro_badge.dart';
import '../../../i18n/tr.dart';

/// All of this month's videos are made: which ones, when there are new ones, and how many
/// more snailog PRO has.
class VideosUsedUp extends StatelessWidget {
  const VideosUsedUp({required this.allowance, super.key});

  final VideoAllowance allowance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = MaterialLocalizations.of(context);
    // Months go by the server's clock.
    final renews = allowance.renewsAt.toUtc();
    final month = nameInside(monthNames[renews.subtract(const Duration(days: 1)).month - 1]);
    final limit = allowance.limit ?? 0;
    final more = allowance.proLimit - limit;
    final made = allowance.made.reversed.take(more > 0 ? 2 : 3).toList().reversed.toList();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          children: [
            const Snail(width: 104),
            const SizedBox(height: 22),
            Text(
              tr('{month}\'s videos are used', {'month': month}),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'You get {limit} new ones on {formatShortMonthDay}. The live session is saved, so its video can wait.',
                {'limit': limit, 'formatShortMonthDay': words.formatShortMonthDay(renews)},
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 30),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                for (final (index, video) in made.indexed)
                  _Column(
                    words: words.formatShortMonthDay(video.madeAt.toLocal()),
                    child: Transform.rotate(
                      angle: const [-2, 1.5, -1][index] * math.pi / 180,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
                        decoration: const BoxDecoration(
                          color: AppTheme.print,
                          boxShadow: paperShadow,
                        ),
                        child: ItemThumb(
                          photoUrl: video.thumbnail,
                          kind: KindEnum.creation,
                          radius: 2,
                        ),
                      ),
                    ),
                  ),
                if (more > 0)
                  _Column(
                    words: tr('every month'),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.lit(context, AppTheme.butter),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          spacing: 6,
                          children: [
                            Text(
                              '+$more',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                color: AppTheme.ink,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const ProBadge(),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Column extends StatelessWidget {
  const _Column({required this.words, required this.child});

  final String words;
  final Widget child;

  @override
  Widget build(BuildContext context) => Flexible(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 110),
      child: Column(
        children: [
          AspectRatio(aspectRatio: 0.72, child: child),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(words, style: Theme.of(context).textTheme.titleSmall),
          ),
        ],
      ),
    ),
  );
}
