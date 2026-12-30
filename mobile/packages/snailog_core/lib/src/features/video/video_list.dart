import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show KindEnum, TimelineEntry;

import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../live/application/live_providers.dart' show liveActionsProvider;
import '../sound/sound_piece.dart';
import '../sound/sound_recorder.dart' show soundRecorderProvider;
import '../sound/sound_widgets.dart' show clockText;
import 'video_piece.dart';
import 'video_recorder.dart';
import 'video_watch_page.dart';
import 'videos.dart';

String sizeText(int bytes) => bytes >= 1000 * 1000 * 1000
    ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
    : '${(bytes / 1e6).ceil()} MB';

/// Plays it, unless one is being recorded: that would hear and wait for this one.
Future<void> watchVideo(BuildContext context, WidgetRef ref, VideoTake take) async {
  if (ref.read(videoRecorderProvider).films) {
    return say(context, tr('Pause the video you’re recording first.'));
  }
  if (ref.read(soundRecorderProvider).listens) {
    return say(context, tr('Pause the recording first.'));
  }
  await Navigator.of(context, rootNavigator: true).push(VideoWatchPage.route(take));
}

/// Deletes it when they're sure of it.
Future<void> removeVideo(BuildContext context, VideoTake take) async {
  final all = ProviderScope.containerOf(context, listen: false);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Delete this video?')),
      content: Text(
        tr('This video is only on this phone, so it’s gone for good. Your photos and notes stay.'),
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
  if (sure == true) await all.read(liveActionsProvider).removeVideo(take);
}

/// The videos of one thing that was made, the newest first.
class VideoList extends ConsumerWidget {
  const VideoList(this.about, {this.elsewhere = const [], this.onPick, this.onRemove, super.key});

  final SoundAbout about;

  /// Those of it that aren't on this phone.
  final List<TimelineEntry> elsewhere;

  /// In place of playing it by itself.
  final ValueChanged<String>? onPick;

  /// Takes back one of [elsewhere]; null when that can't be any more.
  final ValueChanged<TimelineEntry>? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final takes = ref.watch(videosOfProvider(about));
    // The one that isn't over yet stays until it is.
    final going = ref.watch(videoRecorderProvider.select((now) => now.done.firstOrNull?.take));
    if (takes.isEmpty && elsewhere.isEmpty) {
      return Center(
        child: ref.watch(videosProvider).isLoading
            ? const CircularProgressIndicator()
            : Text(tr('No videos yet.'), style: Theme.of(context).textTheme.bodyMedium),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: takes.length + elsewhere.length,
      itemBuilder: (context, index) {
        String clock(DateTime at) =>
            MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(at));
        if (index >= takes.length) {
          final one = elsewhere[index - takes.length];
          return ListTile(
            key: ValueKey(one.id),
            contentPadding: const EdgeInsets.only(left: 20, right: 8),
            minTileHeight: 84,
            leading: SizedBox(
              width: 56,
              height: 68,
              child: ItemThumb(photoUrl: one.thumbnail, kind: KindEnum.creation, radius: 10),
            ),
            title: Text(clock(one.at.toLocal())),
            subtitle: Text(
              '${clockText(one.videoMs ?? 0)} · ${tr('This video isn’t on this phone.')}',
            ),
            onTap: onPick == null ? null : () => onPick!(one.id),
            trailing: onRemove == null
                ? null
                : IconButton(
                    tooltip: tr('Delete'),
                    color: Theme.of(context).colorScheme.error,
                    onPressed: () => onRemove!(one),
                    icon: const Icon(Icons.delete_outline),
                  ),
          );
        }
        final take = takes[index];
        final time = clock(take.at);
        return ListTile(
          key: ValueKey(take.id),
          contentPadding: const EdgeInsets.only(left: 20, right: 8),
          minTileHeight: 84,
          leading: VideoStill(take),
          title: Text(time),
          subtitle: Text(
            [
              sizeText(take.bytes),
              if (take.id == going)
                tr('Still recording')
              else if (take.heard)
                tr('With sound')
              else
                tr('Without sound'),
            ].join(' · '),
          ),
          onTap: () =>
              onPick == null ? unawaited(watchVideo(context, ref, take)) : onPick!(take.id),
          trailing: take.id == going
              ? null
              : IconButton(
                  tooltip: tr('Delete'),
                  color: Theme.of(context).colorScheme.error,
                  onPressed: () => unawaited(removeVideo(context, take)),
                  icon: const Icon(Icons.delete_outline),
                ),
        );
      },
    );
  }
}

/// A small picture of it, with how long it is.
class VideoStill extends ConsumerWidget {
  const VideoStill(this.take, {this.size = const Size(56, 68), this.tells = true, super.key});

  final VideoTake take;
  final Size size;
  final bool tells;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final still = ref.watch(videoStillProvider(take.pieces.first.id)).value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.fromSize(
        size: size,
        child: ColoredBox(
          color: const Color(0xFF3B2A20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (still != null)
                Image.file(
                  still,
                  fit: BoxFit.cover,
                  cacheWidth: (size.width * MediaQuery.devicePixelRatioOf(context)).round(),
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              if (!tells)
                const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22)
              else
                Align(
                  alignment: Alignment.bottomRight,
                  child: Container(
                    margin: const EdgeInsets.all(3),
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xB3241D18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      clockText(take.ms),
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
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
