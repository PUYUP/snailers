import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../feed/presentation/challenge.dart';
import '../../feed/presentation/feed_card.dart';
import '../../feed/presentation/page_viewer.dart';
import '../../feed/presentation/tags.dart' show TagWords;
import '../application/conversation.dart';
import 'comment_photos.dart';
import 'comment_tile.dart';
import 'who_comments.dart';

/// The creation a conversation is about, as the first thing that's said in it.
class RootTile extends ConsumerStatefulWidget {
  const RootTile({
    required this.item,
    this.whole = true,
    this.acts = true,
    this.lines = const TalkLines(),
    this.onComment,
    super.key,
  });

  final FeedItem item;

  /// What the page is about, over the whole width. Otherwise it's above something that was said
  /// about it.
  final bool whole;

  /// Whether something can be done with it here.
  final bool acts;
  final TalkLines lines;

  /// Where the bubble leads.
  final VoidCallback? onComment;

  @override
  ConsumerState<RootTile> createState() => _RootTileState();
}

class _RootTileState extends ConsumerState<RootTile> {
  bool _revealed = false;

  FeedItem get _item => widget.item;
  bool get _isPage => _item.kind == KindEnum.page;

  void _open() => unawaited(
    context.push(switch (_item.liveSessionId) {
      final session? => Routes.liveSession(session),
      null => Routes.feedItem(_item.id),
    }),
  );

  /// Above something that was said, a tap leads to all that was.
  void _openTalk() => unawaited(context.push(Routes.comments(_item.id), extra: _item));

  void _openAuthor() {
    if (_item.author.handle case final handle?) unawaited(context.push(Routes.author(handle)));
  }

  @override
  Widget build(BuildContext context) {
    const depth = 0;
    final author = _item.author;
    final avatar = GestureDetector(
      onTap: _openAuthor,
      child: AuthorAvatar(name: author.name, url: author.avatar, size: TalkShape.avatar(depth)),
    );
    final content = widget.whole
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  avatar,
                  const SizedBox(width: 12),
                  Expanded(child: _head(context)),
                ],
              ),
              const SizedBox(height: 10),
              ..._body(context),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              avatar,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_head(context), ..._body(context)],
                ),
              ),
            ],
          );
    return CustomPaint(
      painter: TalkLinesPainter(
        lines: widget.lines,
        depth: depth,
        color: talkLine(context),
        at: TalkShape.top + TalkShape.avatar(depth) / 2,
      ),
      child: Taps(
        onTap: !widget.acts
            ? null
            : widget.whole
            ? _open
            : _openTalk,
        onTwice: () {
          unawaited(HapticFeedback.lightImpact());
          unawaited(likeItem(context, ref, _item, on: true));
        },
        child: Padding(
          padding: const EdgeInsets.only(left: TalkShape.side, top: TalkShape.top, bottom: 4),
          child: content,
        ),
      ),
    );
  }

  Widget _head(BuildContext context) {
    final theme = Theme.of(context);
    final author = _item.author;
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: _openAuthor,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: author.handle ?? author.name,
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (_item.publishedAt case final at?) TextSpan(text: '  ${timeAgo(context, at)}'),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ),
        if (!widget.acts)
          const SizedBox(width: TalkShape.side)
        else if (_item.mine)
          _MakersMenu(_item)
        else
          FeedItemMenu(item: _item, color: theme.colorScheme.onSurfaceVariant),
      ],
    );
  }

  List<Widget> _body(BuildContext context) {
    final theme = Theme.of(context);
    const side = EdgeInsets.only(right: TalkShape.side);
    return [
      if (!_isPage)
        Padding(
          padding: side,
          child: Text(
            _item.name,
            style: widget.whole
                ? theme.textTheme.titleMedium
                : theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      if (_item.description.isNotEmpty)
        Padding(
          padding: side.copyWith(top: _isPage ? 0 : 4),
          child: Said(
            _item.description,
            style: widget.whole ? theme.textTheme.bodyLarge : theme.textTheme.bodyMedium,
            whole: widget.whole,
          ),
        ),
      if (_item.tags.isNotEmpty) Padding(padding: side, child: TagWords(_item.tags)),
      if (_item.photos.isNotEmpty) ...[const SizedBox(height: 10), _photos()],
      if (_item.challenge case final title? when widget.whole) ChallengeMark(title),
      if (widget.acts)
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Transform.translate(
            // Its first icon under the words, not the room around it.
            offset: const Offset(-10, 0),
            child: ReactionBar(item: _item, onComment: widget.onComment),
          ),
        )
      else
        const SizedBox(height: 12),
    ];
  }

  Widget _photos() {
    final photos = [
      for (final photo in _item.photos)
        (image: photo.image, thumbnail: photo.thumbnail, aspectRatio: photo.aspectRatio.toDouble()),
    ];
    final strip = PhotoStrip(
      photos: photos,
      height: widget.whole ? 280 : 170,
      onTap: _isPage
          ? (index) => unawaited(PageViewer.open(context, _item, first: index, about: false))
          : null,
    );
    if (!_item.sensitive || _item.mine || _revealed) return strip;
    return Stack(
      alignment: Alignment.center,
      children: [
        ClipRect(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: IgnorePointer(child: strip),
          ),
        ),
        TextButton.icon(
          onPressed: () => setState(() => _revealed = true),
          style: TextButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          icon: const Icon(Icons.visibility_off_outlined, size: 18),
          label: Text(tr('Sensitive · Tap to view')),
        ),
      ],
    );
  }
}

/// What its maker can do with the conversation about it.
class _MakersMenu extends ConsumerWidget {
  const _MakersMenu(this.item);

  final FeedItem item;

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final who = await chooseWho(
      context,
      now: item.whoComments,
      about: tr('Only for this one. What’s already said stays.'),
    );
    if (who == null || !context.mounted) return;
    await runAction(
      context,
      () => ref.read(conversationProvider(item.id).notifier).letComment(who),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<VoidCallback>(
    tooltip: tr('More options'),
    icon: Icon(
      Icons.more_horiz_rounded,
      size: 20,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    onSelected: (act) => act(),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: () => unawaited(_choose(context, ref)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Who can comment')),
            Text(whoWords(item.whoComments), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    ],
  );
}
