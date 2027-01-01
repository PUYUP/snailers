import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/brand.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../stats/month_page.dart' show yourMonth;
import '../stats/recaps.dart' show todayProvider;
import 'reminder.dart';

/// The app's name over a strip of tape, the snail out for a walk on it: it comes in from
/// the name, and turns around when tapped. Around the turn of a month or a year it brings a
/// little calendar along ([Reminder]), and says so in a balloon in the name's place, until
/// that or the calendar is tapped for the first time. From then on the calendar has a red dot.
class Masthead extends ConsumerStatefulWidget {
  const Masthead({required this.name, required this.onOpen, super.key});

  final String name;
  final ValueChanged<String> onOpen;

  @override
  ConsumerState<Masthead> createState() => _MastheadState();
}

class _MastheadState extends ConsumerState<Masthead> with SingleTickerProviderStateMixin {
  bool _right = false;

  /// Plays once, in seconds; it all stays as it is at the end.
  late final AnimationController _play = AnimationController(vsync: this, upperBound: 9);
  late final AppLifecycleListener _lifecycle;
  Reminder? _reminder;

  /// It was tapped before this time: it's just there, without walking in.
  bool _known = false;

  static const _pair = 91.0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // It may have become another day behind another app.
      onResume: () {
        final (now, then) = (DateTime.now(), ref.read(todayProvider));
        if ((now.year, now.month, now.day) != (then.year, then.month, then.day)) {
          ref.invalidate(todayProvider);
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _right = true);
      ref.listenManual(reminderProvider, (_, now) {
        if (now.hasValue && !now.isLoading) _bring(now.value);
      }, fireImmediately: true);
    });
  }

  void _bring(Reminder? reminder) {
    // Another day of the same: only the leaf is another one.
    final same = reminder?.id == _reminder?.id;
    setState(() => _reminder = reminder);
    if (same || reminder == null) return;
    _known = ref.read(seenReminderProvider) == reminder.id;
    final until = _known ? 4.0 : (reminder.wholeYear ? _play.upperBound : 5.0);
    if (MediaQuery.disableAnimationsOf(context)) {
      _play.value = _play.upperBound;
    } else {
      _play
        ..value = 0
        ..animateTo(until, duration: Duration(milliseconds: (until * 1000).round()));
    }
  }

  void _open(Reminder reminder) {
    ref.read(seenReminderProvider.notifier).saw(reminder);
    _play.value = _play.upperBound;
    widget.onOpen(reminder.route);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _play.dispose();
    super.dispose();
  }

  /// How far it is between two moments, from 0 to 1.
  double _at(double from, double to, [Curve curve = Curves.linear]) =>
      curve.transform(((_play.value - from) / (to - from)).clamp(0, 1));

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
    child: Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => switch (_reminder) {
              null => _alone(box),
              final reminder => AnimatedBuilder(
                animation: _play,
                builder: (context, _) => _together(box, reminder),
              ),
            },
          ),
        ),
        LayoutBuilder(
          builder: (context, box) => WashiTape(
            color: const Color(0xFFF5B63F),
            pattern: WashiPattern.stripes,
            width: box.maxWidth,
            height: 14,
          ),
        ),
      ],
    ),
  );

  Widget _turning({bool party = false, double width = 50}) => GestureDetector(
    onTap: () => setState(() => _right = !_right),
    child: Transform.flip(
      flipX: !_right,
      child: Snail(width: width, party: party),
    ),
  );

  Widget _name(double room) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: math.max(0, room)),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(header: true, child: Brand(widget.name, size: 33)),
    ),
  );

  Widget _alone(BoxConstraints box) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      // All the room it needs, but for the snail's.
      _name(box.maxWidth - 62),
      const SizedBox(width: 12),
      Expanded(
        child: AnimatedAlign(
          alignment: _right ? Alignment.bottomRight : Alignment.bottomLeft,
          heightFactor: 1,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 2600),
          curve: Curves.easeInOut,
          child: _turning(),
        ),
      ),
    ],
  );

  Widget _together(BoxConstraints box, Reminder reminder) {
    final seen = ref.watch(seenReminderProvider) == reminder.id;
    // Pushing the calendar it comes from the left, and the name is there again behind it.
    final walked = _known ? 1.0 : _at(0.2, 2.6, Curves.easeInOut);
    final x = (box.maxWidth - _pair) * walked;
    final says = seen ? 0.0 : _at(3.5, 4, Curves.easeOutBack);
    final party =
        reminder.wholeYear && !seen && _play.value > 3.4 && _play.value < _play.upperBound;
    final today = reminder.text;
    final opens = switch (reminder.month) {
      final month? => yourMonth(month),
      null => tr('Your {year}', {'year': reminder.year}),
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          bottom: 0,
          child: Opacity(
            opacity: 1 - says.clamp(0, 1).toDouble(),
            child: ClipRect(
              clipper: walked == 1 ? null : _Until(x + 8),
              child: _name(box.maxWidth - _pair - 12),
            ),
          ),
        ),
        if (party)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _Party(_play.value - 3.4, AppPalette.on(context))),
            ),
          ),
        if (says > 0)
          Positioned(
            left: 0,
            bottom: 5,
            child: Transform.scale(
              scale: says,
              alignment: const Alignment(1.1, 0.5),
              child: Semantics(
                button: true,
                label: today,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => _open(reminder),
                  child: _Balloon(today, width: box.maxWidth - _pair - 14),
                ),
              ),
            ),
          ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Transform.translate(
            offset: Offset(x - (box.maxWidth - _pair), 0),
            child: Opacity(
              opacity: _at(0, 0.3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _turning(party: reminder.wholeYear, width: 52),
                  Semantics(
                    button: true,
                    label: opens,
                    excludeSemantics: true,
                    onTap: () => _open(reminder),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _open(reminder),
                      // Larger than it looks: easier to hit.
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(3, 10, 0, 0),
                        child: _calendar(reminder, seen: seen),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _calendar(Reminder reminder, {required bool seen}) {
    final torn = _known ? 1.0 : _at(2.7, 3.5);
    // The leaf of today lifts a little and lies down again.
    final lift = reminder.before == null ? math.sin(torn * math.pi) : 0.0;
    final falls = Curves.easeIn.transform(((torn - 0.3) / 0.7).clamp(0, 1));
    // Three beats, and then it only stays.
    final beat = _known ? math.max(0, math.sin(_at(0.4, 4) * 6 * math.pi)) : 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (lift > 0) const _Leaf(('', '')),
        _Leaf(reminder.leaf, lift: lift * 0.7),
        if (reminder.before case final before? when torn < 1)
          Transform.translate(
            offset: Offset(16, 44) * falls,
            child: Transform.rotate(
              angle: falls * 0.9,
              child: Opacity(
                opacity: 1 - falls,
                child: _Leaf(before, lift: math.min(1, torn / 0.3) * 0.8),
              ),
            ),
          ),
        if (seen)
          Positioned(
            right: -6,
            top: -8,
            child: Transform.scale(
              scale: 1 + 0.25 * beat,
              child: Container(
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.error,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    width: 2.4,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Until extends CustomClipper<Rect> {
  const _Until(this.x);

  final double x;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-10, -10, math.max(-10, x), size.height + 10);

  @override
  bool shouldReclip(_Until old) => old.x != x;
}

/// One leaf of the calendar, as it stands on the tape.
class _Leaf extends StatelessWidget {
  const _Leaf(this.on, {this.lift = 0});

  final (String, String) on;

  /// How far its lower edge comes up, in radians.
  final double lift;

  @override
  Widget build(BuildContext context) {
    final (top, day) = on;
    return Transform(
      alignment: Alignment.topCenter,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.011)
        ..rotateX(-lift),
      child: Container(
        width: 36,
        height: 40,
        padding: const EdgeInsets.all(2.4),
        decoration: BoxDecoration(color: AppTheme.ink, borderRadius: BorderRadius.circular(7)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: MediaQuery.withNoTextScaling(
            child: Column(
              children: [
                _line(top, 13, 8.5, const Color(0xFFF2937E).of(context)),
                Expanded(child: _line(day, null, day.length > 2 ? 11.5 : 17, AppTheme.print)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(String text, double? height, double size, Color color) => Container(
    width: double.infinity,
    height: height,
    color: color,
    alignment: Alignment.center,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: size,
          height: 1,
          fontWeight: FontWeight.w800,
          color: AppTheme.ink,
        ),
      ),
    ),
  );
}

/// What the snail says, on two lines if it has to.
class _Balloon extends StatelessWidget {
  const _Balloon(this.text, {required this.width});

  final String text;

  /// The most there is, its point included.
  final double width;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium!.copyWith(
      fontSize: 16,
      height: 1.15,
      letterSpacing: 0,
      fontWeight: FontWeight.w700,
      color: AppTheme.ink,
    );
    final room = math.max(40.0, width - 28 - _BalloonPainter.point);
    final words = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    // Rather a little smaller than one word on a line of its own; else two lines as long.
    final whole = words.width + 1;
    var line = whole;
    if (whole * 0.85 > room) {
      for (final part in const [0.55, 0.62, 0.7, 0.8]) {
        words.layout(maxWidth: line = whole * part);
        if (words.height < 40) break;
      }
    }
    words.dispose();
    return CustomPaint(
      painter: const _BalloonPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14 + _BalloonPainter.point, 6),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: 34, maxHeight: 38, maxWidth: room),
          child: Center(
            widthFactor: 1,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: line),
                // As large as fits, whatever the size of letters on the phone.
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  textScaler: TextScaler.noScaling,
                  style: style,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BalloonPainter extends CustomPainter {
  const _BalloonPainter();

  static const point = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width - point, size.height);
    final shape = Path.combine(
      PathOperation.union,
      Path()..addRRect(RRect.fromLTRBR(0, 0, w, h, const Radius.circular(17))),
      Path()
        ..moveTo(w - 3, h - 25)
        ..lineTo(w + point, h - 13)
        ..lineTo(w - 3, h - 10)
        ..close(),
    );
    canvas
      ..drawPath(shape, Paint()..color = AppTheme.print)
      ..drawPath(
        shape,
        Paint()
          ..color = AppTheme.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_BalloonPainter old) => false;
}

/// Confetti coming down and fireworks over it, [at] so many seconds.
class _Party extends CustomPainter {
  const _Party(this.at, this.palette);

  final double at;
  final AppPalette palette;

  static const _colors = [
    Color(0xFFF2937E),
    Color(0xFF8FAE6B),
    Color(0xFF8E7BD8),
    Color(0xFFF5B63F),
    Color(0xFF6FAFB8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 26; i++) {
      final t = (at - (i * 37 % 100) / 40) / 2.6;
      if (t <= 0 || t >= 1) continue;
      final x = size.width * ((i * 61 + 13) % 100) / 100 + 6 * math.sin(t * 9 + i);
      canvas
        ..save()
        ..translate(x, -14 + t * (size.height + 26))
        ..rotate(i + t * 5)
        ..drawRRect(
          RRect.fromLTRBR(-4.5, -2.5, 4.5, 2.5, const Radius.circular(1.5)),
          Paint()
            ..color = palette
                .dye(_colors[i % 5])
                .withValues(alpha: math.min(1, math.min(t, 1 - t) * 6)),
        )
        ..restore();
    }
    for (final (x, y, large, from) in const [
      (0.74, 14.0, 17.0, 0.1),
      (0.95, 4.0, 13.0, 0.8),
      (0.56, 6.0, 12.0, 1.6),
      (0.84, 0.0, 16.0, 2.5),
      (0.68, 10.0, 14.0, 3.4),
    ]) {
      final t = (at - from) / 1.3;
      if (t <= 0 || t >= 1) continue;
      final out = Curves.easeOut.transform(t) * large;
      for (var ray = 0; ray < 12; ray++) {
        final way = Offset.fromDirection(ray * math.pi / 6);
        canvas.drawLine(
          Offset(size.width * x, y) + way * out * 0.45,
          Offset(size.width * x, y) + way * out,
          Paint()
            ..color = palette
                .dye(_colors[ray.isEven ? 0 : 3])
                .withValues(alpha: math.min(1, (1 - t) * 2.5))
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Party old) => old.at != at;
}
