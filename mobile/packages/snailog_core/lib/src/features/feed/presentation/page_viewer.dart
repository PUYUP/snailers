import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../config/app_config.dart';
import '../../live/presentation/live_tab.dart' show duration;
import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/book_turn.dart';
import '../../../ui/brand.dart' show Shell;
import '../../../ui/near.dart';
import '../../../ui/net_picture.dart';
import '../../../core/network/api_providers.dart';
import '../../canvas/canvas_page.dart' show openSoundOf, recordedPagesProvider, useLayout;
import '../../canvas/recording_player.dart';
import '../../canvas/used.dart';
import '../../canvas/used_view.dart';
import '../../sound/heard_making.dart';
import '../../sound/share/heard_with.dart';
import '../../sound/sound_piece.dart';
import '../../sound/sound_widgets.dart' show clockText;
import '../../sound/sounds.dart';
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
    final (here: photos, :count) = photosOf(ref, widget.item);
    return Scaffold(
      appBar: AppBar(
        title: count > 1 ? Text('${_page + 1} / $count') : null,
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
          child: PageExtras(item: widget.item, page: _page, on: this, keepsRoom: true),
        ),
      ),
      body: BookTurn(
        count: count,
        first: widget.first,
        enabled: !_near,
        onChanged: (page) {
          stopPlaying();
          setState(() => _page = page);
        },
        builder: (context, index) => switch (photos.elementAtOrNull(index)) {
          // The rest of them is still on its way.
          null => const Center(child: CircularProgressIndicator()),
          final photo => Near(
            onNear: (near) => setState(() => _near = near),
            child: AspectRatio(
              aspectRatio: photo.aspectRatio.toDouble(),
              child: PagePicture(
                photo,
                near: _near && index == _page,
                playing: playing && index == _page ? playerOf(ref, widget.item, index) : null,
              ),
            ),
          ),
        },
      ),
    );
  }
}

/// What can be done with a page someone shows: watch how it was made, and set out one like it.
/// Its room is there before that is known, so the page above it stays where it is.
class PageExtras extends ConsumerWidget {
  const PageExtras({
    required this.item,
    required this.page,
    required this.on,
    this.keepsRoom = false,
    super.key,
  });

  final FeedItem item;

  /// Which of its pages.
  final int page;

  /// The screen it's played on.
  final PlaysMaking on;

  /// Also when there turns out to be less to do, or nothing.
  final bool keepsRoom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asked = ref.watch(shownPagesProvider(item.id));
    final shown = asked.value?.elementAtOrNull(page);
    final heard = item.hasSound
        ? ref
              .watch(heardWithProvider(item.id))
              .value
              ?.where((sound) => sound.page == page)
              .firstOrNull
        : null;
    // One's own: all of it, and everything that can be done with it.
    final pages = item.mine
        ? ref.watch(recordedPagesProvider(item.id)).value ?? const <String>[]
        : const <String>[];
    // Changed here and not there yet, it could be another page.
    final mine = pages.length == item.photos.length ? pages.elementAtOrNull(page) : null;
    final own = mine == null ? null : ref.watch(soundOfProvider(aboutPage(mine)));
    final now = switch (shown) {
      null => const SizedBox.shrink(),
      _ when on.playing => MakingControls(on),
      final shown => _buttons(
        watch: shown.recorded ? on.play : null,
        hear: own != null
            ? () => unawaited(openSoundOf(context, mine!))
            : heard == null
            ? null
            : () => unawaited(_hear(context, ref, shown, heard)),
        time: own?.ms,
        copy: AppConfig.journalCanvas && shown.layout.isNotEmpty
            ? () => unawaited(useLayout(context, shown.layout))
            : null,
        used: shown.used.isEmpty ? null : () => unawaited(_showUsed(context, shown)),
        minutes: shown.minutes,
      ),
    };
    final room = keepsRoom || on.playing || (asked.isLoading && !asked.hasValue);
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // As large as it can get.
          if (room)
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: _buttons(
                watch: () {},
                hear: item.hasSound || own != null ? () {} : null,
                copy: AppConfig.journalCanvas ? () {} : null,
                used: () {},
                minutes: 90,
              ),
            ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: KeyedSubtree(
              key: ValueKey((shown == null, on.playing, heard == null, own?.ms)),
              child: now,
            ),
          ),
        ],
      ),
    );
  }

  /// Together with how it was made, when others may see that.
  Future<void> _hear(BuildContext context, WidgetRef ref, ShownPage shown, SharedSound sound) {
    on.stopPlaying();
    final photo = item.photos.elementAtOrNull(page);
    final server = ref.read(snailogApiProvider).journal;
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => HeardMakingPage(
          title: item.author.name,
          pieces: sound.pieces,
          excerpts: sound.excerpts,
          load: () async => shown.recorded ? await Playable.shown(server, item.id, page) : null,
          still: photo == null
              ? null
              : AspectRatio(aspectRatio: photo.aspectRatio.toDouble(), child: PagePicture(photo)),
        ),
      ),
    );
  }

  static Future<void> _showUsed(BuildContext context, ShownPage shown) => UsedSheet.open(
    context,
    UsedSheet(
      title: tr('Digital journal'),
      rows: [
        for (final one in shown.used)
          // One of a newer version isn't known here.
          switch (UsedKind.values.asNameMap()[one.kind]) {
            final kind? => (
              kind: kind,
              id: one.id,
              amount: one.amount?.toDouble(),
              name: usedName(kind, one.id),
            ),
            null => null,
          },
      ],
      picture: switch (shown.swatches) {
        final url? => NetworkImage(url),
        null => null,
      },
    ),
  );

  static Widget _buttons({
    VoidCallback? watch,
    VoidCallback? hear,
    VoidCallback? copy,
    VoidCallback? used,
    int minutes = 0,
    int? time,
  }) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    alignment: WrapAlignment.center,
    spacing: 10,
    runSpacing: 4,
    children: [
      if (hear != null)
        FilledButton.icon(
          onPressed: hear,
          icon: const Shell(size: 24),
          label: Text(
            time == null ? tr('Hear it being made') : '${tr('Recording')} · ${clockText(time)}',
          ),
        ),
      if (watch != null)
        FilledButton.tonalIcon(
          onPressed: watch,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(tr('See it being made')),
        ),
      if (copy != null)
        OutlinedButton.icon(
          onPressed: copy,
          icon: const Icon(Icons.dashboard_customize_outlined),
          label: Text(tr('Use this layout')),
        ),
      if (used != null)
        TextButton.icon(
          onPressed: used,
          icon: const Icon(Icons.checklist_rounded),
          label: Text(tr('What was used')),
        ),
      if (minutes > 0)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            const Icon(Icons.timer_outlined, size: 18),
            Text(tr('Took {spentTime}', {'spentTime': duration(Duration(minutes: minutes))})),
          ],
        ),
    ],
  );
}

/// A page, or how it's made while that's [playing].
class PagePicture extends StatelessWidget {
  const PagePicture(this.photo, {this.near = false, this.playing, super.key});

  final FeedPhoto photo;

  /// Looked at from close by: with all there is to see on it.
  final bool near;

  /// What's to be seen in place of it.
  final Widget? playing;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // The small one is here already, from the feed.
      Image(
        image: pictureAt(context, photo.thumbnail),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
      Image(
        image: netPicture(context, photo.image),
        fit: BoxFit.cover,
        semanticLabel: tr('Digital journal'),
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
      if (near)
        Image(
          image: pictureAt(context, photo.image),
          fit: BoxFit.cover,
          excludeFromSemantics: true,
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
  static const _speeds = [0.1, 0.25, 0.5, 1.0, 2.0, 4.0];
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

  /// It begins once the recording is here.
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

/// Plays page [index] of [item] as it was recorded.
extension PlayerOf on PlaysMaking {
  Widget? playerOf(WidgetRef ref, FeedItem item, int index) {
    final shown = ref.read(shownPagesProvider(item.id)).value?.elementAtOrNull(index);
    if (shown == null || !shown.recorded) return null;
    final server = ref.read(snailogApiProvider).journal;
    return RecordingPlayer(
      key: ValueKey('${item.id} $index'),
      load: () => Playable.shown(server, item.id, index),
      time: time,
      onReady: begins,
      onNothing: cantPlay,
    );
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
