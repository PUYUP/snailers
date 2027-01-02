import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' hide Replay;

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/stickers.dart';
import '../../../ui/washi.dart';
import '../../canvas/canvas_page.dart' show RemindButton;
import '../../collection/application/collection_providers.dart' show itemProvider;
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../feed/application/feed_providers.dart' show feedActionsProvider, feedItemProvider;
import '../../safety/report_sheet.dart';
import '../../video/video_list.dart';
import '../../video/film.dart';
import '../../video/videos.dart';
import '../../sound/course.dart';
import '../../sound/replay.dart';
import '../../sound/share/excerpts.dart' show aroundA;
import '../../sound/share/heard_with.dart';
import '../../sound/sound_panel.dart';
import '../../sound/sound_piece.dart';
import '../../sound/sound_source.dart';
import '../../sound/sound_widgets.dart';
import '../../sound/sounds.dart';
import '../../sound/two/arrivals.dart' show comingOfProvider;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, FeedItemMenu, ReactionBar;
import '../../share/creation_share_page.dart';
import '../application/lasted.dart';
import '../application/live_outbox.dart' show liveOutboxProvider;
import '../application/live_providers.dart';
import '../application/live_socket.dart';
import '../../kept/errand.dart';
import '../../kept/kept_collection.dart' show keptProvider;
import 'live_moments.dart';
import 'live_stage.dart';
import 'moment_video.dart';
import 'stage_layout.dart';
import 'summary.dart';
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';
import '../../feed/presentation/challenge.dart' show ChallengeMark;
import '../../feed/presentation/tags.dart' show TagWords;

/// The page of a creation made live, for everyone, its maker included: its moments on the
/// stage, what people do with it, and how many tools, materials, photos and notes it
/// has, each opening their list. One being made live is followed here too.
class CreationViewer extends ConsumerStatefulWidget {
  const CreationViewer({
    required this.session,
    this.watching = 0,
    this.momentId,
    this.card,
    super.key,
  });

  final LiveSessionDetail session;
  final int watching;
  final String? momentId;

  /// The creation once published: its words and reactions. Null while there's none.
  final FeedItem? card;

  @override
  ConsumerState<CreationViewer> createState() => _CreationViewerState();
}

class _CreationViewerState extends ConsumerState<CreationViewer> with TickerProviderStateMixin {
  late int _selected = _first();
  late final _pages = PageController(initialPage: _selected);

  /// Following the newest moment: new ones slide in on their own.
  bool _following = false;
  bool _revealed = false;
  bool _sticking = false;

  /// Followed or not on this page; null while nothing was pressed.
  bool? _follows;
  bool _saving = false;

  /// The note after a first sticker: whether to follow its maker.
  bool _asking = false;

  bool get _canFollow => !widget.session.mine && widget.session.author.handle != null;

  @override
  void initState() {
    super.initState();
    // Not once it's asked for: there can be a newer one by then.
    _following = _selected == _last;
  }

  Future<void> _follow({required bool on}) async {
    final handle = widget.session.author.handle;
    if (handle == null || _saving) return;
    setState(() => _saving = true);
    final done = await runAction(
      context,
      () => ref.read(feedActionsProvider).follow(handle, on: on),
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!done) return;
      _follows = on;
      _asking = false;
    });
  }

  bool _asked = false;

  Future<void> _stick(StickerEnumValue sticker) async {
    final sent = await runAction(
      context,
      () => ref.read(liveActionsProvider).stick(widget.session.id, sticker),
    );
    // Once a visit, and only who doesn't follow yet.
    if (!sent || !mounted || _asked || !_canFollow) return;
    if (_follows ?? widget.session.isFollowing) return;
    setState(() => _asked = _asking = true);
  }

  List<TimelineEntry> get _moments => widget.session.timeline;
  int get _last => _moments.isEmpty ? 0 : _moments.length - 1;

  /// Where to start: the moment asked for, if it's still there. Or the newest while
  /// live, and the result (the last photo) after.
  int _first() {
    final asked = _moments.indexWhere((entry) => entry.id == widget.momentId);
    if (asked >= 0) return asked;
    if (widget.session.isLive) return _last;
    final result = _moments.lastIndexWhere((entry) => entry.image != null);
    return result < 0 ? _last : result;
  }

  Future<void> _manage() async {
    final id = widget.session.creationId;
    await context.push(Routes.manageItem(id));
    if (!mounted) return;
    ref
      ..invalidate(liveSessionProvider(widget.session.id))
      ..invalidate(feedItemProvider(id))
      ..invalidate(itemProvider(id));
  }

  List<TimelineEntry> get _photos => [
    for (final entry in _moments)
      if (entry.image != null) entry,
  ];

  /// Starting with the photo on the stage, or else the last one: the result.
  Future<void> _share() {
    final photos = _photos;
    final shown = photos.indexOf(_moments[_selected.clamp(0, _last)]);
    return CreationSharePage.open(
      context,
      name: widget.session.name,
      pack: WashiPack.of(widget.session.pack),
      made: widget.session.endedAt,
      onVideo: widget.session.isLive
          ? null
          : (context) => context.push(Routes.liveVideo(widget.session.id)),
      first: shown < 0 ? photos.length - 1 : shown,
      photos: [
        for (final photo in photos)
          (
            image: photo.image!,
            thumbnail: photo.thumbnail ?? photo.image!,
            aspectRatio: photo.aspectRatio?.toDouble() ?? 1,
          ),
      ],
    );
  }

  Future<void> _list(SummaryKind kind, {required bool blurred}) async {
    if (kind == SummaryKind.videos && widget.session.mine) return _videos();
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SummarySheet(kind: kind, moments: _moments, blurred: blurred),
    );
    if (picked != null && mounted) _go(picked);
  }

  /// Theirs, to play one on the stage or to delete it.
  Future<void> _videos() async {
    final about = aboutLive(widget.session.id);
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                child: Text(tr('Video'), style: Theme.of(context).textTheme.titleLarge),
              ),
              Expanded(
                child: Consumer(
                  builder: (context, ref, _) {
                    final here = {for (final take in ref.watch(videosOfProvider(about))) take.id};
                    return VideoList(
                      about,
                      elsewhere: [
                        for (final entry in _moments)
                          if (kindOf(entry) == MomentKind.video && !here.contains(entry.id)) entry,
                      ],
                      pictures: {
                        for (final entry in _moments) entry.id: ?(entry.thumbnail ?? entry.image),
                      },
                      published: widget.session.finished,
                      onPick: (id) => Navigator.pop(context, id),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final index = _moments.indexWhere((entry) => entry.id == picked);
    if (index < 0) return;
    final take = ref.read(videoOfMomentProvider((about: about, id: picked)));
    take == null ? _go(index) : _playFrom(take.at.millisecondsSinceEpoch);
  }

  @override
  void didUpdateWidget(CreationViewer old) {
    super.didUpdateWidget(old);
    if (_moments.isEmpty) return;
    final target = _following && widget.session.isLive ? _last : _selected.clamp(0, _last);
    // A video was deleted while it's played.
    if (_screen case final screen?
        when !screen.films.every((film) => _moments.any((entry) => entry.id == film.take))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _screen == screen) _endPlay();
      });
    }
    if (target != _selected || old.session.timeline.length != _moments.length) {
      _selected = target;
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(target));
    }
  }

  @override
  void dispose() {
    _seen.dispose();
    _replay?.dispose();
    _playedAt.dispose();
    _pages.dispose();
    super.dispose();
  }

  // ---- played again, in the time it took

  /// While it's played: the sound and the videos lead, one after the other, and the stage shows
  /// what there was at that moment.
  Replay? _replay;

  /// Where the videos are seen; null when there are none of them here.
  FilmScreen? _screen;
  late final _playedAt = ValueNotifier(widget.session.startedAt);
  late final AppLifecycleListener _seen = AppLifecycleListener(onHide: () => _replay?.pause());

  /// Only excerpts are heard: each belongs to the photo that came at the end of it, and that's
  /// to be seen from its beginning.
  bool _early = false;

  int _timeOf(int index, {bool? early}) =>
      _moments[index].at.millisecondsSinceEpoch -
      (early ?? _early ? aroundA(SoundKind.live).before : 0);

  /// Whether there's something to hear of that moment.
  bool _isHeard(SharedSound sound, int index) {
    final at = _timeOf(index, early: false);
    return sound.pieces.any((piece) => piece.began - 1000 <= at && at <= piece.ended + 1000);
  }

  /// All there is of it, in the order it was: from the time [from] on, or from the moment that's on
  /// the stage; from the start when that's the result, unless it's that moment they want to hear.
  void _play(SharedSound? sound, {int? from}) {
    final films = _films();
    _early = films.isEmpty && (sound?.excerpts ?? false);
    final sounds = sound?.pieces ?? const <SoundPiece>[];
    final course = _early
        ? Course.excerpts(
            sounds,
            steps: [
              for (var i = 0; i < _moments.length; i++)
                if (_isHeard(sound!, i)) _timeOf(i),
            ],
          )
        : Course(
            pieces: [...sounds, ...besides(films, sounds)],
            steps: [for (var i = 0; i < _moments.length; i++) _timeOf(i)],
          );
    final (replay, screen) = films.isEmpty
        ? (replayOf(ref, this, course), null)
        : filmsOf(ref, this, course, films);
    if (from != null) {
      replay.seek(course.positionOf(from));
    } else if (_moments.isNotEmpty &&
        (_selected < _last || _early && _isHeard(sound!, _selected))) {
      replay.seek(course.positionOf(_timeOf(_selected)));
    }
    replay.position.addListener(_followSound);
    setState(() {
      _replay = replay..play();
      _screen = screen;
    });
    _followSound();
  }

  /// The videos of it that are on this phone.
  List<FilmPiece> _films() => !widget.session.mine
      ? const []
      : [
          for (final take in ref.read(videosOfProvider(aboutLive(widget.session.id))))
            for (final piece in take.pieces) FilmPiece(piece),
        ];

  void _playFrom(int time) {
    final replay = _replay;
    if (replay == null) return _play(_shared, from: time);
    replay
      ..seek(replay.course.positionOf(time))
      ..play();
  }

  /// Somewhere in a recording on the timeline: from there. A video that isn't here is only shown.
  void _toTime(String? video, int time) {
    if (video != null &&
        ref.read(videoOfMomentProvider((about: aboutLive(widget.session.id), id: video))) == null) {
      return _go(_moments.indexWhere((entry) => entry.id == video));
    }
    _playFrom(time);
  }

  /// What there is to hear, as the page shows it now.
  SharedSound? _shared;

  void _endPlay() {
    final replay = _replay;
    setState(() => _replay = _screen = null);
    // Once nothing shows it any more.
    WidgetsBinding.instance.addPostFrameCallback((_) => replay?.dispose());
  }

  void _followSound() {
    final replay = _replay;
    if (replay == null) return;
    final now = replay.time;
    if ((now.difference(_playedAt.value)).inMilliseconds.abs() >= 1000) _playedAt.value = now;
    if (_moments.isEmpty) return;
    var index = _selected.clamp(0, _last);
    while (index < _last && _timeOf(index + 1) <= now.millisecondsSinceEpoch) {
      index++;
    }
    while (index > 0 && _timeOf(index) > now.millisecondsSinceEpoch) {
      index--;
    }
    if (index == _selected) return;
    setState(() => _selected = index);
    _show(index);
  }

  /// Chosen by hand while it's played: it goes on from there.
  void _soundTo(int index) {
    final replay = _replay;
    if (replay == null) return;
    replay.seek(replay.course.positionOf(_timeOf(index)));
  }

  /// Counts the slides to a chosen moment; the pages passed on the way aren't picked.
  int _slide = 0;
  bool _sliding = false;

  void _paged(int index) {
    if (_sliding) return;
    setState(() {
      _selected = index;
      _following = index == _last;
    });
    _soundTo(index);
  }

  Future<void> _slideTo(int index) async {
    final slide = ++_slide;
    _sliding = true;
    // From far away only the last bit of the way: the photos in between would all be
    // fetched for a glimpse.
    final from = _pages.page ?? index.toDouble();
    if ((index - from).abs() > 3) _pages.jumpToPage(index > from ? index - 1 : index + 1);
    await _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
    if (!mounted || slide != _slide) return; // a newer one took over
    _sliding = false;
    // Stopped by a finger on the way: that's the moment on stage now.
    final page = _pages.hasClients ? _pages.page?.round() : null;
    if (page != null && page != _selected) _paged(page);
  }

  void _show(int index) {
    if (!_pages.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      unawaited(_slideTo(index));
    }
  }

  void _go(int index) {
    setState(() {
      _selected = index;
      _following = index == _last;
    });
    _soundTo(index);
    _show(index);
  }

  bool _isWaiting(LiveSessionDetail session) =>
      session.mine &&
      session.finished &&
      ref.watch(
        keptProvider.select(
          (now) => now.acts.any(
            (act) =>
                act.waiting &&
                act.errand?.kind == ErrandKind.finish &&
                act.path.contains(session.id),
          ),
        ),
      );

  /// All of it when it's on this phone; otherwise what its maker lets others hear.
  SharedSound? _sound() {
    if (ref.watch(soundOfProvider(aboutLive(widget.session.id))) case final own?) {
      return (page: 0, excerpts: false, pieces: own.pieces);
    }
    final card = widget.card;
    if (card == null || !card.hasSound) return null;
    return ref.watch(heardWithProvider(card.id)).value?.firstOrNull;
  }

  /// Their own recording: how long it is, and with it everything that can be done with it.
  Future<void> _open() async {
    final about = aboutLive(widget.session.id);
    if (!await SoundPanel.open(context, about, finished: true) || !mounted) return;
    final own = ref.read(soundOfProvider(about));
    if (own != null) _play((page: 0, excerpts: false, pieces: own.pieces));
  }

  Widget _menu(Widget menu) => Material(
    color: stageGlass,
    shape: const CircleBorder(),
    child: SizedBox.square(dimension: 44, child: menu),
  );

  /// A button above the caption; open, every sticker is one tap away, again and again.
  List<Widget> _stickerTray() => [
    if (_sticking)
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        decoration: BoxDecoration(color: stageGlass, borderRadius: BorderRadius.circular(22)),
        child: Center(heightFactor: 1, child: StickerSheetPaper(onPick: _stick)),
      ),
    StageButton(
      icon: _sticking ? Icons.close_rounded : Icons.add_reaction_outlined,
      tooltip: _sticking ? tr('Close stickers') : tr('Send a sticker'),
      onPressed: () => setState(() => _sticking = !_sticking),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final top = MediaQuery.paddingOf(context).top + 8;
    final blurred = session.sensitive && !session.mine && !_revealed;
    final newer = _last - _selected;
    final current = _moments.isEmpty ? null : _moments[_selected.clamp(0, _last)];
    final theme = Theme.of(context);
    final sound = _shared = session.isLive || blurred ? null : _sound();
    final replay = _replay;
    final about = aboutLive(session.id);
    final (own, coming) = session.isLive || !session.mine
        ? (null, null)
        : (ref.watch(soundOfProvider(about)), ref.watch(comingOfProvider(about)));
    final recorded = own != null || coming != null;
    final filmed = !session.isLive && session.mine && ref.watch(videosOfProvider(about)).isNotEmpty;
    final lasted = ref.lasted(session, sounds: session.mine ? null : sound?.pieces ?? const []);
    return StageLayout(
      // The timeline takes the rest of the screen, as on the maker's page.
      lastAtLeast: replay == null
          ? TimelineCard.atLeast(context, lasted: lasted)
          : TimelineCard.atLeast(context, summary: ReplayControls.height(context), lasted: lasted),
      stage: Stack(
        fit: StackFit.expand,
        children: [
          if (_moments.isEmpty)
            ColoredBox(
              color: theme.colorScheme.surfaceContainerLow,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(48),
                  child: Text(
                    session.isLive
                        ? tr('Nothing yet. The first photo or note shows here.')
                        : tr('No photos yet.'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
            )
          else
            PageView.builder(
              controller: _pages,
              itemCount: _moments.length,
              onPageChanged: _paged,
              itemBuilder: (context, index) => switch (_moments[index]) {
                final entry when kindOf(entry) == MomentKind.video && !blurred => VideoMoment(
                  entry: entry,
                  about: about,
                  mine: session.mine,
                  published: session.mine && session.finished && _replay == null,
                  onPlay: () => _playFrom(entry.at.millisecondsSinceEpoch),
                ),
                final entry => LiveMoment(
                  entry: entry,
                  blurred: blurred,
                  onReveal: () => setState(() => _revealed = true),
                ),
              },
            ),
          // Whoever swipes goes on to the next moment, also while a video is played.
          if (_screen case final screen?)
            Positioned.fill(child: IgnorePointer(child: FilmView(screen))),
          Positioned(
            left: 12,
            right: 12,
            top: top,
            child: StageTopBar(
              below: !session.mine,
              session: session,
              watching: widget.watching,
              trailing: session.isLive
                  ? session.mine
                        ? null
                        : _menu(
                            SafetyMenu(
                              handle: session.author.handle,
                              color: Colors.white,
                              report: (reason, note) =>
                                  ref.read(liveActionsProvider).report(session.id, reason, note),
                              onGone: () =>
                                  context.canPop() ? context.pop() : context.go(Routes.home),
                            ),
                          )
                  : session.mine
                  ? Row(
                      spacing: 8,
                      children: [
                        if (_photos.isNotEmpty)
                          StageButton(
                            icon: Icons.ios_share_rounded,
                            tooltip: tr('Share'),
                            onPressed: _share,
                          ),
                        StageButton(
                          icon: Icons.edit_outlined,
                          tooltip: tr('Edit'),
                          onPressed: _manage,
                        ),
                        RemindButton(
                          item: session.creationId,
                          name: session.name,
                          day: session.startedAt,
                          stage: true,
                        ),
                      ],
                    )
                  : switch (widget.card) {
                      final card? => _menu(FeedItemMenu(item: card, color: Colors.white)),
                      null => null,
                    },
              leading: session.mine
                  ? StagePill(height: 44, child: Text('${session.name} · ${session.author.name}'))
                  : _MakerPill(
                      session: session,
                      // Someone followed before needs no button; it's for the others.
                      follows: _canFollow && !(session.isFollowing && _follows == null)
                          ? _follows ?? false
                          : null,
                      onFollow: _saving ? null : (on) => _follow(on: on),
                    ),
            ),
          ),
          if (session.isLive && newer > 0)
            Positioned(
              top: top + (session.mine ? 58 : 98),
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC62828),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => _go(_last),
                  icon: const Icon(Icons.fiber_manual_record, size: 12),
                  label: Text(tr('Back to live · {newer} newer', {'newer': newer})),
                ),
              ),
            ),
          if (_moments.length > 1) ...[
            Positioned(
              left: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: StageButton(
                  icon: Icons.chevron_left,
                  tooltip: tr('Earlier moment'),
                  onPressed: _selected > 0 ? () => _go(_selected - 1) : null,
                ),
              ),
            ),
            Positioned(
              right: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: StageButton(
                  icon: Icons.chevron_right,
                  tooltip: tr('Later moment'),
                  onPressed: _selected < _last ? () => _go(_selected + 1) : null,
                ),
              ),
            ),
          ],
          if (session.isLive)
            Positioned.fill(
              child: FlyingStickers(
                flying: ref.watch(liveSocketProvider(session.id).notifier).stickers,
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                if (session.isLive && !session.mine) ..._stickerTray(),
                if (sound != null || recorded || !session.isLive && session.mine)
                  Row(
                    spacing: 10,
                    mainAxisAlignment: sound == null && !recorded && !filmed
                        ? MainAxisAlignment.end
                        : MainAxisAlignment.spaceBetween,
                    children: [
                      if (recorded && replay == null)
                        Flexible(
                          child: HearButton(
                            time: (own?.ms ?? 0) + (coming ?? 0),
                            label: tr('Recording'),
                            onPressed: () => unawaited(_open()),
                          ),
                        )
                      else if (replay != null || sound != null || filmed)
                        Flexible(
                          child: HearButton(
                            icon: sound != null
                                ? null
                                : replay == null
                                ? Icons.play_arrow_rounded
                                : Icons.close_rounded,
                            label: replay != null
                                ? sound == null
                                      ? tr('Close')
                                      : tr('Close the sound')
                                : sound == null
                                ? tr('Play all')
                                : sound.excerpts &&
                                      _moments.isNotEmpty &&
                                      _isHeard(sound, _selected.clamp(0, _last))
                                ? tr('Hear this step')
                                : tr('Play with sound'),
                            onPressed: () => replay == null ? _play(sound) : _endPlay(),
                          ),
                        ),
                      if (!session.isLive &&
                          session.mine &&
                          replay == null &&
                          _moments.any((m) => m.image != null))
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                          onPressed: () => context.push(Routes.liveVideo(session.id)),
                          icon: const Icon(Icons.movie_creation_outlined, size: 20),
                          label: Text(tr('Make a video')),
                        ),
                    ],
                  ),
                if (current != null)
                  ListenableBuilder(
                    listenable: Listenable.merge([_screen]),
                    builder: (context, _) => _Caption(
                      entry: current,
                      // What was written meanwhile is read under the video.
                      words: _screen?.shown != null,
                      position: tr('{x} of {length}', {
                        'x': _selected + 1,
                        'length': _moments.length,
                      }),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      below: [
        if (_asking) ...[
          _FollowNote(
            name: session.author.name,
            onNo: () => setState(() => _asking = false),
            onFollow: _saving ? null : () => _follow(on: true),
          ),
          const SizedBox(height: 10),
        ] else if (session.isLive && session.status.isNotEmpty) ...[
          NowCard(status: session.status),
          const SizedBox(height: 10),
        ],
        // On a low screen (a phone on its side) the stage needs the room more.
        // And while it's heard: then it's about what's to be seen.
        if (widget.card case final card?
            when MediaQuery.sizeOf(context).height >= 560 && replay == null) ...[
          _About(item: card),
          const SizedBox(height: 8),
        ] else if (_isWaiting(session)) ...[
          _PublishedLater(session.id, private: session.visibility == VisibilityEnum.private),
          const SizedBox(height: 8),
        ],
        TimelineCard(
          session: session,
          selected: _moments.isEmpty ? null : _selected,
          onSelect: _go,
          fill: true,
          at: replay == null ? null : _playedAt,
          lasted: lasted,
          onTime: blurred || session.isLive ? null : _toTime,
          summary: replay == null
              ? SummaryGrid(
                  moments: _moments,
                  onOpen: (kind) => _list(kind, blurred: blurred),
                )
              : ReplayControls(replay),
        ),
      ],
    );
  }
}

/// Finished on this phone, while not everything was sent yet.
class _PublishedLater extends ConsumerWidget {
  const _PublishedLater(this.sessionId, {required this.private});

  final String sessionId;

  /// It's only sent, for nobody else to see.
  final bool private;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      children: [
        const Icon(Icons.cloud_upload_outlined, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(switch (ref.watch(
            liveOutboxProvider.select(
              (now) => (
                now.offline,
                now.waiting.where((moment) => moment.sessionId == sessionId).length,
              ),
            ),
          )) {
            (false, final left) when left > 0 && !ref.watch(keptProvider).offline =>
              private
                  ? tr('Being sent, {count} to go.', {'count': left})
                  : tr('Being sent, {count} to go. Then it’s published by itself.', {
                      'count': left,
                    }),
            _ when private => tr('Kept on this phone. It’s sent once you’re online again.'),
            _ => tr('It’s published once you’re online again.'),
          }, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}

/// Whose page this is, on the stage: their face leads to all of theirs, and they can be
/// followed right here.
class _MakerPill extends StatelessWidget {
  const _MakerPill({required this.session, required this.follows, required this.onFollow});

  final LiveSessionDetail session;

  /// Null: no button.
  final bool? follows;

  /// Null while it's being saved.
  final ValueChanged<bool>? onFollow;

  @override
  Widget build(BuildContext context) {
    final author = session.author;
    final follows = this.follows;
    final onFollow = this.onFollow;
    return Material(
      color: stageGlass,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: switch (author.handle) {
          null => null,
          final handle => () => context.push(Routes.author(handle)),
        },
        child: Padding(
          padding: EdgeInsets.fromLTRB(5, 4, follows == null ? 16 : 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AuthorAvatar(name: author.name, url: author.avatar, size: 36),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      author.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      session.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.25),
                    ),
                  ],
                ),
              ),
              if (follows != null) ...[
                const SizedBox(width: 10),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: follows ? Colors.white24 : null,
                    foregroundColor: follows ? Colors.white : null,
                  ),
                  onPressed: onFollow == null ? null : () => onFollow(!follows),
                  child: Text(follows ? tr('Following') : tr('Follow')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// After a sticker: a good moment to ask.
class _FollowNote extends StatelessWidget {
  const _FollowNote({required this.name, required this.onNo, required this.onFollow});

  final String name;
  final VoidCallback onNo;

  /// Null while it's being saved.
  final VoidCallback? onFollow;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: TapedSheet(
      color: AppTheme.butter,
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.hearts,
      padding: const EdgeInsets.fromLTRB(18, 20, 12, 10),
      child: Theme(
        data: AppTheme.onPaper(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('{name} got your sticker. Hear when they’re live again?', {'name': name}),
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 16,
                height: 1.3,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 4,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: AppTheme.ink,
                  ),
                  onPressed: onNo,
                  child: Text(tr('Not now')),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                  ),
                  onPressed: onFollow,
                  child: Text(
                    tr('Follow {name}', {'name': name}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _Caption extends StatelessWidget {
  const _Caption({required this.entry, required this.position, this.words = false});

  final TimelineEntry entry;
  final String position;

  /// The words of a note too, when it isn't on the stage itself.
  final bool words;

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    final kind = switch (entry) {
      TimelineEntry(kind: TimelineKindEnumKnown(value: TimelineKindEnumValue.material)) => tr(
        'Material used',
      ),
      TimelineEntry(:final videoMs?) => '${tr('Video')} ${clockText(videoMs)}',
      TimelineEntry(image: _?) => tr('Photo'),
      _ => tr('Note'),
    };
    // A note is on the stage already, in full.
    final text = kindOf(entry) == MomentKind.note && !words ? null : entry.note;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(color: stageGlass, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            [kind, time, position].join(' · '),
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          if (text case final note? when note.isNotEmpty)
            Text(
              note,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
        ],
      ),
    );
  }
}

/// What the maker wrote about it (tap to read it all), and the reactions.
class _About extends StatelessWidget {
  const _About({required this.item});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final tags = item.tags.map((tag) => '#$tag').join('  ');
    final hasWords = item.description.isNotEmpty || tags.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasWords)
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => _AboutSheet(item: item),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.description.isNotEmpty)
                    Text(
                      item.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  if (tags.isNotEmpty)
                    Text(tags, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                ],
              ),
            ),
          ),
        ReactionBar(item: item),
      ],
    );
  }
}

class _AboutSheet extends StatelessWidget {
  const _AboutSheet({required this.item});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(item.name, style: theme.textTheme.titleLarge),
              if (item.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(item.description, style: theme.textTheme.bodyLarge),
              ],
              if (item.challenge case final title?) ChallengeMark(title),
              if (item.tags.isNotEmpty) ...[const SizedBox(height: 12), TagWords(item.tags)],
            ],
          ),
        ),
      ),
    );
  }
}
