import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_errors.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../collection/application/collection_providers.dart';
import '../collection/presentation/collection_widgets.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/hobbies.dart';
import 'stats_charts.dart' show SpentClock;
import 'stats_page.dart' show Podium;
import 'stats_providers.dart';
import 'stats_share_page.dart' show sharePictureProvider;
import 'stats_words.dart';

/// Today, for what depends on the season.
final todayProvider = Provider.autoDispose<DateTime>((_) => DateTime.now());

/// The year to look back on: this one in December, the last one in January, else none.
int? yearToRecap(DateTime today) => switch (today.month) {
  DateTime.december => today.year,
  DateTime.january => today.year - 1,
  _ => null,
};

StatsRange _yearRange(int year) =>
    (preset: StatsPreset.custom, start: DateTime(year), end: DateTime(year, 12, 31));

/// Photos of what was finished that year, newest first.
final _yearPhotosProvider = FutureProvider.autoDispose.family<List<Item>, int>((ref, year) async {
  final query = const ItemQuery(
    kind: KindEnum.creation,
    draft: false,
  ).inModule(ref.watch(hobbyProvider).module);
  final list = await ref.watch(itemsProvider(query).future);
  return [
    for (final item in list.items)
      if (item.publishedAt?.toLocal().year == year && item.coverPhoto != null) item,
  ];
});

/// The way to the year in review, while it's the season for it.
class YearBanner extends ConsumerWidget {
  const YearBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final year = yearToRecap(ref.watch(todayProvider));
    if (year == null) return const SizedBox.shrink();
    return TapedPaper(
      color: AppTheme.rose,
      print: PaperPrint.dots,
      tape: const Color(0xFFF5B63F),
      pattern: WashiPattern.hearts,
      tapeAt: const Alignment(-0.7, 0),
      tilt: -0.7,
      label: 'Your $year in review',
      onTap: () => context.push(Routes.year(year)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 14, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your $year',
                    style: AppTheme.handwriting.copyWith(
                      fontSize: 34,
                      height: 1,
                      color: AppTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'All you made, page by page',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.ink),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Theme(data: AppTheme.onPaper(context), child: const Snail(width: 62)),
          ],
        ),
      ),
    );
  }
}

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
  final _pictures = <int, GlobalKey>{};
  final _button = GlobalKey();
  int _at = 0;
  bool _busy = false;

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

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary = _pictures[_at]!.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final box = _button.currentContext?.findRenderObject() as RenderBox?;
      await ref.read(sharePictureProvider)(
        data!.buffer.asUint8List(),
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error, trace) {
      debugPrint('Sharing failed: $error\n$trace');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text("Couldn't share the picture. Try again.")));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = ref.watch(statsProvider(_yearRange(widget.year)));
    // Only decoration: without them the pages still say everything.
    final photos = ref.watch(_yearPhotosProvider(widget.year));
    return Scaffold(
      appBar: itemBar(context, title: 'Your ${widget.year}'),
      body: switch (stats) {
        AsyncValue(:final value?) when !photos.isLoading =>
          value.creations == 0 && value.activeDays == 0
              ? Center(
                  child: QuietMessage(
                    title: 'A quiet year',
                    body:
                        'Nothing was written down in ${widget.year}. The next page is empty '
                        'and waiting.',
                  ),
                )
              : _book(context, value, photos.value ?? const []),
        AsyncValue(:final error?) => Center(
          child: QuietMessage(
            title: "Couldn't load your year",
            body: describeApiError(error),
            action: OutlinedButton(
              onPressed: () => ref.invalidate(statsProvider(_yearRange(widget.year))),
              child: const Text('Try again'),
            ),
          ),
        ),
        _ => const Center(
          child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
        ),
      },
    );
  }

  Widget _book(BuildContext context, Stats stats, List<Item> photos) {
    final hobby = ref.watch(hobbyProvider);
    final app = hobby.appName;
    final handle = ref.watch(myProfileProvider).value?.handle;
    final months = [
      for (final bucket in stats.buckets)
        if (DateTime.parse(bucket.start) case final month when month.year == widget.year)
          (month.month, bucket.creations),
    ];
    final chapters = <(Color, Color, Widget)>[
      (
        AppTheme.butter,
        const Color(0xFFF2937E),
        _Cover(year: widget.year, hobby: app.split(' ').last, photos: photos),
      ),
      if (stats.creations > 0)
        (AppTheme.peach, const Color(0xFF6FAFB8), _Made(count: stats.creations, photos: photos)),
      if (stats.minutes > 0) (AppTheme.lilac, const Color(0xFFF5B63F), _Spent(stats: stats)),
      if (stats.materials.isNotEmpty)
        (AppTheme.sage, const Color(0xFFE5766F), _Loved(stats: stats)),
      if (months.any((month) => month.$2 > 0))
        (AppTheme.rose, const Color(0xFF8E7BD8), _Months(months: months, stats: stats)),
      (AppTheme.butter, const Color(0xFF8FAE6B), _AllOfIt(year: widget.year, stats: stats)),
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
                    final (paper, tape, content) = chapters[index];
                    return Semantics(
                      label: 'Page ${index + 1} of ${chapters.length}',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        // As in stories: the left third goes back, the rest goes on.
                        onTapUp: (tap) {
                          final back = tap.localPosition.dx < box.maxWidth / 3;
                          final to = _at + (back ? -1 : 1);
                          if (to >= 0 && to <= last) _go(to);
                        },
                        child: Center(
                          child: FittedBox(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: DecoratedBox(
                                decoration: const BoxDecoration(boxShadow: paperShadow),
                                child: RepaintBoundary(
                                  key: _pictures.putIfAbsent(index, GlobalKey.new),
                                  child: _Paper(
                                    color: paper,
                                    tape: tape,
                                    signature: [app, if (handle != null) '@$handle'].join(' · '),
                                    child: content,
                                  ),
                                ),
                              ),
                            ),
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
                      key: _button,
                      onPressed: _busy ? null : _share,
                      icon: const Icon(Icons.ios_share_rounded, size: 20),
                      label: const Text('Share'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _at == last ? _go(0) : _go(_at + 1),
                      child: Text(_at == last ? 'Once more' : 'Next'),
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

/// A page of the year, always light and always the same size: what's shared is what's seen.
class _Paper extends StatelessWidget {
  const _Paper({
    required this.color,
    required this.tape,
    required this.signature,
    required this.child,
  });

  final Color color;
  final Color tape;
  final String signature;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: Theme(
      data: AppTheme.onPaper(context),
      child: Builder(
        builder: (context) => DefaultTextStyle(
          style: Theme.of(context).textTheme.titleMedium!.copyWith(color: AppTheme.ink),
          textAlign: TextAlign.center,
          child: SizedBox(
            width: 360,
            height: 640,
            child: ColoredBox(
              color: color.of(context),
              child: DottedPage(
                child: Stack(
                  children: [
                    for (final (corner, pattern) in const [
                      (Alignment.topLeft, WashiPattern.stripes),
                      (Alignment.bottomRight, WashiPattern.hearts),
                    ])
                      Align(
                        alignment: corner,
                        child: Transform.translate(
                          offset: corner == Alignment.topLeft
                              ? const Offset(-18, 14)
                              : const Offset(18, -16),
                          child: Transform.rotate(
                            angle: -0.5,
                            child: WashiTape(color: tape, pattern: pattern),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 40, 26, 22),
                      child: Column(
                        children: [
                          Expanded(
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: SizedBox(width: 308, child: child),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            signature,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w800),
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
    ),
  );
}

Widget _written(String text, {double size = 40}) => Text(
  text,
  style: AppTheme.handwriting.copyWith(fontSize: size, height: 1, color: AppTheme.ink),
);

Widget _large(String text, {double size = 96}) => FittedBox(
  fit: BoxFit.scaleDown,
  child: Text(
    text,
    style: TextStyle(
      fontSize: size,
      height: 1.05,
      fontWeight: FontWeight.w800,
      color: AppTheme.ink,
    ),
  ),
);

/// Small photo prints lying across each other.
class _Prints extends StatelessWidget {
  const _Prints({required this.photos, required this.size});

  final List<Item> photos;
  final double size;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 6,
    runSpacing: 8,
    children: [
      for (final (index, item) in photos.indexed)
        Transform.rotate(
          angle: const [-5, 3, -2, 6, -4, 2][index % 6] * math.pi / 180,
          child: Container(
            width: size,
            height: size * 1.14,
            padding: const EdgeInsets.fromLTRB(5, 5, 5, 13),
            decoration: const BoxDecoration(color: AppTheme.print, boxShadow: paperShadow),
            child: ItemThumb(photoUrl: item.coverPhoto, kind: item.kind, radius: 2),
          ),
        ),
    ],
  );
}

class _Cover extends StatelessWidget {
  const _Cover({required this.year, required this.hobby, required this.photos});

  final int year;
  final String hobby;
  final List<Item> photos;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _written('My $hobby year'),
      _large('$year', size: 120),
      const SizedBox(height: 18),
      if (photos.isNotEmpty) _Prints(photos: photos.take(3).toList(), size: 92),
      const SizedBox(height: 30),
      const Snail(width: 96),
    ],
  );
}

class _Made extends StatelessWidget {
  const _Made({required this.count, required this.photos});

  final int count;
  final List<Item> photos;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _written('I made'),
      _large('$count'),
      Text(count == 1 ? 'thing, start to finish' : 'things, start to finish'),
      const SizedBox(height: 26),
      if (photos.isNotEmpty) _Prints(photos: photos.take(6).toList(), size: 94),
    ],
  );
}

class _Spent extends StatelessWidget {
  const _Spent({required this.stats});

  final Stats stats;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _written('and took my time'),
      const SizedBox(height: 26),
      SpentClock(minutes: stats.minutes, size: 168),
      const SizedBox(height: 22),
      _large(spentTime(stats.minutes), size: 62),
      const Text('of making'),
      if (stats.longest > 0 && stats.timed > 1) ...[
        const SizedBox(height: 20),
        _written('the longest took ${spentTime(stats.longest)}', size: 27),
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
      _written('What I kept reaching for', size: 34),
      const SizedBox(height: 30),
      Podium(top: stats.materials),
      if (stats.tools.firstOrNull case final tool?) ...[
        const SizedBox(height: 26),
        _written('and never without', size: 27),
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

  static const _names = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  @override
  Widget build(BuildContext context) {
    final counts = {for (final (month, count) in months) month: count};
    final best = months.reduce((a, b) => b.$2 > a.$2 ? b : a);
    final rhythm = rhythmOf(stats);
    return Column(
      children: [
        _written('My busiest month was'),
        const SizedBox(height: 4),
        _large(_names[best.$1 - 1], size: 62),
        Text('${best.$2} ${best.$2 == 1 ? 'creation' : 'creations'}'),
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
                        _names[month - 1][0],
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
          _written(rhythm.name, size: 34),
          Text(rhythm.when),
        ],
      ],
    );
  }
}

class _AllOfIt extends StatelessWidget {
  const _AllOfIt({required this.year, required this.stats});

  final int year;
  final Stats stats;

  @override
  Widget build(BuildContext context) {
    final facts = [
      if (stats.creations > 0)
        ('${stats.creations}', stats.creations == 1 ? 'creation' : 'creations'),
      if (stats.minutes > 0) (spentTime(stats.minutes), 'of making'),
      if (stats.activeDays > 0)
        ('${stats.activeDays}', stats.activeDays == 1 ? 'active day' : 'active days'),
      if (stats.bestStreak > 1) ('${stats.bestStreak}', 'weeks in a row'),
      if (stats.likes > 0)
        ('${stats.likes}', stats.likes == 1 ? 'like received' : 'likes received'),
      if (stats.materials.firstOrNull case final first?) ('${first.creations}×', first.item.name),
    ];
    return Column(
      children: [
        _written('That was $year', size: 46),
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
                      _large(value, size: 28),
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
        _written('slowly on to ${year + 1}', size: 32),
      ],
    );
  }
}
