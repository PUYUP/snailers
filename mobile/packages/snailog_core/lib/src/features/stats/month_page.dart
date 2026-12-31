import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_errors.dart';
import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../collection/presentation/collection_widgets.dart' show QuietMessage;
import '../collection/presentation/item_steps.dart' show itemBar;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/hobbies.dart';
import '../share/share_look.dart' show SharePaper, sharePapers;
import 'recap_paper.dart';
import 'recaps.dart';
import 'stats_words.dart';

/// "Your January".
String yourMonth(int month) => tr('Your {month}', {'month': nameInside(monthNames[month - 1])});

/// A month looked back on, on one page: the days with something on them, what was made, and
/// a picture of it to share.
class MonthPage extends ConsumerWidget {
  const MonthPage({required this.year, required this.month, super.key});

  final int year;
  final int month;

  /// A paper of its own for each month.
  SharePaper get _paper => sharePapers[(month - 1) % sharePapers.length];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = monthRange(year, month);
    final read = ref.watch(recapProvider(range));
    // Only decoration: without them the page still says everything.
    final photos = ref.watch(recapPrintsProvider(range));
    final today = ref.watch(todayProvider);
    final running = today.isBefore(DateTime(year, month + 1));
    final handle = ref.watch(myProfileProvider).value?.handle;
    final name = nameInside(monthNames[month - 1]);
    return Scaffold(
      appBar: itemBar(context, title: _capital(monthOfYear(year, month))),
      body: switch (read) {
        AsyncValue(:final value?) when value.isEmpty => Center(
          child: QuietMessage(
            title: running ? tr('Still empty') : tr('A quiet month'),
            body: running
                ? tr('Nothing in {month} so far. One page is enough to begin.', {'month': name})
                : tr('Nothing was written down in {month}.', {'month': name}),
          ),
        ),
        AsyncValue(:final value?) => Builder(
          builder: (context) {
            final prints = (photos.value ?? const <RecapPrint>[]).take(3).toList();
            final signature = [
              ref.watch(hobbyProvider).appName,
              if (handle != null) '@$handle',
            ].join(' · ');
            final sheet = _Month(year: year, month: month, recap: value, prints: prints);
            return SafeArea(
              top: false,
              child: Padding(
                padding: readable(context, const EdgeInsets.fromLTRB(20, 4, 20, 14), max: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: RecapOnTable(
                        sheet: RecapSheet(paper: _paper, signature: signature, child: sheet),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.tertiary,
                        foregroundColor: Theme.of(context).colorScheme.onTertiary,
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecapSharePage(
                            paper: _paper,
                            signature: signature,
                            prints: prints,
                            child: sheet,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 20),
                      label: Text(tr('Share')),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        AsyncValue(:final error?) => Center(
          child: QuietMessage(
            title: tr('Couldn\'t load your month'),
            body: describeApiError(error),
            action: OutlinedButton(
              onPressed: () => ref.invalidate(recapProvider(range)),
              child: Text(tr('Try again')),
            ),
          ),
        ),
        _ => const Center(
          child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
        ),
      },
    );
  }
}

String _capital(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

/// One thing worth saying about the [days] of a month; null when there are too few of them.
String? monthInWords(Set<DateTime> days) {
  if (days.length < 3) return null;
  final weekend = days.where((day) => day.weekday > 5).length;
  // They're two days of the seven.
  if (weekend * 20 >= days.length * 9) {
    return tr('Most of it on weekends: {x} of {y} days.', {'x': weekend, 'y': days.length});
  }
  var (run, best) = (0, 0);
  for (var day = 1; day <= 31; day++) {
    run = days.any((one) => one.day == day) ? run + 1 : 0;
    best = math.max(best, run);
  }
  if (best > 2) return tr('{count} days in a row, your best run.', {'count': best});
  final on = [for (var i = 1; i <= 7; i++) days.where((day) => day.weekday == i).length];
  final most = on.reduce(math.max);
  if (most < 2 || on.where((count) => count == most).length > 1) return null;
  return tr('Most of it on {day}: {x} of {y} days.', {
    'day': nameInside(weekdayNames[on.indexOf(most)]),
    'x': most,
    'y': days.length,
  });
}

class _Month extends StatelessWidget {
  const _Month({
    required this.year,
    required this.month,
    required this.recap,
    required this.prints,
  });

  final int year;
  final int month;
  final Recap recap;
  final List<RecapPrint> prints;

  @override
  Widget build(BuildContext context) {
    final stats = recap.stats;
    final facts = [
      if (recap.days.isNotEmpty)
        (
          '${recap.days.length}',
          recap.days.length == 1 ? tr('day of journaling') : tr('days of journaling'),
        ),
      if (stats.creations > 0)
        ('${stats.creations}', stats.creations == 1 ? tr('creation') : tr('creations')),
      if (recap.pages > 0)
        ('${recap.pages}', recap.pages == 1 ? tr('digital page') : tr('digital pages')),
      if (stats.minutes > 0) (spentTime(stats.minutes), tr('of making')),
    ].take(3);
    final words = monthInWords(recap.days);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: recapWritten(yourMonth(month), size: 56),
              ),
            ),
            const SizedBox(width: 12),
            const Snail(width: 62),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            for (final (value, label) in facts)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    recapLarge(value, size: 34),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      textAlign: TextAlign.start,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        _Days(year: year, month: month, days: recap.days),
        if (words != null) ...[
          const SizedBox(height: 16),
          Text(
            words,
            textAlign: TextAlign.start,
            style: const TextStyle(fontSize: 16, height: 1.35, color: AppTheme.ink),
          ),
        ],
        if (prints.isNotEmpty) ...[
          const SizedBox(height: 20),
          RecapPrints(prints: prints, size: 92),
        ],
      ],
    );
  }
}

/// The month as it hangs on a wall, the days with something on them filled in.
class _Days extends StatelessWidget {
  const _Days({required this.year, required this.month, required this.days});

  final int year;
  final int month;
  final Set<DateTime> days;

  @override
  Widget build(BuildContext context) {
    final before = DateTime(year, month).weekday - 1;
    final count = DateTime(year, month + 1, 0).day;
    final filled = {for (final day in days) day.day};
    Widget cell(String text, {bool on = false, bool head = false}) => Expanded(
      child: Container(
        height: head ? 20 : 34,
        margin: EdgeInsets.symmetric(horizontal: head ? 0 : 3),
        alignment: Alignment.center,
        decoration: on
            ? const BoxDecoration(
                color: AppTheme.orange,
                borderRadius: BorderRadius.all(Radius.circular(17)),
              )
            : null,
        child: Text(
          text,
          maxLines: 1,
          style: TextStyle(
            fontSize: head ? 13 : 14,
            height: 1,
            fontWeight: head || on ? FontWeight.w800 : FontWeight.w500,
            color: AppTheme.ink,
          ),
        ),
      ),
    );
    return Semantics(
      label: (filled.toList()..sort()).join(', '),
      excludeSemantics: true,
      child: Column(
        spacing: 5,
        children: [
          Row(children: [for (var i = 0; i < 7; i++) cell(weekdayLetter(i), head: true)]),
          for (var first = 1 - before; first <= count; first += 7)
            Row(
              children: [
                for (var day = first; day < first + 7; day++)
                  cell(day < 1 || day > count ? '' : '$day', on: filled.contains(day)),
              ],
            ),
        ],
      ),
    );
  }
}
