import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../ui/net_picture.dart';
import '../../sound/sound_piece.dart';
import '../../video/video_piece.dart';
import '../../video/video_playback.dart';
import '../../video/videos.dart';

/// The video of a moment, when it's on this phone.
final videoOfMomentProvider = Provider.autoDispose
    .family<VideoTake?, ({SoundAbout about, String id})>(
      (ref, one) =>
          ref.watch(videosOfProvider(one.about)).where((take) => take.id == one.id).firstOrNull,
    );

/// A video on the stage, among the photos and the notes: how it looks, and played right there.
class VideoMoment extends ConsumerWidget {
  const VideoMoment({
    required this.entry,
    required this.about,
    required this.mine,
    required this.playback,
    required this.onPlay,
    this.blurred = false,
    super.key,
  });

  final TimelineEntry entry;
  final SoundAbout about;
  final bool mine;

  /// While it's played.
  final VideoPlayback? playback;
  final ValueChanged<VideoTake> onPlay;
  final bool blurred;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final take = ref.watch(videoOfMomentProvider((about: about, id: entry.id)));
    final Widget shown;
    if (playback case final playback?) {
      shown = VideoPicture(playback);
    } else {
      final small = take == null || entry.image != null
          ? null
          : ref.watch(videoStillProvider(take.pieces.last.id)).value;
      final picture = switch (entry.image) {
        final url? => netPicture(context, url),
        null => small == null ? null : FileImage(small) as ImageProvider,
      };
      final says = entry.videoGoing
          ? tr('Recording a video')
          : take == null && mine
          ? tr('This video isn’t on this phone.')
          : null;
      shown = Stack(
        fit: StackFit.expand,
        children: [
          if (picture != null)
            ImageFiltered(
              enabled: blurred,
              imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Image(
                image: picture,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                if (take != null && !entry.videoGoing)
                  IconButton.filled(
                    tooltip: tr('Play'),
                    iconSize: 44,
                    style: IconButton.styleFrom(fixedSize: const Size.square(76)),
                    onPressed: () => onPlay(take),
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                if (says != null)
                  DecoratedBox(
                    decoration: const ShapeDecoration(
                      color: Color(0xB3241D18),
                      shape: StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 9,
                        children: [
                          if (entry.videoGoing)
                            const Icon(Icons.circle, size: 11, color: Color(0xFFFF6B5E)),
                          Flexible(
                            child: Text(
                              says,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: ColoredBox(color: const Color(0xFF2A231E), child: shown),
    );
  }
}
