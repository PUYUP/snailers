import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../config/app_config.dart';
import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/book_turn.dart';
import '../../../core/network/api_providers.dart';
import '../../canvas/canvas_page.dart' show useLayout;
import '../../canvas/recording_player.dart';
import '../application/feed_providers.dart';

/// The pages of a digital journal over the whole screen, to look at from close by: straight
/// from the feed, or from their own page.
class PageViewer extends ConsumerStatefulWidget {
  const PageViewer({required this.item, this.first = 0, this.about = true, super.key});

  final FeedItem item;
  final int first;

  /// Whether there's a way from here to what's said about it.
  final bool about;

  static Future<void> open(
    BuildContext context,
    FeedItem item, {
    int first = 0,
    bool about = true,
  }) => Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PageViewer(item: item, first: first, about: about),
    ),
  );

  @override
  ConsumerState<PageViewer> createState() => _PageViewerState();
}

class _PageViewerState extends ConsumerState<PageViewer>
    with SingleTickerProviderStateMixin, PlaysMaking {
  late int _page = widget.first;
  bool _near = false;

  @override
  Widget build(BuildContext context) {
    final photos = widget.item.photos;
    return Scaffold(
      appBar: AppBar(
        title: photos.length > 1 ? Text('${_page + 1} / ${photos.length}') : null,
        actions: [
          if (widget.about)
            TextButton(
              onPressed: () {
                final router = GoRouter.of(context);
                Navigator.pop(context);
                unawaited(router.push(Routes.feedItem(widget.item.id)));
              },
              child: Text(tr('About this page')),
            ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: PageExtras(item: widget.item, page: _page, on: this),
        ),
      ),
      body: BookTurn(
        count: photos.length,
        first: widget.first,
        enabled: !_near,
        onChanged: (page) {
          stopPlaying();
          setState(() => _page = page);
        },
        builder: (context, index) => _Near(
          onNear: (near) => setState(() => _near = near),
          child: AspectRatio(
            aspectRatio: photos[index].aspectRatio.toDouble(),
            child: PagePicture(
              photos[index],
              playing: playing && index == _page ? playerOf(ref, widget.item, index) : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Larger with two fingers, or with two taps where one wants to look.
class _Near extends StatefulWidget {
  const _Near({required this.onNear, required this.child});

  final ValueChanged<bool> onNear;
  final Widget child;

  @override
  State<_Near> createState() => _NearState();
}

class _NearState extends State<_Near> with SingleTickerProviderStateMixin {
  final _view = TransformationController();
  late final _moving = AnimationController(vsync: this, duration: const Duration(milliseconds: 240))
    ..addListener(_move);
  Animation<Matrix4>? _way;
  Offset _tapped = Offset.zero;
  bool _near = false;

  @override
  void initState() {
    super.initState();
    _view.addListener(_look);
  }

  @override
  void dispose() {
    _moving.dispose();
    _view.dispose();
    super.dispose();
  }

  void _move() => _view.value = _way!.value;

  void _look() {
    final near = _view.value.getMaxScaleOnAxis() > 1.02;
    if (near == _near) return;
    setState(() => _near = near);
    widget.onNear(near);
  }

  void _twice() {
    const scale = 2.6;
    final to = _near
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-_tapped.dx * (scale - 1), -_tapped.dy * (scale - 1), 0, 1)
            ..scaleByDouble(scale, scale, 1, 1));
    _way = Matrix4Tween(
      begin: _view.value,
      end: to,
    ).animate(CurvedAnimation(parent: _moving, curve: Curves.easeOutCubic));
    unawaited(_moving.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (details) => _tapped = details.localPosition,
    onDoubleTap: _twice,
    child: InteractiveViewer(
      transformationController: _view,
      maxScale: 6,
      panEnabled: _near,
      child: Center(child: widget.child),
    ),
  );
}

/// What can be done with a page someone shows: watch how it was made, and set out one like it.
class PageExtras extends ConsumerWidget {
  const PageExtras({required this.item, required this.page, required this.on, super.key});

  final FeedItem item;

  /// Which of its pages.
  final int page;

  /// The screen it's played on.
  final PlaysMaking on;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = (ref.watch(shownPagesProvider(item.id)).value ?? const []).elementAtOrNull(page);
    if (shown == null) return const SizedBox.shrink();
    if (on.playing) return MakingControls(on);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 4,
      children: [
        if (shown.recorded || shown.making != null)
          FilledButton.tonalIcon(
            onPressed: on.play,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(tr('See it being made')),
          ),
        if (AppConfig.journalCanvas && shown.layout.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => unawaited(useLayout(context, ref, shown.layout)),
            icon: const Icon(Icons.dashboard_customize_outlined),
            label: Text(tr('Use this layout')),
          ),
      ],
    );
  }
}

/// A page, or how it's made while that's [playing].
class PagePicture extends StatelessWidget {
  const PagePicture(this.photo, {this.playing, super.key});

  final FeedPhoto photo;

  /// What's to be seen in place of it.
  final Widget? playing;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // The small one is here already, from the feed.
      Image.network(
        photo.thumbnail,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
      Image.network(
        photo.image,
        fit: BoxFit.cover,
        semanticLabel: tr('Digital journal'),
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
      ?playing,
    ],
  );
}

/// For a screen that can show how a page was made: how far it is, how fast it goes, and
/// whether it's on. It can be stopped and moved to any moment.
mixin PlaysMaking<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  /// As it was chosen the last time.
  static double _speed = 1;
  static const _speeds = [0.5, 1.0, 2.0, 4.0];
  Duration _length = const Duration(seconds: 6);

  late final AnimationController time = AnimationController(vsync: this, duration: _long);
  bool playing = false;

  Duration get _long => _length * (1 / _speed);
  double get speed => _speed;

  @override
  void dispose() {
    time.dispose();
    super.dispose();
  }

  /// It begins once its stages are here.
  void play() => setState(() {
    time.value = 0;
    playing = true;
  });

  /// It's here, and lasts this long at the normal speed.
  void begins(Duration length) {
    _length = length;
    time.duration = _long;
    goOn();
  }

  void cantPlay([Object? _]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('That can’t be played now. Try again later.'))));
    stopPlaying();
  }

  void stopPlaying() {
    time.stop();
    setState(() => playing = false);
  }

  void goOn() => unawaited(time.forward(from: time.isCompleted ? 0 : null));

  void go(double speed) => setState(() {
    _speed = speed;
    time.duration = _long;
    if (time.isAnimating) goOn();
  });
}

/// Plays page [index] of [item]: as it was recorded, or in its stages if it's from before that.
extension PlayerOf on PlaysMaking {
  Widget? playerOf(WidgetRef ref, FeedItem item, int index) {
    final shown = ref.read(shownPagesProvider(item.id)).value?.elementAtOrNull(index);
    if (shown == null) return null;
    final key = ValueKey('${item.id} $index');
    if (shown.recorded) {
      final server = ref.read(snailogApiProvider).journal;
      return RecordingPlayer(
        key: key,
        load: () => Playable.shown(server, item.id, index),
        time: time,
        onReady: begins,
        onNothing: cantPlay,
      );
    }
    return switch (shown.making) {
      final making? => MakingPlayer(
        NetworkImage(making),
        key: key,
        time: time,
        onReady: begins,
        onFailed: cantPlay,
      ),
      null => null,
    };
  }
}

/// Under a page that's being played: stop and go on, to any moment, and how fast.
class MakingControls extends StatelessWidget {
  const MakingControls(this.on, {this.onClose, super.key});

  final PlaysMaking on;

  /// In place of only stopping it.
  final VoidCallback? onClose;

  static String _named(double speed) =>
      '${speed == speed.roundToDouble() ? speed.round() : speed}×';

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: on.time,
    builder: (context, _) => SizedBox(
      // A slider is as high as it can be, which would be all of the screen.
      height: 52,
      child: Row(
        children: [
          IconButton(
            tooltip: on.time.isAnimating ? tr('Pause') : tr('Play'),
            onPressed: on.time.isAnimating
                ? () {
                    on.time.stop();
                    // Stopping says nothing by itself.
                    (context as Element).markNeedsBuild();
                  }
                : on.goOn,
            icon: Icon(
              on.time.isAnimating
                  ? Icons.pause_rounded
                  : on.time.isCompleted
                  ? Icons.replay_rounded
                  : Icons.play_arrow_rounded,
            ),
          ),
          Expanded(
            child: Slider(
              value: on.time.value,
              semanticFormatterCallback: (value) => '${(value * 100).round()}%',
              onChanged: (value) => on.time.value = value,
            ),
          ),
          PopupMenuButton<double>(
            tooltip: tr('Speed'),
            initialValue: on.speed,
            onSelected: on.go,
            itemBuilder: (_) => [
              for (final speed in PlaysMaking._speeds)
                PopupMenuItem(
                  value: speed,
                  child: Text(
                    speed == 1 ? '${_named(speed)}  ${tr('Normal speed')}' : _named(speed),
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              child: Text(_named(on.speed), style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          IconButton(
            tooltip: tr('Close'),
            onPressed: onClose ?? on.stopPlaying,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    ),
  );
}

/// The stages of a page, which are all in one picture, 6 across and 4 down, at the moment
/// [time] is at.
class MakingPlayer extends StatefulWidget {
  const MakingPlayer(
    this.stages, {
    required this.time,
    required this.onReady,
    required this.onFailed,
    super.key,
  });

  final ImageProvider stages;
  final AnimationController time;
  final ValueChanged<Duration> onReady;
  final VoidCallback onFailed;

  static const across = 6, down = 4;

  @override
  State<MakingPlayer> createState() => _MakingPlayerState();
}

class _MakingPlayerState extends State<MakingPlayer> {
  late final _listener = ImageStreamListener(_ready, onError: _failed);
  ImageStream? _stream;
  ImageInfo? _image;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream != null) return;
    _stream = widget.stages.resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  void _ready(ImageInfo image, bool _) {
    if (!mounted) return image.dispose();
    _image?.dispose();
    setState(() => _image = image);
    widget.onReady(const Duration(seconds: 6));
  }

  void _failed(Object _, StackTrace? _) {
    if (mounted) widget.onFailed();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_image) {
    null => const Center(child: CircularProgressIndicator()),
    final image => CustomPaint(painter: _StagesPainter(image.image, widget.time)),
  };
}

class _StagesPainter extends CustomPainter {
  _StagesPainter(this.stages, this.time) : super(repaint: time);

  final ui.Image stages;
  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    const count = MakingPlayer.across * MakingPlayer.down;
    final wide = stages.width / MakingPlayer.across, high = stages.height / MakingPlayer.down;
    void stage(int index, double strength) => canvas.drawImageRect(
      stages,
      Rect.fromLTWH(
        index % MakingPlayer.across * wide,
        index ~/ MakingPlayer.across * high,
        wide,
        high,
      ).deflate(0.5),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Colors.black.withValues(alpha: strength),
    );

    // At the end it's the page itself, which is sharper.
    if (time.value >= 1) return;
    final at = time.value * (count - 1);
    final index = at.floor();
    stage(index, 1);
    if (index + 1 < count && at > index) stage(index + 1, Curves.easeInOut.transform(at - index));
  }

  @override
  bool shouldRepaint(_StagesPainter old) => old.stages != stages;
}
