import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';

/// Minutes from [start] to [at].
double minutesSince(DateTime start, DateTime at) => at.difference(start).inMilliseconds / 60000;

/// A session's moments on a horizontal ruler: a tick a minute, the clock every five, and
/// a needle in the middle marking the moment on stage. Choosing another moment slides
/// the ruler so it comes under the needle. Swiping it steps from moment to moment, so
/// ones too close together to tap can be reached too. The other moments each hang on a
/// thin dashed line, so their place in time can be read off the ruler.
class LiveTimeline extends StatefulWidget {
  const LiveTimeline({
    required this.start,
    required this.entries,
    required this.selected,
    this.onSelect,
    this.at,
    super.key,
  });

  final DateTime start;
  final List<TimelineEntry> entries;

  /// What the needle is at while it's played, in place of the moment [selected].
  final DateTime? at;

  /// The moment under the needle; null before there is any.
  final int? selected;

  /// Picking a moment; null where they only show (the maker's view).
  final ValueChanged<int>? onSelect;

  /// Minutes across the ruler's width.
  static const span = 30.0;

  /// How far to drag for each moment.
  static const swipeStep = 40.0;

  @override
  State<LiveTimeline> createState() => _LiveTimelineState();
}

class _LiveTimelineState extends State<LiveTimeline> {
  /// The swipe under way: where it started, how far it went, the moment it's at now.
  int _from = 0;
  int _at = 0;
  double _dragged = 0;

  void _swipeStart(DragStartDetails details) {
    _from = _at = widget.selected ?? 0;
    _dragged = 0;
  }

  void _swipe(DragUpdateDetails details) {
    _dragged += details.delta.dx;
    // Pulling the ruler left brings later moments under the needle.
    _pick(_from - (_dragged / LiveTimeline.swipeStep).truncate());
  }

  /// A short swipe, less than a whole step, still moves one.
  void _swipeEnd(DragEndDetails details) {
    if (_at == _from && _dragged.abs() >= 8) _pick(_from - _dragged.sign.toInt());
  }

  void _pick(int index) {
    if (widget.entries.isEmpty) return;
    final next = index.clamp(0, widget.entries.length - 1);
    if (next == _at) return;
    _at = next;
    widget.onSelect?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final ruler = ClipRect(child: _ruler(context));
    if (widget.onSelect == null) return ruler;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onHorizontalDragStart: _swipeStart,
      onHorizontalDragUpdate: _swipe,
      onHorizontalDragEnd: _swipeEnd,
      child: ruler,
    );
  }

  Widget _ruler(BuildContext context) {
    final LiveTimeline(:start, :entries, :onSelect, selected: index) = widget;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final played = widget.at;
    final anchor = played != null
        ? minutesSince(start, played)
        : index == null || entries.isEmpty
        ? minutesSince(start, DateTime.now())
        : minutesSince(start, entries[index].at);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: anchor),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, center, _) => LayoutBuilder(
        builder: (context, box) {
          final perMinute = box.maxWidth / LiveTimeline.span;
          double x(double minutes) => box.maxWidth / 2 + (minutes - center) * perMinute;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _Ticks(
                    start: start,
                    center: center,
                    perMinute: perMinute,
                    tick: colors.outline,
                    label: theme.textTheme.bodySmall!.copyWith(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: CustomPaint(
                  key: const Key('moment-lines'),
                  painter: _MomentLines(
                    at: [
                      for (final (i, entry) in entries.indexed)
                        if (i != index)
                          if (x(minutesSince(start, entry.at)) case final at
                              when at >= 0 && at <= box.maxWidth)
                            at,
                    ],
                    color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
              Positioned(
                left: box.maxWidth / 2 - 1,
                top: 0,
                bottom: 20,
                child: Container(width: 2, color: colors.primary),
              ),
              // The one on stage last, so it's on top of its neighbours.
              for (final (i, entry) in [
                for (final each in entries.indexed)
                  if (each.$1 != index) each,
                if (index != null && index < entries.length) (index, entries[index]),
              ])
                if (x(minutesSince(start, entry.at)) case final left
                    when left > -24 && left < box.maxWidth + 24)
                  Positioned(
                    key: ValueKey(i),
                    left: left - 22,
                    top: 0,
                    child: _Marker(
                      entry: entry,
                      selected: i == index,
                      onTap: onSelect == null ? null : () => onSelect(i),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _Ticks extends CustomPainter {
  _Ticks({
    required this.start,
    required this.center,
    required this.perMinute,
    required this.tick,
    required this.label,
  });

  final DateTime start;
  final double center;
  final double perMinute;
  final Color tick;
  final TextStyle label;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tick
      ..strokeWidth = 1;
    final half = LiveTimeline.span / 2 + 1;
    final base = size.height - 20;
    // Ticks grow with the ruler's height (a tall timeline on a tall screen), clear of
    // the markers along the top.
    final room = math.max(0.0, base - 46);
    final majorTick = math.max(22.0, room * 0.7);
    final minorTick = math.max(11.0, room * 0.35);
    // Ticks on whole clock minutes, wherever the session started.
    final offset = start.toLocal().second / 60;
    for (var m = (center - half).floor(); m <= (center + half).ceil(); m++) {
      final minute = m - offset;
      final x = size.width / 2 + (minute - center) * perMinute;
      final clock = start.toLocal().add(Duration(seconds: (minute * 60).round()));
      final major = clock.minute % 5 == 0;
      canvas.drawLine(Offset(x, base), Offset(x, base - (major ? majorTick : minorTick)), paint);
      if (major) {
        TextPainter clockText(double opacity) => TextPainter(
          text: TextSpan(
            text:
                '${clock.hour}${appLanguage == AppLanguage.indonesian ? '.' : ':'}'
                '${clock.minute.toString().padLeft(2, '0')}',
            style: label.copyWith(color: label.color?.withValues(alpha: opacity)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        // Whole or not at all: a time fades out as it nears the edge, never cut in half.
        final width = clockText(1).width;
        final clear = math.min(x, size.width - x) - width / 2;
        if (clear <= 0) continue;
        final text = clockText(math.min(1, clear / 12));
        text.paint(canvas, Offset(x - width / 2, size.height - text.height));
      }
    }
  }

  @override
  bool shouldRepaint(_Ticks old) =>
      old.center != center || old.perMinute != perMinute || old.start != start;
}

/// A thin dashed line from each moment's marker down to the ruler's base.
class _MomentLines extends CustomPainter {
  _MomentLines({required this.at, required this.color});

  /// Where the moments in view are, from the left.
  final List<double> at;
  final Color color;

  static const _dash = 4.0;
  static const _gap = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (at.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final base = size.height - 20;
    // All in one go: a dash at a time is thousands of them in every frame of a slide.
    canvas.drawPoints(PointMode.lines, [
      for (final x in at)
        // From just under the marker.
        for (var y = 40.0; y < base; y += _dash + _gap) ...[
          Offset(x, y),
          Offset(x, math.min(y + _dash, base)),
        ],
    ], paint);
  }

  @override
  bool shouldRepaint(_MomentLines old) => old.color != color || !listEquals(old.at, at);
}

class _Marker extends StatelessWidget {
  const _Marker({required this.entry, required this.selected, this.onTap});

  final TimelineEntry entry;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final icon = switch (entry) {
      TimelineEntry(kind: TimelineKindEnumKnown(value: TimelineKindEnumValue.material)) =>
        Icons.inventory_2_outlined,
      TimelineEntry(videoMs: _?) => Icons.videocam_outlined,
      TimelineEntry(image: _?) => Icons.photo_camera_outlined,
      _ => Icons.notes,
    };
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    final kind = switch (icon) {
      Icons.inventory_2_outlined => tr('Material'),
      Icons.videocam_outlined => tr('Video'),
      Icons.photo_camera_outlined => tr('Photo'),
      _ => tr('Note'),
    };
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: tr('{kind} at {time}', {'kind': kind, 'time': time}),
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.tertiary : colors.surfaceContainerLow,
                border: Border.all(
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                  width: 2,
                ),
              ),
              child: Icon(icon, size: 16, color: selected ? colors.onTertiary : colors.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}
