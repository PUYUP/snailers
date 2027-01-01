import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:video_player/video_player.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/responsive.dart';
import '../../../ui/snail.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/item_steps.dart' show itemBar;
import '../../pro/pro_status.dart';
import '../application/live_providers.dart';
import 'videos_used_up.dart';
import '../../../i18n/tr.dart';

/// Fetches the video at a signed address and hands it to the phone's own share sheet:
/// Instagram, TikTok, WhatsApp, or saving it. A browser that can't share downloads it.
final shareVideoProvider = Provider<Future<void> Function(String url, Rect? from)>(
  (_) => (url, from) async {
    // No sign-in goes along: the address itself is the key.
    final dio = Dio();
    try {
      final film = await dio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(film.data!),
              mimeType: 'video/mp4',
              name: 'snailog.mp4',
            ),
          ],
          fileNameOverrides: const ['snailog.mp4'],
          sharePositionOrigin: from,
        ),
      );
    } finally {
      dio.close();
    }
  },
);

/// The short video of my finished session: made when this opens, then played and shared.
class LiveVideoPage extends ConsumerStatefulWidget {
  const LiveVideoPage({required this.sessionId, super.key});

  final String sessionId;

  @override
  ConsumerState<LiveVideoPage> createState() => _LiveVideoPageState();
}

class _LiveVideoPageState extends ConsumerState<LiveVideoPage> {
  static const _again = Duration(seconds: 2);

  final _button = GlobalKey();
  Timer? _asking;
  VideoPlayerController? _player;
  String? _url;
  VideoAllowance? _usedUp;
  bool _failed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ask(first: true));
  }

  @override
  void dispose() {
    _asking?.cancel();
    unawaited(_player?.dispose());
    super.dispose();
  }

  Future<void> _ask({bool first = false}) async {
    if (first && _failed) setState(() => _failed = false);
    final actions = ref.read(liveActionsProvider);
    try {
      final video = await (first
          ? actions.makeVideo(widget.sessionId)
          : actions.video(widget.sessionId));
      if (!mounted) return;
      if (video.url case final url?) {
        setState(() => _url = url);
        await _play(url);
      } else if (video.state == VideoStateEnum.making) {
        _asking = Timer(_again, _ask);
      } else {
        setState(() => _failed = true);
      }
    } on DioException catch (error) {
      if (!mounted) return;
      if (error.response?.statusCode == 402) return _tellUsedUp();
      // It goes on being made while the connection is gone.
      if (!first && error.response == null) {
        _asking = Timer(_again * 2, _ask);
      } else {
        setState(() => _failed = true);
      }
    }
  }

  Future<void> _tellUsedUp() async {
    try {
      final allowance = await ref.read(liveActionsProvider).videoAllowance();
      if (mounted) setState(() => _usedUp = allowance);
    } on DioException {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _seePro() async {
    await context.push(Routes.pro);
    // A member now: on with the video.
    if (!mounted || !ref.read(hasEverythingProvider)) return;
    setState(() => _usedUp = null);
    await _ask(first: true);
  }

  Future<void> _play(String url) async {
    final player = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await player.initialize();
      await player.setVolume(0);
      await player.setLooping(true);
    } on Object {
      // It can still be shared.
      await player.dispose();
      return;
    }
    if (!mounted) return player.dispose();
    setState(() => _player = player);
    if (!MediaQuery.disableAnimationsOf(context)) await player.play();
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final box = _button.currentContext?.findRenderObject() as RenderBox?;
      final from = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
      final share = ref.read(shareVideoProvider);
      try {
        await share(_url!, from);
      } on DioException catch (error) {
        if (error.response == null) rethrow;
        // Its address is only good for some hours, and this page stayed open.
        final again = (await ref.read(liveActionsProvider).video(widget.sessionId)).url;
        if (again == null) rethrow;
        _url = again;
        await share(again, from);
      }
    } on Object catch (error, trace) {
      debugPrint('Sharing failed: $error\n$trace');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('Couldn\'t share the video. Try again.'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: itemBar(context, title: tr('Your video')),
    body: DottedPage(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: readable(context, const EdgeInsets.fromLTRB(20, 4, 20, 14), max: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_usedUp case final allowance?)
                Expanded(child: VideosUsedUp(allowance: allowance))
              else
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 9 / 16,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
                        child: Stack(
                          clipBehavior: Clip.none,
                          fit: StackFit.expand,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: AppTheme.print,
                                boxShadow: paperShadow,
                              ),
                              child: Theme(
                                data: AppTheme.onPaper(context),
                                child: ColoredBox(
                                  color: const Color(0xFFF6EEE2).of(context),
                                  child: _inside(context),
                                ),
                              ),
                            ),
                            Positioned(
                              top: -12,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Transform.rotate(
                                  angle: -0.05,
                                  child: const WashiTape(
                                    color: Color(0xFFF2937E),
                                    pattern: WashiPattern.stripes,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              if (_usedUp != null) ...[
                if (!ref.watch(hasEverythingProvider))
                  FilledButton(onPressed: _seePro, child: Text(tr('See snailog PRO'))),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('OK'),
                ),
              ] else if (_failed)
                FilledButton.icon(
                  onPressed: () => _ask(first: true),
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(tr('Try again')),
                )
              else
                FilledButton.icon(
                  key: _button,
                  onPressed: _url == null || _busy ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(_busy ? tr('Getting it ready…') : tr('Share')),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _inside(BuildContext context) {
    if (_player case final player?) {
      return Semantics(
        button: true,
        label: tr('Play or pause'),
        child: GestureDetector(
          onTap: () => player.value.isPlaying ? player.pause() : player.play(),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(child: VideoPlayer(player)),
              ValueListenableBuilder(
                valueListenable: player,
                builder: (_, value, _) => AnimatedOpacity(
                  opacity: value.isPlaying ? 0 : 1,
                  duration: const Duration(milliseconds: 160),
                  child: const CircleAvatar(
                    radius: 34,
                    backgroundColor: Color(0xB32B211B),
                    child: Icon(Icons.play_arrow_rounded, size: 40, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final (title, words) = switch ((_failed, _url)) {
      (true, _) => (tr('That didn’t work'), tr('The video couldn’t be made just now.')),
      (_, _?) => (tr('It’s ready!'), tr('Share it, or save it to your phone.')),
      _ => (
        tr('Gluing it together…'),
        tr('Your photos become a short video. It takes about a minute.'),
      ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_failed || _url != null) const Snail(width: 72) else const _Crawling(),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTheme.handwritten(fontSize: 32, height: 1, color: AppTheme.ink),
            ),
            const SizedBox(height: 8),
            Text(
              words,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// The snail busy going along its line, over and over.
class _Crawling extends StatefulWidget {
  const _Crawling();

  @override
  State<_Crawling> createState() => _CrawlingState();
}

class _CrawlingState extends State<_Crawling> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0.5;
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 60,
    child: ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        child: const Snail(width: 64),
        builder: (_, child) => Align(
          alignment: Alignment(_controller.value * 3.4 - 1.7, 1),
          child: Transform.rotate(angle: 0.04 * math.sin(_controller.value * 40), child: child),
        ),
      ),
    ),
  );
}
