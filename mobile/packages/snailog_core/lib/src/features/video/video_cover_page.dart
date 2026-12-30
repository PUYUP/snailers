import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/say.dart';
import '../live/application/live_providers.dart' show liveActionsProvider;
import '../sound/sound_widgets.dart' show ClockText, clockText;
import 'footage.dart';
import 'video_address.dart';
import 'video_piece.dart';
import 'video_playback.dart';
import 'video_store.dart';
import 'videos.dart';

/// Which moment of a video others see it and what was made by.
class VideoCoverPage extends ConsumerStatefulWidget {
  const VideoCoverPage(this.take, {super.key});

  final VideoTake take;

  static Route<void> route(VideoTake take) =>
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => VideoCoverPage(take));

  @override
  ConsumerState<VideoCoverPage> createState() => _VideoCoverPageState();
}

class _VideoCoverPageState extends ConsumerState<VideoCoverPage> {
  /// Near the end is the result; at the very end there's the hand that stops it.
  late int _at = math.max(0, widget.take.ms - 5000);
  late final VideoPlayback _playback;
  bool _keeping = false;

  /// Where a finger wants it, while it's still on its way to where it was before.
  int? _wanted;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _playback = playbackOf(ref, widget.take, plays: false, from: _at);
  }

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  Future<void> _to(int ms) async {
    setState(() => _at = ms.clamp(0, widget.take.ms));
    _wanted = _at;
    if (_moving) return;
    _moving = true;
    while (_wanted != null && mounted) {
      final to = _wanted!;
      _wanted = null;
      await _playback.seek(to.toDouble());
    }
    _moving = false;
  }

  Future<void> _choose() async {
    setState(() => _keeping = true);
    final (tell, navigator) = (voiceOf(context), Navigator.of(context));
    final all = ProviderScope.containerOf(context, listen: false);
    final (take, (piece, at)) = (widget.take, widget.take.partAt(_at));
    try {
      final store = await all.read(videoStoreProvider.future);
      final address = await all.read(videoAddressProvider)(piece.id);
      final picture = await store.cover(take.id);
      await all
          .read(footageProvider)
          .still(
            address.isScheme('file') ? File.fromUri(address) : File('$address'),
            picture,
            // The very last picture isn't always there.
            at: math.min(at, math.max(0, piece.ms - 100)),
            side: 2400,
            exact: true,
          );
      await all
          .read(liveActionsProvider)
          .cover(take.about.id, moment: take.id, picture: await picture.readAsBytes());
      // Wherever a small picture of it is shown on this phone.
      await picture.copy((await store.still(take.pieces.first.id)).path);
      all.read(pictureTurnsProvider.notifier).turn();
      tell(tr('This is the cover now'));
      navigator.pop();
    } on Object catch (error) {
      debugPrint('Video: $error');
      tell(tr('That didn’t work. Try again in a moment.'));
      if (mounted) setState(() => _keeping = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(color: Colors.white, fontSize: 13);
    final all = widget.take.ms;
    Widget step(int seconds) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        minimumSize: const Size(56, 44),
        padding: EdgeInsets.zero,
      ),
      onPressed: _keeping ? null : () => unawaited(_to(_at + seconds * 1000)),
      child: Semantics(
        label: seconds < 0
            ? tr('Seconds back: {count}', {'count': -seconds})
            : tr('Seconds on: {count}', {'count': seconds}),
        excludeSemantics: true,
        child: Text('${seconds < 0 ? '−' : '+'}${seconds.abs()} s'),
      ),
    );
    return Scaffold(
      backgroundColor: const Color(0xFF1C1612),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(tr('Choose the cover'), style: const TextStyle(color: Colors.white)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: IgnorePointer(child: VideoPicture(_playback))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                tr('Slide to the moment that shows it best. Others see your creation by it.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Row(
                children: [
                  ClockText(_at, style: small),
                  Expanded(
                    child: Slider(
                      value: _at.clamp(0, all).toDouble(),
                      max: math.max(1, all).toDouble(),
                      activeColor: Colors.white,
                      inactiveColor: Colors.white30,
                      semanticFormatterCallback: (value) => clockText(value.round()),
                      onChanged: _keeping ? null : (value) => unawaited(_to(value.round())),
                    ),
                  ),
                  ClockText(all, style: small),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [step(-10), step(-1), step(1), step(10)],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: ListenableBuilder(
                listenable: _playback,
                builder: (context, _) => FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _keeping || _playback.player == null
                      ? null
                      : () => unawaited(_choose()),
                  child: Text(_keeping ? tr('One moment…') : tr('Make it the cover')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
