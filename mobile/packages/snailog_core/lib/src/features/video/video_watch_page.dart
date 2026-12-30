import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'video_piece.dart';
import 'video_playback.dart';

/// One video by itself, while it's still being made: afterwards it plays on the stage.
class VideoWatchPage extends ConsumerStatefulWidget {
  const VideoWatchPage(this.take, {super.key});

  final VideoTake take;

  static Route<void> route(VideoTake take) =>
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => VideoWatchPage(take));

  @override
  ConsumerState<VideoWatchPage> createState() => _VideoWatchPageState();
}

class _VideoWatchPageState extends ConsumerState<VideoWatchPage> {
  late final _playback = playbackOf(ref, widget.take);

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(widget.take.at));
    return Scaffold(
      backgroundColor: const Color(0xFF1C1612),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(tr('Video · {time}', {'time': at})),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: VideoPicture(_playback)),
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 20, 16), child: VideoBar(_playback)),
          ],
        ),
      ),
    );
  }
}
