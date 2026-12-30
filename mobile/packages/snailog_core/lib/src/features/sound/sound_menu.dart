import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;

import '../../i18n/tr.dart';
import '../../ui/say.dart';
import 'aac.dart';
import 'cloud/cloud.dart';
import 'cloud/where_it_is.dart';
import 'share/sharing.dart';
import 'sound_piece.dart';
import 'sound_recorder.dart';
import 'sounds.dart';

/// What can be done with a recording, the same wherever it's shown.
class SoundMenu extends ConsumerWidget {
  const SoundMenu(
    this.sound, {
    required this.onRemove,
    this.onWatch,
    this.onWho,
    this.offers = false,
    super.key,
  });

  final SoundOf sound;

  /// To see what was made with it, and to choose who hears it: where that isn't said already.
  final VoidCallback? onWatch;
  final VoidCallback? onWho;

  /// It isn't in the cloud, and could be.
  final bool offers;

  /// [removeSound], and what has to be done for it here.
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<VoidCallback>(
    tooltip: tr('More'),
    onSelected: (what) => what(),
    itemBuilder: (_) => [
      if (onWatch case final watch?)
        PopupMenuItem(value: watch, child: Text(tr('Watch it with the sound'))),
      if (onWho case final who?) PopupMenuItem(value: who, child: Text(tr('Who can hear it?'))),
      if (offers)
        PopupMenuItem(
          value: () => ref.read(keepsSoundProvider)
              ? unawaited(ref.read(cloudProvider.notifier).want(sound.about))
              : seeSoundPlan(context),
          child: Text(tr('Keep it in the cloud too')),
        ),
      if (!sound.isHere)
        PopupMenuItem(
          value: () => unawaited(_bring(context, sound)),
          child: Text(tr('Keep it on this phone too')),
        ),
      PopupMenuItem(
        value: () => unawaited(_save(context, sound)),
        child: Text(tr('Save the sound file')),
      ),
      PopupMenuItem(value: onRemove, child: Text(tr('Delete'))),
    ],
  );
}

Future<void> _save(BuildContext context, SoundOf sound) async {
  final (tell, all) = (voiceOf(context), ProviderScope.containerOf(context, listen: false));
  final box = context.findRenderObject() as RenderBox?;
  final from = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  try {
    final store = await all.read(soundStoreProvider.future);
    if (!sound.isHere) {
      tell(tr('Getting it from the cloud…'));
      await all.read(cloudProvider.notifier).bring(sound.about);
    }
    final files = [for (final piece in sound.pieces) ?await store.file(piece.id)];
    final folder = await getTemporaryDirectory();
    final day = sound.at.toIso8601String().substring(0, 10);
    final out = File('${folder.path}/snailog-$day.m4a');
    if (await joined(files, out) == null) throw StateError('nothing to share');
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(out.path, mimeType: 'audio/mp4')],
        sharePositionOrigin: from,
      ),
    );
  } on Object catch (error) {
    debugPrint('Sounds: $error');
    tell(tr('Couldn\'t save the recording. Try again.'));
  }
}

Future<void> _bring(BuildContext context, SoundOf sound) async {
  final (tell, all) = (voiceOf(context), ProviderScope.containerOf(context, listen: false));
  tell(tr('Getting it from the cloud…'));
  try {
    await all.read(cloudProvider.notifier).bring(sound.about);
    tell(tr('It’s on this phone now.'));
  } on Object catch (error) {
    debugPrint('Sounds: $error');
    tell(tr('That didn’t work. Try again in a moment.'));
  }
}

/// Deletes one stretch of a recording when they're sure of it, everywhere. What others hear of
/// it goes along when that's excerpts: they could be of this one.
Future<void> removeSoundPiece(
  BuildContext context,
  SoundPiece piece, {
  VoidCallback? onSure,
}) async {
  final all = ProviderScope.containerOf(context, listen: false);
  final sound = await all.read(soundsProvider.notifier).of(piece.about);
  if (!context.mounted || sound == null) return;
  if (sound.pieces.length == 1 && !all.read(soundRecorderProvider).on) {
    return removeSound(context, sound, onSure: onSure);
  }
  final excerpts = switch (all.read(heardByProvider(piece.about))) {
    (:final others, :final full, held: _, waits: _) => others && !full,
  };
  final cloud = piece.cloud == CloudPlace.kept;
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Delete this recording?')),
      content: Text(
        [
          if (piece.here && cloud)
            tr('It’s on this phone and in the cloud. What you made stays as it is.')
          else if (cloud)
            tr('It’s in the cloud, and gone for good then. What you made stays as it is.')
          else
            tr('It’s only on this phone, so it’s gone for good. What you made stays as it is.'),
          if (excerpts) tr('Others won’t hear the excerpts any more either.'),
        ].join(' '),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('Delete')),
        ),
      ],
    ),
  );
  if (sure != true) return;
  onSure?.call();
  if (excerpts) await all.read(sharingProvider.notifier).takeBack(piece.about);
  await all.read(cloudProvider.notifier).throwAway(piece);
  all.read(soundRecorderProvider.notifier).forget(piece);
}

enum _From { here, cloud, everywhere }

/// Deletes it when they're sure of it: everywhere; or only from here, or from the cloud, when it's in both.
Future<void> removeSound(BuildContext context, SoundOf sound, {VoidCallback? onSure}) async {
  final all = ProviderScope.containerOf(context, listen: false);
  final by = all.read(heardByProvider(sound.about));
  final (cloud, both) = (sound.partInCloud, sound.isHere && sound.inCloud);
  final from = await showDialog<_From>(
    context: context,
    builder: (context) {
      TextButton button(_From from, String label) => TextButton(
        style: from == _From.everywhere
            ? TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error)
            : null,
        onPressed: () => Navigator.pop(context, from),
        child: Text(label),
      );
      return AlertDialog(
        title: Text(tr('Delete this recording?')),
        content: Text(
          [
            if (both)
              tr('It’s on this phone and in the cloud. What you made stays as it is.')
            else if (cloud)
              tr('It’s in the cloud, and gone for good then. What you made stays as it is.')
            else
              tr('It’s only on this phone, so it’s gone for good. What you made stays as it is.'),
            if (by.others && by.full)
              tr('Out of the cloud, others won’t hear it any more either.')
            else if (by.others)
              tr('Others won’t hear the excerpts any more either.'),
          ].join(' '),
        ),
        actionsOverflowButtonSpacing: 2,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          if (both) ...[
            button(_From.here, tr('Only from this phone')),
            button(_From.cloud, tr('Only from the cloud')),
            button(_From.everywhere, tr('Everywhere')),
          ] else
            button(_From.everywhere, tr('Delete')),
        ],
      );
    },
  );
  if (from == null || !context.mounted) return;
  onSure?.call();
  final clouds = all.read(cloudProvider.notifier);
  if (from == _From.here) return clouds.letGo(sound.about);
  if (by.others && (by.full || from == _From.everywhere)) {
    await all.read(sharingProvider.notifier).takeBack(sound.about);
  }
  if (cloud || sound.goesToCloud) await clouds.takeOut(sound.about);
  if (from == _From.everywhere) await all.read(soundsProvider.notifier).remove(sound);
}
