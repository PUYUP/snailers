import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_errors.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import '../../ui/washi.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import 'book_choice.dart';
import 'book_pages.dart';
import 'look_inside_page.dart';

/// A book of a month or a year: which one, the colour of its cover and what goes in it.
class BookPage extends ConsumerStatefulWidget {
  const BookPage({super.key});

  @override
  ConsumerState<BookPage> createState() => _BookPageState();
}

class _BookPageState extends ConsumerState<BookPage> {
  /// Null until they pick one: the last month with something in it.
  BookSpan? _picked;

  /// The month offered beside its whole year.
  BookSpan? _month;

  void _pick(BookSpan span) => setState(() {
    _picked = span;
    if (span.month != null) _month = span;
  });

  Future<void> _pickAnother(BookSpan now) async {
    final span = await showModalBottomSheet<BookSpan>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _MonthSheet(now: now),
    );
    if (span != null && mounted) _pick(span);
  }

  @override
  Widget build(BuildContext context) {
    final latest = ref.watch(latestMonthProvider);
    final span = _picked ?? latest.value;
    return Scaffold(
      appBar: itemBar(context, title: 'Journal book'),
      body: DottedPage(
        child: span == null
            ? latest.hasError
                  ? _Failed(
                      error: latest.error!,
                      onAgain: () => ref.invalidate(latestMonthProvider),
                    )
                  : const _Waiting()
            : _choosing(context, span),
      ),
    );
  }

  Widget _choosing(BuildContext context, BookSpan span) {
    final read = ref.watch(bookProvider(span));
    final choices = ref.watch(bookChoicesProvider);
    final all = read.value ?? const <BookCreation>[];
    final maker = ref.watch(myProfileProvider).value?.name ?? '';
    final creations = [
      for (final creation in all)
        if (choices.private || !creation.private) creation,
    ];
    void change(BookChoices choices) => ref.read(bookChoicesProvider.notifier).change(choices);
    final theme = Theme.of(context);
    final month = span.month != null ? span : _month ?? _lastOf(span.year);
    final year = span.month == null;
    final failed = read.hasError && !read.isLoading;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: readable(context, const EdgeInsets.fromLTRB(20, 8, 20, 24), max: 480),
            children: [
              Center(
                child: ClosedBook(
                  width: 252,
                  leaf: bookCover(span: span, creations: creations, choices: choices, maker: maker),
                ),
              ),
              const SizedBox(height: 28),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                children: [
                  for (final cover in BookCover.values)
                    _Swatch(
                      cover: cover,
                      chosen: cover == choices.cover,
                      onTap: () => change(choices.copyWith(cover: cover)),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (month != null)
                    ChoiceChip(
                      label: Text(monthNames[month.month! - 1]),
                      showCheckmark: false,
                      selected: !year,
                      onSelected: (_) => _pick(month),
                    ),
                  ChoiceChip(
                    label: Text('All of ${span.year}'),
                    showCheckmark: false,
                    selected: year,
                    onSelected: (_) => _pick((year: span.year, month: null)),
                  ),
                  IconButton(
                    tooltip: 'Pick another month or year',
                    style: IconButton.styleFrom(
                      backgroundColor: theme.colorScheme.surfaceContainerLow,
                      fixedSize: const Size.square(44),
                    ),
                    icon: const Icon(Icons.calendar_today_outlined, size: 20),
                    onPressed: () => _pickAnother(span),
                  ),
                ],
              ),
              const SizedBox(height: 30),
              TapedSheet(
                tape: const Color(0xFF8DB36B),
                pattern: WashiPattern.gingham,
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
                child: Column(
                  children: [
                    for (final (index, (words, on, turn)) in [
                      (
                        'Stories and captions',
                        choices.stories,
                        (bool on) => choices.copyWith(stories: on),
                      ),
                      (
                        'What I used',
                        choices.madeWith,
                        (bool on) => choices.copyWith(madeWith: on),
                      ),
                      if (all.any((one) => one.madeLive))
                        (
                          'How live ones came together',
                          choices.live,
                          (bool on) => choices.copyWith(live: on),
                        ),
                      (
                        year ? 'My year in numbers' : 'My month in numbers',
                        choices.numbers,
                        (bool on) => choices.copyWith(numbers: on),
                      ),
                      if (all.any((one) => one.private))
                        (
                          'Private creations',
                          choices.private,
                          (bool on) => choices.copyWith(private: on),
                        ),
                    ].indexed) ...[
                      if (index > 0) const DashedRule(),
                      _Turn(words: words, on: on, onChanged: (on) => change(turn(on))),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Prices and shops are never printed.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: readable(context, const EdgeInsets.fromLTRB(20, 10, 20, 16), max: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (failed || (read.hasValue && creations.isEmpty))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      failed
                          ? describeApiError(read.error!)
                          : all.isEmpty
                          ? 'Nothing finished in ${span.days}. Pick another one.'
                          : 'All of ${span.days} is private.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                if (failed)
                  FilledButton(
                    onPressed: () => ref.invalidate(bookProvider(span)),
                    child: const Text('Try again'),
                  )
                else
                  FilledButton(
                    onPressed: creations.isEmpty
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => LookInsidePage(
                                span: span,
                                creations: creations,
                                choices: choices,
                                maker: maker,
                              ),
                            ),
                          ),
                    child: Text(read.isLoading ? 'Gathering your pages…' : 'Look inside'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Which month to offer beside a year that was picked: its last with something in it.
  BookSpan? _lastOf(int year) {
    final months = ref.watch(madeInMonthsProvider(year)).value;
    final last = months?.lastIndexWhere((count) => count > 0) ?? -1;
    return last < 0 ? null : (year: year, month: last + 1);
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => const Center(
    child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
  );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.error, required this.onAgain});

  final Object error;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(describeApiError(error), textAlign: TextAlign.center),
          OutlinedButton(onPressed: onAgain, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

/// A book lying there, its pages below the cover.
class ClosedBook extends StatelessWidget {
  const ClosedBook({required this.leaf, required this.width, super.key});

  final BookLeaf leaf;
  final double width;

  static const _corners = BorderRadius.horizontal(
    left: Radius.circular(4),
    right: Radius.circular(10),
  );

  @override
  Widget build(BuildContext context) {
    final height = width * bookPageSize.height / bookPageSize.width;
    return ExcludeSemantics(
      child: SizedBox(
        width: width + 14,
        height: height + 14,
        child: Transform.rotate(
          angle: 0.022,
          child: Stack(
            children: [
              Positioned(
                left: 5,
                top: 5,
                right: 2,
                bottom: 4,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    borderRadius: _corners,
                    boxShadow: [
                      BoxShadow(color: Color(0x33251509), blurRadius: 26, offset: Offset(0, 12)),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: _corners,
                    child: const CustomPaint(painter: _EdgesPainter()),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                width: width,
                height: height,
                child: ClipRRect(
                  borderRadius: _corners,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FittedBox(child: BookPageView(leaf)),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 14,
                          height: double.infinity,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0x2E2B211B), Color(0x0A2B211B), Color(0x242B211B)],
                                stops: [0, 0.8, 1],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EdgesPainter extends CustomPainter {
  const _EdgesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
    final line = Paint()..color = const Color(0xFFE5DBCB);
    for (var x = 2.0; x < size.width; x += 3) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), line);
    }
  }

  @override
  bool shouldRepaint(_EdgesPainter old) => false;
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.cover, required this.chosen, required this.onTap});

  final BookCover cover;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      label: '${cover.label} cover',
      child: InkResponse(
        onTap: onTap,
        radius: 28,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 50,
          height: 50,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: chosen ? colors.onSurface : Colors.transparent, width: 3),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: cover.color,
              shape: BoxShape.circle,
              boxShadow: const [
                BoxShadow(color: Color(0x294A301C), blurRadius: 8, offset: Offset(0, 3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn({required this.words, required this.on, required this.onChanged});

  final String words;
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        words,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      value: on,
      onChanged: onChanged,
    ),
  );
}

/// Any month with something in it, or a whole year.
class _MonthSheet extends ConsumerStatefulWidget {
  const _MonthSheet({required this.now});

  final BookSpan now;

  @override
  ConsumerState<_MonthSheet> createState() => _MonthSheetState();
}

class _MonthSheetState extends ConsumerState<_MonthSheet> {
  late int _year = widget.now.year;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final months = ref.watch(madeInMonthsProvider(_year)).value;
    final thisYear = ref.watch(bookClockProvider)().year;
    final all = months?.fold(0, (sum, count) => sum + count) ?? 0;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Year before',
                      onPressed: _year > 1970 ? () => setState(() => _year--) : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Text(
                        '$_year',
                        textAlign: TextAlign.center,
                        style: AppTheme.handwriting.copyWith(
                          fontSize: 34,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Year after',
                      onPressed: _year < thisYear ? () => setState(() => _year++) : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (var row = 0; row < 4; row++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      spacing: 8,
                      children: [
                        for (var month = row * 3 + 1; month <= row * 3 + 3; month++)
                          Expanded(
                            child: _MonthButton(
                              month: month,
                              count: months?[month - 1] ?? 0,
                              chosen: widget.now == (year: _year, month: month),
                              onTap: () =>
                                  Navigator.of(context).pop<BookSpan>((year: _year, month: month)),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: all == 0
                      ? null
                      : () => Navigator.of(context).pop<BookSpan>((year: _year, month: null)),
                  child: Text('All of $_year'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthButton extends StatelessWidget {
  const _MonthButton({
    required this.month,
    required this.count,
    required this.chosen,
    required this.onTap,
  });

  final int month;
  final int count;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final any = count > 0;
    final ink = chosen ? colors.onTertiary : colors.onSurface.withValues(alpha: any ? 1 : 0.38);
    return Semantics(
      button: true,
      enabled: any,
      selected: chosen,
      label: '${monthNames[month - 1]}, ${count == 1 ? '1 creation' : '$count creations'}',
      excludeSemantics: true,
      child: Material(
        color: chosen
            ? colors.tertiary
            : any
            ? colors.surfaceContainerHighest
            : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: any ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Column(
              children: [
                Text(
                  monthNames[month - 1].substring(0, 3),
                  style: TextStyle(fontWeight: FontWeight.w800, color: ink),
                ),
                Text(any ? '$count' : '–', style: TextStyle(fontSize: 13, color: ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The way to the book.
class BookBanner extends StatelessWidget {
  const BookBanner({this.padding = const EdgeInsets.fromLTRB(24, 14, 24, 4), super.key});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: readable(context, padding, max: 560),
    child: TapedPaper(
      color: AppTheme.sage,
      print: PaperPrint.dots,
      tape: const Color(0xFF8DB36B),
      pattern: WashiPattern.gingham,
      tapeAt: const Alignment(-0.75, 0),
      tilt: 0.5,
      label: 'Make a journal book',
      onTap: () => context.push(Routes.book),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 17, 18, 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Journal book',
                    style: AppTheme.handwriting.copyWith(
                      fontSize: 27,
                      height: 1.05,
                      color: AppTheme.ink,
                    ),
                  ),
                  Text(
                    'A month or a year, ready to print',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.ink),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const _TinyBook(),
          ],
        ),
      ),
    ),
  );
}

class _TinyBook extends StatelessWidget {
  const _TinyBook();

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: 6 * math.pi / 180,
    child: DecoratedBox(
      decoration: const BoxDecoration(boxShadow: paperShadow),
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(3),
          right: Radius.circular(6),
        ),
        child: SizedBox(
          width: 40,
          height: 54,
          child: ColoredBox(
            color: const Color(0xFFF2937E).of(context),
            child: const Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 5,
                  child: ColoredBox(color: Color(0x332B211B)),
                ),
                Positioned(
                  left: 11,
                  right: 6,
                  top: 10,
                  height: 17,
                  child: ColoredBox(color: AppTheme.print),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
