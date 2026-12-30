import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../live/presentation/live_stage.dart';
import '../sound/sound_piece.dart';
import '../sound/sound_recorder.dart';
import '../sound/sound_widgets.dart' show clockText;
import 'stage_camera.dart';
import 'video_list.dart';
import 'video_recorder.dart';
import 'video_trial.dart';
import 'videos.dart';

/// Whether a video can be recorded here.
final videoIsThereProvider = Provider<bool>(
  (_) =>
      AppConfig.videoTrial &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS),
);

const _red = Color(0xFFE5484D);

/// What the camera on the stage is for. Null for [onChanged]: a video is being recorded.
class PhotoOrVideo extends StatelessWidget {
  const PhotoOrVideo({required this.video, required this.onChanged, super.key});

  final bool video;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onChanged == null ? 0.55 : 1,
    child: DecoratedBox(
      decoration: const ShapeDecoration(color: stageGlass, shape: StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (here, icon, label) in [
              (false, Icons.photo_camera_rounded, tr('Photo')),
              (true, Icons.videocam_rounded, tr('Video')),
            ])
              Semantics(
                button: true,
                selected: here == video,
                child: Material(
                  color: here == video ? Colors.white : Colors.transparent,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onChanged == null || here == video ? null : () => onChanged!(here),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(
                            icon,
                            size: 18,
                            color: here == video ? const Color(0xFF3B2A20) : Colors.white,
                          ),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: here == video ? const Color(0xFF3B2A20) : Colors.white,
                            ),
                          ),
                        ],
                      ),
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

/// The sound of the video, then Pause, the button that begins and ends it, and what there is.
class VideoControls extends ConsumerWidget {
  const VideoControls({
    required this.about,
    required this.title,
    required this.onPreview,
    super.key,
  });

  final SoundAbout about;
  final String title;
  final bool onPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(videoRecorderProvider.select((now) => now.phase));
    final recorder = ref.watch(videoRecorderProvider.notifier);
    final on = phase != VideoPhase.idle;
    final busy = phase == VideoPhase.starting;
    final tell = voiceOf(context);
    final latest = ref.watch(videosOfProvider(about)).firstOrNull;

    Future<void> main() async {
      if (on) {
        final done = await recorder.stop();
        if (done.isNotEmpty) tell(tr('Your video is kept on this phone.'));
      } else if (!await recorder.start(about, title: title)) {
        if (ref.context.mounted) {
          if (ref.read(videoRecorderProvider).problem case final problem?) tell(problem);
        }
      }
    }

    return Column(
      children: [
        SizedBox(
          height: 36,
          child: _Heard(recorder: recorder, busy: busy),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox.square(
              dimension: 44,
              child: !on
                  ? null
                  : StageButton(
                      icon: phase == VideoPhase.paused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      tooltip: phase == VideoPhase.paused ? tr('Go on filming') : tr('Pause'),
                      onPressed: busy
                          ? null
                          : () => unawaited(
                              phase == VideoPhase.paused ? recorder.resume() : recorder.pause(),
                            ),
                    ),
            ),
            const SizedBox(width: 32),
            Semantics(
              button: true,
              label: on ? tr('Stop the video') : tr('Record a video'),
              excludeSemantics: true,
              child: GestureDetector(
                onTap: busy ? null : () => unawaited(main()),
                child: Container(
                  width: 68,
                  height: 68,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: onPreview ? Colors.white : Theme.of(context).colorScheme.outline,
                      width: 4,
                    ),
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: on ? 26 : 52,
                    height: on ? 26 : 52,
                    decoration: BoxDecoration(
                      color: busy ? _red.withValues(alpha: 0.5) : _red,
                      borderRadius: BorderRadius.circular(on ? 7 : 26),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 32),
            SizedBox.square(
              dimension: 44,
              child: latest == null
                  ? null
                  : Semantics(
                      button: true,
                      label: tr('Play the last video'),
                      excludeSemantics: true,
                      child: GestureDetector(
                        onTap: () => unawaited(watchVideo(context, ref, latest)),
                        child: VideoStill(latest, size: const Size.square(44), tells: false),
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Whether the video has its own sound.
class _Heard extends ConsumerStatefulWidget {
  const _Heard({required this.recorder, required this.busy});

  final VideoRecorder recorder;
  final bool busy;

  @override
  ConsumerState<_Heard> createState() => _HeardState();
}

class _HeardState extends ConsumerState<_Heard> {
  @override
  Widget build(BuildContext context) {
    // The other phone listens: that's the sound then.
    final far = ref.watch(soundRecorderProvider.select((now) => now.far != null));
    final heard = widget.recorder.heard && !far;
    return Semantics(
      toggled: heard,
      child: Material(
        color: heard ? Theme.of(context).colorScheme.tertiary : stageGlass,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: far || widget.busy
              ? null
              : () {
                  unawaited(widget.recorder.hear(on: !heard));
                  setState(() {});
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(
                  heard ? Icons.mic_rounded : Icons.mic_off_rounded,
                  size: 18,
                  color: heard ? Theme.of(context).colorScheme.onTertiary : Colors.white,
                ),
                Text(
                  far
                      ? tr('Sound from your other phone')
                      : heard
                      ? tr('With sound')
                      : tr('Without sound'),
                  style: TextStyle(
                    color: heard ? Theme.of(context).colorScheme.onTertiary : Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Over what the camera sees: how long already at the top left, and in large that it's paused,
/// and why.
class VideoSays extends ConsumerWidget {
  const VideoSays({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(videoRecorderProvider);
    final opened = ref.watch(stageCameraProvider.select((camera) => camera.lens != null));
    final paused = now.phase == VideoPhase.paused;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (paused) _Paused(why: now.problem),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Column(
            children: [
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  _Length(),
                  // As much as fits beside it, and the rest under that.
                  Expanded(child: AppConfig.videoTrial ? TrialNote() : SizedBox.shrink()),
                ],
              ),
              if (now.films && now.warm != null) ...[const SizedBox(height: 10), _Warm(now.warm!)],
              if (!paused && !now.films) ...[
                const SizedBox(height: 10),
                Text(
                  now.phase == VideoPhase.starting || !opened
                      ? tr('One moment…')
                      : tr('No photos are taken during a video'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    shadows: [Shadow(blurRadius: 4), Shadow(blurRadius: 2)],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Paused extends StatelessWidget {
  const _Paused({this.why});

  final String? why;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xA6000000),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            const Icon(Icons.pause_circle_filled_rounded, size: 56, color: Colors.white),
            Text(
              tr('Paused'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              why ?? tr('Tap ▶ when you’re back.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The phone is getting hot.
class _Warm extends StatelessWidget {
  const _Warm(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFFFE5A6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            const Icon(Icons.device_thermostat_rounded, size: 20, color: Color(0xFFB3261E)),
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: Color(0xFF2B211B),
                  fontSize: 13.5,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The camera isn't on the stage now, but it records.
class VideoGoesOn extends ConsumerWidget {
  const VideoGoesOn({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (films, warm) = ref.watch(videoRecorderProvider.select((now) => (now.films, now.warm)));
    if (!films) return const SizedBox.shrink();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [const _Length(), if (warm != null) _Warm(warm)],
      ),
    );
  }
}

class _Length extends ConsumerWidget {
  const _Length();

  @override
  Widget build(BuildContext context, WidgetRef ref) => StagePill(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 7,
      children: [
        if (ref.watch(videoRecorderProvider.select((now) => now.films)))
          Semantics(
            label: tr('Recording a video'),
            child: const Icon(Icons.circle, size: 11, color: _red),
          ),
        ValueListenableBuilder(
          valueListenable: ref.watch(videoRecorderProvider.notifier).length,
          builder: (_, ms, _) => Text(
            clockText(ms),
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    ),
  );
}
