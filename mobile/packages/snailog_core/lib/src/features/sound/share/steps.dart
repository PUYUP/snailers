import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart' show VisibilityEnum;

import '../../../i18n/tr.dart';
import '../../canvas/recording.dart';
import '../../canvas/shelf.dart';
import '../../canvas/showing.dart';
import '../../live/application/live_providers.dart';
import '../../live/presentation/live_moments.dart';
import '../heard_making.dart' show stepName;
import '../sound_piece.dart';
import 'excerpts.dart';

/// What was done while something was recorded; and whether others can see it already, so far as
/// that's known here.
typedef Steps = ({List<SoundStep> steps, bool seen});

final stepsOfProvider = FutureProvider.autoDispose.family<Steps, SoundAbout>((ref, about) async {
  if (about.kind == SoundKind.live) {
    final session = await ref.watch(liveSessionProvider(about.id).future);
    return (
      steps: [
        for (final entry in session.timeline)
          (
            at: entry.at.millisecondsSinceEpoch,
            name: kindOf(entry) == MomentKind.material ? materialLabel(entry) : entry.note,
            what: switch (kindOf(entry)) {
              MomentKind.photo => tr('Photo'),
              MomentKind.video => tr('Video'),
              MomentKind.note => tr('Note'),
              MomentKind.material => tr('Material used'),
            },
          ),
      ],
      seen: true,
    );
  }
  final shelf = await Shelf.open();
  final recording = await Recording.read([
    for (final key in shelf.recordedPieces(about.id)) await shelf.recordingFile(key).readAsBytes(),
  ]);
  return (
    steps: [
      for (final step in recording?.steps ?? const <MakingStep>[])
        (at: step.when, name: stepName(step.kind), what: ''),
    ],
    seen: shelf.sightOf(about.id) != VisibilityEnum.private,
  );
});
