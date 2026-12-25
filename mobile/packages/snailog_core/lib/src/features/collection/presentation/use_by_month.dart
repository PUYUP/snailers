import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../../stats/stats_charts.dart' show ColumnChart;
import '../application/collection_providers.dart';
import 'edit_creation_materials.dart' show UsedMaterial;

/// How many times a material or tool was used, month by month. Nothing before its first use.
class UseByMonth extends ConsumerWidget {
  const UseByMonth({required this.itemId, super.key});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The rest of the page works without: nothing while it's read, or when it can't be.
    final months = ref.watch(useByMonthProvider(itemId)).value ?? const [];
    if (months.isEmpty) return const SizedBox.shrink();
    final words = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final days = [for (final month in months) DateTime.parse(month.month)];
    // Since the first use: the months before it say nothing about how often.
    final since = months.skipWhile((month) => month.times == 0);
    final average = since.fold(0, (sum, month) => sum + month.times) / since.length;
    final about = average.round();
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: TapedSheet(
        tape: const Color(0xFFF2937E),
        pattern: WashiPattern.hearts,
        tapeAt: Alignment.topRight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Used per month',
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            ColumnChart(
              values: [for (final month in months) month.times.toDouble()],
              names: [for (final day in days) words.formatMonthYear(day)],
              ticks: [for (final day in days) words.formatShortMonthDay(day).split(' ').first],
              tell: (index) =>
                  months[index].times == 0 ? 'Not used' : UsedMaterial.times(months[index].times),
              color: const Color(0xFFD9730D),
              height: 120,
            ),
            const SizedBox(height: 10),
            Text(
              about < 1
                  ? 'less than once a month'
                  : about == 1
                  ? 'about once a month'
                  : 'about $about times a month',
              style: AppTheme.handwriting.copyWith(
                fontSize: 22,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
