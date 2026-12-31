import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../i18n/tr.dart';
import '../../../ui/net_picture.dart';
import '../../sound/sound_piece.dart';
import '../../video/video_menu.dart';
import '../../video/video_piece.dart';
import '../../video/videos.dart';
import 'live_stage.dart' show stageGlass;

/// The video of a moment, when it's on this phone.
final videoOfMomentProvider = Provider.autoDispose
    .family<VideoTake?, ({SoundAbout about, String id})>(
      (ref, one) =>
          ref.watch(videosOfProvider(one.about)).where((take) => take.id == one.id).firstOrNull,
    );

/// A video on the stage, among the photos and the notes: how it looks, to play it right there.
class VideoMoment extends ConsumerWidget {
  const VideoMoment({
    required this.entry,
    required this.about,
    required this.mine,
    required this.onPlay,
    this.blurred = false,
    this.published = false,
    super.key,
  });

  final TimelineEntry entry;
  final SoundAbout about;
  final bool mine;

  /// From its beginning, when it's on this phone.
  final VoidCallback onPlay;
  final bool blurred;

  /// Others can see what was made.
  final bool published;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final take = ref.watch(videoOfMomentProvider((about: about, id: entry.id)));
    final small = take == null || entry.image != null
        ? null
        : ref.watch(videoStillProvider(take.pieces.last.id)).value;
    final chosen = take == null ? null : ref.watch(chosenCoverProvider(take.id)).value;
    final picture = switch (entry.image) {
      _ when chosen != null => FileImage(chosen) as ImageProvider,
      final url? => netPicture(context, url),
      null => small == null ? null : FileImage(small),
    };
    final says = entry.videoGoing
        ? tr('Recording a video')
        : take == null && mine
        ? tr('This video isn’t on this phone.')
        : null;
    final shown = Stack(
      fit: StackFit.expand,
      children: [
        if (picture != null)
          ImageFiltered(
            enabled: blurred,
            imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Image(
              key: ValueKey(ref.watch(pictureTurnsProvider)),
              image: picture,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        if (take != null && published)
          Positioned(
            right: 12,
            // Under what's on top of the stage.
            top: MediaQuery.paddingOf(context).top + 64,
            child: Material(
              color: stageGlass,
              shape: const CircleBorder(),
              child: SizedBox.square(
                dimension: 44,
                child: VideoMenu(take, published: true, color: Colors.white),
              ),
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
                  style: AppTheme.mainIcon(context, size: const Size.square(76)),
                  onPressed: onPlay,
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
