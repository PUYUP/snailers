import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/stickers.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../application/feed_providers.dart';
import 'used_item.dart';
import '../../../ui/packs/pack.dart';

/// "now", "5m", "3h", "2d", then the date.
String timeAgo(BuildContext context, DateTime at) {
  final age = DateTime.now().difference(at);
  if (age.inMinutes < 1) return 'now';
  if (age.inHours < 1) return '${age.inMinutes}m';
  if (age.inDays < 1) return '${age.inHours}h';
  if (age.inDays < 7) return '${age.inDays}d';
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
              : Image.network(
                  url!,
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
  bool get _mine => _item.author.handle != null && _item.author.handle == widget.myHandle;

  void _open() => context.push(switch (_item.liveSessionId) {
    final session? => Routes.liveSession(session),
    null => Routes.feedItem(_item.id),
  });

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
              if (!_mine) FeedItemMenu(item: _item),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              const gap = 14.0;
              final photos = _Photos(
                item: _item,
                blurred: _item.sensitive && !_revealed,
                onReveal: () => setState(() => _revealed = true),
                onTap: _open,
              );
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
          GestureDetector(
            onTap: _open,
            child: Text(_item.name, style: theme.textTheme.titleMedium),
          ),
          if (_item.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              _item.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ],
          if (_item.tags.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(_item.tags.map((t) => '#$t').join('  '), style: muted),
          ],
          const SizedBox(height: 4),
          ReactionBar(item: _item),
        ],
      ),
    );
  }
}

/// Like, collect, stickers, and copy the link.
class ReactionBar extends ConsumerStatefulWidget {
  const ReactionBar({required this.item, super.key});

  final FeedItem item;

  @override
  ConsumerState<ReactionBar> createState() => _ReactionBarState();
}

class _ReactionBarState extends ConsumerState<ReactionBar> {
  late Reactions _reactions = Reactions(
    likeCount: widget.item.likeCount,
    collectCount: widget.item.collectCount,
    liked: widget.item.liked,
    collected: widget.item.collected,
    stickers: widget.item.stickers,
  );
  bool _busy = false;

  FeedItem get _item => widget.item;

  Future<void> _react(Future<Reactions> Function(FeedActions actions) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final reactions = await action(ref.read(feedActionsProvider));
      if (mounted) setState(() => _reactions = reactions);
    } on Object catch (error) {
      if (mounted) {
        await runAction(context, () => Future<void>.error(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                'Stick one on',
                style: AppTheme.handwriting.copyWith(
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
    if (picked != null) await _react((a) => a.stick(_item, picked, on: !mine.contains(picked)));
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
      label: total == 0 ? 'Stickers' : 'Stickers, $total',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Stickers',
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
  Widget build(BuildContext context) => Row(
    children: [
      _Reaction(
        tooltip: _reactions.liked ? 'Unlike' : 'Like',
        icon: _reactions.liked ? Icons.favorite : Icons.favorite_border,
        count: _reactions.likeCount,
        onPressed: () => _react((a) => a.like(_item, on: !_reactions.liked)),
      ),
      _Reaction(
        tooltip: _reactions.collected ? 'Remove from collected' : 'Collect',
        icon: _reactions.collected ? Icons.bookmark : Icons.bookmark_border,
        count: _reactions.collectCount,
        onPressed: () => _react((a) => a.collect(_item, on: !_reactions.collected)),
      ),
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: FittedBox(fit: BoxFit.scaleDown, child: _stuckOn(context)),
        ),
      ),
      if (_item.shareUrl case final url?)
        IconButton(
          tooltip: 'Copy link',
          icon: const Icon(Icons.link, size: 20),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Link copied')));
            }
          },
        ),
    ],
  );
}

class _Reaction extends StatelessWidget {
  const _Reaction({
    required this.tooltip,
    required this.icon,
    required this.count,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
      icon: Icon(icon, size: 20, semanticLabel: tooltip),
      label: Text(
        count == 0 ? '' : '$count',
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// Photo prints, swipeable, in the shape of the first one; blurred behind a "tap to view" for sensitive creations.
class _Photos extends StatefulWidget {
  const _Photos({required this.item, required this.blurred, required this.onReveal, this.onTap});

  final FeedItem item;
  final bool blurred;
  final VoidCallback onReveal;

  final VoidCallback? onTap;

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final photos = widget.item.photos;
    final colors = Theme.of(context).colorScheme;
    Widget content = photos.isEmpty
        ? const ItemThumb(photoUrl: null, kind: KindEnum.creation, iconSize: 40)
        : ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: PhotoPages(
              count: photos.length,
              onChanged: (page) => setState(() => _page = page),
              builder: (_, index) => GestureDetector(
                onTap: widget.onTap,
                child: ItemThumb(photoUrl: photos[index].thumbnail, kind: KindEnum.creation),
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
              label: const Text('Sensitive · Tap to view'),
            ),
          ),
        ],
      );
    }
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        content,
        if (photos.length > 1 && !widget.blurred)
          Positioned(
            right: 10,
            bottom: 10,
            child: IgnorePointer(
              child: PhotoCount(page: _page, count: photos.length),
            ),
          ),
      ],
    );
    return AspectRatio(
      aspectRatio: printRatio(photos.firstOrNull?.aspectRatio.toDouble()),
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
          Text('No materials listed', style: muted),
        for (final material in shown) _MaterialPrint(material: material),
        if (more > 0) Text('+$more more', style: muted),
        if (item.hiddenMaterials > 0) Text('+${item.hiddenMaterials} private', style: muted),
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
    final handle = item.author.handle;
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_horiz, size: 20, color: color),
      onSelected: (choice) async {
        final actions = ref.read(feedActionsProvider);
        switch (choice) {
          case 'hide':
            await runAction(context, () => actions.hide(item));
          case 'report':
            await showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) =>
                  ReportSheet(send: (reason, note) => actions.report(item, reason, note)),
            );
          case 'block' when handle != null:
            await confirmBlock(context, ref, handle);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'hide', child: Text('Not interested')),
        const PopupMenuItem(value: 'report', child: Text('Report…')),
        if (handle != null) PopupMenuItem(value: 'block', child: Text('Block @$handle')),
      ],
    );
  }
}

/// Asks first; whether they're blocked now.
Future<bool> confirmBlock(BuildContext context, WidgetRef ref, String handle) async {
  final actions = ref.read(feedActionsProvider);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Block @$handle?'),
      content: const Text(
        'You won’t see each other’s creations or drawers. You can unblock them later.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Block')),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  return runAction(context, () => actions.block(handle));
}

/// Why something shouldn't be here. Closes with true once it's sent.
class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({required this.send, super.key});

  final Future<void> Function(ReportReasonEnum reason, String note) send;

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  ReportReasonEnum? _reason;
  final _note = TextEditingController();
  bool _busy = false;

  static const _reasons = [
    (ReportReasonEnum.unmarkedSensitive, 'Sensitive, but not marked as such'),
    (ReportReasonEnum.spam, 'Spam or advertising'),
    (ReportReasonEnum.harassment, 'Harassment or hate'),
    (ReportReasonEnum.stolen, 'Someone else’s work'),
    (ReportReasonEnum.other, 'Something else'),
  ];

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _busy) return;
    setState(() => _busy = true);
    final ok = await runAction(context, () => widget.send(reason, _note.text.trim()));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Thanks. Moderators will take a look.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Report', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'It disappears from your feed right away.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            for (final (reason, label) in _reasons)
              ListTile(
                title: Text(label),
                trailing: reason == _reason ? const Icon(Icons.check, size: 20) : null,
                onTap: () => setState(() => _reason = reason),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Details (optional)'),
              maxLines: null,
            ),
            const SizedBox(height: 28),
            PrimaryButton(
              label: 'Send report',
              busy: _busy,
              onPressed: _reason == null ? null : _send,
            ),
          ],
        ),
      ),
    );
  }
}
