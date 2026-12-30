import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../video/video_recorder.dart';
import 'cloud/cloud.dart';
import 'cloud/where_it_is.dart';
import 'course.dart';
import 'replay.dart';
import 'sound_menu.dart';
import 'sound_panel.dart';
import 'sound_piece.dart';
import 'sound_recorder.dart';
import 'sound_source.dart';
import 'sound_widgets.dart';
import 'sounds.dart';
import 'two/arrivals.dart';

/// What was recorded with one thing, the newest first: each stretch by itself, a pause begins
/// a new one.
class SoundList extends ConsumerStatefulWidget {
  const SoundList(this.about, {super.key});

  final SoundAbout about;

  @override
  ConsumerState<SoundList> createState() => _SoundListState();
}

class _SoundListState extends ConsumerState<SoundList> with TickerProviderStateMixin {
  /// The one that's open to be heard.
  String? _open;
  Replay? _replay;
  late final AppLifecycleListener _seen = AppLifecycleListener(onHide: () => _replay?.pause());

  @override
  void initState() {
    super.initState();
    _seen;
  }

  @override
  void dispose() {
    _seen.dispose();
    _replay?.dispose();
    super.dispose();
  }

  void _hear(SoundPiece? piece) {
    if (piece != null) {
      // The microphone would hear it too.
      if (ref.read(soundRecorderProvider).listens || ref.read(videoRecorderProvider).films) {
        return say(context, tr('Pause the recording first.'));
      }
      if (piece.id == _open) return _replay!.playing ? _replay!.pause() : _replay!.play();
    }
    final before = _replay;
    setState(() {
      _open = piece?.id;
      _replay = piece == null ? null : (replayOf(ref, this, Course.excerpts([piece]))..play());
    });
    // Once nothing shows it any more.
    WidgetsBinding.instance.addPostFrameCallback((_) => before?.dispose());
  }

  @override
  Widget build(BuildContext context) {
    // It goes on being recorded: what plays would be in it.
    ref.listen(soundRecorderProvider.select((now) => now.listens), (_, listens) {
      if (listens) _replay?.pause();
    });
    final pieces = (ref.watch(soundOfProvider(widget.about))?.pieces ?? const <SoundPiece>[])
        .reversed
        .toList();
    final going = ref.watch(
      soundRecorderProvider.select((now) => now.on && now.about == widget.about),
    );
    final coming = ref.watch(comingOfProvider(widget.about));
    final first = [
      if (going) const _Going(),
      if (coming != null)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          leading: const Icon(Icons.phone_android_rounded),
          title: Text(tr('Your sound comes here from the second phone by itself.')),
        ),
    ];
    if (pieces.isEmpty && first.isEmpty) {
      return Center(
        child: ref.watch(soundsProvider).isLoading
            ? const CircularProgressIndicator()
            : Text(tr('No sound yet.'), style: Theme.of(context).textTheme.bodyMedium),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: first.length + pieces.length,
      itemBuilder: (context, index) {
        if (index < first.length) return first[index];
        final piece = pieces[index - first.length];
        return _Row(
          key: ValueKey(piece.id),
          piece,
          replay: piece.id == _open ? _replay : null,
          onPlay: () => _hear(piece),
          onRemove: () => unawaited(
            removeSoundPiece(
              context,
              piece,
              onSure: () {
                if (piece.id == _open) _hear(null);
              },
            ),
          ),
        );
      },
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row(
    this.piece, {
    required this.replay,
    required this.onPlay,
    required this.onRemove,
    super.key,
  });

  final SoundPiece piece;

  /// While it's open to be heard.
  final Replay? replay;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final sound = SoundOf(piece.about, [piece]);
    final where = whereItIs(
      sound,
      // How far it is changes all the time; that's of interest only while it goes.
      now: sound.goesToCloud ? ref.watch(cloudProvider) : const CloudNow(),
      may: ref.watch(keepsSoundProvider),
    );
    final replay = this.replay;
    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.only(left: 20, right: 8),
          minTileHeight: 84,
          leading: replay != null
              ? PlayButton(replay, size: 56)
              : IconButton(
                  tooltip: tr('Play'),
                  style: IconButton.styleFrom(
                    backgroundColor: colors.secondaryContainer,
                    foregroundColor: colors.onSecondaryContainer,
                    fixedSize: const Size.square(56),
                  ),
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow_rounded, size: 30),
                ),
          title: Text(
            MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(piece.at)),
          ),
          subtitle: Text('${clockText(piece.ms)} · ${where.text}'),
          onTap: onPlay,
          trailing: IconButton(
            tooltip: tr('Delete'),
            color: colors.error,
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline),
          ),
        ),
        if (replay != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              children: [WaveSlider(replay, height: 44, steps: false), ReplayTimes(replay)],
            ),
          ),
      ],
    );
  }
}

/// What's being recorded right now, with the way to pause or to stop it.
class _Going extends ConsumerWidget {
  const _Going();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(soundRecorderProvider);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      minTileHeight: 84,
      leading: const ListeningShell(),
      title: Text(
        now.phase == SoundPhase.paused ? tr('Recording is paused') : tr('Recording your sound'),
      ),
      subtitle: const RecordedTime(),
      onTap: () => unawaited(SoundPanel.open(context, now.about!)),
    );
  }
}
