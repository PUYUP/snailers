import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../theme/app_theme.dart';
import '../../i18n/tr.dart';
import '../sound/sound_widgets.dart' show ClockText, clockText;
import 'video_address.dart';
import 'video_piece.dart';

/// Plays one video, all its pieces as if they were one: the next is ready before it's needed.
class VideoPlayback extends ChangeNotifier {
  VideoPlayback(this.take, {required this._address, bool plays = true, int from = 0}) {
    var at = 0;
    for (final piece in take.pieces) {
      _begins.add(at);
      at += piece.ms;
    }
    final index = math.max(0, _begins.lastIndexWhere((begin) => begin <= from));
    unawaited(_go(index, from - _begins[index], plays: plays));
  }

  final VideoTake take;
  final Future<Uri> Function(String id) _address;

  final _open = <int, Future<VideoPlayerController>>{};
  final _begins = <int>[];
  int _index = 0;
  int _turn = 0;
  bool _gone = false;

  /// What's to be seen now; null until there's something.
  VideoPlayerController? get player => _player;
  VideoPlayerController? _player;

  /// Nothing of it can be played.
  bool get failed => _failed;
  bool _failed = false;

  bool get plays => _player?.value.isPlaying ?? false;

  /// Where it is, in milliseconds; where a finger drags it to, while one does.
  int get at {
    if (_dragged case final to?) return to;
    final here = _player?.value.position.inMilliseconds ?? 0;
    return _begins[_index] + math.min(here, take.pieces[_index].ms);
  }

  int? _dragged;

  Future<VideoPlayerController> _ready(int index) => _open[index] ??= () async {
    final player = playerOf(await _address(take.pieces[index].id));
    try {
      await player.initialize();
    } on Object {
      await player.dispose();
      rethrow;
    }
    return player;
  }();

  /// To [ms] in the piece with this [index].
  Future<void> _go(int index, int ms, {required bool plays}) async {
    final turn = ++_turn;
    await _player?.pause();
    try {
      final player = await _ready(index);
      if (_gone || turn != _turn) return;
      await player.seekTo(Duration(milliseconds: ms));
      if (_gone || turn != _turn) return;
      _player?.removeListener(_moved);
      _player = player..addListener(_moved);
      _index = index;
      notifyListeners();
      if (plays) await player.play();
    } on Object catch (error) {
      debugPrint('Video: $error');
      _open.remove(index)?.ignore();
      if (_gone || turn != _turn) return;
      // One that can't be played is passed over.
      if (index + 1 < take.pieces.length) return _go(index + 1, 0, plays: plays);
      if (_player == null) {
        _failed = true;
        notifyListeners();
      }
      return;
    }
    // Only its neighbour is kept ready: each of them takes a decoder of the phone.
    for (final other in [..._open.keys]) {
      if (other == index || other == index + 1) continue;
      unawaited(_open.remove(other)!.then((player) => player.dispose(), onError: (_) {}));
    }
    if (index + 1 < take.pieces.length) _ready(index + 1).ignore();
  }

  void _moved() {
    if (_gone) return;
    final player = _player!;
    if (player.value.isCompleted && _dragged == null && _index + 1 < take.pieces.length) {
      player.removeListener(_moved);
      unawaited(_go(_index + 1, 0, plays: true));
      return;
    }
    notifyListeners();
  }

  /// A finger is on it.
  void drag(double to) {
    _dragged = to.round();
    notifyListeners();
  }

  Future<void> seek(double to) async {
    final ms = to.round();
    final index = math.max(0, _begins.lastIndexWhere((begin) => begin <= ms));
    await _go(index, ms - _begins[index], plays: plays);
    _dragged = null;
    if (!_gone) notifyListeners();
  }

  void tapped() {
    final player = _player;
    if (player == null) return;
    if (player.value.isPlaying) {
      unawaited(player.pause());
    } else if (player.value.isCompleted) {
      unawaited(_go(0, 0, plays: true));
    } else {
      unawaited(player.play());
    }
  }

  void pause() => unawaited(_player?.pause());

  @override
  void dispose() {
    _gone = true;
    _turn++;
    _player?.removeListener(_moved);
    for (final one in _open.values) {
      unawaited(one.then((player) => player.dispose(), onError: (_) {}));
    }
    super.dispose();
  }
}

/// Plays [take], from this phone or from the cloud.
VideoPlayback playbackOf(WidgetRef ref, VideoTake take, {bool plays = true, int from = 0}) =>
    VideoPlayback(take, address: ref.read(videoAddressProvider), plays: plays, from: from);

/// The picture of it, as large as it fits; a tap waits and goes on.
class VideoPicture extends StatelessWidget {
  const VideoPicture(this.playback, {super.key});

  final VideoPlayback playback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) => Center(
      child: playback.failed
          ? Text(
              tr('This video can’t be played.'),
              style: const TextStyle(color: Colors.white, fontSize: 16),
            )
          : switch (playback.player) {
              null => const CircularProgressIndicator(color: Colors.white),
              final player => AspectRatio(
                aspectRatio: player.value.aspectRatio,
                child: GestureDetector(onTap: playback.tapped, child: VideoPlayer(player)),
              ),
            },
    ),
  );
}

/// Where it is, to go anywhere in it, and to pause it. White, for on something dark.
class VideoBar extends StatelessWidget {
  const VideoBar(this.playback, {this.trailing, super.key});

  final VideoPlayback playback;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(color: Colors.white, fontSize: 13);
    final all = playback.take.ms;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final ready = playback.player != null;
        return Row(
          children: [
            IconButton.filled(
              tooltip: playback.plays ? tr('Pause') : tr('Play'),
              iconSize: 28,
              style: AppTheme.mainIcon(context),
              onPressed: ready ? playback.tapped : null,
              icon: Icon(playback.plays ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            const SizedBox(width: 10),
            ClockText(playback.at, style: small),
            Expanded(
              child: Slider(
                value: playback.at.clamp(0, all).toDouble(),
                max: math.max(1, all).toDouble(),
                semanticFormatterCallback: (value) => clockText(value.round()),
                onChanged: ready ? playback.drag : null,
                onChangeEnd: (value) => unawaited(playback.seek(value)),
              ),
            ),
            ClockText(all, style: small),
            ?trailing,
          ],
        );
      },
    );
  }
}
