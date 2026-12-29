import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/say.dart';
import 'microphone.dart';
import 'sound_panel.dart';
import 'sound_piece.dart';
import 'sound_recorder.dart';
import 'sound_widgets.dart';
import 'sounds.dart';

/// The shell to record with: one tap and it listens. Tapped while it does, it shows what can be
/// done with it. Nothing where there's no microphone.
mixin _Records<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  SoundAbout get about;
  String get title;
  VoidCallback? get onStopped => null;

  bool get isThere => ref.watch(microphoneProvider).isThere;

  Future<void> tapped() async {
    final now = ref.read(soundRecorderProvider);
    if (now.on) return SoundPanel.open(context, live: about.kind == SoundKind.live);
    final tell = voiceOf(context);
    if (await ref.read(soundRecorderProvider.notifier).start(about, title: title)) return;
    if (ref.read(soundRecorderProvider).problem case final problem?) tell(problem);
  }

  String get said => switch (ref.watch(soundRecorderProvider.select((now) => now.phase))) {
    SoundPhase.idle => tr('Record your sound'),
    SoundPhase.paused => tr('Recording is paused'),
    _ => tr('Recording your sound'),
  };
}

/// Beside the stage of who is live: the shell with what it does, or how long already, under it.
class StageRecordButton extends ConsumerStatefulWidget {
  const StageRecordButton({required this.about, required this.title, super.key});

  final SoundAbout about;
  final String title;

  static const width = 68.0;
  static const height = 86.0;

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
    final theme = Theme.of(context);
    final on = ref.watch(soundRecorderProvider.select((now) => now.on));
    final style = theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.2);
    return Semantics(
      button: true,
      label: said,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(tapped()),
        child: SizedBox(
          width: StageRecordButton.width,
          height: StageRecordButton.height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              const ListeningShell(),
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: Container(
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: on
                      ? ShapeDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          shape: const StadiumBorder(),
                        )
                      : null,
                  child: Center(
                    widthFactor: 1,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: on
                          ? RecordedTime(style: style)
                          : Text(tr('Record'), maxLines: 1, style: style),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// On the table beside a page: the shell, and while it listens how long already.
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
    final theme = Theme.of(context);
    final on = ref.watch(soundRecorderProvider.select((now) => now.on));
    // Until someone knows what the shell is for.
    final fresh = ref.watch(soundsProvider.select((all) => all.value?.isEmpty ?? false));
    final style = theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800);
    return Semantics(
      button: true,
      label: said,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(tapped()),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: on || fresh
                ? ShapeDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    shape: const StadiumBorder(),
                    shadows: const [
                      BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
                    ],
                  )
                : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListeningShell(size: 46),
                if (on || fresh)
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 14),
                      child: on ? RecordedTime(style: style) : Text(tr('Record'), style: style),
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
