import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_errors.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart' show paperShadow;
import '../../i18n/dates.dart';
import '../collection/presentation/collection_widgets.dart' show QuietMessage;
import '../collection/presentation/item_steps.dart' show itemBar;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/hobbies.dart';
import '../share/share_look.dart';
import 'stats_charts.dart' show SpentClock;
import 'stats_page.dart' show Podium;
import 'recap_paper.dart';
import 'recaps.dart';
import 'stats_words.dart';
import '../../i18n/tr.dart';

/// A year looked back on, a page at a time: swiped or tapped through, and each page a
/// picture to share.
class YearPage extends ConsumerStatefulWidget {
  const YearPage({required this.year, super.key});

  final int year;

  @override
  ConsumerState<YearPage> createState() => _YearPageState();
}

class _YearPageState extends ConsumerState<YearPage> {
  final _pages = PageController();
  int _at = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final range = yearRange(widget.year);
    final recap = ref.watch(recapProvider(range));
    // Only decoration: without them the pages still say everything.
    final photos = ref.watch(recapPrintsProvider(range));
    return Scaffold(
      appBar: itemBar(context, title: tr('Your {year}', {'year': widget.year})),
      body: switch (recap) {
        AsyncValue(:final value?) when photos.hasValue || !photos.isLoading =>
          value.isEmpty
              ? Center(
                  child: QuietMessage(
                    title: tr('A quiet year'),
                    body: tr(
                      'Nothing was written down in {year}. The next page is empty and waiting.',
                      {'year': widget.year},
                    ),
                  ),
                )
              : _book(context, value, photos.value ?? const []),
        AsyncValue(:final error?) => Center(
          child: QuietMessage(
            title: tr('Couldn\'t load your year'),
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

  Widget _book(BuildContext context, Recap recap, List<RecapPrint> photos) {
    final stats = recap.stats;
    final hobby = ref.watch(hobbyProvider);
    final app = hobby.appName;
    final handle = ref.watch(myProfileProvider).value?.handle;
    final months = [
      for (final bucket in stats.buckets)
        if (DateTime.parse(bucket.start) case final month when month.year == widget.year)
          (month.month, bucket.creations),
    ];
    final signature = [app, if (handle != null) '@$handle'].join(' · ');
    final chapters = <(SharePaper, Widget)>[
      (
        (AppTheme.butter, const Color(0xFFF2937E)),
        _Cover(year: widget.year, hobby: app.split(' ').last, photos: photos),
      ),
      if (stats.creations > 0)
        (
          (AppTheme.peach, const Color(0xFF6FAFB8)),
          _Made(
            count: stats.creations,
            words: stats.creations == 1
                ? tr('thing, start to finish')
                : tr('things, start to finish'),
            photos: [...photos.where((print) => print.file == null)],
          ),
        ),
      if (recap.pages > 0)
        (
          (AppTheme.sage, const Color(0xFFF5B63F)),
          _Made(
            count: recap.pages,
            words: recap.pages == 1 ? tr('digital page') : tr('digital pages'),
            photos: [...photos.where((print) => print.file != null)],
          ),
        ),
      if (stats.minutes > 0) ((AppTheme.lilac, const Color(0xFFF5B63F)), _Spent(stats: stats)),
      if (stats.materials.isNotEmpty)
        ((AppTheme.sage, const Color(0xFFE5766F)), _Loved(stats: stats)),
      if (months.any((month) => month.$2 > 0))
        ((AppTheme.rose, const Color(0xFF8E7BD8)), _Months(months: months, stats: stats)),
      ((AppTheme.butter, const Color(0xFF8FAE6B)), _AllOfIt(year: widget.year, recap: recap)),
    ];
    final last = chapters.length - 1;
    return SafeArea(
      top: false,
      child: Padding(
        padding: readable(context, const EdgeInsets.fromLTRB(0, 4, 0, 14), max: 560),
        child: Column(
          children: [
            _Trail(at: _at, count: chapters.length),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => PageView.builder(
                  controller: _pages,
                  itemCount: chapters.length,
                  onPageChanged: (page) => setState(() => _at = page),
                  itemBuilder: (context, index) {
                    return Semantics(
                      label: tr('Page {x} of {length}', {
                        'x': index + 1,
                        'length': chapters.length,
                      }),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        // As in stories: the left third goes back, the rest goes on.
                        onTapUp: (tap) {
                          final back = tap.localPosition.dx < box.maxWidth / 3;
                          final to = _at + (back ? -1 : 1);
                          if (to >= 0 && to <= last) _go(to);
                        },
                        child: RecapOnTable(
                          sheet: RecapSheet(
                            paper: chapters[index].$1,
                            signature: signature,
                            child: chapters[index].$2,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => RecapSharePage(
                            paper: chapters[_at].$1,
                            signature: signature,
                            prints: photos.take(printsOnAPage).toList(),
                            child: chapters[_at].$2,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 20),
                      label: Text(tr('Share')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _at == last ? _go(0) : _go(_at + 1),
                      child: Text(_at == last ? tr('Once more') : tr('Next')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How far through the year they are: the snail walks its line.
class _Trail extends StatelessWidget {
  const _Trail({required this.at, required this.count});

  final int at;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final along = count < 2 ? 0.0 : at / (count - 1);
    return ExcludeSemantics(
      child: SizedBox(
        height: 40,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 4,
                child: LinearProgressIndicator(
                  value: along,
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(2),
                  color: AppTheme.orange.of(context),
                  backgroundColor: colors.outlineVariant,
                ),
              ),
              AnimatedAlign(
                alignment: Alignment(along * 2 - 1, 0),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 420),
                curve: Curves.easeInOut,
                child: const Snail(width: 40),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.year, required this.hobby, required this.photos});

  final int year;
  final String hobby;
  final List<RecapPrint> photos;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      recapWritten(tr('My {hobby} year', {'hobby': tr(hobby)})),
      recapLarge('$year', size: 120),
      const SizedBox(height: 18),
      if (photos.isNotEmpty) RecapPrints(prints: photos.take(3).toList(), size: 92),
      const SizedBox(height: 30),
      const Snail(width: 96),
    ],
  );
}

class _Made extends StatelessWidget {
  const _Made({required this.count, required this.words, required this.photos});

  final int count;
  final String words;
  final List<RecapPrint> photos;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      recapWritten(tr('I made')),
      recapLarge('$count'),
      Text(words),
      const SizedBox(height: 26),
      if (photos.isNotEmpty) RecapPrints(prints: photos.take(printsOnAPage).toList(), size: 94),
    ],
  );
}

class _Spent extends StatelessWidget {
  const _Spent({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      recapWritten(tr('and took my time')),
      const SizedBox(height: 26),
      SpentClock(minutes: stats.minutes, size: 168),
      const SizedBox(height: 22),
      recapLarge(spentTime(stats.minutes), size: 62),
      Text(tr('of making')),
      if (stats.longest > 0 && stats.timed > 1) ...[
        const SizedBox(height: 20),
        recapWritten(
          tr('the longest took {spentTime}', {'spentTime': spentTime(stats.longest)}),
          size: 27,
        ),
      ],
    ],
  );
}

class _Loved extends StatelessWidget {
  const _Loved({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      recapWritten(tr('What I kept reaching for'), size: 34),
      const SizedBox(height: 30),
      Podium(top: stats.materials),
      if (stats.tools.firstOrNull case final tool?) ...[
        const SizedBox(height: 26),
        recapWritten(tr('and never without'), size: 27),
        const SizedBox(height: 4),
        Text(
          tool.item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppTheme.ink),
        ),
      ],
    ],
  );
}

class _Months extends StatelessWidget {
  const _Months({required this.months, required this.stats});

  final List<(int, int)> months;
  final Stats stats;

  @override
  Widget build(BuildContext context) {
    final counts = {for (final (month, count) in months) month: count};
    final best = months.reduce((a, b) => b.$2 > a.$2 ? b : a);
    final rhythm = rhythmOf(stats);
    return Column(
      children: [
        recapWritten(tr('My busiest month was')),
        const SizedBox(height: 4),
        recapLarge(monthNames[best.$1 - 1], size: 62),
        Text('${best.$2} ${best.$2 == 1 ? tr('creation') : tr('creations')}'),
        const SizedBox(height: 26),
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 7,
            children: [
              for (var month = 1; month <= 12; month++)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: 4 + 116 * (counts[month] ?? 0) / best.$2,
                        decoration: BoxDecoration(
                          color: (month == best.$1 ? AppTheme.orange : const Color(0xFFF5B9A8)).of(
                            context,
                          ),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        monthLetter(month),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: month == best.$1 ? FontWeight.w800 : FontWeight.w500,
                          color: AppTheme.ink,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (rhythm != null) ...[
          const SizedBox(height: 26),
          Icon(rhythm.icon, size: 34, color: AppTheme.ink),
          recapWritten(rhythm.name, size: 34),
          Text(rhythm.when),
        ],
      ],
    );
  }
}

class _AllOfIt extends StatelessWidget {
  const _AllOfIt({required this.year, required this.recap});

  final int year;
  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final stats = recap.stats;
    final active = recap.days.length;
    final facts = [
      if (stats.creations > 0)
        ('${stats.creations}', stats.creations == 1 ? tr('creation') : tr('creations')),
      if (stats.minutes > 0) (spentTime(stats.minutes), tr('of making')),
      if (recap.pages > 0)
        ('${recap.pages}', recap.pages == 1 ? tr('digital page') : tr('digital pages')),
      if (active > 0) ('$active', active == 1 ? tr('active day') : tr('active days')),
      if (stats.bestStreak > 1) ('${stats.bestStreak}', tr('weeks in a row')),
      if (stats.likes > 0)
        ('${stats.likes}', stats.likes == 1 ? tr('like received') : tr('likes received')),
      if (stats.materials.firstOrNull case final first?) ('${first.creations}×', first.item.name),
    ];
    return Column(
      children: [
        recapWritten(tr('That was {year}', {'year': year}), size: 46),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 14,
          children: [
            for (final (index, (value, label)) in facts.indexed)
              Transform.rotate(
                angle: const [-1.6, 1.4, 1, -1.2, 0.8, -1][index % 6] * math.pi / 180,
                child: Container(
                  width: 148,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.print,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: paperShadow,
                  ),
                  child: Column(
                    children: [
                      recapLarge(value, size: 28),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, color: AppTheme.ink),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 34),
        const Snail(width: 84),
        const SizedBox(height: 10),
        recapWritten(tr('slowly on to {x}', {'x': year + 1}), size: 32),
      ],
    );
  }
}
