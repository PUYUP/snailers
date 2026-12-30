import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/preferences.dart';
import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../video/video_recorder.dart';
import 'microphone.dart';
import 'sound_panel.dart';
import 'sound_piece.dart';
import 'sound_recorder.dart';
import 'sound_widgets.dart';
import 'sounds.dart';
import 'two/arrivals.dart';
import 'two/far_phone.dart';

/// How long it is; whether some of it is here to be heard, or all of it is still to come.
typedef _Kept = ({int ms, bool here});

/// The shell to record with: one tap and it listens. Tapped while it does, or when there's sound
/// with this already, it shows that and what can be done with it. Nothing where there's no
/// microphone.
mixin _Records<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  SoundAbout get about;
  String get title;

  /// Whether they've been told how to stop it.
  static const _known = 'sound.stop.known';

  bool get isThere => ref.watch(microphoneProvider).isThere;

  /// The second phone was stopped over there: that ends it here too. An open panel shows it.
  void hearsTheEnd() => ref.listen(soundRecorderProvider, (before, next) {
    if (before?.far?.phase != FarPhase.over || next.on) return;
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    final comes = ref.read(soundRecorderProvider.notifier).comes;
    SoundPanel.tellKept(
      ScaffoldMessenger.of(context),
      Navigator.of(context, rootNavigator: true),
      const [],
      comes: comes,
    );
  });

  /// What there is with this already.
  _Kept? get kept {
    final (here, coming) = (ref.watch(soundOfProvider(about)), ref.watch(comingOfProvider(about)));
    if (here == null && coming == null) return null;
    return (ms: (here?.ms ?? 0) + (coming ?? 0), here: here != null);
  }

  Future<void> tapped(_Kept? kept) async {
    final tell = voiceOf(context);
    // The microphone is the video's until that's over, unless another phone listens.
    if (ref.read(videoRecorderProvider).on && ref.read(soundRecorderProvider).far == null) {
      return tell(tr('A video is being recorded. After it you can record your sound here.'));
    }
    final preferences = ref.read(preferencesProvider);
    if (kept != null || ref.read(soundRecorderProvider).on) {
      // They found how to stop it.
      if (ref.read(soundRecorderProvider).on) unawaited(preferences?.setBool(_known, true));
      if (!await SoundPanel.open(context, about) || !mounted) return;
    }
    if (await ref.read(soundRecorderProvider.notifier).start(about, title: title)) {
      if (!(preferences?.getBool(_known) ?? false)) {
        tell(tr('Your sound is recorded. Tap the shell again to pause or stop.'));
      }
      return;
    }
    if (ref.read(soundRecorderProvider).problem case final problem?) tell(problem);
  }

  String said(_Kept? kept) => switch (ref.watch(soundRecorderProvider.select((now) => now.phase))) {
    SoundPhase.idle when kept != null => '${tr('Recorded so far')}: ${clockText(kept.ms)}',
    SoundPhase.idle => tr('Record your sound'),
    SoundPhase.starting => tr('One moment…'),
    SoundPhase.paused => tr('Recording is paused'),
    _ => tr('Recording your sound'),
  };
}

/// What it does; or how long already, while it listens and when there's something to hear.
class _Label extends StatelessWidget {
  const _Label({required this.on, required this.kept, required this.style, this.idle});

  final bool on;
  final _Kept? kept;
  final TextStyle? style;

  /// What it says when there's nothing yet, if more fits than on the stage.
  final String? idle;

  @override
  Widget build(BuildContext context) {
    if (on) return RecordedTime(style: style);
    final kept = this.kept;
    if (kept == null) {
      return Text(idle ?? tr('Record'), maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    }
    final size = style?.fontSize ?? 14;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          kept.here ? Icons.play_arrow_rounded : Icons.phone_android_rounded,
          size: size * (kept.here ? 1.35 : 1.1),
          color: style?.color,
        ),
        SizedBox(width: kept.here ? 1 : 4),
        ClockText(kept.ms, style: style),
      ],
    );
  }
}

/// Beside the stage of who is live: the shell with what it does, or how long already, under it.
class StageRecordButton extends ConsumerStatefulWidget {
  const StageRecordButton({required this.about, required this.title, super.key});

  final SoundAbout about;
  final String title;

  static const width = 68.0;
  static const height = 66.0;

  /// As large as the other buttons of the stage.
  static const shell = 44.0;

  @override
  ConsumerState<StageRecordButton> createState() => _StageRecordButtonState();
}

class _StageRecordButtonState extends ConsumerState<StageRecordButton>
    with _Records<StageRecordButton> {
  @override
  SoundAbout get about => widget.about;
  @override
  String get title => widget.title;

  @override
  Widget build(BuildContext context) {
    if (!isThere) return const SizedBox.shrink();
    hearsTheEnd();
    final theme = Theme.of(context);
    final on = ref.watch(soundRecorderProvider.select((now) => now.on));
    // The video has the sound then; a tap says so.
    final rests = !on && ref.watch(videoRecorderProvider.select((now) => now.on));
    final kept = this.kept;
    // Small: the shell is what matters, this only has to be readable.
    final style = theme.textTheme.labelSmall?.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      height: 1.2,
      letterSpacing: 0,
    );
    return Semantics(
      button: true,
      label: said(kept),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(tapped(kept)),
        child: AnimatedOpacity(
          opacity: rests ? 0.4 : 1,
          duration: const Duration(milliseconds: 200),
          child: SizedBox(
            width: StageRecordButton.width,
            height: StageRecordButton.height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                const ListeningShell(size: StageRecordButton.shell, stops: true),
                const SizedBox(height: 5),
                ExcludeSemantics(
                  child: Container(
                    height: 17,
                    padding: on
                        ? const EdgeInsets.symmetric(horizontal: 6)
                        : kept != null
                        ? const EdgeInsets.only(left: 3, right: 6)
                        : EdgeInsets.zero,
                    decoration: on || kept != null
                        ? ShapeDecoration(
                            color: on
                                ? theme.colorScheme.secondaryContainer
                                : theme.colorScheme.surfaceContainerLow,
                            shape: const StadiumBorder(),
                          )
                        : null,
                    child: Center(
                      widthFactor: 1,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _Label(on: on, kept: kept, style: style),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// In the narrow strip above a page: the shell, with what it does or how long already beside it.
class TableRecordButton extends ConsumerStatefulWidget {
  const TableRecordButton({required this.about, required this.title, super.key});

  final SoundAbout about;
  final String title;

  @override
  ConsumerState<TableRecordButton> createState() => _TableRecordButtonState();
}

class _TableRecordButtonState extends ConsumerState<TableRecordButton>
    with _Records<TableRecordButton> {
  @override
  SoundAbout get about => widget.about;
  @override
  String get title => widget.title;

  @override
  Widget build(BuildContext context) {
    if (!isThere) return const SizedBox.shrink();
    hearsTheEnd();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final on = ref.watch(soundRecorderProvider.select((now) => now.on));
    final kept = this.kept;
    final style = theme.textTheme.labelLarge?.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      height: 1.2,
      color: on ? colors.onSecondaryContainer : colors.onSurface,
    );
    return Semantics(
      button: true,
      label: said(kept),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(tapped(kept)),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.centerLeft,
          child: Container(
            height: 32,
            padding: const EdgeInsets.only(left: 2, right: 12),
            decoration: ShapeDecoration(
              // Only while it's recording: otherwise the bar at the top is one clean ground.
              color: on ? colors.secondaryContainer : Colors.transparent,
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListeningShell(size: 28, stops: true),
                const SizedBox(width: 7),
                // It's the sound, not a video: that's said whatever it's doing.
                if (on || kept != null) ...[
                  Icon(Icons.mic_rounded, size: 17, color: style?.color),
                  const SizedBox(width: 3),
                ],
                Flexible(
                  child: ExcludeSemantics(
                    child: _Label(on: on, kept: kept, style: style, idle: tr('Record sound')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
