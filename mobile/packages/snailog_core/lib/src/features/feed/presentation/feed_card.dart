import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/bubble.dart';
import '../../../ui/net_picture.dart';
import '../../../ui/stickers.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../../collection/presentation/paper_fields.dart' show VisibilityPicker;
import '../application/feed_providers.dart';
import '../../safety/report_sheet.dart';
import 'page_viewer.dart';
import 'used_item.dart';
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';
import '../../sound/sound_widgets.dart' show WithSound;
import 'challenge.dart';
import 'tags.dart';

/// "now", "5m", "3h", "2d", then the date.
String timeAgo(BuildContext context, DateTime at) {
  final age = DateTime.now().difference(at);
  if (age.inMinutes < 1) return tr('now');
  if (age.inHours < 1) return tr('{n}m', {'n': age.inMinutes});
  if (age.inDays < 1) return tr('{n}h', {'n': age.inHours});
  if (age.inDays < 7) return tr('{n}d', {'n': age.inDays});
  return MaterialLocalizations.of(context).formatMediumDate(at.toLocal());
}

class AuthorAvatar extends StatelessWidget {
  const AuthorAvatar({required this.name, this.url, this.size = 32, super.key});

  final String name;
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final initial = Text(
      name.isEmpty ? '·' : name.characters.first.toUpperCase(),
      // A picture of them: as large as its circle, however large the letters are.
      textScaler: TextScaler.noScaling,
      style: TextStyle(fontSize: size * 0.42, color: colors.onSurfaceVariant),
    );
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.surfaceContainerLow,
          border: Border.all(color: colors.outlineVariant),
        ),
        child: ClipOval(
          child: url == null
              ? Center(child: initial)
              : Image(
                  // Hundreds of people can be on one page.
                  image: ResizeImage(
                    pictureAt(context, url!),
                    width: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
                  ),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Center(child: initial),
                ),
        ),
      ),
    );
  }
}

/// A creation in the feed: photos (70%) beside what it was made with (30%), then its
/// words and reactions.
class FeedCard extends ConsumerStatefulWidget {
  const FeedCard({required this.item, this.myHandle, super.key});

  final FeedItem item;

  /// Hides the moderation menu on my own creations.
  final String? myHandle;

  @override
  ConsumerState<FeedCard> createState() => _FeedCardState();
}

class _FeedCardState extends ConsumerState<FeedCard> {
  bool _revealed = false;

  FeedItem get _item => widget.item;
  bool get _isPage => _item.kind == KindEnum.page;
  bool get _mine => _item.author.handle != null && _item.author.handle == widget.myHandle;

  void _open() => context.push(switch (_item.liveSessionId) {
    final session? => Routes.liveSession(session),
    null => Routes.feedItem(_item.id),
  });

  void _enlarge(int index) => unawaited(PageViewer.open(context, _item, first: index));

  void _openAuthor() {
    final handle = _item.author.handle;
    if (handle != null) context.push(Routes.author(handle));
  }

  @override
  Widget build(BuildContext context) {
    final pack = WashiPack.of(_item.pack);
    return Dressed(
      pack: pack,
      child: Builder(
        builder: (context) => pack.isEveryday
            ? Card(margin: _margin, child: _content(context))
            : Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 11),
                    child: Card(
                      margin: _margin,
                      color: Theme.of(context).colorScheme.surface,
                      clipBehavior: Clip.antiAlias,
                      child: PackGround(child: _content(context)),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Transform.rotate(
                          angle: _item.id.hashCode.isEven ? -0.05 : 0.04,
                          child: PackStrip(pack.tapes.first, width: 116, height: 27),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  static const _margin = EdgeInsets.symmetric(horizontal: 16);

  Widget _content(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final author = _item.author;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: _openAuthor,
                child: AuthorAvatar(name: author.name, url: author.avatar),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: _openAuthor,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: author.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: [
                            if (author.handle case final handle?) '  @$handle',
                            if (_item.publishedAt case final at?) '  ·  ${timeAgo(context, at)}',
                          ].join(),
                          style: muted,
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              // Not for everyone: whoever sees it here is one of them, or made it.
              if (_item.visibility case VisibilityEnum.selected || VisibilityEnum.followers) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: _item.visibility.label,
                  child: Icon(
                    VisibilityPicker.iconOf(_item.visibility),
                    size: 18,
                    semanticLabel: _item.visibility.label,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (!_mine) FeedItemMenu(item: _item),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              const gap = 14.0;
              final photos = Stack(
                children: [
                  _Photos(
                    item: _item,
                    blurred: _item.sensitive && !_revealed,
                    onReveal: () => setState(() => _revealed = true),
                    // A page is there to be looked at: right away, from close by.
                    onTap: (index) => _isPage ? _enlarge(index) : _open(),
                  ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: IgnorePointer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [FeedBadge(_item), if (_item.hasSound) const WithSound()],
                      ),
                    ),
                  ),
                ],
              );
              // A page of a digital journal is all there is to it.
              if (_isPage) return KeyedSubtree(key: const Key('feed-photos'), child: photos);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    key: const Key('feed-photos'),
                    width: (box.maxWidth - gap) * 0.7,
                    child: photos,
                  ),
                  const SizedBox(width: gap),
                  Expanded(child: _MadeWith(item: _item)),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          if (!_isPage)
            GestureDetector(
              onTap: _open,
              child: Text(_item.name, style: theme.textTheme.titleMedium),
            ),
          if (_item.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            GestureDetector(
              onTap: _open,
              child: Text(
                _item.description,
                maxLines: _isPage ? 4 : 2,
                overflow: TextOverflow.ellipsis,
                style: _isPage ? theme.textTheme.bodyLarge : theme.textTheme.bodyMedium,
              ),
            ),
          ],
          if (_item.challenge case final title?) ChallengeMark(title),
          if (_item.tags.isNotEmpty) ...[const SizedBox(height: 4), TagWords(_item.tags)],
          const SizedBox(height: 4),
          ReactionBar(item: _item),
        ],
      ),
    );
  }
}

/// What it is, at a glance: made live, a creation, or the page of a digital journal.
class FeedBadge extends StatelessWidget {
  const FeedBadge(this.item, {super.key});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (icon, label, ground, ink) = item.liveSessionId != null
        ? (Icons.radio_button_checked, tr('Live'), colors.primary, colors.onPrimary)
        : item.kind == KindEnum.page
        ? (Icons.draw_rounded, tr('Digital journal'), colors.onSurface, colors.surface)
        : (Icons.auto_stories_rounded, tr('Paper journal'), colors.surface, colors.onSurface);
    return DecoratedBox(
      decoration: ShapeDecoration(color: ground, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, 4, 11, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: ink),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// [to] is seen at once; what the server makes of it follows.
Future<void> _react(
  BuildContext context,
  WidgetRef ref,
  FeedItem item,
  Reactions to,
  Future<Reactions?> Function(FeedActions actions) action,
) async {
  final actions = ref.read(feedActionsProvider);
  try {
    await ref.read(reactionsNowProvider.notifier).react(item, to, () => action(actions));
  } on Object catch (error) {
    if (context.mounted) await runAction(context, () => Future<void>.error(error));
  }
}

/// A heart for [item], or not any more.
Future<void> likeItem(
  BuildContext context,
  WidgetRef ref,
  FeedItem item, {
  required bool on,
}) async {
  final now = ReactionsNow.of(item, ref.read(reactionsNowProvider));
  if (now.liked == on) return;
  await _react(
    context,
    ref,
    item,
    now.but(liked: on, likeCount: now.likeCount + (on ? 1 : -1)),
    (actions) => actions.like(item, on: on),
  );
}

/// Like, comment, collect, stickers, and copy the link.
class ReactionBar extends ConsumerStatefulWidget {
  const ReactionBar({required this.item, this.onComment, super.key});

  final FeedItem item;

  /// Where the bubble leads, when that isn't to all that's said about it.
  final VoidCallback? onComment;

  @override
  ConsumerState<ReactionBar> createState() => _ReactionBarState();
}

class _ReactionBarState extends ConsumerState<ReactionBar> {
  FeedItem get _item => widget.item;
  Reactions get _reactions => ReactionsNow.of(_item, ref.read(reactionsNowProvider));

  void _like() => unawaited(likeItem(context, ref, _item, on: !_reactions.liked));

  /// Where nothing is said yet, the keyboard is up already.
  void _comment(int count) => unawaited(
    context.push(Routes.comments(_item.id, write: count == 0 && _item.canComment), extra: _item),
  );

  void _collect() {
    final now = _reactions;
    final on = !now.collected;
    unawaited(
      _react(
        context,
        ref,
        _item,
        now.but(collected: on, collectCount: now.collectCount + (on ? 1 : -1)),
        (a) => a.collect(_item, on: on),
      ),
    );
  }

  Future<void> _stickers(Map<StickerEnumValue, int> counts, Set<StickerEnumValue> mine) async {
    final picked = await showModalBottomSheet<StickerEnumValue>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr('Stick one on'),
                style: AppTheme.handwritten(
                  fontSize: 28,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 18),
              StickerSheetPaper(
                counts: counts,
                mine: mine,
                onPick: (sticker) => Navigator.pop(context, sticker),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final on = !mine.contains(picked);
    await _react(
      context,
      ref,
      _item,
      _reactions.withSticker(picked, on: on),
      (a) => a.stick(_item, picked, on: on),
    );
  }

  /// The most used ones as small stickers and how many there are, or a blank one to start.
  Widget _stuckOn(BuildContext context) {
    final counts = <StickerEnumValue, int>{};
    final mine = <StickerEnumValue>{};
    for (final stuck in _reactions.stickers) {
      if (knownSticker(stuck.sticker) case final sticker?) {
        counts[sticker] = stuck.count;
        if (stuck.mine) mine.add(sticker);
      }
    }
    final shown = counts.keys.take(3).toList();
    final total = counts.values.fold(0, (sum, count) => sum + count);
    const step = MiniSticker.size - 8;
    return Semantics(
      button: true,
      label: total == 0 ? tr('Stickers') : tr('Stickers, {total}', {'total': total}),
      excludeSemantics: true,
      child: Tooltip(
        message: tr('Stickers'),
        child: TextButton(
          onPressed: () => _stickers(counts, mine),
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (shown.isEmpty)
                const Icon(Icons.add_reaction_outlined, size: 20)
              else
                SizedBox(
                  width: MiniSticker.size + step * (shown.length - 1),
                  height: MiniSticker.size,
                  child: Stack(
                    children: [
                      for (final (index, sticker) in shown.indexed.toList().reversed)
                        Positioned(
                          left: index * step,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(sticker),
                            // Slapped on.
                            tween: Tween(begin: 1.7, end: 1),
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 260),
                            curve: Curves.easeInCubic,
                            builder: (_, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: MiniSticker(sticker),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(width: 8),
              Text(
                total == 0 ? '' : '$total',
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(reactionsNowProvider.select((now) => now[_item.id]));
    final comments = ref.watch(commentsNowProvider.select((now) => CommentsNow.of(_item, now)));
    return _row(context, comments);
  }

  Widget _row(BuildContext context, int comments) => Row(
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          // On a narrow phone, or with large letters, all of them a little smaller.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Reaction(
                  tooltip: _reactions.liked ? tr('Unlike') : tr('Like'),
                  icon: Icon(_reactions.liked ? Icons.favorite : Icons.favorite_border),
                  count: _reactions.likeCount,
                  onPressed: _like,
                ),
                _Reaction(
                  tooltip: tr('Comments'),
                  icon: const Bubble(size: 20),
                  count: comments,
                  onPressed: widget.onComment ?? () => _comment(comments),
                ),
                _Reaction(
                  tooltip: _reactions.collected ? tr('Remove from collected') : tr('Collect'),
                  icon: Icon(_reactions.collected ? Icons.bookmark : Icons.bookmark_border),
                  count: _reactions.collectCount,
                  onPressed: _collect,
                ),
                _stuckOn(context),
              ],
            ),
          ),
        ),
      ),
      if (_item.shareUrl case final url?)
        IconButton(
          tooltip: tr('Copy link'),
          icon: const Icon(Icons.link, size: 20),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(tr('Link copied'))));
            }
          },
        ),
    ],
  );
}

extension on Reactions {
  Reactions but({
    int? likeCount,
    bool? liked,
    int? collectCount,
    bool? collected,
    List<Sticker>? stickers,
  }) => Reactions(
    likeCount: math.max(0, likeCount ?? this.likeCount),
    liked: liked ?? this.liked,
    collectCount: math.max(0, collectCount ?? this.collectCount),
    collected: collected ?? this.collected,
    stickers: stickers ?? this.stickers,
  );

  /// With [sticker] of mine on it, or without.
  Reactions withSticker(StickerEnumValue sticker, {required bool on}) {
    final had = stickers.where((one) => knownSticker(one.sticker) == sticker).firstOrNull;
    final count = (had?.count ?? 0) + (on ? 1 : -1);
    return but(
      stickers: [
        for (final one in stickers)
          if (one != had) one,
        if (count > 0) Sticker(sticker: StickerEnumKnown(sticker), count: count, mine: on),
      ]..sort((a, b) => b.count.compareTo(a.count)),
    );
  }
}

class _Reaction extends StatelessWidget {
  const _Reaction({
    required this.tooltip,
    required this.icon,
    required this.count,
    required this.onPressed,
  });

  final String tooltip;
  final Widget icon;
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
      icon: Semantics(
        label: tooltip,
        child: IconTheme.merge(data: const IconThemeData(size: 20), child: icon),
      ),
      label: Text(
        count == 0 ? '' : '$count',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// Photo prints, swipeable, in the shape of the first one; blurred behind a "tap to view" for sensitive creations.
class _Photos extends ConsumerStatefulWidget {
  const _Photos({
    required this.item,
    required this.blurred,
    required this.onReveal,
    required this.onTap,
  });

  final FeedItem item;
  final bool blurred;
  final VoidCallback onReveal;

  /// With which of them it was.
  final ValueChanged<int> onTap;

  @override
  ConsumerState<_Photos> createState() => _PhotosState();
}

class _PhotosState extends ConsumerState<_Photos> {
  int _page = 0;

  /// They went on past the few that came with the list.
  bool _on = false;

  @override
  Widget build(BuildContext context) {
    final (here: photos, :count) = photosOf(ref, widget.item, wanted: _on);
    final colors = Theme.of(context).colorScheme;
    Widget content = photos.isEmpty
        ? const ItemThumb(photoUrl: null, kind: KindEnum.creation, iconSize: 40)
        : ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: PhotoPages(
              count: count,
              onChanged: (page) => setState(() {
                _page = page;
                _on = _on || page >= widget.item.photos.length - 3;
              }),
              builder: (_, index) => GestureDetector(
                onTap: () => widget.onTap(index),
                child: ItemThumb(
                  photoUrl: photos.elementAtOrNull(index)?.thumbnail,
                  kind: KindEnum.creation,
                ),
              ),
            ),
          );
    if (widget.blurred) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: IgnorePointer(child: content),
            ),
          ),
          Center(
            child: TextButton.icon(
              onPressed: widget.onReveal,
              style: TextButton.styleFrom(
                backgroundColor: colors.surface.withValues(alpha: 0.85),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              icon: const Icon(Icons.visibility_off_outlined, size: 18),
              label: Text(tr('Sensitive · Tap to view')),
            ),
          ),
        ],
      );
    }
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        content,
        if (widget.item.kind == KindEnum.page && photos.isNotEmpty && !widget.blurred)
          Positioned(
            left: 10,
            bottom: 10,
            child: FilledButton.icon(
              onPressed: () => widget.onTap(_page),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
              ),
              icon: const Icon(Icons.zoom_out_map_rounded, size: 20),
              label: Text(tr('Enlarge')),
            ),
          ),
        if (count > 1 && !widget.blurred)
          Positioned(
            right: 10,
            bottom: 10,
            child: IgnorePointer(
              child: PhotoCount(page: _page, count: count),
            ),
          ),
      ],
    );
    return AspectRatio(
      aspectRatio: switch (photos.firstOrNull?.aspectRatio.toDouble()) {
        // The whole page, but for a very long one.
        final ratio? when widget.item.kind == KindEnum.page => math.max(ratio, 0.6),
        final ratio => printRatio(ratio),
      },
      child: stack,
    );
  }
}

/// The 30% column: small prints of what it was made with, then "+N more".
class _MadeWith extends StatelessWidget {
  const _MadeWith({required this.item});

  final FeedItem item;

  static const _few = 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall;
    final materials = UsedItem.group(item.materials);
    final shown = materials.take(_few).toList();
    final more = materials.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (materials.isEmpty && item.hiddenMaterials == 0)
          Text(tr('No materials listed'), style: muted),
        for (final material in shown) _MaterialPrint(material: material),
        if (more > 0) Text(tr('+{more} more', {'more': more}), style: muted),
        if (item.hiddenMaterials > 0)
          Text(
            tr('+{hiddenMaterials} private', {'hiddenMaterials': item.hiddenMaterials}),
            style: muted,
          ),
      ],
    );
  }
}

/// Its photo, then its name (two lines at most) with how many were used at the right.
/// Tools aren't counted.
class _MaterialPrint extends StatelessWidget {
  const _MaterialPrint({required this.material});

  final UsedItem material;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: 52,
            child: ItemThumb(photoUrl: material.thumbnail, kind: material.kind, iconSize: 20),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  material.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.3),
                ),
              ),
              if (material.count case final quantity?) ...[
                const SizedBox(width: 6),
                Text(
                  '$quantity',
                  style: theme.textTheme.bodySmall?.copyWith(
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Hide, report, block.
class FeedItemMenu extends ConsumerWidget {
  const FeedItemMenu({required this.item, this.color, super.key});

  final FeedItem item;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(feedActionsProvider);
    return SafetyMenu(
      handle: item.author.handle,
      color: color,
      onHide: () => actions.hide(item),
      report: (reason, note) => actions.report(item, reason, note),
    );
  }
}
