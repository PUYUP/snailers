import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../application/feed_providers.dart';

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
/// words and reactions. [expanded] shows the whole description and every material.
class FeedCard extends ConsumerStatefulWidget {
  const FeedCard({required this.item, this.expanded = false, this.myHandle, super.key});

  final FeedItem item;
  final bool expanded;

  /// Hides the moderation menu on my own creations.
  final String? myHandle;

  @override
  ConsumerState<FeedCard> createState() => _FeedCardState();
}

class _FeedCardState extends ConsumerState<FeedCard> {
  late Reactions _reactions = Reactions(
    likeCount: widget.item.likeCount,
    collectCount: widget.item.collectCount,
    liked: widget.item.liked,
    collected: widget.item.collected,
  );
  bool _revealed = false;
  bool _busy = false;

  FeedItem get _item => widget.item;
  bool get _mine => _item.author.handle != null && _item.author.handle == widget.myHandle;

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

  void _open() => context.push(Routes.feedItem(_item.id));

  void _openAuthor() {
    final handle = _item.author.handle;
    if (handle != null) context.push(Routes.author(handle));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final author = _item.author;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      child: Padding(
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
                if (!_mine) _Menu(item: _item),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                const gap = 14.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      key: const Key('feed-photos'),
                      width: (box.maxWidth - gap) * 0.7,
                      child: _Photos(
                        item: _item,
                        blurred: _item.sensitive && !_revealed,
                        onReveal: () => setState(() => _revealed = true),
                        onTap: widget.expanded ? null : _open,
                      ),
                    ),
                    const SizedBox(width: gap),
                    Expanded(
                      child: _MadeWith(item: _item, all: widget.expanded),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: widget.expanded ? null : _open,
              child: Text(_item.name, style: theme.textTheme.titleMedium),
            ),
            if (_item.description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _item.description,
                maxLines: widget.expanded ? null : 2,
                overflow: widget.expanded ? null : TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ],
            if (_item.tags.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(_item.tags.map((t) => '#$t').join('  '), style: muted),
            ],
            const SizedBox(height: 4),
            Row(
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
                const Spacer(),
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
            ),
          ],
        ),
      ),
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
        : PageView.builder(
            itemCount: photos.length,
            onPageChanged: (page) => setState(() => _page = page),
            clipBehavior: Clip.none,
            itemBuilder: (_, index) => GestureDetector(
              onTap: widget.onTap,
              child: ItemThumb(photoUrl: photos[index].thumbnail, kind: KindEnum.creation),
            ),
          );
    if (widget.blurred) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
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
            bottom: 14,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < photos.length; i++)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: i == _page ? 0.95 : 0.5),
                    ),
                  ),
              ],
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
  const _MadeWith({required this.item, required this.all});

  final FeedItem item;

  /// Every material, not just the first few.
  final bool all;

  static const _few = 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall;
    final materials = item.materials;
    final shown = all ? materials : materials.take(_few).toList();
    final more = materials.length - shown.length;
    return Column(
      children: [
        Text(
          'made with',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 21,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        if (materials.isEmpty && item.hiddenMaterials == 0)
          Text('Nothing listed', textAlign: TextAlign.center, style: muted),
        for (final material in shown) _MaterialPrint(material: material),
        if (more > 0) Text('+$more more', style: muted),
        if (item.hiddenMaterials > 0) Text('+${item.hiddenMaterials} private', style: muted),
      ],
    );
  }
}

class _MaterialPrint extends StatelessWidget {
  const _MaterialPrint({required this.material});

  final FeedMaterial material;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = switch (material.quantity) {
      null => material.kind.label,
      final quantity => ['$quantity', if (material.partName case final part?) '× $part'].join(' '),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          SizedBox.square(
            dimension: 52,
            child: ItemThumb(photoUrl: material.thumbnail, kind: material.kind, iconSize: 20),
          ),
          const SizedBox(height: 5),
          Text(
            material.name,
            maxLines: 1,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
          Text(
            amount,
            maxLines: 1,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

/// Hide, report, block.
class _Menu extends ConsumerWidget {
  const _Menu({required this.item});

  final FeedItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handle = item.author.handle;
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: const Icon(Icons.more_horiz, size: 20),
      onSelected: (choice) async {
        final actions = ref.read(feedActionsProvider);
        switch (choice) {
          case 'hide':
            await runAction(context, () => actions.hide(item));
          case 'report':
            await showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => ReportSheet(item: item),
            );
          case 'block' when handle != null:
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text('Block @$handle?'),
                content: const Text(
                  'You won’t see each other’s creations. You can unblock them later.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Block'),
                  ),
                ],
              ),
            );
            if (confirmed == true && context.mounted) {
              await runAction(context, () => actions.block(handle));
            }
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

class ReportSheet extends ConsumerStatefulWidget {
  const ReportSheet({required this.item, super.key});

  final FeedItem item;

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
    final ok = await runAction(
      context,
      () => ref.read(feedActionsProvider).report(widget.item, reason, _note.text.trim()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context);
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
