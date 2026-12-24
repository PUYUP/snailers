import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

/// Minutes from [start] to [at].
double minutesSince(DateTime start, DateTime at) => at.difference(start).inMilliseconds / 60000;

/// A session's moments on a horizontal ruler: a tick a minute, the clock every five, and
/// a needle in the middle marking the moment on stage. Choosing another moment slides
/// the ruler so it comes under the needle.
class LiveTimeline extends StatelessWidget {
  const LiveTimeline({
    required this.start,
    required this.entries,
    required this.selected,
    this.onSelect,
    super.key,
  });

  final DateTime start;
  final List<TimelineEntry> entries;

  /// The moment under the needle; null before there is any.
  final int? selected;

  /// Picking a moment; null where they only show (the maker's view).
  final ValueChanged<int>? onSelect;

  /// Minutes across the ruler's width.
  static const span = 30.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final index = selected;
    final anchor = index == null || entries.isEmpty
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
          final perMinute = box.maxWidth / span;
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
              Positioned(
                left: box.maxWidth / 2 - 1,
                top: 0,
                bottom: 20,
                child: Container(width: 2, color: colors.primary),
              ),
              for (final (i, entry) in entries.indexed)
                if (x(minutesSince(start, entry.at)) case final left
                    when left > -24 && left < box.maxWidth + 24)
                  Positioned(
                    left: left - 22,
                    top: 0,
                    child: _Marker(
                      entry: entry,
                      selected: i == index,
                      onTap: onSelect == null ? null : () => onSelect!(i),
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
        final text = TextPainter(
          text: TextSpan(
            text: '${clock.hour}:${clock.minute.toString().padLeft(2, '0')}',
            style: label,
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, Offset(x - text.width / 2, size.height - text.height));
      }
    }
  }

  @override
  bool shouldRepaint(_Ticks old) =>
      old.center != center || old.perMinute != perMinute || old.start != start;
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
      TimelineEntry(image: _?) => Icons.photo_camera_outlined,
      _ => Icons.notes,
    };
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    final kind = switch (icon) {
      Icons.inventory_2_outlined => 'Material',
      Icons.photo_camera_outlined => 'Photo',
      _ => 'Note',
    };
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: '$kind at $time',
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
                color: selected ? colors.primary : colors.surfaceContainerLow,
                border: Border.all(
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                  width: 2,
                ),
              ),
              child: Icon(icon, size: 16, color: selected ? colors.onPrimary : colors.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}
