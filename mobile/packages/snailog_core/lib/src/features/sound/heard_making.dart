import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Ink;

import '../../i18n/tr.dart';
import '../../ui/brand.dart';
import '../../ui/responsive.dart';
import '../canvas/canvas_page.dart' show journalTable;
import '../canvas/recording.dart' show MakingStep;
import '../canvas/recording_player.dart';
import '../canvas/things.dart';
import 'course.dart';
import 'replay.dart';
import 'sound_piece.dart';
import 'sound_source.dart';
import 'sound_widgets.dart';

/// What was done in a step of a digital page.
String stepName(Type kind) => switch (kind) {
  const (Tape) => tr('Washi'),
  const (Sticker) => tr('Stickers'),
  const (Photo) => tr('Photo'),
  const (Frame) => tr('Shapes'),
  const (Words) => tr('Text'),
  _ => tr('Pen'),
};

/// How a digital page was made, with the sound of then: one's own, or what someone lets others
/// hear of it.
class HeardMakingPage extends ConsumerStatefulWidget {
  const HeardMakingPage({
    required this.title,
    required this.pieces,
    required this.load,
    this.excerpts = false,
    this.still,
    this.onVideo,
    super.key,
  });

  final String title;
  final List<SoundPiece> pieces;

  /// How it was made; null when that isn't to be seen.
  final Future<Playable?> Function() load;

  /// The sounds are only parts of it: those one after the other, and nothing in between.
  final bool excerpts;

  /// The page itself, in place of how it was made.
  final Widget? still;
  final VoidCallback? onVideo;

  @override
  ConsumerState<HeardMakingPage> createState() => _HeardMakingPageState();
}

class _HeardMakingPageState extends ConsumerState<HeardMakingPage> with TickerProviderStateMixin {
  Playable? _playable;
  Replay? _replay;
  List<MakingStep> _steps = const [];
  late final AppLifecycleListener _seen = AppLifecycleListener(onHide: () => _replay?.pause());

  @override
  void initState() {
    super.initState();
    _seen;
    unawaited(_load());
  }

  Future<void> _load() async {
    Playable? found;
    try {
      found = await widget.load();
    } on Object catch (error) {
      debugPrint('journal: only the sound: $error');
    }
    if (!mounted) return found?.dispose();
    final recording = found?.recording;
    final pieces = widget.pieces;
    _steps = [
      for (final step in recording?.steps ?? const <MakingStep>[])
        if (!widget.excerpts ||
            pieces.any((one) => one.began <= step.when && step.when < one.ended))
          step,
    ];
    final steps = [for (final step in _steps) step.when];
    final course = widget.excerpts
        ? Course.excerpts(pieces, steps: steps)
        : Course(pieces: pieces, moments: recording?.moments ?? const [], steps: steps);
    setState(() {
      _playable = found;
      _replay = replayOf(ref, this, course)..play();
    });
  }

  @override
  void dispose() {
    _seen.dispose();
    _replay?.dispose();
    _playable?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (playable, replay) = (_playable, _replay);
    return Scaffold(
      backgroundColor: journalTable(context),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  _Round(
                    icon: Icons.close_rounded,
                    spoken: tr('Close'),
                    onTap: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: replay == null || playable == null
                        ? Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium,
                          )
                        : _StepName(replay, _steps, title: widget.title),
                  ),
                  if (widget.onVideo case final onVideo?)
                    _Round(
                      icon: Icons.movie_creation_outlined,
                      spoken: tr('Video'),
                      onTap: playable == null
                          ? null
                          : () {
                              replay?.pause();
                              onVideo();
                            },
                    )
                  else
                    const SizedBox(width: 44),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Center(
                  child: replay == null
                      ? const CircularProgressIndicator()
                      : playable == null
                      ? widget.still ?? const Shell(size: 96)
                      : AspectRatio(
                          aspectRatio:
                              playable.recording.size.width / playable.recording.size.height,
                          child: HeardPage(playable, replay),
                        ),
                ),
              ),
            ),
            Material(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  child: ReadableWidth(
                    child: replay == null
                        ? SizedBox(width: double.infinity, height: ReplayControls.height(context))
                        : ReplayControls(replay),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.spoken, required this.onTap});

  final IconData icon;
  final String spoken;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: spoken,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(dimension: 44, child: Icon(icon, size: 21)),
      ),
    ),
  );
}

/// What was being done, and which step of how many that is.
class _StepName extends StatelessWidget {
  const _StepName(this.replay, this.steps, {required this.title});

  final Replay replay;
  final List<MakingStep> steps;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: replay.position,
      builder: (context, _, _) {
        final step = replay.course.stepAt(replay.at);
        return Column(
          children: [
            Text(
              step < 0 || step >= steps.length ? title : stepName(steps[step].kind),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
            if (steps.isNotEmpty)
              Text(
                tr('Step {x} of {count}', {'x': math.max(1, step + 1), 'count': steps.length}),
                style: theme.textTheme.bodySmall,
              ),
          ],
        );
      },
    );
  }
}
