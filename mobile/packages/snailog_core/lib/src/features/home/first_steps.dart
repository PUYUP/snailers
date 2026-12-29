import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show Home, KindEnum;

import '../../core/storage/preferences.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/confetti.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../../i18n/tr.dart';

/// [unknown]: this device hasn't shown them; [started] once it did, until they're all done
/// or skipped.
enum StepsState { unknown, started, finished }

class FirstStepsController extends Notifier<StepsState> {
  static const _key = 'first_steps';

  @override
  StepsState build() =>
      StepsState.values.asNameMap()[ref.watch(preferencesProvider)?.getString(_key)] ??
      StepsState.unknown;

  void _keep(StepsState next) {
    state = next;
    ref.read(preferencesProvider)?.setString(_key, next.name);
  }

  void start() => _keep(StepsState.started);
  void finish() => _keep(StepsState.finished);

  void forget() {
    state = StepsState.unknown;
    ref.read(preferencesProvider)?.remove(_key);
  }
}

final firstStepsProvider = NotifierProvider<FirstStepsController, StepsState>(
  FirstStepsController.new,
);

/// What a new member does first, a stamp for each: something to make with, something made,
/// and making it live. The snail waits at the next one.
class FirstSteps extends ConsumerStatefulWidget {
  const FirstSteps({required this.home, required this.materials, required this.onOpen, super.key});

  final Home home;

  /// What the hobby calls its materials.
  final String materials;
  final ValueChanged<String> onOpen;

  @override
  ConsumerState<FirstSteps> createState() => _FirstStepsState();
}

class _FirstStepsState extends ConsumerState<FirstSteps> {
  late final List<bool> _before = _done(widget.home);

  static List<bool> _done(Home home) => [
    home.materials.count + home.tools.count > 0,
    home.creations.count > 0,
    home.beenLive,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(firstStepsProvider) == StepsState.unknown) {
        ref.read(firstStepsProvider.notifier).start();
      }
    });
  }

  @override
  void didUpdateWidget(FirstSteps old) {
    super.didUpdateWidget(old);
    final done = _done(widget.home).where((step) => step).length;
    if (done > _done(old.home).where((step) => step).length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) celebrate(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done(widget.home);
    final next = done.indexOf(false);
    final steps = [
      (
        stamp: tr('Stocked'),
        ink: const Color(0xFF2F6B3A),
        icon: Icons.inventory_2_outlined,
        title: tr('What do you make things with?'),
        body: tr('Add one thing you love using. It counts down as you use it up.'),
        button: tr('Add my first one'),
        route: Routes.newItem(KindEnum.consumable),
      ),
      (
        stamp: tr('Made it'),
        ink: const Color(0xFF5B43A8),
        icon: Icons.auto_stories_outlined,
        title: tr('Now show what you made'),
        body: tr('Anything counts, old or new. Snap it, and stick on what you used.'),
        button: tr('Add a paper journal'),
        route: Routes.newItem(KindEnum.creation),
      ),
      (
        stamp: tr('Live'),
        ink: const Color(0xFFA33A2C),
        icon: Icons.radio_button_checked,
        title: tr('Let others watch it grow'),
        body: tr('Going live takes photos while you work. No video, no talking.'),
        button: tr('Try going live'),
        route: Routes.live,
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: TapedSheet(
        color: AppTheme.print,
        tape: const Color(0xFF8DB36B),
        pattern: WashiPattern.hearts,
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
        child: Theme(
          data: AppTheme.onPaper(context),
          child: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              final step = next < 0 ? null : steps[next];
              final steady = ref.read(firstStepsProvider.notifier);
              final heading = Text(
                next < 0 ? tr('All three stamps!') : tr('Three stamps to start'),
                style: AppTheme.handwritten(fontSize: 27, color: theme.colorScheme.onSurface),
              );
              final skip = next < 0
                  ? null
                  : TextButton(
                      onPressed: steady.finish,
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.onSurfaceVariant,
                        textStyle: theme.textTheme.titleSmall,
                      ),
                      child: Text(tr('Skip')),
                    );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (largeLetters(context)) ...[
                    heading,
                    if (skip != null) Align(alignment: Alignment.centerRight, child: skip),
                  ] else
                    Row(
                      children: [
                        Expanded(child: heading),
                        ?skip,
                      ],
                    ),
                  const SizedBox(height: 4),
                  // The snail stands on the next empty place; when all are filled, on the last.
                  AnimatedAlign(
                    alignment: Alignment((next < 0 ? 2 : next) - 1.0, 0),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 1100),
                    curve: Curves.easeInOutCubic,
                    child: const FractionallySizedBox(
                      widthFactor: 1 / 3,
                      child: Center(
                        heightFactor: 1,
                        child: ExcludeSemantics(child: Snail(width: 44)),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (index, step) in steps.indexed)
                        Expanded(
                          child: _Place(
                            stamp: step.stamp,
                            ink: step.ink,
                            icon: step.icon,
                            filled: done[index],
                            fresh: !_before[index],
                            here: index == next,
                            turn: const [-0.16, 0.1, -0.08][index],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    step?.title ?? tr('You know your way around'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    step?.body ?? tr('Your stats start counting from here. Have fun making.'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: step == null ? steady.finish : () => widget.onOpen(step.route),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    child: Text(step?.button ?? tr('Let’s go')),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Where a stamp goes: a dashed ring, then the stamp that comes down on it.
class _Place extends StatelessWidget {
  const _Place({
    required this.stamp,
    required this.ink,
    required this.icon,
    required this.filled,
    required this.fresh,
    required this.here,
    required this.turn,
  });

  final String stamp;
  final Color ink;
  final IconData icon;
  final bool filled;

  /// It wasn't there when the page was opened: it's stamped while they look.
  final bool fresh;
  final bool here;
  final double turn;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label:
          '$stamp, ${filled
              ? tr('done')
              : here
              ? tr('next')
              : tr('to do')}',
      excludeSemantics: true,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 86),
          child: AspectRatio(
            aspectRatio: 1,
            child: filled
                ? TweenAnimationBuilder<double>(
                    tween: Tween(begin: fresh ? 0 : 1, end: 1),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 420),
                    curve: Curves.easeInCubic,
                    builder: (_, t, child) => Opacity(
                      opacity: t,
                      child: Transform.rotate(
                        angle: turn,
                        child: Transform.scale(scale: 1.9 - 0.9 * t, child: child),
                      ),
                    ),
                    child: CustomPaint(
                      painter: _RingPainter(ink, dashed: false),
                      child: Padding(
                        padding: const EdgeInsets.all(13),
                        child: FittedBox(
                          child: Column(
                            children: [
                              Icon(icon, size: 24, color: ink),
                              Text(
                                stamp.toUpperCase(),
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: ink,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: _RingPainter(here ? colors.primary : colors.outline, dashed: true),
                    child: Icon(
                      icon,
                      size: 28,
                      color: here ? colors.primary : colors.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.color, {required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 3;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = dashed ? 2 : 3.2;
    if (!dashed) {
      canvas
        ..drawCircle(center, radius, line)
        ..drawCircle(center, radius - 5, line..strokeWidth = 1.2);
      return;
    }
    const dashes = 22;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        i * 2 * math.pi / dashes,
        math.pi / dashes,
        false,
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.color != color || old.dashed != dashed;
}
