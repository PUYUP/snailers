import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/brand.dart';
import '../../ui/nudge.dart';
import '../modules/hobbies.dart' show amberShell;
import '../../theme/palette.dart';
import 'replay.dart';
import 'sound_recorder.dart';

/// 12:47, or 1:12:47.
String clockText(int ms) {
  final seconds = ms ~/ 1000;
  String two(int number) => '$number'.padLeft(2, '0');
  return seconds < 3600
      ? '${seconds ~/ 60}:${two(seconds % 60)}'
      : '${seconds ~/ 3600}:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}';
}

const _writesComma = {
  AppLanguage.indonesian,
  AppLanguage.german,
  AppLanguage.french,
  AppLanguage.spanish,
  AppLanguage.portuguese,
  AppLanguage.italian,
  AppLanguage.polish,
};

/// "0,25×": how fast it goes, written as here.
String speedText(double speed) {
  final text = '${speed == speed.roundToDouble() ? speed.round() : speed}';
  return '${_writesComma.contains(appLanguage) ? text.replaceAll('.', ',') : text}×';
}

/// The shell that's pressed to record. While it listens, rings around it grow with what it
/// hears; nothing moves by itself.
class ListeningShell extends ConsumerWidget {
  const ListeningShell({this.size = 56, this.stops = false, super.key});

  final double size;

  /// It's a button to stop it with: that's in the middle of it then, and beats now and then.
  final bool stops;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(soundRecorderProvider.select((now) => now.phase));
    final wave = ref.watch(soundRecorderProvider.notifier).wave;
    final listens = phase == SoundPhase.recording;
    final still = MediaQuery.disableAnimationsOf(context);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          if (listens)
            ValueListenableBuilder(
              valueListenable: wave,
              builder: (_, wave, _) => TweenAnimationBuilder(
                tween: Tween<double>(end: still ? 0.3 : 0.15 + 0.85 * (wave.lastOrNull ?? 0)),
                duration: const Duration(milliseconds: 220),
                builder: (_, level, _) => CustomPaint(painter: _Rings(level, amberShell.shell)),
              ),
            ),
          Opacity(
            opacity: phase == SoundPhase.starting ? 0.6 : 1,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
                ],
              ),
              child: Shell(size: size),
            ),
          ),
          if (listens && stops)
            Nudge(
              every: const Duration(seconds: 2),
              lasts: const Duration(milliseconds: 650),
              builder: (_, moved, child) =>
                  Transform.scale(scale: 1 + 0.2 * math.sin(moved * math.pi), child: child),
              child: Center(
                child: Container(
                  width: size * 0.6,
                  height: size * 0.6,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                  child: Icon(Icons.stop_rounded, size: size * 0.5, color: const Color(0xFFD9363B)),
                ),
              ),
            ),
          if (phase == SoundPhase.paused)
            Center(
              child: Container(
                width: size * 0.54,
                height: size * 0.54,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xE6FFFFFF)),
                child: Icon(Icons.pause_rounded, size: size * 0.38, color: const Color(0xFF2B211B)),
              ),
            ),
        ],
      ),
    );
  }
}

class _Rings extends CustomPainter {
  _Rings(this.level, this.color);

  final double level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final (middle, radius) = (size.center(Offset.zero), size.width / 2);
    for (final (far, strong) in const [(0.34, 0.22), (0.17, 0.4)]) {
      canvas.drawCircle(
        middle,
        radius * (1 + far * (0.35 + 0.65 * level)),
        Paint()..color = color.withValues(alpha: strong),
      );
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.level != level || old.color != color;
}

/// How long it's been recording, second by second, going on from what there was already.
class RecordedTime extends ConsumerWidget {
  const RecordedTime({this.style, super.key});

  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final before = ref.watch(soundRecorderProvider.select((now) => now.before));
    return ValueListenableBuilder(
      valueListenable: ref.watch(soundRecorderProvider.notifier).heard,
      builder: (_, heard, _) => ClockText(before + heard, style: style),
    );
  }
}

/// A time that doesn't move while its seconds go by.
class ClockText extends StatelessWidget {
  const ClockText(this.ms, {this.style, super.key});

  final int ms;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    clockText(ms),
    maxLines: 1,
    style: (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

/// Bars of a sound; those until [until] (0 to 1) in [color], the others in [rest].
class WavePainter extends CustomPainter {
  WavePainter(
    this.bars, {
    required this.color,
    this.rest,
    this.until,
    this.needle,
    this.marks,
    this.parts = const [],
    super.repaint,
  });

  final List<double> bars;
  final Color color;
  final Color? rest;

  /// How far it is; all of it without one.
  final double Function()? until;

  /// The line where it is.
  final Color? needle;

  /// Dots under it, 0 to 1.
  final List<double>? marks;

  /// Only these stretches in [color], 0 to 1, in place of [until].
  final List<(double, double)> parts;

  static const _step = 6.0;
  static const _under = 14.0;

  /// How many bars fit.
  static int fitting(double width) => math.max(1, width ~/ _step);

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final height = marks == null ? size.height : size.height - _under;
    final far = until?.call();
    final step = size.width / bars.length;
    final thick = math.min(3.4, step * 0.6);
    final paint = Paint()
      ..strokeWidth = thick
      ..strokeCap = StrokeCap.round;
    for (final (index, bar) in bars.indexed) {
      final part = (index + 0.5) / bars.length;
      final on = parts.isNotEmpty
          ? parts.any(
              (one) => part + 0.5 / bars.length >= one.$1 && part - 0.5 / bars.length <= one.$2,
            )
          : far == null || part <= far;
      final half = math.max(1.2, (height - thick) / 2 * bar);
      final x = size.width * part;
      canvas.drawLine(
        Offset(x, height / 2 - half),
        Offset(x, height / 2 + half),
        paint..color = on ? color : rest ?? color,
      );
    }
    var last = double.negativeInfinity;
    for (final mark in marks ?? const <double>[]) {
      final x = (size.width * mark).clamp(3.0, size.width - 3);
      if (x - last < 9) continue; // hundreds of them would be a line
      last = x;
      canvas.drawCircle(Offset(x, size.height - 4), 3, Paint()..color = color);
    }
    if (needle case final needle? when far != null) {
      final x = (size.width * far).clamp(2.5, size.width - 2.5);
      canvas.drawLine(
        Offset(x, 2.5),
        Offset(x, height - 2.5),
        Paint()
          ..color = needle
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(WavePainter old) =>
      old.bars != bars || old.color != color || old.parts != parts || old.marks != marks;
}

/// The wave of what's played, to go to any moment of it.
class WaveSlider extends StatefulWidget {
  const WaveSlider(this.replay, {this.height = 56, this.steps = true, super.key});

  final Replay replay;
  final double height;

  /// Dots where something happened.
  final bool steps;

  @override
  State<WaveSlider> createState() => _WaveSliderState();
}

class _WaveSliderState extends State<WaveSlider> {
  List<double> _bars = const [];
  double? _dragged;

  Replay get _replay => widget.replay;

  void _to(double x, double width, {required bool holds}) {
    _dragged = x;
    _replay.seek((x / width).clamp(0, 1) * _replay.course.ms, holds: holds);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final course = _replay.course;
    return LayoutBuilder(
      builder: (context, box) {
        final count = WavePainter.fitting(box.maxWidth);
        if (_bars.length != count) _bars = course.wave(count);
        return AnimatedBuilder(
          animation: _replay,
          builder: (context, child) => Semantics(
            slider: true,
            label: tr('Where it is'),
            value: '${clockText(_replay.at)} / ${clockText(course.ms)}',
            increasedValue: clockText(math.min(course.ms, _replay.at + 10000)),
            decreasedValue: clockText(math.max(0, _replay.at - 10000)),
            onIncrease: () => _replay.seek(_replay.at + 10000),
            onDecrease: () => _replay.seek(_replay.at - 10000),
            child: child,
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _to(details.localPosition.dx, box.maxWidth, holds: false),
            onHorizontalDragStart: (details) =>
                _to(details.localPosition.dx, box.maxWidth, holds: true),
            onHorizontalDragUpdate: (details) =>
                _to(details.localPosition.dx, box.maxWidth, holds: true),
            onHorizontalDragEnd: (_) => _to(_dragged ?? 0, box.maxWidth, holds: false),
            onHorizontalDragCancel: () {
              if (_dragged case final x?) _to(x, box.maxWidth, holds: false);
            },
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size(box.maxWidth, widget.height),
                painter: WavePainter(
                  _bars,
                  color: colors.primary,
                  rest: colors.primary.withValues(alpha: 0.28),
                  until: () => course.ms == 0 ? 0 : _replay.position.value / course.ms,
                  needle: colors.onSurface,
                  marks: widget.steps && course.steps.isNotEmpty
                      ? [
                          for (final step in course.steps)
                            course.positionOf(step) / math.max(1, course.ms),
                        ]
                      : null,
                  repaint: _replay.position,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Where it is and how long it is, under its wave.
class ReplayTimes extends StatelessWidget {
  const ReplayTimes(this.replay, {this.heard = false, super.key});

  final Replay replay;

  /// With what there is to hear at this speed, beside where it is.
  final bool heard;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      children: [
        ExcludeSemantics(child: _Seconds(replay, style)),
        const SizedBox(width: 10),
        Expanded(child: heard ? _Heard(replay) : const SizedBox.shrink()),
        const SizedBox(width: 10),
        ExcludeSemantics(child: Text(clockText(replay.course.ms), style: style)),
      ],
    );
  }
}

class _Heard extends StatelessWidget {
  const _Heard(this.replay);

  final Replay replay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: 5,
      children: [
        const Shell(size: 15),
        Flexible(
          child: AnimatedBuilder(
            animation: replay,
            builder: (_, _) => Text(
              heardText(replay.heard),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Built anew once a second, and not for every frame.
class _Seconds extends StatefulWidget {
  const _Seconds(this.replay, this.style);

  final Replay replay;
  final TextStyle? style;

  @override
  State<_Seconds> createState() => _SecondsState();
}

class _SecondsState extends State<_Seconds> {
  late int _shown = widget.replay.at ~/ 1000;

  @override
  void initState() {
    super.initState();
    widget.replay.position.addListener(_look);
  }

  @override
  void didUpdateWidget(_Seconds old) {
    super.didUpdateWidget(old);
    if (old.replay == widget.replay) return;
    old.replay.position.removeListener(_look);
    widget.replay.position.addListener(_look);
    _look();
  }

  void _look() {
    final now = widget.replay.at ~/ 1000;
    if (now != _shown) setState(() => _shown = now);
  }

  @override
  void dispose() {
    widget.replay.position.removeListener(_look);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(clockText(_shown * 1000), style: widget.style);
}

/// Everything to go through a recording with: its wave, how it sounds, the steps, and how fast.
class ReplayControls extends StatelessWidget {
  const ReplayControls(this.replay, {super.key});

  final Replay replay;

  static double height(BuildContext context) =>
      56 + 2 + MediaQuery.textScalerOf(context).scale(22) + 6 + 60;

  @override
  Widget build(BuildContext context) {
    final steps = replay.course.steps.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        WaveSlider(replay),
        const SizedBox(height: 2),
        ReplayTimes(replay, heard: true),
        const SizedBox(height: 6),
        AnimatedBuilder(
          animation: replay,
          builder: (context, _) => Row(
            spacing: 12,
            children: [
              // As wide as what's at the other side, so playing stays in the middle.
              const Spacer(),
              if (steps)
                _Round(
                  icon: Icons.skip_previous_rounded,
                  tooltip: tr('Step before'),
                  onPressed: () => replay.step(-1),
                ),
              PlayButton(replay),
              if (steps)
                _Round(
                  icon: Icons.skip_next_rounded,
                  tooltip: tr('Next step'),
                  onPressed: replay.isOver ? null : () => replay.step(1),
                ),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: _SpeedButton(replay)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// How fast it goes; a tap shows the others.
class _SpeedButton extends StatelessWidget {
  const _SpeedButton(this.replay);

  final Replay replay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopupMenuButton<double>(
      tooltip: tr('Speed'),
      initialValue: replay.speed,
      onSelected: replay.go,
      borderRadius: BorderRadius.circular(22),
      itemBuilder: (_) => [
        for (final speed in Replay.speeds)
          PopupMenuItem(
            value: speed,
            child: Text(
              speed == 1 ? '${speedText(speed)}  ${tr('Normal speed')}' : speedText(speed),
            ),
          ),
      ],
      child: Container(
        height: 44,
        padding: const EdgeInsets.only(left: 11, right: 5),
        decoration: ShapeDecoration(
          shape: StadiumBorder(side: BorderSide(color: theme.colorScheme.outlineVariant)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(speedText(replay.speed), style: theme.textTheme.titleSmall),
              Icon(
                Icons.arrow_drop_down_rounded,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String heardText(Heard heard) => switch (heard) {
  Heard.asItWas => tr('The sound as it was'),
  Heard.slower => tr('The sound is slower too'),
  Heard.faster => tr('The sound is faster too'),
  Heard.tooFast => tr('No sound: too fast to hear'),
  Heard.tooSlow => tr('No sound: too slow to hear'),
  Heard.nothing => tr('Nothing was recorded here'),
  Heard.missing => tr('This sound can’t be played now'),
  Heard.silent => tr('The video has no sound'),
  Heard.unseen => tr('This video can’t be played.'),
};

class PlayButton extends StatelessWidget {
  const PlayButton(this.replay, {this.size = 60, super.key});

  final Replay replay;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: replay,
      builder: (context, _) => IconButton(
        tooltip: replay.playing ? tr('Pause') : tr('Play'),
        style: IconButton.styleFrom(
          backgroundColor: colors.tertiary,
          foregroundColor: colors.onTertiary,
          fixedSize: Size.square(size),
          iconSize: size * 0.52,
        ),
        onPressed: replay.playing ? replay.pause : replay.play,
        icon: Icon(
          replay.playing
              ? Icons.pause_rounded
              : replay.isOver && !replay.course.isEmpty
              ? Icons.replay_rounded
              : Icons.play_arrow_rounded,
        ),
      ),
    );
  }
}

/// On the stage: there's a sound with this.
class HearButton extends StatelessWidget {
  const HearButton({required this.label, required this.onPressed, this.time, this.icon, super.key});

  final String label;
  final VoidCallback onPressed;

  /// In place of the shell, when it isn't about a sound.
  final IconData? icon;

  /// How long it is in milliseconds, never cut off.
  final int? time;

  static const _style = TextStyle(
    color: Color(0xFF211A16),
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    elevation: 2,
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 5, 16, 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            if (icon case final icon?)
              SizedBox.square(
                dimension: 36,
                child: Icon(icon, color: AppPalette.on(context).accent),
              )
            else
              const Shell(size: 36),
            if (time case final time?) ClockText(time, style: _style),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _style),
            ),
          ],
        ),
      ),
    ),
  );
}

/// On a photo of something: there's a sound with it.
class WithSound extends StatelessWidget {
  const WithSound({super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const ShapeDecoration(color: Color(0xF2FFFFFF), shape: StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 11, 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          const Shell(size: 22),
          Text(
            tr('With sound'),
            style: const TextStyle(
              color: Color(0xFF211A16),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      style: IconButton.styleFrom(
        backgroundColor: colors.secondaryContainer,
        foregroundColor: colors.onSecondaryContainer,
        fixedSize: const Size.square(48),
      ),
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }
}

/// A sound by itself: play, its wave and how long it is.
class SoundLine extends StatelessWidget {
  const SoundLine(this.replay, {super.key});

  final Replay replay;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 14,
    children: [
      PlayButton(replay, size: 54),
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            WaveSlider(replay, height: 40, steps: false),
            const SizedBox(height: 2),
            ReplayTimes(replay),
          ],
        ),
      ),
    ],
  );
}

/// The same on a card.
class SoundCard extends StatelessWidget {
  const SoundCard(this.replay, {super.key});

  final Replay replay;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.fromLTRB(14, 14, 16, 12), child: SoundLine(replay)),
  );
}
