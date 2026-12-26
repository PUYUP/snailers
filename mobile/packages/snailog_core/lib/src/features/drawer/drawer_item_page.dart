import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/responsive.dart';
import '../../ui/washi.dart';
import '../collection/presentation/collection_widgets.dart';
import '../collection/presentation/item_photos.dart' show PhotoPrints;
import '../collection/presentation/item_steps.dart' show itemBar;
import '../feed/presentation/feed_card.dart' show AuthorAvatar, ReportSheet, confirmBlock;
import '../share/creation_share_page.dart';
import 'drawer_providers.dart';

/// A material or tool from someone's drawer: its photos, what they say about it and the
/// creations it's on. Never what it cost, where it's from or how many are left.
class DrawerItemPage extends ConsumerStatefulWidget {
  const DrawerItemPage({required this.itemId, super.key});

  final String itemId;

  @override
  ConsumerState<DrawerItemPage> createState() => _DrawerItemPageState();
}

class _DrawerItemPageState extends ConsumerState<DrawerItemPage> {
  bool _revealed = false;
  bool _busy = false;

  Future<void> _wish(DrawerItemDetail item) async {
    setState(() => _busy = true);
    await runAction(context, () => ref.read(drawerActionsProvider).wish(item.id, on: !item.wished));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _edit(String id) async {
    await context.push(Routes.item(id));
    if (mounted) ref.invalidate(drawerItemProvider(id));
  }

  Future<void> _more(String choice, DrawerItemDetail item) async {
    switch (choice) {
      case 'report':
        final sent = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          builder: (_) => ReportSheet(
            send: (reason, note) => ref.read(drawerActionsProvider).report(item.id, reason, note),
          ),
        );
        if (sent == true && mounted) Navigator.of(context).pop();
      case 'block':
        final blocked = await confirmBlock(context, ref, item.author.handle!);
        if (blocked && mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(drawerItemProvider(widget.itemId));
    final item = value.value;
    final handle = item?.author.handle;
    return Scaffold(
      appBar: itemBar(
        context,
        title: '',
        actions: [
          if (item != null && item.mine) ...[
            if (item.photos.isNotEmpty)
              (
                tip: 'Share',
                icon: Icons.ios_share_rounded,
                onTap: () => CreationSharePage.open(
                  context,
                  name: item.name,
                  photos: [
                    for (final photo in item.photos)
                      (
                        image: photo.image,
                        thumbnail: photo.thumbnail,
                        aspectRatio: photo.aspectRatio.toDouble(),
                      ),
                  ],
                ),
              ),
            (tip: 'Open mine', icon: Icons.edit_outlined, onTap: () => _edit(item.id)),
          ],
        ],
        trailing: item == null || item.mine
            ? null
            : PopupMenuButton<String>(
                tooltip: 'More',
                icon: const Icon(Icons.more_horiz),
                onSelected: (choice) => _more(choice, item),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'report', child: Text('Report…')),
                  if (handle != null) PopupMenuItem(value: 'block', child: Text('Block @$handle')),
                ],
              ),
      ),
      bottomNavigationBar: item == null || item.mine ? null : _want(context, item),
      body: DottedPage(
        child: SizedBox.expand(
          child: SingleChildScrollView(
            padding: readable(context, const EdgeInsets.fromLTRB(22, 4, 22, 32), max: 560),
            child: AsyncSection(
              value: value,
              onRetry: () => ref.invalidate(drawerItemProvider(widget.itemId)),
              builder: (item) => _page(context, item),
            ),
          ),
        ),
      ),
    );
  }

  Widget _want(BuildContext context, DrawerItemDetail item) => SafeArea(
    child: Padding(
      padding: readable(context, const EdgeInsets.fromLTRB(22, 8, 22, 14), max: 560),
      child: item.wished
          ? OutlinedButton.icon(
              onPressed: _busy ? null : () => _wish(item),
              icon: const Icon(Icons.check_rounded, size: 20),
              label: const Text('On your wishlist'),
            )
          : FilledButton(
              onPressed: _busy ? null : () => _wish(item),
              child: const Text('I want one too'),
            ),
    ),
  );

  Widget _page(BuildContext context, DrawerItemDetail item) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final handle = item.author.handle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PhotoPrints(
          photos: [
            for (final photo in item.photos)
              (
                image: photo.image,
                thumbnail: photo.thumbnail,
                aspectRatio: photo.aspectRatio.toDouble(),
                caption: photo.caption,
              ),
          ],
          kind: item.kind,
          blurred: item.sensitive && !item.mine && !_revealed,
          onReveal: () => setState(() => _revealed = true),
        ),
        const SizedBox(height: 24),
        Text(
          item.name,
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: handle == null ? null : () => context.push(Routes.author(handle, drawer: true)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                AuthorAvatar(name: item.author.name, url: item.author.avatar),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: item.author.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (item.timesUsed > 0)
                          TextSpan(
                            text: item.timesUsed == 1
                                ? ' used it once'
                                : ' used it ${item.timesUsed} times',
                            style: TextStyle(color: quiet),
                          ),
                      ],
                    ),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (item.description.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(item.description, style: theme.textTheme.bodyLarge),
        ],
        if (item.tags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            item.tags.map((tag) => '#$tag').join('  '),
            style: theme.textTheme.bodyMedium?.copyWith(color: quiet),
          ),
        ],
        if (item.seenOn.isNotEmpty) ...[
          const SizedBox(height: 28),
          Text(
            'Seen on these pages',
            style: AppTheme.handwriting.copyWith(
              fontSize: 28,
              height: 1.1,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [for (final page in item.seenOn) _seen(context, page)],
            ),
          ),
        ],
      ],
    );
  }

  Widget _seen(BuildContext context, SeenOn page) => SizedBox(
    width: 124,
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => context.push(Routes.feedItem(page.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 104,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ImageFiltered(
                enabled: page.sensitive && page.thumbnail != null,
                imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: ItemThumb(photoUrl: page.thumbnail, kind: KindEnum.creation),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 7, 2, 0),
            child: Text(
              page.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(height: 1.25),
            ),
          ),
        ],
      ),
    ),
  );
}
