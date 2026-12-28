import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' hide Used;

import '../../i18n/dates.dart';
import '../../core/network/api_errors.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../collection/presentation/collection_widgets.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import '../collection/presentation/labels.dart';
import '../live/presentation/live_tab.dart' show duration;
import '../modules/hobbies.dart';
import '../pro/pro_badge.dart';
import '../pro/pro_status.dart';
import '../canvas/shelf.dart';
import '../canvas/used.dart';
import '../canvas/used_view.dart';
import 'stats_charts.dart';
import 'stats_providers.dart';
import 'stats_share_page.dart';
import 'stats_words.dart';
import 'year_page.dart';
import '../../i18n/tr.dart';

part 'stats_digital.dart';

/// What the hobby adds up to: the time, the money, the creations and the favourites, of all
/// time or of any days they pick, and a picture of it to share.
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  StatsRange _range = allTime;

  /// What's on the page while another period is read.
  (StatsRange, Stats)? _last;

  Future<void> _choose(StatsPreset preset) async {
    if (preset != StatsPreset.custom) {
      setState(() => _range = rangeOf(preset, DateTime.now()));
      return;
    }
    if (!ref.read(hasEverythingProvider)) {
      await context.push(Routes.pro);
      return;
    }
    final now = DateTime.now();
    final (preset: _, :start, :end) = _range;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: start == null || end == null ? null : DateTimeRange(start: start, end: end),
      helpText: tr('Which days?'),
    );
    if (picked == null || !mounted) return;
    setState(() => _range = (preset: StatsPreset.custom, start: picked.start, end: picked.end));
  }

  void _share(StatsRange range, Stats stats) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StatsSharePage(range: range, stats: stats),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(statsProvider(_range));
    if (read.value case final stats?) _last = (_range, stats);
    final last = _last;
    final failed = read.hasError && !read.isLoading;
    return Scaffold(
      appBar: itemBar(
        context,
        title: tr('My stats'),
        actions: [
          if (last != null && !_empty(last.$2))
            (
              tip: tr('Share'),
              icon: Icons.ios_share_rounded,
              onTap: () => _share(last.$1, last.$2),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: readable(context, const EdgeInsets.fromLTRB(20, 2, 20, 10), max: 560),
            child: _RangeBar(
              chosen: _range.preset,
              locked: !ref.watch(hasEverythingProvider),
              onChosen: _choose,
            ),
          ),
          Expanded(
            child: failed
                ? SingleChildScrollView(
                    child: QuietMessage(
                      title: tr('Couldn\'t load your stats'),
                      body: describeApiError(read.error!),
                      action: OutlinedButton(
                        onPressed: () => ref.invalidate(statsProvider(_range)),
                        child: Text(tr('Try again')),
                      ),
                    ),
                  )
                : last == null
                ? const Center(
                    child: SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    ),
                  )
                : AnimatedOpacity(
                    opacity: read.isLoading ? 0.45 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: RefreshIndicator(
                      onRefresh: () => ref.refresh(statsProvider(_range).future),
                      child: _Sheets(
                        range: last.$1,
                        stats: last.$2,
                        onShare: () => _share(last.$1, last.$2),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

bool _empty(Stats stats) =>
    stats.creations == 0 && stats.timed == 0 && stats.purchases == 0 && stats.activeDays == 0;

/// The periods side by side, none hidden; the last picks any days.
class _RangeBar extends StatelessWidget {
  const _RangeBar({required this.chosen, required this.locked, required this.onChosen});

  final StatsPreset chosen;

  /// Picking the days comes with snailog PRO.
  final bool locked;
  final ValueChanged<StatsPreset> onChosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        for (final preset in StatsPreset.values)
          Expanded(
            flex: preset == StatsPreset.quarter ? 11 : 10,
            child: Semantics(
              button: true,
              selected: preset == chosen,
              label: preset == StatsPreset.custom ? tr('Pick the days') : preset.label,
              excludeSemantics: true,
              onTap: () => onChosen(preset),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: ShapeDecoration(
                  color: preset == chosen ? colors.tertiary : colors.tertiary.withValues(alpha: 0),
                  shape: const StadiumBorder(),
                ),
                child: InkWell(
                  onTap: () => onChosen(preset),
                  customBorder: const StadiumBorder(),
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          if (preset == StatsPreset.custom) ...[
                            if (locked)
                              const ProBadge(small: true)
                            else
                              Icon(
                                Icons.edit_calendar_outlined,
                                size: 17,
                                color: preset == chosen ? colors.onTertiary : colors.primary,
                              ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            preset.label,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: preset == chosen
                                  ? colors.onTertiary
                                  : preset == StatsPreset.custom
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              fontWeight: preset == chosen ? FontWeight.w800 : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Sheets extends ConsumerWidget {
  const _Sheets({required this.range, required this.stats, required this.onShare});

  final StatsRange range;
  final Stats stats;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hobby = ref.watch(hobbyProvider);
    final colors = Theme.of(context).colorScheme;
    final empty = _empty(stats);
    final digital = ref.watch(journalSumProvider(range)).value;
    return DottedPage(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: readable(
          context,
          EdgeInsets.fromLTRB(20, 4, 20, 40 + MediaQuery.paddingOf(context).bottom),
          max: 560,
        ),
        children: [
          Text(
            daysOf(context, stats),
            textAlign: TextAlign.center,
            style: AppTheme.handwritten(fontSize: 23, color: colors.onSurface),
          ),
          const SizedBox(height: 22),
          if (range.preset == StatsPreset.all && !empty)
            if (yearToRecap(ref.watch(todayProvider)) != null)
              const Padding(padding: EdgeInsets.only(bottom: 34), child: YearBanner()),
          if (empty && digital != null)
            _Digital(digital)
          else if (empty)
            Column(
              children: [
                SizedBox(height: 24),
                QuietMessage(
                  title: tr('Nothing in these days'),
                  body: tr('Make something, or pick other days.'),
                ),
              ],
            )
          else
            for (final sheet in [
              _Time(stats: stats),
              _Tiles(stats: stats),
              _Trend(stats: stats),
              if (stats.materials.isNotEmpty || stats.tools.isNotEmpty)
                _Favourites(
                  stats: stats,
                  labels: (materials: hobby.materialsLabel, tools: hobby.toolsLabel),
                ),
              if (digital != null) _Digital(digital, key: ValueKey(range)),
              if (stats.purchases > 0) _Money(stats: stats),
              if (stats.creationCosts.isNotEmpty) _Costs(stats: stats),
              if (stats.activeDays > 0) _Rhythm(stats: stats),
              if (stats.activeDays > 0) _Calendar(stats: stats),
              if (stats.tags.isNotEmpty) _Tags(tags: stats.tags),
              if (stats.waitingCount > 0) _Waiting(stats: stats),
              FilledButton.icon(
                onPressed: onShare,
                icon: const Icon(Icons.ios_share_rounded),
                label: Text(tr('Share my stats')),
              ),
            ])
              Padding(padding: const EdgeInsets.only(bottom: 34), child: sheet),
        ],
      ),
    );
  }
}

TextStyle? _titleStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 18);

TextStyle? _quiet(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

/// Pastel paper stays light in the dark theme too, and so does what's written on it.
class _Pastel extends StatelessWidget {
  const _Pastel({required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.onPaper(context),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: AppTheme.ink),
      child: Builder(builder: builder),
    ),
  );
}

/// More or less than in the period before; nothing for all time, or without any before.
class _Change extends StatelessWidget {
  const _Change({required this.now, required this.before});

  final double now;
  final double? before;

  @override
  Widget build(BuildContext context) {
    final before = this.before;
    if (before == null || before == 0) return const SizedBox.shrink();
    final percent = ((now - before) / before * 100).round();
    final up = now >= before;
    return Semantics(
      label: tr('{abs} percent {x} than the period before', {
        'abs': percent.abs(),
        'x': up ? tr('more') : tr('less'),
      }),
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(7, 3, 10, 3),
        decoration: const ShapeDecoration(color: Color(0x99FFFFFF), shape: StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              percent == 0
                  ? Icons.drag_handle_rounded
                  : up
                  ? Icons.arrow_upward_rounded
                  : Icons.arrow_downward_rounded,
              size: 15,
              color: AppTheme.ink,
            ),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                tr('{abs}% vs before', {'abs': percent.abs()}),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppTheme.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Time extends StatelessWidget {
  const _Time({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) => TapedSheet(
    color: AppTheme.butter,
    tape: const Color(0xFFF2937E),
    pattern: WashiPattern.stripes,
    child: _Pastel(
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Time spent'), style: _titleStyle(context)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        spentTime(stats.minutes),
                        style: Theme.of(context).textTheme.displaySmall
                            ?.copyWith(fontSize: 44, fontWeight: FontWeight.w800),
                      ),
                    ),
                    _Change(now: stats.minutes.toDouble(), before: stats.minutesBefore?.toDouble()),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Column(
                children: [
                  const Snail(width: 44),
                  Transform.translate(
                    offset: const Offset(0, -3),
                    child: SpentClock(minutes: stats.minutes),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (stats.timed == 0)
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(
                      'Go live while you make something, or write on a creation how long it took.',
                    ),
                    style: _quiet(context),
                  ),
                ),
                TextButton(onPressed: () => context.push(Routes.live), child: Text(tr('Go live'))),
              ],
            )
          else ...[
            Text(
              tr('{timed} timed {x} · the longest {spentTime}', {
                'timed': stats.timed,
                'x': stats.timed == 1 ? tr('creation') : tr('creations'),
                'spentTime': spentTime(stats.longest),
              }),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(color: AppTheme.ink),
            ),
            const SizedBox(height: 2),
            Text(tr('Measured while live, or as you wrote it down.'), style: _quiet(context)),
          ],
        ],
      ),
    ),
  );
}

/// The rest of the headlines, as stickers.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) {
    Widget tile(int index, Color color, IconData icon, int value, String label, [Widget? change]) =>
        Expanded(
          child: Transform.rotate(
            angle: const [-1.2, 1, 0.8, -0.9][index] * math.pi / 180,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              decoration: BoxDecoration(
                color: AppTheme.lit(context, color),
                borderRadius: BorderRadius.circular(18),
                boxShadow: paperShadow,
              ),
              child: _Pastel(
                builder: (context) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '$value',
                              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                fontSize: 36,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        Icon(icon, size: 26, color: AppTheme.ink),
                      ],
                    ),
                    Text(label, style: Theme.of(context).textTheme.titleSmall),
                    ?change,
                  ],
                ),
              ),
            ),
          ),
        );
    String many(int count, String one, String several) => tr(count == 1 ? one : several);
    return Column(
      spacing: 14,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              tile(
                0,
                AppTheme.peach,
                Icons.auto_stories_outlined,
                stats.creations,
                many(stats.creations, 'creation', 'creations'),
                _Change(now: stats.creations.toDouble(), before: stats.creationsBefore?.toDouble()),
              ),
              tile(
                1,
                AppTheme.sage,
                Icons.event_available_outlined,
                stats.activeDays,
                many(stats.activeDays, 'active day', 'active days'),
              ),
            ],
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              tile(
                2,
                AppTheme.lilac,
                Icons.local_fire_department_outlined,
                stats.bestStreak,
                many(stats.bestStreak, 'week in a row', 'weeks in a row'),
              ),
              tile(
                3,
                AppTheme.rose,
                Icons.favorite_border_rounded,
                stats.likes,
                many(stats.likes, 'like received', 'likes received'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _Measure {
  time('Time', Color(0xFFD9730D)),
  money('Money', Color(0xFF4F8A4B)),
  creations('Paper journal', Color(0xFF7C68C8));

  const _Measure(this._label, this.color);

  final String _label;
  String get label => tr(_label);
  final Color color;
}

/// Two or three words side by side, one of them chosen.
class _Switch<T> extends StatelessWidget {
  const _Switch({required this.options, required this.chosen, required this.onChosen});

  final List<(T, String)> options;
  final T chosen;
  final ValueChanged<T> onChosen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          for (final (value, label) in options)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Semantics(
                selected: value == chosen,
                child: TextButton(
                  onPressed: () => onChosen(value),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    minimumSize: const Size(48, 38),
                    shape: const StadiumBorder(),
                    backgroundColor: value == chosen ? colors.onSurface : Colors.transparent,
                    foregroundColor: value == chosen ? colors.surface : colors.onSurfaceVariant,
                  ),
                  child: Text(label),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Trend extends StatefulWidget {
  const _Trend({required this.stats});

  final Stats stats;

  @override
  State<_Trend> createState() => _TrendState();
}

class _TrendState extends State<_Trend> {
  late _Measure _measure = widget.stats.minutes > 0
      ? _Measure.time
      : widget.stats.creations > 0
      ? _Measure.creations
      : _Measure.money;

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final buckets = stats.buckets;
    final (:names, :ticks) = bucketNames(context, stats);
    return TapedSheet(
      tape: const Color(0xFF8DB36B),
      pattern: WashiPattern.gingham,
      tapeAt: Alignment.topRight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: _Switch<_Measure>(
              options: [for (final measure in _Measure.values) (measure, measure.label)],
              chosen: _measure,
              onChosen: (measure) => setState(() => _measure = measure),
            ),
          ),
          const SizedBox(height: 14),
          ColumnChart(
            values: [
              for (final bucket in buckets)
                switch (_measure) {
                  _Measure.time => bucket.minutes.toDouble(),
                  _Measure.money => double.tryParse(bucket.spent) ?? 0,
                  _Measure.creations => bucket.creations.toDouble(),
                },
            ],
            names: names,
            ticks: ticks,
            color: _measure.color.of(context),
            tell: (index) => switch (_measure) {
              _Measure.time => spentTime(buckets[index].minutes),
              _Measure.money => money(stats, buckets[index].spent),
              _Measure.creations =>
                '${buckets[index].creations} '
                    '${buckets[index].creations == 1 ? tr('creation') : tr('creations')}',
            },
          ),
        ],
      ),
    );
  }
}

/// The three used most on a podium, the next ones under it.
class _Favourites extends StatefulWidget {
  const _Favourites({required this.stats, required this.labels});

  final Stats stats;
  final ({String materials, String tools}) labels;

  @override
  State<_Favourites> createState() => _FavouritesState();
}

class _FavouritesState extends State<_Favourites> {
  late bool _tools = widget.stats.materials.isEmpty;

  @override
  Widget build(BuildContext context) {
    final top = _tools ? widget.stats.tools : widget.stats.materials;
    return TapedSheet(
      color: AppTheme.lilac,
      tape: const Color(0xFFF5B63F),
      pattern: WashiPattern.dots,
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 14),
      child: _Pastel(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Used the most'), style: _titleStyle(context)),
            const SizedBox(height: 8),
            _Switch<bool>(
              options: [(false, widget.labels.materials), (true, widget.labels.tools)],
              chosen: _tools,
              onChosen: (tools) => setState(() => _tools = tools),
            ),
            const SizedBox(height: 18),
            if (top.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(tr('None used in these days.'), style: _quiet(context)),
              )
            else ...[
              Podium(top: top, onTap: (item) => context.push(Routes.item(item.id))),
              for (final (index, favourite) in top.skip(3).indexed)
                InkWell(
                  onTap: () => context.push(Routes.item(favourite.item.id)),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 26,
                          child: Text('${index + 4}', style: _titleStyle(context)),
                        ),
                        SizedBox.square(
                          dimension: 42,
                          child: ItemThumb(
                            photoUrl: favourite.item.thumbnail,
                            kind: favourite.item.kind,
                            iconSize: 20,
                            radius: 10,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            favourite.item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('${favourite.creations}×', style: _titleStyle(context)),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Text(tr('× = creations it was used in'), style: _quiet(context)),
            ],
          ],
        ),
      ),
    );
  }
}

/// The first three, the first in the middle and the highest.
class Podium extends StatelessWidget {
  const Podium({required this.top, this.onTap, super.key});

  final List<Favourite> top;
  final ValueChanged<ItemRef>? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget step(int place) {
      final favourite = top.elementAtOrNull(place);
      if (favourite == null) return const Expanded(child: SizedBox());
      final photo = place == 0 ? 84.0 : 66.0;
      return Expanded(
        child: Semantics(
          button: onTap != null,
          label: tr('Number {x}: {name}, used in {creations} creations', {
            'x': place + 1,
            'name': favourite.item.name,
            'creations': favourite.creations,
          }),
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap == null ? null : () => onTap!(favourite.item),
            child: Column(
              children: [
                if (place == 0) const Snail(width: 40),
                Transform.rotate(
                  angle: const [-2, 4, -5][place] * math.pi / 180,
                  child: Container(
                    width: photo,
                    height: photo * 1.16,
                    padding: const EdgeInsets.fromLTRB(5, 5, 5, 12),
                    decoration: const BoxDecoration(color: AppTheme.print, boxShadow: paperShadow),
                    child: ItemThumb(
                      photoUrl: favourite.item.thumbnail,
                      kind: favourite.item.kind,
                      radius: 2,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: Text(
                    favourite.item.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelMedium?.copyWith(
                      color: AppTheme.ink,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  height: const [74.0, 54.0, 40.0][place],
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const [
                      Color(0xFFFFC95C),
                      Color(0xFFFFF3D6),
                      Color(0xFFF6D6CB),
                    ][place].of(context),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                  ),
                  child: FittedBox(
                    child: Text(
                      '${favourite.creations}×',
                      style: text.titleLarge?.copyWith(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 6,
      children: [step(1), step(0), step(2)],
    );
  }
}

/// Everything bought in the period, on one long receipt.
class _Money extends StatefulWidget {
  const _Money({required this.stats});

  final Stats stats;

  @override
  State<_Money> createState() => _MoneyState();
}

class _MoneyState extends State<_Money> {
  static const _few = 4;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stats = widget.stats;
    Widget line(String left, String right, [TextStyle? style]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(left, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(right, style: style),
            ),
          ),
        ],
      ),
    );
    final before = double.tryParse(stats.spentBefore ?? '');
    return ReceiptPaper(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Money spent'), textAlign: TextAlign.center, style: _titleStyle(context)),
          Text(
            '${stats.purchases} ${stats.purchases == 1 ? tr('purchase') : tr('purchases')}',
            textAlign: TextAlign.center,
            style: _quiet(context),
          ),
          if (stats.shops.isNotEmpty) ...[
            const SizedBox(height: 14),
            const DashedRule(),
            const SizedBox(height: 10),
          ],
          for (final shop in _all ? stats.shops : stats.shops.take(_few))
            line(
              shop.place.isEmpty ? tr('No shop written down') : shop.place,
              money(stats, shop.total),
              theme.textTheme.bodyMedium,
            ),
          if (stats.shops.length > _few)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => setState(() => _all = !_all),
                child: Text(
                  _all
                      ? tr('Show fewer')
                      : stats.shops.length == _few + 1
                      ? tr('1 more shop')
                      : tr('{x} more shops', {'x': stats.shops.length - _few}),
                ),
              ),
            ),
          const SizedBox(height: 10),
          const DashedRule(),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(tr('Total'), style: _titleStyle(context)),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    money(stats, stats.spent),
                    style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
          for (final other in stats.spentOther)
            line(tr('and'), formatPrice(other.total, other.currency), theme.textTheme.titleSmall),
          if (before != null && before > 0)
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                margin: const EdgeInsets.only(top: 6),
                decoration: ShapeDecoration(
                  color: AppTheme.sage.of(context),
                  shape: const StadiumBorder(),
                ),
                child: Transform.translate(
                  offset: const Offset(0, -4),
                  child: _Change(now: double.tryParse(stats.spent) ?? 0, before: before),
                ),
              ),
            ),
          if (stats.costPerCreation case final cost?) ...[
            const SizedBox(height: 14),
            Text(
              tr('about {money} of materials in each creation', {
                'money': money(stats, _whole(cost)),
              }),
              textAlign: TextAlign.center,
              style: AppTheme.handwritten(fontSize: 22, color: theme.colorScheme.onSurface),
            ),
          ],
        ],
      ),
    );
  }
}

/// The creations that cost the most, each with the worth of what went into it.
class _Costs extends StatefulWidget {
  const _Costs({required this.stats});

  final Stats stats;

  @override
  State<_Costs> createState() => _CostsState();
}

class _CostsState extends State<_Costs> {
  static const _few = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final costs = stats.creationCosts;
    final most = double.tryParse(costs.first.cost) ?? 0;
    return TapedSheet(
      color: AppTheme.peach,
      tape: const Color(0xFF6FAFB8),
      pattern: WashiPattern.dots,
      tapeAt: Alignment.topRight,
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 14),
      child: _Pastel(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('What each creation cost'), style: _titleStyle(context)),
            Text(tr('Its materials, at what you paid for them.'), style: _quiet(context)),
            const SizedBox(height: 10),
            for (final row in _all ? costs : costs.take(_few))
              InkWell(
                onTap: () => context.push(Routes.item(row.item.id)),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 46,
                        child: ItemThumb(
                          photoUrl: row.item.thumbnail,
                          kind: row.item.kind,
                          iconSize: 20,
                          radius: 10,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 7,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    row.item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.titleSmall,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 120),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      money(stats, _whole(row.cost)),
                                      style: Theme.of(context).textTheme.titleSmall
                                          ?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            ExcludeSemantics(
                              child: LinearProgressIndicator(
                                value: most == 0 ? 0 : (double.tryParse(row.cost) ?? 0) / most,
                                minHeight: 7,
                                borderRadius: BorderRadius.circular(4),
                                color: AppTheme.orange.of(context),
                                backgroundColor: const Color(0x99FFFFFF),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (costs.length > _few)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(_all ? tr('Show fewer') : tr('{x} more', {'x': costs.length - _few})),
                ),
              )
            else
              const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

/// An amount worked out from others doesn't need its cents once it's in the hundreds.
String _whole(String cost) {
  final value = double.tryParse(cost) ?? 0;
  return value < 100 ? cost : value.round().toString();
}

/// Which days and hours they're at it.
class _Rhythm extends StatelessWidget {
  const _Rhythm({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) {
    final rhythm = rhythmOf(stats);
    if (rhythm == null) return const SizedBox.shrink();
    return TapedSheet(
      tape: const Color(0xFFA08BE0),
      pattern: WashiPattern.hearts,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppTheme.butter.of(context),
                  shape: BoxShape.circle,
                ),
                child: Icon(rhythm.icon, color: AppTheme.ink),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rhythm.name,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      rhythm.when,
                      style: AppTheme.handwritten(
                        fontSize: 22,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _Bars(
            values: stats.weekdays,
            names: [for (var day = 0; day < 7; day++) shortWeekday(day)],
            one: tr('day'),
          ),
          const SizedBox(height: 20),
          _Bars(
            values: stats.hours,
            names: [
              for (var hour = 0; hour < 24; hour++)
                hour % 6 == 0
                    ? MaterialLocalizations.of(context).formatTimeOfDay(
                        TimeOfDay(hour: hour, minute: 0),
                        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                      )
                    : '',
            ],
            one: tr('hour'),
          ),
        ],
      ),
    );
  }
}

/// Small columns, only the highest in full colour and with its number.
class _Bars extends StatelessWidget {
  const _Bars({required this.values, required this.names, required this.one});

  final List<int> values;
  final List<String> names;
  final String one;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final most = values.fold(1, math.max);
    final top = values.indexOf(most);
    final label = theme.textTheme.labelSmall?.copyWith(
      fontSize: 12,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Semantics(
      label: values.length == 7
          ? [for (final (i, value) in values.indexed) '${weekdayNames[i]} $value'].join(', ')
          : tr('Busiest around {top}:00', {'top': top}),
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (index, value) in values.indexed)
            Expanded(
              child: Column(
                children: [
                  SizedBox(
                    height: 18,
                    child: index == top && values.length < 24
                        ? Text('$value', style: label?.copyWith(fontWeight: FontWeight.w800))
                        : null,
                  ),
                  Container(
                    height: value == 0 ? 3 : 4 + 52 * value / most,
                    width: values.length < 24 ? 22 : null,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: value == 0
                          ? theme.colorScheme.outline
                          : AppTheme.orange.of(context).withValues(alpha: index == top ? 1 : 0.45),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    ),
                  ),
                  const SizedBox(height: 5),
                  SizedBox(
                    height: 17,
                    child: OverflowBox(
                      maxWidth: 60,
                      alignment: values.length < 24 ? Alignment.center : Alignment.centerLeft,
                      child: Text(names[index], textScaler: TextScaler.noScaling, style: label),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Calendar extends StatelessWidget {
  const _Calendar({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) => TapedSheet(
    tape: const Color(0xFFF5B63F),
    pattern: WashiPattern.zigzag,
    tapeAt: Alignment.topRight,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Day by day'), style: _titleStyle(context)),
        const SizedBox(height: 10),
        StampCalendar(key: ValueKey((stats.start, stats.end)), stats: stats),
      ],
    ),
  );
}

/// Hashtags on tape, the longer the more they were used.
class _Tags extends StatelessWidget {
  const _Tags({required this.tags});

  final List<TagCount> tags;

  @override
  Widget build(BuildContext context) {
    const tapes = [AppTheme.butter, AppTheme.rose, AppTheme.sage, AppTheme.lilac, AppTheme.peach];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Favourite themes'), style: _titleStyle(context)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 12,
          children: [
            for (final (index, tag) in tags.indexed)
              Transform.rotate(
                angle: const [-1.5, 1.2, 0.6, -0.8][index % 4] * math.pi / 180,
                child: WashiLabel(
                  '#${tag.name}  ${tag.count}',
                  color: tapes[index % tapes.length],
                  pattern: WashiPattern.values[index % WashiPattern.values.length],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Bought, and never used so far.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) => TapedSheet(
    color: AppTheme.sage,
    tape: const Color(0xFFE5766F),
    pattern: WashiPattern.stripes,
    child: _Pastel(
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('{waitingCount} never used yet', {'waitingCount': stats.waitingCount}),
            style: _titleStyle(context),
          ),
          Text(
            tr('maybe on the next page?'),
            style: AppTheme.handwritten(fontSize: 21, color: AppTheme.ink),
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 10,
            children: [
              for (final item in stats.waiting)
                Semantics(
                  button: true,
                  label: item.name,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => context.push(Routes.item(item.id)),
                    child: SizedBox.square(
                      dimension: 50,
                      child: ItemThumb(photoUrl: item.thumbnail, kind: item.kind, iconSize: 22),
                    ),
                  ),
                ),
              if (stats.waitingCount > stats.waiting.length)
                Text('+${stats.waitingCount - stats.waiting.length}', style: _titleStyle(context)),
            ],
          ),
        ],
      ),
    ),
  );
}
