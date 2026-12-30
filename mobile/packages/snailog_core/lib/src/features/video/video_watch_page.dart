import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../i18n/tr.dart';
import '../sound/sound_widgets.dart' show clockText;
import 'video_piece.dart';
import 'video_store.dart';

/// One video, all its pieces as if they were one: the next is ready before it's needed.
class VideoWatchPage extends ConsumerStatefulWidget {
  const VideoWatchPage(this.take, {super.key});

  final VideoTake take;

  static Route<void> route(VideoTake take) =>
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => VideoWatchPage(take));

  @override
  ConsumerState<VideoWatchPage> createState() => _VideoWatchPageState();
}

class _VideoWatchPageState extends ConsumerState<VideoWatchPage> {
  final _open = <int, Future<VideoPlayerController>>{};
  late final _begins = <int>[];
  VideoPlayerController? _player;
  int _index = 0;
  bool _failed = false;

  /// Somebody drags: where to.
  double? _dragged;
  int _turn = 0;

  List<VideoPiece> get _pieces => widget.take.pieces;

  @override
  void initState() {
    super.initState();
    var at = 0;
    for (final piece in _pieces) {
      _begins.add(at);
      at += piece.ms;
    }
    unawaited(_go(0, 0, plays: true));
  }

  Future<VideoPlayerController> _ready(int index) => _open[index] ??= () async {
    final store = await ref.read(videoStoreProvider.future);
    final player = VideoPlayerController.file(await store.file(_pieces[index].id));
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
      if (!mounted || turn != _turn) return;
      await player.seekTo(Duration(milliseconds: ms));
      if (!mounted || turn != _turn) return;
      _player?.removeListener(_moved);
      setState(() {
        _player = player..addListener(_moved);
        _index = index;
      });
      if (plays) await player.play();
    } on Object catch (error) {
      debugPrint('Video: $error');
      _open.remove(index)?.ignore();
      if (!mounted || turn != _turn) return;
      // One that can't be played is passed over.
      if (index + 1 < _pieces.length) return _go(index + 1, 0, plays: plays);
      if (_player == null) setState(() => _failed = true);
      return;
    }
    // Only its neighbour is kept ready: each of them takes a decoder of the phone.
    for (final other in [..._open.keys]) {
      if (other == index || other == index + 1) continue;
      unawaited(_open.remove(other)!.then((player) => player.dispose(), onError: (_) {}));
    }
    if (index + 1 < _pieces.length) _ready(index + 1).ignore();
  }

  void _moved() {
    if (!mounted) return;
    final player = _player!;
    if (player.value.isCompleted && _dragged == null && _index + 1 < _pieces.length) {
      player.removeListener(_moved);
      unawaited(_go(_index + 1, 0, plays: true));
      return;
    }
    setState(() {});
  }

  int get _at {
    final here = _player?.value.position.inMilliseconds ?? 0;
    return _begins[_index] + math.min(here, _pieces[_index].ms);
  }

  Future<void> _seek(double to) async {
    final ms = to.round();
    var index = _begins.lastIndexWhere((begin) => begin <= ms);
    if (index < 0) index = 0;
    await _go(index, ms - _begins[index], plays: _player?.value.isPlaying ?? false);
    if (mounted) setState(() => _dragged = null);
  }

  void _tapped() {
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

  @override
  void dispose() {
    _turn++;
    _player?.removeListener(_moved);
    for (final one in _open.values) {
      unawaited(one.then((player) => player.dispose(), onError: (_) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final all = widget.take.ms;
    final plays = player?.value.isPlaying ?? false;
    final at = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(widget.take.at));
    const small = TextStyle(
      color: Colors.white,
      fontSize: 13,
      fontFeatures: [FontFeature.tabularFigures()],
    );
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
            Expanded(
              child: Center(
                child: _failed
                    ? Text(tr('This video can’t be played.'), style: small.copyWith(fontSize: 16))
                    : player == null
                    ? const CircularProgressIndicator(color: Colors.white)
                    : AspectRatio(
                        aspectRatio: player.value.aspectRatio,
                        child: GestureDetector(onTap: _tapped, child: VideoPlayer(player)),
                      ),
              ),
            ),
            Slider(
              value: (_dragged ?? _at.toDouble()).clamp(0, all.toDouble()),
              max: math.max(1, all).toDouble(),
              semanticFormatterCallback: (value) => clockText(value.round()),
              onChanged: player == null ? null : (value) => setState(() => _dragged = value),
              onChangeEnd: (value) => unawaited(_seek(value)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(clockText(_dragged?.round() ?? _at), style: small),
                  IconButton.filled(
                    tooltip: plays ? tr('Pause') : tr('Play'),
                    iconSize: 34,
                    onPressed: player == null ? null : _tapped,
                    icon: Icon(plays ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                  Text(clockText(all), style: small),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
