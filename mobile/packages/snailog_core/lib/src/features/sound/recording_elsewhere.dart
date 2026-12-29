import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import 'sound_piece.dart';
import 'sound_recorder.dart';
import 'sound_widgets.dart';

/// Someone who's live and looks something up meanwhile is still being recorded: that's never
/// out of sight, and one tap leads back.
class RecordingElsewhere extends ConsumerWidget {
  const RecordingElsewhere({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final about = ref.watch(soundRecorderProvider.select((now) => now.on ? now.about : null));
    if (about == null || about.kind != SoundKind.live) return const SizedBox.shrink();
    final router = ref.watch(routerProvider);
    final there = Routes.liveSession(about.id);
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        if (router.routerDelegate.currentConfiguration.uri.path == there) {
          return const SizedBox.shrink();
        }
        final theme = Theme.of(context);
        return Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.only(left: 12, bottom: MediaQuery.paddingOf(context).bottom + 88),
            child: Semantics(
              button: true,
              label: tr('Recording your sound'),
              child: Material(
                color: theme.colorScheme.surfaceContainerLow,
                elevation: 3,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => unawaited(router.push(there)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(5, 5, 16, 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: [
                        const ListeningShell(size: 38),
                        RecordedTime(style: theme.textTheme.titleSmall),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
