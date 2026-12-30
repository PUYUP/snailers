import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../sound/sound_piece.dart';
import '../sound/sound_recorder.dart' show soundRecorderProvider;
import '../sound/sound_widgets.dart' show ClockText, clockText;
import 'video_piece.dart';
import 'video_recorder.dart';
import 'video_watch_page.dart';
import 'videos.dart';

String _size(int bytes) => bytes >= 1000 * 1000 * 1000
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
  if (sure == true) await all.read(videosProvider.notifier).remove(take);
}

/// The videos of one thing that was made, the newest first.
class VideoList extends ConsumerWidget {
  const VideoList(this.about, {super.key});

  final SoundAbout about;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final takes = ref.watch(videosOfProvider(about));
    // The one that isn't over yet stays until it is.
    final going = ref.watch(videoRecorderProvider.select((now) => now.done.firstOrNull?.take));
    if (takes.isEmpty) {
      return Center(
        child: ref.watch(videosProvider).isLoading
            ? const CircularProgressIndicator()
            : Text(tr('No videos yet.'), style: Theme.of(context).textTheme.bodyMedium),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: takes.length,
      itemBuilder: (context, index) {
        final take = takes[index];
        final time = MaterialLocalizations.of(context)
            .formatTimeOfDay(TimeOfDay.fromDateTime(take.at));
        return ListTile(
          key: ValueKey(take.id),
          contentPadding: const EdgeInsets.only(left: 20, right: 8),
          minTileHeight: 84,
          leading: VideoStill(take),
          title: Text(time),
          subtitle: Text(
            [
              _size(take.bytes),
              if (take.id == going)
                tr('Still recording')
              else if (take.heard)
                tr('With sound')
              else
                tr('Without sound'),
            ].join(' · '),
          ),
          onTap: () => unawaited(watchVideo(context, ref, take)),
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

/// On the page of what was made: how much video there is of it, and the way to it. Nothing when
/// there's none.
class VideosButton extends ConsumerWidget {
  const VideosButton(this.about, {super.key});

  final SoundAbout about;

  Future<void> _list(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: Text(tr('Video'), style: Theme.of(context).textTheme.titleLarge),
            ),
            Expanded(child: VideoList(about)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final takes = ref.watch(videosOfProvider(about));
    if (takes.isEmpty) return const SizedBox.shrink();
    const style = TextStyle(color: Color(0xFF211A16), fontSize: 15, fontWeight: FontWeight.w700);
    return Material(
      color: Colors.white,
      elevation: 2,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => unawaited(_list(context)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 5, 16, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              VideoStill(takes.first, size: const Size.square(36), tells: false),
              ClockText(takes.fold(0, (sum, take) => sum + take.ms), style: style),
              Text(
                takes.length == 1 ? tr('Video') : tr('Videos {count}', {'count': takes.length}),
                style: style,
              ),
            ],
          ),
        ),
      ),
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
