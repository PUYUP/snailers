import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../../core/phone.dart';
import '../live/presentation/live_stage.dart';
import '../sound/sound_widgets.dart' show clockText;
import 'video_piece.dart';
import 'video_recorder.dart';
import 'video_store.dart';

/// Only for trying it out (`AppConfig.videoTrial`), so in one language: how warm the phone gets
/// while it records. Every look is a line in `video-trial.csv`, which a computer can read.
class VideoTrial extends Notifier<PhoneState?> {
  @override
  PhoneState? build() {
    ref.read(videoRecorderProvider.notifier).onLook = (phone) {
      state = phone;
      unawaited(_write(phone));
    };
    unawaited(ref.read(phoneProvider).state().then((phone) => state = phone));
    return null;
  }

  Future<void> _write(PhoneState phone) async {
    try {
      final folder = Platform.isAndroid
          ? await getExternalStorageDirectory()
          : await getApplicationDocumentsDirectory();
      final now = ref.read(videoRecorderProvider);
      final last = now.done.lastOrNull;
      final gap = now.done.length < 2 ? '' : last!.began - now.done[now.done.length - 2].ended;
      await File('${folder!.path}/video-trial.csv').writeAsString(
        '${DateTime.now().toIso8601String()},${now.phase.name},'
        '${ref.read(videoRecorderProvider.notifier).length.value ~/ 1000},'
        '${phone.heat},${phone.celsius},${phone.battery},${phone.charging},${phone.free},'
        '${now.done.length},${last?.ms},${last?.bytes},${last?.heard},$gap\n',
        mode: FileMode.append,
      );
    } on Object catch (error) {
      debugPrint('Video trial: $error');
    }
  }
}

final videoTrialProvider = NotifierProvider<VideoTrial, PhoneState?>(VideoTrial.new);

class TrialPill extends ConsumerWidget {
  const TrialPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = ref.watch(videoTrialProvider);
    if (phone == null) return const SizedBox.shrink();
    final room = (phone.free ?? 0) / 1e9;
    return StagePill(
      height: 26,
      child: Text(
        '${phone.celsius ?? '?'} °C · panas ${phone.heat ?? '?'}/6 · baterai ${phone.battery}% · '
        '${room.toStringAsFixed(1)} GB',
        style: const TextStyle(fontSize: 11.5),
      ),
    );
  }
}

/// What was recorded, piece by piece.
class VideoTrialPage extends ConsumerStatefulWidget {
  const VideoTrialPage({super.key});

  static Route<void> route() => MaterialPageRoute(builder: (_) => const VideoTrialPage());

  @override
  ConsumerState<VideoTrialPage> createState() => _VideoTrialPageState();
}

class _VideoTrialPageState extends ConsumerState<VideoTrialPage> {
  List<VideoPiece>? _pieces;
  VideoPlayerController? _player;
  String? _playing;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final store = await ref.read(videoStoreProvider.future);
    final pieces = await store.load();
    if (mounted) setState(() => _pieces = pieces.reversed.toList());
  }

  Future<void> _play(VideoPiece piece) async {
    final store = await ref.read(videoStoreProvider.future);
    final player = VideoPlayerController.file(await store.file(piece.id));
    await player.initialize();
    if (!mounted) return player.dispose();
    final before = _player;
    setState(() {
      _player = player;
      _playing = piece.id;
    });
    await before?.dispose();
    await player.play();
  }

  @override
  void dispose() {
    unawaited(_player?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final pieces = _pieces;
    return Scaffold(
      appBar: AppBar(title: const Text('Uji coba video')),
      body: Column(
        children: [
          if (player != null)
            Flexible(
              flex: 3,
              child: Center(
                child: AspectRatio(
                  aspectRatio: player.value.aspectRatio,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      GestureDetector(
                        onTap: () =>
                            unawaited(player.value.isPlaying ? player.pause() : player.play()),
                        child: VideoPlayer(player),
                      ),
                      VideoProgressIndicator(player, allowScrubbing: true),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            flex: 2,
            child: pieces == null
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: pieces.length,
                    itemBuilder: (context, index) {
                      final piece = pieces[index];
                      final at = TimeOfDay.fromDateTime(piece.at).format(context);
                      return ListTile(
                        selected: piece.id == _playing,
                        leading: const Icon(Icons.play_circle_outline_rounded),
                        title: Text('$at · ${clockText(piece.ms)}'),
                        subtitle: Text(
                          '${piece.title} · ${(piece.bytes / 1e6).toStringAsFixed(1)} MB · '
                          '${piece.heard ? 'dengan suara' : 'tanpa suara'}',
                        ),
                        onTap: () => unawaited(_play(piece)),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
