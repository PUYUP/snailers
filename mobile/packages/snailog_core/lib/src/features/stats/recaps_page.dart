import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import 'month_page.dart' show yourMonth;
import 'recaps.dart';
import 'stats_providers.dart';

/// The way to every month and year there is to look back on.
class RecapsPaper extends StatelessWidget {
  const RecapsPaper({super.key});

  @override
  Widget build(BuildContext context) => _Paper(
    title: tr('Looking back'),
    line: tr('Every month and every year, on a page of its own'),
    onTap: () => context.push(Routes.recaps),
  );
}

class _Paper extends StatelessWidget {
  const _Paper({required this.title, required this.line, required this.onTap, this.party = false});

  final String title;
  final String line;
  final VoidCallback onTap;
  final bool party;

  @override
  Widget build(BuildContext context) => TapedPaper(
    color: AppTheme.rose,
    print: PaperPrint.dots,
    tape: const Color(0xFFF5B63F),
    pattern: WashiPattern.hearts,
    tapeAt: const Alignment(-0.7, 0),
    tilt: -0.7,
    label: title,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 14, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTheme.handwritten(fontSize: 34, height: 1, color: AppTheme.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  line,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.ink),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Theme(
            data: AppTheme.onPaper(context),
            child: Snail(width: 62, party: party),
          ),
        ],
      ),
    ),
  );
}

/// A year at a time: the whole of it, and its months with how many days have something.
class RecapsPage extends ConsumerStatefulWidget {
  const RecapsPage({super.key});

  @override
  ConsumerState<RecapsPage> createState() => _RecapsPageState();
}

class _RecapsPageState extends ConsumerState<RecapsPage> {
  late int _year = ref.read(todayProvider).year;

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    // The first month there's anything of, on paper or not.
    final starts = [
      ?switch (ref.watch(myStatsProvider(allTime)).value?.start) {
        final day? => DateTime.tryParse(day),
        null => null,
      },
      ?switch (ref.watch(journalSumProvider(allTime)).value?.months.firstOrNull) {
        final first? => DateTime(first.year, first.month),
        null => null,
      },
    ]..sort();
    final first = starts.firstOrNull ?? DateTime(today.year);
    final days = ref.watch(recapProvider(yearRange(_year))).value?.days;
    final colors = Theme.of(context).colorScheme;

    Widget step(IconData icon, String tip, int year) => IconButton(
      tooltip: tip,
      iconSize: 30,
      onPressed: year < first.year || year > today.year ? null : () => setState(() => _year = year),
      icon: Icon(icon),
    );

    return Scaffold(
      appBar: itemBar(context, title: tr('Looking back')),
      body: DottedPage(
        child: ListView(
          padding: readable(
            context,
            EdgeInsets.fromLTRB(20, 4, 20, 40 + MediaQuery.paddingOf(context).bottom),
            max: 560,
          ),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                step(Icons.chevron_left_rounded, tr('Year before'), _year - 1),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      header: true,
                      child: Text(
                        '$_year',
                        style: AppTheme.handwritten(
                          fontSize: 38,
                          height: 1,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
                step(Icons.chevron_right_rounded, tr('Next year'), _year + 1),
              ],
            ),
            const SizedBox(height: 18),
            _Paper(
              title: tr('Your {year}', {'year': _year}),
              line: tr('All you made, page by page'),
              party: true,
              onTap: () => context.push(Routes.year(_year)),
            ),
            const SizedBox(height: 26),
            for (var row = 0; row < 4; row++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 14,
                    children: [
                      for (var month = row * 3 + 1; month <= row * 3 + 3; month++)
                        Expanded(
                          child: _Leaf(
                            month: month,
                            days: days?.where((day) => day.month == month).length,
                            onTap:
                                DateTime(_year, month).isAfter(today) ||
                                    DateTime(_year, month + 1, 0).isBefore(first)
                                ? null
                                : () => context.push(Routes.month(_year, month)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A month, as a leaf of a small calendar.
class _Leaf extends StatelessWidget {
  const _Leaf({required this.month, required this.days, required this.onTap});

  final int month;

  /// Null as long as that isn't known.
  final int? days;

  /// Null for one there can't be anything of.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final count = days;
    final said = count == null ? '' : counted(count, 'day', 'days');
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: [yourMonth(month), if (onTap != null && said.isNotEmpty) said].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: onTap == null ? null : paperShadow,
          ),
          child: Material(
            color: AppTheme.lit(context, AppTheme.print),
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: AppTheme.ink),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: double.infinity,
                      color: (count ?? 0) > 0 && onTap != null
                          ? const Color(0xFFF2937E).of(context)
                          : const Color(0xFFF0E4D6).of(context),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          shortMonth(month),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 10, 6, 10),
                      child: Column(
                        children: [
                          Text(
                            onTap == null || count == null ? '–' : '$count',
                            style: const TextStyle(
                              fontSize: 26,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              tr(count == 1 ? 'day' : 'days'),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
