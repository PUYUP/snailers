import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show KindEnum, TimelineEntry;

import '../../i18n/tr.dart';
import '../../ui/net_picture.dart';
import '../../ui/say.dart';
import '../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../sound/sound_piece.dart';
import '../sound/sound_recorder.dart' show soundRecorderProvider;
import '../sound/sound_widgets.dart' show clockText;
import 'cloud/where_a_video_is.dart';
import 'video_menu.dart';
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

/// The videos of one thing that was made, the newest first.
class VideoList extends ConsumerWidget {
  const VideoList(
    this.about, {
    this.elsewhere = const [],
    this.pictures = const {},
    this.published = false,
    this.onPick,
    this.onRemove,
    super.key,
  });

  final SoundAbout about;

  /// Those of it that aren't on this phone.
  final List<TimelineEntry> elsewhere;

  /// How the server shows them, by their id: for those that are only in the cloud.
  final Map<String, String> pictures;

  /// Others can see what was made: a video can give it another cover.
  final bool published;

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
          leading: VideoStill(take, url: pictures[take.id]),
          title: Text(time),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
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
              if (take.id != going) WhereAVideoIs(take),
            ],
          ),
          onTap: () =>
              onPick == null ? unawaited(watchVideo(context, ref, take)) : onPick!(take.id),
          trailing: take.id == going
              ? null
              : VideoMenu(
                  take,
                  published: published,
                  onLeave: published ? () => Navigator.pop(context) : null,
                ),
        );
      },
    );
  }
}

/// A small picture of it, with how long it is.
class VideoStill extends ConsumerWidget {
  const VideoStill(
    this.take, {
    this.size = const Size(56, 68),
    this.tells = true,
    this.url,
    super.key,
  });

  final VideoTake take;
  final Size size;
  final bool tells;

  /// Where else there's a picture of it.
  final String? url;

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
                  key: ValueKey(ref.watch(pictureTurnsProvider)),
                  fit: BoxFit.cover,
                  cacheWidth: (size.width * MediaQuery.devicePixelRatioOf(context)).round(),
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                )
              else if (url case final url?)
                Image(
                  image: netPicture(context, url),
                  fit: BoxFit.cover,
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
