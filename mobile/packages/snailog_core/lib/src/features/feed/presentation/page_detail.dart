import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/book_turn.dart';
import '../../../ui/responsive.dart';
import '../../share/creation_share_page.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart';
import 'page_viewer.dart';

/// The page of a digital journal: the page itself, large, whose it is and what they say about
/// it. Nothing it was made with and no other photos: this is all of it.
class PageDetail extends ConsumerStatefulWidget {
  const PageDetail({required this.item, super.key});

  final FeedItem item;

  @override
  ConsumerState<PageDetail> createState() => _PageDetailState();
}

class _PageDetailState extends ConsumerState<PageDetail>
    with SingleTickerProviderStateMixin, PlaysMaking {
  bool _revealed = false;
  int _page = 0;
  final _book = GlobalKey<BookTurnState>();

  bool get _blurred => _item.sensitive && !_item.mine && !_revealed;

  FeedItem get _item => widget.item;

  String? get _making =>
      ref.read(shownPagesProvider(_item.id)).value?.elementAtOrNull(_page)?.making;

  Future<void> _share() => CreationSharePage.open(
    context,
    name: _item.description.isEmpty ? tr('Digital journal') : _item.name,
    made: _item.publishedAt,
    photos: [
      for (final photo in _item.photos)
        (image: photo.image, thumbnail: photo.thumbnail, aspectRatio: photo.aspectRatio.toDouble()),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final author = _item.author;
    final handle = author.handle;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Digital journal')),
        actions: [
          if (_item.mine && _item.photos.isNotEmpty)
            IconButton(
              tooltip: tr('Share'),
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: _share,
            ),
          if (!_item.mine) FeedItemMenu(item: _item),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: readable(context, const EdgeInsets.fromLTRB(16, 6, 16, 12), max: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              child: ReactionBar(item: _item),
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(feedItemProvider(_item.id).future),
        child: ListView(
          padding: readable(context, const EdgeInsets.fromLTRB(20, 8, 20, 28), max: 620),
          children: [
            if (_item.photos case final pages when pages.isNotEmpty) ...[
              AspectRatio(
                aspectRatio: pages.first.aspectRatio.toDouble(),
                child: BookTurn(
                  key: _book,
                  count: pages.length,
                  onChanged: (page) {
                    stopPlaying();
                    setState(() => _page = page);
                  },
                  builder: (context, index) => _Page(
                    pages[index],
                    blurred: _blurred,
                    making: playing && index == _page ? _making : null,
                    time: time,
                    onFailed: stopPlaying,
                    onReveal: () => setState(() => _revealed = true),
                    onEnlarge: () =>
                        unawaited(PageViewer.open(context, _item, first: index, about: false)),
                  ),
                ),
              ),
              if (pages.length > 1)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: tr('Page before'),
                      onPressed: _page == 0 ? null : () => _book.currentState?.turn(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text('${_page + 1} / ${pages.length}', style: theme.textTheme.titleMedium),
                    IconButton(
                      tooltip: tr('Next page'),
                      onPressed: _page == pages.length - 1
                          ? null
                          : () => _book.currentState?.turn(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
              if (!_blurred)
                Padding(
                  padding: EdgeInsets.only(top: pages.length > 1 ? 2 : 14),
                  child: PageExtras(item: _item, page: _page, on: this),
                ),
            ],
            const SizedBox(height: 20),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: handle == null ? null : () => context.push(Routes.author(handle)),
              child: Row(
                children: [
                  AuthorAvatar(name: author.name, url: author.avatar, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(author.name, style: theme.textTheme.titleMedium),
                        Text(
                          [
                            if (handle != null) '@$handle',
                            if (_item.publishedAt case final at?) timeAgo(context, at),
                          ].join('  ·  '),
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_item.description.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(_item.description, style: theme.textTheme.bodyLarge),
            ],
            if (_item.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(_item.tags.map((tag) => '#$tag').join('  '), style: muted),
            ],
          ],
        ),
      ),
    );
  }
}

/// The page as it lies in its book; larger still when it's tapped.
class _Page extends StatelessWidget {
  const _Page(
    this.photo, {
    required this.blurred,
    required this.onReveal,
    required this.onEnlarge,
    required this.time,
    required this.onFailed,
    this.making,
  });

  final FeedPhoto photo;
  final bool blurred;
  final VoidCallback onReveal;
  final VoidCallback onEnlarge;
  final AnimationController time;
  final VoidCallback onFailed;
  final String? making;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: photo.aspectRatio.toDouble(),
    child: Material(
      elevation: 4,
      shadowColor: const Color(0x884A3420),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            enabled: blurred,
            imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: PagePicture(photo, making: making, time: time, onFailed: onFailed),
          ),
          if (blurred)
            Center(
              child: FilledButton.tonalIcon(
                onPressed: onReveal,
                icon: const Icon(Icons.visibility_off_outlined, size: 18),
                label: Text(tr('Sensitive · Tap to view')),
              ),
            )
          else
            Material(
              type: MaterialType.transparency,
              child: Tooltip(
                message: tr('Enlarge'),
                child: InkWell(onTap: onEnlarge),
              ),
            ),
        ],
      ),
    ),
  );
}
