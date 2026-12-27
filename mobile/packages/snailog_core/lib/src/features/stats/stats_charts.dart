import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import 'stats_words.dart';
import '../../i18n/tr.dart';

/// Columns that grow from the baseline; the one under the finger tells its value above.
class ColumnChart extends StatefulWidget {
  const ColumnChart({
    required this.values,
    required this.names,
    required this.ticks,
    required this.tell,
    required this.color,
    this.height = 150,
    this.badges,
    super.key,
  });

  final List<double> values;

  /// Short names stuck beside the value, "Dec 2026", in place of the line under it.
  final List<String>? badges;

  /// What each column is: "December 2026".
  final List<String> names;

  /// Short, under the columns; those that don't fit are left out.
  final List<String> ticks;
  final String Function(int index) tell;
  final Color color;
  final double height;

  @override
  State<ColumnChart> createState() => _ColumnChartState();
}

class _ColumnChartState extends State<ColumnChart> {
  int? _picked;

  @override
  void didUpdateWidget(ColumnChart old) {
    super.didUpdateWidget(old);
    if (old.values.length != widget.values.length) _picked = null;
  }

  int get _highest => widget.values.indexed.reduce((a, b) => b.$2 > a.$2 ? b : a).$1;

  void _pick(double x, double width) {
    final index = (x / width * widget.values.length).floor().clamp(0, widget.values.length - 1);
    if (index == _picked) return;
    HapticFeedback.selectionClick();
    setState(() => _picked = index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final values = widget.values;
    final most = values.fold(0.0, math.max);
    final shown = _picked ?? _highest;
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Text(
                      widget.tell(shown),
                      style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (widget.badges case final badges?)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                        child: _Badge(badges[shown], says: widget.names[shown]),
                      ),
                  ],
                ),
              ),
              if (widget.badges == null)
                Text(
                  _picked == null && most > 0
                      ? tr('{x}, the most', {'x': widget.names[shown]})
                      : widget.names[shown],
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            final band = box.maxWidth / values.length;
            final every = math.max(1, (34 / band).ceil());
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _pick(details.localPosition.dx, box.maxWidth),
              onHorizontalDragUpdate: (details) => _pick(details.localPosition.dx, box.maxWidth),
              child: MouseRegion(
                onHover: (event) => _pick(event.localPosition.dx, box.maxWidth),
                child: Column(
                  children: [
                    Container(
                      height: widget.height,
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: colors.outline)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final (index, value) in values.indexed)
                            Expanded(
                              child: Semantics(
                                label: '${widget.names[index]}: ${widget.tell(index)}',
                                child: Center(
                                  heightFactor: 1,
                                  child: AnimatedContainer(
                                    duration: still
                                        ? Duration.zero
                                        : Duration(
                                            milliseconds: 380 + 260 * index ~/ values.length,
                                          ),
                                    curve: Curves.easeOutCubic,
                                    width: math.min(24, math.max(2, band - 4)),
                                    height: value <= 0
                                        ? 0
                                        : math.max(4, (widget.height - 4) * value / most),
                                    decoration: BoxDecoration(
                                      color: widget.color.withValues(
                                        alpha: index == shown ? 1 : 0.42,
                                      ),
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(5),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    ExcludeSemantics(
                      child: SizedBox(
                        height: 18,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            for (var i = 0; i < values.length; i += every)
                              Positioned(
                                left: band * (i + 0.5) - 24,
                                width: 48,
                                child: Text(
                                  widget.ticks[i],
                                  textAlign: TextAlign.center,
                                  textScaler: TextScaler.noScaling,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                    fontWeight: i == shown ? FontWeight.w800 : null,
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
            );
          },
        ),
      ],
    );
  }
}

/// A sticker put on a little crooked.
class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.says});

  final String text;
  final String says;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: -0.07,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.butter.of(context),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        text,
        semanticsLabel: says,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w800),
      ),
    ),
  );
}

/// A square per day, darker the more was done on it, the newest week at the right edge.
class StampCalendar extends StatefulWidget {
  const StampCalendar({required this.stats, super.key});

  final Stats stats;

  @override
  State<StampCalendar> createState() => _StampCalendarState();
}

class _StampCalendarState extends State<StampCalendar> {
  static const _cell = 17.0;
  static const _step = _cell + 4;

  /// One hue, the most the furthest from the paper: dark on light, bright on dark.
  static const _onLight = [
    Color(0xFFFFDF9E),
    Color(0xFFF9B94F),
    Color(0xFFE88A1A),
    Color(0xFFB45F0A),
  ];
  static const _onDark = [
    Color(0xFF7A4712),
    Color(0xFFB86A17),
    Color(0xFFF09A2B),
    Color(0xFFFFD98C),
  ];

  DateTime? _picked;

  static DateTime _date(DateTime day, int plus) =>
      DateTime.utc(day.year, day.month, day.day + plus);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final words = MaterialLocalizations.of(context);
    final counts = {for (final day in widget.stats.days) day.date: day.count};
    int on(DateTime day) => counts[day.toIso8601String().substring(0, 10)] ?? 0;
    final most = counts.values.fold(1, math.max);
    final steps = [
      for (final step in theme.brightness == Brightness.dark ? _onDark : _onLight) step.of(context),
    ];
    Color colorOf(int count) => count == 0
        ? colors.outline.withValues(alpha: 0.45)
        : steps[math.min(3, ((count / most) * 4).ceil() - 1)];

    final start = DateTime.parse('${widget.stats.start}T00:00:00Z');
    final end = DateTime.parse('${widget.stats.end}T00:00:00Z');
    final lastMonday = _date(end, 1 - end.weekday);
    final weeks = (lastMonday.difference(_date(start, 1 - start.weekday)).inDays ~/ 7) + 1;
    final picked = _picked;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 20 + _step * 7,
          child: LayoutBuilder(
            builder: (context, box) => ListView.builder(
              scrollDirection: Axis.horizontal,
              reverse: true,
              // A page of weeks even when the period is shorter, so it never looks broken.
              itemCount: math.max(weeks, (box.maxWidth / _step).floor()),
              itemExtent: _step,
              itemBuilder: (context, back) {
                final monday = _date(lastMonday, -7 * back);
                final newMonth = _date(monday, 6).day <= 7;
                return Column(
                  children: [
                    SizedBox(
                      height: 20,
                      child: OverflowBox(
                        maxWidth: 40,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          newMonth
                              ? words.formatShortMonthDay(_date(monday, 6)).split(' ').first
                              : '',
                          textScaler: TextScaler.noScaling,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    for (var weekday = 0; weekday < 7; weekday++)
                      if (_date(monday, weekday) case final day)
                        SizedBox(
                          height: _step,
                          child: day.isAfter(end)
                              ? null
                              : Semantics(
                                  button: true,
                                  excludeSemantics: true,
                                  label: '${words.formatFullDate(day)}: ${on(day)}',
                                  onTap: () => setState(() => _picked = day),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => setState(() => _picked = day),
                                    child: Align(
                                      alignment: Alignment.topLeft,
                                      child: Container(
                                        width: _cell,
                                        height: _cell,
                                        decoration: BoxDecoration(
                                          color: day.isBefore(start)
                                              ? colors.outline.withValues(alpha: 0.18)
                                              : colorOf(on(day)),
                                          borderRadius: BorderRadius.circular(5),
                                          border: day == picked
                                              ? Border.all(color: colors.onSurface, width: 2)
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              picked == null
                  ? tr('Tap a day')
                  : '${words.formatMediumDate(picked)}: '
                        '${switch (on(picked)) {
                          0 => tr('a day off'),
                          1 => tr('1 thing done'),
                          final count => tr('{count} things done', {'count': count}),
                        }}',
              style: AppTheme.handwriting.copyWith(fontSize: 21, color: colors.onSurface),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('less '), style: theme.textTheme.labelSmall),
                  for (final color in steps)
                    Container(
                      width: 12,
                      height: 12,
                      margin: const EdgeInsets.only(left: 3),
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(3.5),
                      ),
                    ),
                  Text(tr('  more'), style: theme.textTheme.labelSmall),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A clock whose hands run up to the time spent.
class SpentClock extends StatelessWidget {
  const SpentClock({
    required this.minutes,
    this.size = 108,
    this.duration = const Duration(milliseconds: 1400),
    super.key,
  });

  final int minutes;
  final double size;
  final Duration duration;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: minutes.toDouble()),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration,
      curve: Curves.easeOutCubic,
      builder: (_, minutes, _) => CustomPaint(
        size: Size.square(size),
        painter: _ClockPainter(minutes, AppTheme.orange.of(context)),
      ),
    ),
  );
}

class _ClockPainter extends CustomPainter {
  const _ClockPainter(this.minutes, this.color);

  final double minutes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    Offset at(double turn, double reach) =>
        center + Offset(math.sin(turn * math.pi * 2), -math.cos(turn * math.pi * 2)) * reach;
    final hour = minutes / 720;
    canvas
      ..drawCircle(center.translate(0, 4), radius - 2, Paint()..color = const Color(0x1F4A3420))
      ..drawCircle(center, radius - 2, Paint()..color = AppTheme.print)
      // The hours gone by, as a slice; whole turns start over.
      ..drawArc(
        Rect.fromCircle(center: center, radius: radius - 8),
        -math.pi / 2,
        (hour % 1) * math.pi * 2,
        true,
        Paint()..color = color.withValues(alpha: 0.25),
      )
      ..drawCircle(
        center,
        radius - 3,
        Paint()
          ..color = AppTheme.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    final line = Paint()
      ..color = AppTheme.ink
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      canvas.drawLine(
        at(i / 12, radius - (i % 3 == 0 ? 15 : 12)),
        at(i / 12, radius - 9),
        line..strokeWidth = i % 3 == 0 ? 3 : 1.8,
      );
    }
    canvas
      ..drawLine(center, at(hour, radius * 0.46), line..strokeWidth = 5)
      ..drawLine(center, at(minutes / 60, radius * 0.68), line..strokeWidth = 3.2)
      ..drawCircle(center, 5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ClockPainter old) => old.minutes != minutes || old.color != color;
}

/// Names for the columns of [stats], long and short.
({List<String> names, List<String> ticks}) bucketNames(BuildContext context, Stats stats) {
  final words = MaterialLocalizations.of(context);
  final days = [for (final bucket in stats.buckets) DateTime.parse(bucket.start)];
  String month(DateTime day) => words.formatShortMonthDay(day).split(' ').first;
  return switch (stats.bucket) {
    BucketEnumKnown(value: BucketEnumValue.year) => (
      names: [for (final day in days) '${day.year}'],
      ticks: [for (final day in days) '${day.year}'],
    ),
    BucketEnumKnown(value: BucketEnumValue.month) => (
      names: [for (final day in days) words.formatMonthYear(day)],
      ticks: [for (final day in days) month(day)],
    ),
    BucketEnumKnown(value: BucketEnumValue.week) => (
      names: [
        for (final day in days)
          tr('Week of {formatShortMonthDay}', {
            'formatShortMonthDay': words.formatShortMonthDay(day),
          }),
      ],
      ticks: [for (final day in days) '${day.day}/${day.month}'],
    ),
    _ => (
      names: [
        for (final day in days)
          '${weekdayNames[day.weekday - 1]}, ${words.formatShortMonthDay(day)}',
      ],
      ticks: [for (final day in days) '${day.day}'],
    ),
  };
}
