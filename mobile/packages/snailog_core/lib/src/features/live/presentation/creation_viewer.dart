import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/stickers.dart';
import '../../collection/application/collection_providers.dart' show itemProvider;
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../feed/application/feed_providers.dart' show feedItemProvider;
import '../../feed/presentation/feed_card.dart' show FeedItemMenu, ReactionBar;
import '../../share/creation_share_page.dart';
import '../application/live_providers.dart';
import '../application/live_socket.dart';
import 'live_moments.dart';
import 'live_stage.dart';
import 'stage_layout.dart';
import 'summary.dart';
import '../../../ui/packs/pack.dart';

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

class _CreationViewerState extends ConsumerState<CreationViewer> {
  late int _selected = _first();
  late final _pages = PageController(initialPage: _selected);

  /// Following the newest moment: new ones slide in on their own.
  late bool _following = _selected == _last;
  bool _revealed = false;
  bool _sticking = false;

  List<TimelineEntry> get _moments => widget.session.timeline;
  int get _last => _moments.isEmpty ? 0 : _moments.length - 1;

  /// Where to start: the moment asked for, if it's still there. Or the newest while
  /// live, and the result (the last photo) after.
  int _first() {
    final asked = _moments.indexWhere((entry) => entry.id == widget.momentId);
    if (asked >= 0) return asked;
    if (widget.session.isLive) return _last;
    final result = _moments.lastIndexWhere((entry) => kindOf(entry) == MomentKind.photo);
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
      if (kindOf(entry) == MomentKind.photo) entry,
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
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SummarySheet(kind: kind, moments: _moments, blurred: blurred),
    );
    if (picked != null && mounted) _go(picked);
  }

  @override
  void didUpdateWidget(CreationViewer old) {
    super.didUpdateWidget(old);
    if (_moments.isEmpty) return;
    final target = _following && widget.session.isLive ? _last : _selected.clamp(0, _last);
    if (target != _selected || old.session.timeline.length != _moments.length) {
      _selected = target;
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(target));
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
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
  }

  Future<void> _slideTo(int index) async {
    final slide = ++_slide;
    _sliding = true;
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
    _show(index);
  }

  /// A button above the caption; open, every sticker is one tap away, again and again.
  List<Widget> _stickerTray() => [
    if (_sticking)
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        decoration: BoxDecoration(color: stageGlass, borderRadius: BorderRadius.circular(22)),
        child: Center(
          heightFactor: 1,
          child: StickerSheetPaper(
            onPick: (sticker) => runAction(
              context,
              () => ref.read(liveActionsProvider).stick(widget.session.id, sticker),
            ),
          ),
        ),
      ),
    StageButton(
      icon: _sticking ? Icons.close_rounded : Icons.add_reaction_outlined,
      tooltip: _sticking ? 'Close stickers' : 'Send a sticker',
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
    return StageLayout(
      // The timeline takes the rest of the screen, as on the maker's page.
      lastAtLeast: TimelineCard.atLeast(context),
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
                        ? 'Nothing yet. The first photo or note shows here.'
                        : 'No photos yet.',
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
              itemBuilder: (context, index) => LiveMoment(
                entry: _moments[index],
                blurred: blurred,
                onReveal: () => setState(() => _revealed = true),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            top: top,
            child: StageTopBar(
              session: session,
              watching: widget.watching,
              trailing: session.isLive
                  ? null
                  : session.mine
                  ? Row(
                      spacing: 8,
                      children: [
                        if (_photos.isNotEmpty)
                          StageButton(
                            icon: Icons.ios_share_rounded,
                            tooltip: 'Share',
                            onPressed: _share,
                          ),
                        StageButton(icon: Icons.edit_outlined, tooltip: 'Edit', onPressed: _manage),
                      ],
                    )
                  : switch (widget.card) {
                      final card? => Material(
                        color: stageGlass,
                        shape: const CircleBorder(),
                        child: SizedBox.square(
                          dimension: 44,
                          child: FeedItemMenu(item: card, color: Colors.white),
                        ),
                      ),
                      null => null,
                    },
              leading: StagePill(
                height: 44,
                child: Text('${session.name} · ${session.author.name}'),
              ),
            ),
          ),
          if (session.isLive && newer > 0)
            Positioned(
              top: top + 58,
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
                  label: Text('Back to live · $newer newer'),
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
                  tooltip: 'Earlier moment',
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
                  tooltip: 'Later moment',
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
                if (!session.isLive && session.mine && _moments.any((m) => m.image != null))
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: () => context.push(Routes.liveVideo(session.id)),
                    icon: const Icon(Icons.movie_creation_outlined, size: 20),
                    label: const Text('Make a video'),
                  ),
                if (current != null)
                  _Caption(entry: current, position: '${_selected + 1} of ${_moments.length}'),
              ],
            ),
          ),
        ],
      ),
      below: [
        if (session.isLive && session.status.isNotEmpty) ...[
          NowCard(status: session.status),
          const SizedBox(height: 10),
        ],
        // On a low screen (a phone on its side) the stage needs the room more.
        if (widget.card case final card? when MediaQuery.sizeOf(context).height >= 560) ...[
          _About(item: card),
          const SizedBox(height: 8),
        ],
        TimelineCard(
          session: session,
          selected: _moments.isEmpty ? null : _selected,
          onSelect: _go,
          fill: true,
          summary: SummaryGrid(
            moments: _moments,
            onOpen: (kind) => _list(kind, blurred: blurred),
          ),
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.entry, required this.position});

  final TimelineEntry entry;
  final String position;

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    final kind = switch (entry) {
      TimelineEntry(kind: TimelineKindEnumKnown(value: TimelineKindEnumValue.material)) =>
        'Material used',
      TimelineEntry(image: _?) => 'Photo',
      _ => 'Note',
    };
    final text = entry.image == null && kind == 'Note' ? null : entry.note;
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
              if (item.tags.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  item.tags.map((tag) => '#$tag').join('  '),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
