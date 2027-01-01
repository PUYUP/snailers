import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../canvas/canvas_page.dart' show openSoundsWith;
import '../../theme/palette.dart';
import 'cloud/cloud.dart';
import 'cloud/where_it_is.dart';
import 'course.dart';
import 'replay.dart';
import 'share/sharing.dart';
import 'share/who_hears.dart';
import 'sound_menu.dart';
import 'sound_piece.dart';
import 'sound_recorder.dart';
import 'sound_saved_page.dart';
import 'sound_source.dart';
import 'sound_widgets.dart';
import 'sounds.dart';
import 'two/arrivals.dart';
import 'two/far_phone.dart';
import 'two/record_with.dart';

/// The sound that belongs to what someone is at. While it's recorded: that it's heard, who hears
/// it, and the way to pause or to stop. Otherwise what there is by now, to hear it or to go on
/// with it: whoever comes back to their journal finds it here.
class SoundPanel extends ConsumerStatefulWidget {
  const SoundPanel(this.about, {this.finished = false, super.key});

  final SoundAbout about;

  /// Nothing is added to it from here: it's to be watched with its sound instead.
  final bool finished;

  /// True when they want to record, or go on with it; when it's [finished], to watch it.
  static Future<bool> open(BuildContext context, SoundAbout about, {bool finished = false}) async =>
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: false,
        builder: (_) => SoundPanel(about, finished: finished),
      ) ??
      false;

  /// It's on this phone now, with the way to hear it; or it [comes] from the other one.
  static void tellKept(
    ScaffoldMessengerState messenger,
    NavigatorState navigator,
    List<SoundOf> heard, {
    bool comes = false,
  }) {
    if (!messenger.mounted) return;
    if (comes) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(tr('Your sound comes here from the second phone by itself.'))),
        );
      return;
    }
    if (heard.isEmpty) return;
    messenger
      ..removeCurrentSnackBar()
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
  ConsumerState<SoundPanel> createState() => _SoundPanelState();
}

class _SoundPanelState extends ConsumerState<SoundPanel> {
  /// Stopped here just now: all of it, also what was with other pages.
  List<SoundOf>? _heard;

  Future<void> _stop() async {
    final heard = await ref.read(soundRecorderProvider.notifier).stop();
    if (mounted && heard.isNotEmpty) setState(() => _heard = heard);
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(soundRecorderProvider.select((now) => now.on));
    final own = ref.watch(soundOfProvider(widget.about));
    final coming = ref.watch(comingOfProvider(widget.about));
    if (on && !widget.finished) {
      return _Recording(live: widget.about.kind == SoundKind.live, onStop: _stop);
    }
    final all = _heard ?? [?own];
    if (all.isEmpty && coming == null) {
      // Not a moment of it was heard: there's nothing to show.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && (ModalRoute.isCurrentOf(context) ?? false)) Navigator.pop(context);
      });
    }
    return _SoFar(
      all,
      about: widget.about,
      coming: coming,
      finished: widget.finished,
      onRemoved: () => setState(() => _heard = null),
      key: ValueKey(
        [
          for (final sound in all)
            for (final piece in sound.pieces) piece.id,
        ].join(' '),
      ),
    );
  }
}

/// It listens, or waits for it.
class _Recording extends ConsumerWidget {
  const _Recording({required this.live, required this.onStop});

  /// Others are watching.
  final bool live;
  final Future<void> Function() onStop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = ref.watch(soundRecorderProvider);
    final recorder = ref.watch(soundRecorderProvider.notifier);
    final paused = now.phase == SoundPhase.paused;
    final far = now.far;
    final asks = far?.phase == FarPhase.asking;
    final busy = now.phase == SoundPhase.starting && !asks;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Head(
              asks
                  ? tr('Waiting for the second phone…')
                  : paused
                  ? tr('Recording is paused')
                  : tr('Recording your sound'),
              time: RecordedTime(style: _Head.style(theme)),
            ),
            if (now.before > 0)
              Text(
                tr('{time} of it is from before', {'time': clockText(now.before)}),
                style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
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
                  ], color: paused ? colors.outline : soundWave(context)),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (now.problem case final problem?)
              _Line(icon: Icons.error_outline_rounded, text: problem, wrong: true)
            else if (far == null)
              _Line(
                icon: Icons.mic_none_rounded,
                text: tr('This phone listens'),
                action: tr('Use 2 phones'),
                onAction: () => unawaited(RecordWith.open(context)),
              )
            else ...[
              _Line(
                icon: switch (far.phase) {
                  FarPhase.asking => Icons.phone_android_rounded,
                  FarPhase.silent => Icons.cloud_off_outlined,
                  _ => Icons.mic_none_rounded,
                },
                text: switch (far.phase) {
                  FarPhase.asking => tr(
                    'Open snailog on the second phone, with the same account. It asks by itself.',
                  ),
                  FarPhase.silent => tr('The second phone can’t be reached. It goes on by itself.'),
                  _ => switch (far.battery) {
                    final percent? => tr('The second phone listens · battery {percent}%', {
                      'percent': percent,
                    }),
                    null => tr('The second phone listens'),
                  },
                },
              ),
              if (far.phase case FarPhase.asking || FarPhase.silent)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 21),
                    child: TextButton(
                      onPressed: () => unawaited(recorder.useThis()),
                      child: Text(tr('Use this phone')),
                    ),
                  ),
                ),
            ],
            _Line(
              icon: Icons.lock_outline_rounded,
              text: live
                  ? tr('Whoever watches live doesn’t hear this')
                  : ref.watch(keepsSoundProvider) &&
                        ref.watch(cloudProvider.select((now) => now.all))
                  ? tr('Kept on this phone, and then in the cloud')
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
                    onPressed: busy || asks ? null : (paused ? recorder.resume : recorder.pause),
                    child: Text(paused ? tr('Resume') : tr('Pause')),
                  ),
                ),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                    ),
                    onPressed: busy ? null : () => unawaited(onStop()),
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
}

/// What it's at and how long already, and the way out.
class _Head extends StatelessWidget {
  const _Head(this.text, {required this.time, this.menu});

  final String text;
  final Widget time;
  final Widget? menu;

  static TextStyle? style(ThemeData theme) =>
      theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary),
              ),
              time,
            ],
          ),
        ),
        ?menu,
        IconButton.filledTonal(
          tooltip: tr('Close'),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

/// What was recorded until now.
class _SoFar extends ConsumerStatefulWidget {
  const _SoFar(
    this.sounds, {
    required this.about,
    required this.coming,
    required this.finished,
    required this.onRemoved,
    super.key,
  });

  final List<SoundOf> sounds;
  final SoundAbout about;
  final bool finished;
  final VoidCallback onRemoved;

  /// So many milliseconds of it are still on their way from the second phone; null: nothing is.
  final int? coming;

  @override
  ConsumerState<_SoFar> createState() => _SoFarState();
}

class _SoFarState extends ConsumerState<_SoFar> with SingleTickerProviderStateMixin {
  late final Replay _replay = replayOf(
    ref,
    this,
    Course.excerpts([for (final sound in widget.sounds) ...sound.pieces]),
  );
  late final AppLifecycleListener _seen = AppLifecycleListener(onHide: _replay.pause);

  @override
  void initState() {
    super.initState();
    _seen;
  }

  Future<void> _remove(SoundAbout about) async {
    final now = ref.read(soundOfProvider(about));
    if (now == null) return;
    await removeSound(context, now, onSure: _replay.pause);
    if (mounted) widget.onRemoved();
  }

  @override
  void dispose() {
    _seen.dispose();
    _replay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sounds = widget.sounds;
    final inJournal = widget.about.kind == SoundKind.page;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Head(
              widget.finished ? tr('Recording') : tr('Recorded so far'),
              time: ClockText(
                sounds.fold(widget.coming ?? 0, (sum, sound) => sum + sound.ms),
                style: _Head.style(theme),
              ),
              // Of several pages at once each has its own, in the list.
              menu: sounds.length != 1
                  ? null
                  : SoundMenu(
                      ref.watch(soundOfProvider(sounds.single.about)) ?? sounds.single,
                      onRemove: () => unawaited(_remove(sounds.single.about)),
                    ),
            ),
            if (sounds.length > 1)
              Text(
                [
                  for (final sound in sounds.take(3))
                    if (sound.title.isNotEmpty) sound.title,
                  if (sounds.length > 3) '…',
                ].join(' · '),
                style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
              ),
            if (sounds.isNotEmpty) ...[const SizedBox(height: 14), SoundLine(_replay)],
            const SizedBox(height: 14),
            if (widget.coming != null)
              _Line(
                icon: Icons.phone_android_rounded,
                text: tr('Your sound comes here from the second phone by itself.'),
              ),
            if (sounds.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: WhereItIs([
                  for (final sound in sounds) ref.watch(soundOfProvider(sound.about)) ?? sound,
                ], onLeave: _replay.pause),
              ),
              Consumer(
                builder: (context, ref, _) {
                  final by = [for (final sound in sounds) ref.watch(heardByProvider(sound.about))];
                  final others = by.where((one) => one.others).firstOrNull;
                  return _Line(
                    icon: others == null ? Icons.lock_outline_rounded : Icons.group_outlined,
                    text: heardByText(others ?? by.first),
                    action: others == null ? tr('Share') : tr('Change'),
                    onAction: () {
                      _replay.pause();
                      unawaited(
                        Navigator.of(
                          context,
                          rootNavigator: true,
                        ).push<void>(SoundSavedPage.route(sounds)),
                      );
                    },
                  );
                },
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
              onPressed: widget.finished && sounds.isEmpty
                  ? null
                  : () {
                      _replay.pause();
                      Navigator.pop(context, true);
                    },
              icon: Icon(widget.finished ? Icons.play_arrow_rounded : Icons.mic_none_rounded),
              label: Text(widget.finished ? tr('Watch it with the sound') : tr('Go on recording')),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () {
                _replay.pause();
                unawaited(
                  inJournal
                      ? openSoundsWith(context, widget.about.id)
                      : context.push(Routes.sounds),
                );
              },
              child: Text(inJournal ? tr('Recordings in this journal') : tr('All recordings')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Of the wave while it's recorded: that of the buttons, darker on white so it can be seen.
Color soundWave(BuildContext context) =>
    (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFFF5B63F)
            : const Color(0xFFDD9A23))
        .of(context);

class _Line extends StatelessWidget {
  const _Line({
    required this.icon,
    required this.text,
    this.wrong = false,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final bool wrong;
  final String? action;
  final VoidCallback? onAction;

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
          if (action case final action?)
            Semantics(
              button: true,
              child: InkWell(
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    action,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      decoration: TextDecoration.underline,
                      decorationColor: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
