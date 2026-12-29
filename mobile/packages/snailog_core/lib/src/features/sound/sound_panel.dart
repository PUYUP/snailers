import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'sound_piece.dart';
import 'sound_recorder.dart';
import 'sound_saved_page.dart';
import 'sound_widgets.dart';

/// What's being recorded: that it's heard, who hears it, and the way to pause or to stop.
class SoundPanel extends ConsumerWidget {
  const SoundPanel({required this.live, super.key});

  /// Others are watching.
  final bool live;

  static Future<void> open(BuildContext context, {required bool live}) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final heard = await showModalBottomSheet<List<SoundOf>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: false,
      builder: (_) => SoundPanel(live: live),
    );
    if (heard != null) tellKept(messenger, navigator, heard);
  }

  /// It's on this phone now, with the way to hear it.
  static void tellKept(
    ScaffoldMessengerState messenger,
    NavigatorState navigator,
    List<SoundOf> heard,
  ) {
    if (heard.isEmpty || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(tr('Your sound is kept on this phone.')),
          persist: false,
          action: SnackBarAction(
            label: tr('Listen'),
            onPressed: () {
              if (navigator.mounted) unawaited(navigator.push<void>(SoundSavedPage.route(heard)));
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = ref.watch(soundRecorderProvider);
    final recorder = ref.watch(soundRecorderProvider.notifier);
    final paused = now.phase == SoundPhase.paused;
    final busy = now.phase == SoundPhase.starting;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        paused ? tr('Recording is paused') : tr('Recording your sound'),
                        style: theme.textTheme.titleSmall?.copyWith(color: colors.primary),
                      ),
                      RecordedTime(
                        style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: tr('Close'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 44,
              child: ValueListenableBuilder(
                valueListenable: recorder.wave,
                builder: (_, wave, _) => CustomPaint(
                  painter: WavePainter([
                    for (var i = wave.length; i < 56; i++) 0,
                    ...wave,
                  ], color: paused ? colors.outline : amberWave(context)),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (now.problem case final problem?)
              _Line(icon: Icons.error_outline_rounded, text: problem, wrong: true)
            else
              _Line(icon: Icons.mic_none_rounded, text: tr('This phone listens')),
            _Line(
              icon: Icons.lock_outline_rounded,
              text: live
                  ? tr('Whoever watches live doesn’t hear this')
                  : tr('Only kept on this phone'),
            ),
            const SizedBox(height: 16),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.secondaryContainer,
                      foregroundColor: colors.onSecondaryContainer,
                    ),
                    onPressed: busy ? null : (paused ? recorder.resume : recorder.pause),
                    child: Text(paused ? tr('Resume') : tr('Pause')),
                  ),
                ),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                    ),
                    onPressed: busy ? null : () => unawaited(_stop(context, recorder)),
                    icon: const Icon(Icons.stop_rounded),
                    label: Text(tr('Stop')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _stop(BuildContext context, SoundRecorder recorder) async {
    final navigator = Navigator.of(context);
    final heard = await recorder.stop();
    if (navigator.mounted) navigator.pop(heard);
  }
}

/// Of the wave while it's recorded: the shell's own, darker on white so it can be seen.
Color amberWave(BuildContext context) => Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFFF5B63F)
    : const Color(0xFFDD9A23);

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text, this.wrong = false});

  final IconData icon;
  final String text;
  final bool wrong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = wrong ? theme.colorScheme.error : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Icon(icon, size: 21, color: color ?? theme.colorScheme.primary),
          Expanded(
            child: Text(text, style: theme.textTheme.bodyLarge?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}
