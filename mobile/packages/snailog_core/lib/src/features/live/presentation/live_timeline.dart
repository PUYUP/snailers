import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../theme/app_theme.dart';
import '../../sound/sound_widgets.dart' show clockText;
import '../application/lasted.dart';
import '../application/span.dart';

/// Minutes from [start] to [at].
double minutesSince(DateTime start, DateTime at) => at.difference(start).inMilliseconds / 60000;

/// A session's moments on a horizontal ruler: a tick a minute, the clock every five, and
/// a needle in the middle marking the moment on stage. Choosing another moment slides
/// the ruler so it comes under the needle. Swiping it steps from moment to moment, so
/// ones too close together to tap can be reached too. The other moments each hang on a
/// thin dashed line, so their place in time can be read off the ruler.
///
/// What went on for a while, sound and video, is as long as that, in a row of its own: photos and
/// notes come while it's recorded, and would cover it. They take turns there; only with two
/// phones they go on at the same time, and then the row is shared.
///
/// While the maker is live it's [running]: it goes along with the clock by itself, and the needle is
/// now. What's being recorded ends there, with how long it is already, counting: without that a long
/// one seems to stand still against the side of the screen.
class LiveTimeline extends StatefulWidget {
  const LiveTimeline({
    required this.start,
    required this.entries,
    required this.selected,
    this.onSelect,
    this.at,
    this.lasted = const Lasted(),
    this.onTime,
    this.running = false,
    super.key,
  });

  final DateTime start;
  final List<TimelineEntry> entries;

  /// It goes on by itself. It can be pulled back to see what was before, and returns by itself.
  final bool running;

  /// What the needle is at while it's played, in place of the moment [selected].
  final DateTime? at;

  /// The moment under the needle; null before there is any.
  final int? selected;

  /// Picking a moment; null where they only show (the maker's view).
  final ValueChanged<int>? onSelect;

  final Lasted lasted;

  /// A point in a recording: when that was, and of which video; null of the sound.
  final void Function(String? video, int time)? onTime;

  /// How much the row of the recordings takes.
  static const bandRow = 28.0;

  /// Minutes across the ruler's width; fewer while it's [running], to see it move.
  static const span = 30.0, runningSpan = 12.0;

  /// Where now is while it's [running]: what was is seen, and there's room for how long it takes.
  static const nowAt = 0.72;

  /// How long it stays where it was pulled to.
  static const lookingBack = Duration(seconds: 5);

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

  /// What's being recorded grows by itself, and the clock goes on.
  Timer? _growing;
  Duration? _every;

  /// While it's running: how many minutes it was pulled back, whether it's being pulled now, and
  /// when it returns.
  double _back = 0;
  bool _pulling = false;
  Timer? _returning;

  @override
  void initState() {
    super.initState();
    _grow();
  }

  @override
  void didUpdateWidget(LiveTimeline old) {
    super.didUpdateWidget(old);
    _grow();
  }

  void _grow() {
    // A second at a time and nothing in between: the phone is warm enough from recording.
    final every = switch (widget) {
      LiveTimeline(running: true, lasted: Lasted(grows: true)) => const Duration(seconds: 1),
      LiveTimeline(running: true) ||
      LiveTimeline(lasted: Lasted(grows: true)) => const Duration(seconds: 5),
      _ => null,
    };
    if (every == _every) return;
    _growing?.cancel();
    _every = every;
    _growing = every == null ? null : Timer.periodic(every, (_) => setState(() {}));
  }

  @override
  void dispose() {
    _growing?.cancel();
    _returning?.cancel();
    super.dispose();
  }

  void _pull(double by, double width) {
    // Until the beginning is at the left.
    const shown = LiveTimeline.runningSpan * (LiveTimeline.nowAt - 0.08);
    final most = math.max(0.0, minutesSince(widget.start, DateTime.now()) - shown);
    setState(() {
      _pulling = true;
      _back = (_back + by / width * LiveTimeline.runningSpan).clamp(0, most);
    });
  }

  void _letGo() {
    _returning?.cancel();
    setState(() => _pulling = false);
    _returning = Timer(LiveTimeline.lookingBack, () => setState(() => _back = 0));
  }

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
    if (widget.running) {
      return LayoutBuilder(
        builder: (context, box) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (_) => _returning?.cancel(),
          onHorizontalDragUpdate: (details) => _pull(details.delta.dx, box.maxWidth),
          onHorizontalDragEnd: (_) => _letGo(),
          onHorizontalDragCancel: _letGo,
          child: ruler,
        ),
      );
    }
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
    final LiveTimeline(:start, :entries, :onSelect, :lasted, :running, selected: index) = widget;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final played = widget.at;
    final now = minutesSince(start, DateTime.now());
    final anchor = running
        // How far back; what's now is added in every turn, so that nothing has to move for it.
        ? -_back
        : played != null
        ? minutesSince(start, played)
        : index == null || entries.isEmpty
        ? now
        : minutesSince(start, entries[index].at);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: anchor),
      duration: MediaQuery.disableAnimationsOf(context) || _pulling
          ? Duration.zero
          : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, at, _) => LayoutBuilder(
        builder: (context, box) {
          final center = running ? now + at : at;
          final eye = box.maxWidth * (running ? LiveTimeline.nowAt : 0.5);
          final perMinute = box.maxWidth / (running ? LiveTimeline.runningSpan : LiveTimeline.span);
          double x(double minutes) => eye + (minutes - center) * perMinute;
          double xOf(int time) => x((time - start.millisecondsSinceEpoch) / 60000);
          Widget? band(
            List<Span> spans, {
            required double height,
            required double top,
            required Color color,
            required IconData icon,
            required String label,
            Key? key,
            bool selected = false,
            VoidCallback? onStart,
            ValueChanged<int>? onTime,
          }) => _Band.over(
            [
              for (final (:began, :ended) in spans)
                (xOf(began), ended == null ? x(now) : xOf(ended)),
            ],
            width: box.maxWidth,
            height: height,
            top: top,
            color: color,
            icon: icon,
            label: tr('{kind} at {time}', {
              'kind': label,
              'time': MaterialLocalizations.of(context).formatTimeOfDay(
                TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(spans.first.began)),
              ),
            }),
            key: key,
            selected: selected,
            onStart: onStart,
            onTap: onTime == null
                ? null
                : (at) {
                    final minutes = center + (at - eye) / perMinute;
                    final time = start.millisecondsSinceEpoch + (minutes * 60000).round();
                    // In a pause: what came after it.
                    final span = spans.where((span) => (span.ended ?? time + 1) > time).firstOrNull;
                    if (span != null) onTime(math.max(time, span.began));
                  },
          );
          final onTime = widget.onTime;
          final together = lasted.together;

          /// How long it has been recorded for, where it ends.
          Widget? counting(List<Span> spans, {required double top, required double height}) =>
              spans.isEmpty || spans.last.ended != null || !running
              ? null
              : Positioned(
                  left: x(now) + 8,
                  top: top + 6,
                  height: height,
                  child: _Counting(spans, size: together ? 11 : 13),
                );
          final needle = Positioned(
            left: (running ? x(now) : eye) - 1,
            top: 0,
            bottom: 20,
            child: IgnorePointer(child: Container(width: 2, color: colors.primary)),
          );
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _Ticks(
                    start: start,
                    center: center,
                    eye: eye,
                    perMinute: perMinute,
                    top: lasted.isEmpty ? 46 : 46 + LiveTimeline.bandRow,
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
                        if ((i != index || running) && !lasted.videos.containsKey(entry.id))
                          if (x(minutesSince(start, entry.at)) case final at
                              when at >= 0 && at <= box.maxWidth)
                            at,
                    ],
                    color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
              if (lasted.sounds.isNotEmpty)
                ?band(
                  lasted.sounds,
                  height: together ? 15 : 22,
                  top: together ? 57 : 43,
                  color: AppTheme.lilac,
                  icon: Icons.mic_none_rounded,
                  label: tr('Sound'),
                  key: const Key('sound-band'),
                  onStart: onTime == null ? null : () => onTime(null, lasted.sounds.first.began),
                  onTime: onTime == null ? null : (time) => onTime(null, time),
                ),
              ?counting(lasted.sounds, height: together ? 15 : 22, top: together ? 57 : 43),
              for (final spans in lasted.videos.values)
                ?counting(spans, height: together ? 15 : 22, top: together ? 40 : 43),
              if (played == null) needle,
              for (final (i, entry) in entries.indexed)
                if (lasted.videos[entry.id] case final spans?)
                  ?band(
                    spans,
                    height: together ? 15 : 22,
                    top: together ? 40 : 43,
                    color: AppTheme.sand,
                    icon: Icons.videocam_outlined,
                    label: tr('Video'),
                    key: ValueKey(i),
                    selected: i == index,
                    onStart: onSelect == null ? null : () => onSelect(i),
                    onTime: onTime == null ? null : (time) => onTime(entry.id, time),
                  ),
              // Where it is in one that's played.
              if (played != null) needle,
              // The one on stage last, so it's on top of its neighbours.
              for (final (i, entry) in [
                for (final each in entries.indexed)
                  if (each.$1 != index) each,
                if (index != null && index < entries.length) (index, entries[index]),
              ])
                if (x(minutesSince(start, entry.at)) case final left
                    when left > -24 &&
                        left < box.maxWidth + 24 &&
                        !lasted.videos.containsKey(entry.id))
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
    required this.eye,
    required this.perMinute,
    required this.top,
    required this.tick,
    required this.label,
  });

  final DateTime start;

  /// The minute that's at [eye], from the left.
  final double center;
  final double eye;
  final double perMinute;

  /// Where the markers above end.
  final double top;
  final Color tick;
  final TextStyle label;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tick
      ..strokeWidth = 1;
    final base = size.height - 20;
    // Ticks grow with the ruler's height (a tall timeline on a tall screen), clear of
    // the markers along the top.
    final room = math.max(0.0, base - top);
    final majorTick = math.max(22.0, room * 0.7);
    final minorTick = math.max(11.0, room * 0.35);
    // Ticks on whole clock minutes, wherever the session started.
    final offset = start.toLocal().second / 60;
    final first = (center - eye / perMinute).floor() - 1;
    final last = (center + (size.width - eye) / perMinute).ceil() + 1;
    for (var m = first; m <= last; m++) {
      final minute = m - offset;
      final x = eye + (minute - center) * perMinute;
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
      old.center != center ||
      old.eye != eye ||
      old.perMinute != perMinute ||
      old.start != start ||
      old.top != top;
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

/// How long something has been recorded for, without its pauses, next to a light that blinks. Drawn
/// again each second along with the ruler, so it needs no clock of its own.
class _Counting extends StatelessWidget {
  const _Counting(this.spans, {required this.size});

  final List<Span> spans;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now().millisecondsSinceEpoch;
    final time = spans.fold(0, (all, span) => all + (span.ended ?? now) - span.began);
    final lit = (now ~/ 1000).isEven || MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: Row(
        spacing: 5,
        children: [
          Opacity(
            opacity: lit ? 1 : 0.3,
            child: SizedBox.square(
              dimension: size - 4,
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: theme.colorScheme.error),
              ),
            ),
          ),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Text(
              clockText(time),
              style: theme.textTheme.labelLarge?.copyWith(
                fontSize: size,
                height: 1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Something that went on for a while, over the ruler: as long as it took, a thin line where it
/// was paused, and never smaller than the marker of a moment.
class _Band extends StatelessWidget {
  const _Band._({
    required this.parts,
    required this.height,
    required this.iconAt,
    required this.startEnds,
    required this.color,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onStart,
    required this.onTap,
  });

  /// Its [parts] from left to right on a ruler of this [width]. Null when it's out of sight.
  static Widget? over(
    List<(double, double)> parts, {
    required double width,
    required double height,
    required double top,
    required Color color,
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback? onStart,
    required ValueChanged<double>? onTap,
    Key? key,
  }) {
    final half = height / 2;
    // Its beginning is as wide as a marker, with the moment it began in the middle.
    final start = parts.first.$1;
    final drawn = <(double, double)>[];
    for (final (i, (from, to)) in parts.indexed) {
      final left = i == 0 ? from - half : math.max(from, drawn.last.$2);
      drawn.add((left, math.max(to, i == 0 ? from + half : left + 4)));
    }
    if (drawn.last.$2 < 0 || drawn.first.$1 > width) return null;
    // Only what's to be seen of it: an evening is many screens long.
    const beyond = 40.0;
    double near(double at) => at.clamp(-beyond, width + beyond);
    final left = near(drawn.first.$1);
    // What it is can always be read, also in the middle of it.
    final shows = drawn.firstWhere((part) => part.$2 >= half * 2, orElse: () => drawn.last);
    final iconAt = math.max(shows.$1 + half, half);
    return Positioned(
      key: key,
      left: left,
      top: top,
      width: math.max(1, near(drawn.last.$2) - left),
      height: height + 12,
      child: _Band._(
        parts: [
          for (final (from, to) in drawn)
            if (to > -beyond && from < width + beyond) (near(from) - left, near(to) - left),
        ],
        height: height,
        iconAt: iconAt - left,
        startEnds: start + half - left,
        color: color,
        icon: icon,
        label: label,
        selected: selected,
        onStart: onStart,
        onTap: onTap == null ? null : (at) => onTap(at + left),
      ),
    );
  }

  final List<(double, double)> parts;
  final double height;
  final double iconAt;

  /// Until here a tap is on its beginning.
  final double startEnds;
  final Color color;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onStart;
  final ValueChanged<double>? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final size = math.max(11.0, height / 2);
    return Semantics(
      button: onStart != null,
      selected: selected,
      label: label,
      onTap: onStart,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: onStart == null
            ? null
            : (details) {
                final at = details.localPosition.dx, tap = onTap;
                at <= startEnds || tap == null ? onStart!() : tap(at);
              },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 6,
              height: height,
              child: CustomPaint(
                painter: _BandPainter(
                  parts: parts,
                  fill: selected ? colors.tertiary : color,
                  line: selected ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ),
            Positioned(
              left: iconAt - size / 2,
              top: 6 + (height - size) / 2,
              child: Icon(icon, size: size, color: selected ? colors.onTertiary : AppTheme.ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _BandPainter extends CustomPainter {
  _BandPainter({required this.parts, required this.fill, required this.line});

  final List<(double, double)> parts;
  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    if (parts.isEmpty) return;
    final edge = Paint()
      ..color = line
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final middle = size.height / 2;
    canvas.drawLine(Offset(parts.first.$2 - 1, middle), Offset(parts.last.$1 + 1, middle), edge);
    for (final (from, to) in parts) {
      final part = RRect.fromLTRBR(
        from,
        0,
        to,
        size.height,
        Radius.circular(math.min(middle, (to - from) / 2)),
      );
      canvas
        ..drawRRect(part, Paint()..color = fill)
        ..drawRRect(part.deflate(1), edge);
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.fill != fill || old.line != line || !listEquals(old.parts, parts);
}
