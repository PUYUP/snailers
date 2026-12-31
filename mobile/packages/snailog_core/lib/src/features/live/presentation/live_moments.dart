import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../collection/presentation/collection_widgets.dart' show ItemThumb, runAction;
import '../../collection/presentation/labels.dart';
import '../application/live_outbox.dart';
import '../application/live_providers.dart';
import '../application/live_waiting.dart';
import '../../sound/microphone.dart';
import '../../sound/sound_list.dart';
import '../../sound/sound_menu.dart' show removeSoundPiece;
import '../../sound/sound_piece.dart';
import '../../sound/sound_recorder.dart';
import '../../sound/sound_widgets.dart' show clockText;
import '../../sound/sounds.dart';
import '../../video/video_controls.dart';
import '../../video/video_list.dart';
import '../../video/video_menu.dart';
import '../../video/video_recorder.dart';
import '../../video/videos.dart';
import '../../../i18n/tr.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/surely.dart';
import 'summary_tile.dart';

/// What sort of moment an entry is, for the maker's review.
enum MomentKind { photo, video, note, material }

MomentKind kindOf(TimelineEntry entry) => switch (entry) {
  TimelineEntry(kind: TimelineKindEnumKnown(value: TimelineKindEnumValue.material)) =>
    MomentKind.material,
  TimelineEntry(videoMs: _?) => MomentKind.video,
  TimelineEntry(image: _?) => MomentKind.photo,
  _ => MomentKind.note,
};

/// The lists of a session: its moments by kind, and the videos and the sound of it.
enum SessionList {
  photos(MomentKind.photo, 'Photos', AppTheme.butter, Icons.photo_camera_outlined),
  videos(MomentKind.video, 'Video', AppTheme.sand, Icons.videocam_outlined),
  sound(null, 'Sound', AppTheme.lilac, Icons.mic_none_rounded),
  notes(MomentKind.note, 'Notes', AppTheme.peach, Icons.notes),
  materials(MomentKind.material, 'Materials', AppTheme.sage, Icons.inventory_2_outlined);

  const SessionList(this.kind, this._label, this.color, this.icon);

  final MomentKind? kind;
  final String _label;
  String get label => tr(_label);
  final Color color;
  final IconData icon;
}

/// "2 × Cat from Cats & Friends", for a material moment.
String materialLabel(TimelineEntry entry) => [
  entry.materialName ?? tr('A private material'),
  if (entry.partName case final part?) '· $part',
  if (entry.quantity case final quantity?) '× $quantity',
].join(' ');

String _time(BuildContext context, DateTime at) =>
    MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(at.toLocal()));

/// Takes a moment back, when they're sure of it: a photo or note is removed, a material is
/// undone (stock back).
Future<void> takeBack(
  BuildContext context,
  WidgetRef ref,
  String sessionId,
  TimelineEntry entry,
) async {
  final kind = kindOf(entry);
  // Asked for first: what's behind the question can be gone by the answer.
  final actions = ref.read(liveActionsProvider);
  final sure = await surely(
    context,
    grave: kind != MomentKind.material,
    title: switch (kind) {
      MomentKind.photo => tr('Remove this photo?'),
      MomentKind.video => tr('Remove this video?'),
      MomentKind.note => tr('Remove this note?'),
      MomentKind.material => tr('Take this material back?'),
    },
    action: kind == MomentKind.material ? tr('Take back') : tr('Remove'),
    points: [
      if (kind == MomentKind.material) (Icons.inventory_2_outlined, materialLabel(entry)),
      if (kind == MomentKind.note)
        (
          Icons.notes_rounded,
          entry.note.length > 80 ? '${entry.note.substring(0, 80)}…' : entry.note,
        ),
      (Icons.timeline_rounded, tr('It leaves the timeline, also for whoever is watching.')),
      if (kind != MomentKind.material)
        forGood
      else if (entry.quantity != null)
        (Icons.undo_rounded, tr('What you used of it is in your stock again.')),
    ],
  );
  if (!sure || !context.mounted) return;
  await runAction(
    context,
    () => kind == MomentKind.material
        ? actions.undoUsage(sessionId, entry.id)
        : actions.removeUpdate(sessionId, entry.id),
  );
}

/// Under the maker's stage: the last thing they added, to undo it, and the way to every
/// moment of the session. Stays put, so it never covers the timeline.
class LastActionBar extends ConsumerWidget {
  const LastActionBar({required this.session, this.tab = SessionList.photos, super.key});

  final LiveSessionDetail session;

  /// The list to open on: the kind the stage is making right now.
  final SessionList tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final outbox = ref.watch(liveOutboxProvider);
    final waiting = outbox.waiting.where((moment) => moment.sessionId == session.id).length;
    final about = aboutLive(session.id);
    final videos = ref.watch(videosOfProvider(about));
    final video = videos.firstOrNull;
    final here = {for (final one in videos) one.id};
    // A video that's here is known better than the timeline does: until when it goes, too.
    final last = waiting > 0
        ? null
        : session.timeline.where((entry) => !here.contains(entry.id)).lastOrNull;
    final sound = ref.watch(soundOfProvider(about))?.pieces.last;
    // Whichever of them came last.
    final (at, filmed, heard) = (
      last?.at.millisecondsSinceEpoch ?? 0,
      video?.ended ?? 0,
      sound?.ended ?? 0,
    );
    TextButton removes(VoidCallback onPressed) => TextButton(
      style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
      onPressed: onPressed,
      child: Text(tr('Remove')),
    );
    if (waiting == 0 && video != null && filmed > at && filmed >= heard) {
      final going = ref.watch(videoRecorderProvider.select((now) => now.done.firstOrNull?.take));
      return _bar(
        context,
        glyph: GestureDetector(
          onTap: () => unawaited(watchVideo(context, ref, video)),
          child: VideoStill(video, size: const Size.square(36), tells: false),
        ),
        text: tr('Video · {time}', {'time': _time(context, video.at)}),
        lasts: video.ms,
        grows: video.id == going ? ref.watch(videoRecorderProvider.notifier).length : null,
        button: video.id == going ? null : removes(() => unawaited(removeVideo(context, video))),
      );
    }
    if (waiting == 0 && sound != null && heard > at) {
      return _bar(
        context,
        glyph: const _Glyph(Icons.mic_none_rounded),
        text: tr('Sound · {time}', {'time': _time(context, sound.at)}),
        lasts: sound.ms,
        button: removes(() => unawaited(removeSoundPiece(context, sound))),
      );
    }
    final kind = last == null ? null : kindOf(last);
    return _bar(
      context,
      glyph: switch (kind) {
        MomentKind.photo || MomentKind.video => ItemThumb(
          photoUrl: last!.thumbnail,
          kind: KindEnum.creation,
          radius: 10,
        ),
        MomentKind.material => _Glyph(KindEnum.fromJson(last!.materialKind ?? 'consumable').icon),
        MomentKind.note => const _Glyph(Icons.notes),
        null => _Glyph(
          waiting == 0
              ? Icons.schedule
              : outbox.offline
              ? Icons.cloud_off_outlined
              : Icons.cloud_upload_outlined,
        ),
      },
      text: switch (kind) {
        MomentKind.photo => tr('Photo · {time}', {'time': _time(context, last!.at)}),
        MomentKind.video => tr('Video · {time}', {'time': _time(context, last!.at)}),
        MomentKind.material => materialLabel(last!),
        MomentKind.note => '“${last!.note}”',
        null when waiting > 0 =>
          outbox.offline
              ? tr('No connection · {waiting} kept, sent later', {'waiting': waiting})
              : tr('Sending…'),
        null => tr('Nothing added yet'),
      },
      lasts: kind == MomentKind.video ? last!.videoMs ?? 0 : null,
      // The first part of it.
      grows: kind == MomentKind.video && ref.watch(videoRecorderProvider.select((now) => now.on))
          ? switch (ref.watch(videoRecorderProvider.notifier)) {
              final film when film.take == last!.id => film.length,
              _ => null,
            }
          : null,
      button: last == null || last.videoGoing
          ? null
          : TextButton(
              style: TextButton.styleFrom(
                foregroundColor: kind == MomentKind.material ? null : theme.colorScheme.error,
              ),
              onPressed: () => takeBack(context, ref, session.id, last),
              child: Text(kind == MomentKind.material ? tr('Undo') : tr('Remove')),
            ),
    );
  }

  Widget _bar(
    BuildContext context, {
    required Widget glyph,
    required String text,
    required Widget? button,
    int? lasts,
    ValueListenable<int>? grows,
  }) {
    final theme = Theme.of(context);
    Widget says(int? ms) => Text(
      ms == null ? text : '$text · ${clockText(ms)}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium,
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        children: [
          SizedBox.square(dimension: 36, child: glyph),
          const SizedBox(width: 10),
          Expanded(
            // As long as it is by now, while it's recorded.
            child: grows == null
                ? says(lasts)
                : ValueListenableBuilder(valueListenable: grows, builder: (_, ms, _) => says(ms)),
          ),
          ?button,
          IconButton(
            tooltip: tr('Everything in this session'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => MomentsSheet(sessionId: session.id, initialTab: tab),
            ),
            icon: const Icon(Icons.view_list_outlined),
          ),
        ],
      ),
    );
  }
}

class _Glyph extends StatelessWidget {
  const _Glyph(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: colors.primary),
    );
  }
}

/// Every moment of the session by kind (photos, notes, materials), to review and take
/// back any of them. Follows the session as it changes.
class MomentsSheet extends ConsumerStatefulWidget {
  const MomentsSheet({required this.sessionId, this.initialTab = SessionList.photos, super.key});

  final String sessionId;
  final SessionList initialTab;

  @override
  ConsumerState<MomentsSheet> createState() => _MomentsSheetState();
}

class _MomentsSheetState extends ConsumerState<MomentsSheet> {
  late SessionList _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = switch (ref.watch(liveSessionProvider(widget.sessionId)).value) {
      null => const <TimelineEntry>[],
      final session => ref.asItIs(session).timeline,
    };
    final shown = [
      for (final entry in all.reversed)
        if (kindOf(entry) == _tab.kind) entry,
    ];
    final about = aboutLive(widget.sessionId);
    final here = {for (final take in ref.watch(videosOfProvider(about))) take.id};
    final elsewhere = [
      for (final entry in all.reversed)
        if (kindOf(entry) == MomentKind.video && !here.contains(entry.id) && !entry.videoGoing)
          entry,
    ];
    final videos = here.length + elsewhere.length;
    final sounds =
        (ref.watch(soundOfProvider(about))?.pieces.length ?? 0) +
        (ref.watch(soundRecorderProvider.select((now) => now.listens && now.about == about))
            ? 1
            : 0);
    int count(SessionList list) => switch (list) {
      SessionList.videos => videos,
      SessionList.sound => sounds,
      _ => all.where((entry) => kindOf(entry) == list.kind).length,
    };
    final lists = [
      for (final list in SessionList.values)
        if (switch (list) {
          SessionList.videos => videos > 0 || ref.watch(videoIsThereProvider),
          SessionList.sound => sounds > 0 || ref.watch(microphoneProvider).isThere,
          _ => true,
        })
          list,
    ];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(tr('This session'), style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                spacing: 6,
                children: [
                  for (final list in lists)
                    Expanded(
                      child: SummaryTile(
                        icon: list.icon,
                        color: list.color,
                        label: list.label,
                        count: count(list),
                        selected: list == _tab,
                        onTap: () => setState(() => _tab = list),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _tab == SessionList.videos
                  ? VideoList(
                      about,
                      elsewhere: elsewhere,
                      onRemove: (entry) => takeBack(context, ref, widget.sessionId, entry),
                    )
                  : _tab == SessionList.sound
                  ? SoundList(about)
                  : shown.isEmpty
                  ? Center(
                      child: Text(switch (_tab) {
                        SessionList.photos => tr('No photos yet.'),
                        SessionList.notes => tr('No notes yet.'),
                        _ => tr('No materials used yet.'),
                      }, style: theme.textTheme.bodyMedium),
                    )
                  : _tab == SessionList.photos
                  ? GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 140,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                      ),
                      itemCount: shown.length,
                      itemBuilder: (context, index) => _PhotoTile(
                        entry: shown[index],
                        onRemove: () => takeBack(context, ref, widget.sessionId, shown[index]),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: shown.length,
                      separatorBuilder: (_, _) => const Divider(indent: 24, endIndent: 24),
                      itemBuilder: (context, index) {
                        final entry = shown[index];
                        final material = _tab == SessionList.materials;
                        return ListTile(
                          contentPadding: const EdgeInsets.only(left: 24, right: 12),
                          title: Text(material ? materialLabel(entry) : entry.note),
                          subtitle: Text(_time(context, entry.at)),
                          trailing: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: material ? null : theme.colorScheme.error,
                            ),
                            onPressed: () => takeBack(context, ref, widget.sessionId, entry),
                            child: Text(material ? tr('Undo') : tr('Remove')),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.entry, required this.onRemove});

  final TimelineEntry entry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ItemThumb(photoUrl: entry.thumbnail, kind: KindEnum.creation),
      Positioned(
        right: 4,
        top: 4,
        child: IconButton.filled(
          tooltip: tr('Remove photo from {time}', {'time': _time(context, entry.at)}),
          style: IconButton.styleFrom(backgroundColor: const Color(0xB3241D18)),
          iconSize: 18,
          onPressed: onRemove,
          icon: const Icon(Icons.delete_outline, color: Colors.white),
        ),
      ),
    ],
  );
}
