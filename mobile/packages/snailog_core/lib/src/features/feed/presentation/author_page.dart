import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../ui/controls.dart';
import '../../../ui/responsive.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../drawer/drawer_view.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart';
import 'feed_tab.dart';
import 'share_page_sheet.dart';

/// A maker's public profile: their creations, and the drawer with the materials and tools
/// they show.
class AuthorPage extends ConsumerStatefulWidget {
  const AuthorPage({required this.handle, this.drawer = false, super.key});

  final String handle;

  /// Opens at the drawer.
  final bool drawer;

  @override
  ConsumerState<AuthorPage> createState() => _AuthorPageState();
}

class _AuthorPageState extends ConsumerState<AuthorPage> {
  late bool? _drawer = widget.drawer ? true : null;

  String get handle => widget.handle;

  @override
  Widget build(BuildContext context) {
    final author = ref.watch(authorProvider(handle));
    final myHandle = ref.watch(myProfileProvider).value?.handle;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(
        title: Text('@$handle'),
        actions: [
          if (handle == myHandle)
            const SharePageButton()
          else if (author.value?.webUrl case final url?)
            SharePageButton(url: url),
          if (handle != myHandle && author.value != null)
            PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_horiz),
              onSelected: (_) async {
                final ok = await runAction(
                  context,
                  () => ref.read(feedActionsProvider).block(handle),
                );
                if (ok && context.mounted) Navigator.of(context).pop();
              },
              itemBuilder: (_) => [PopupMenuItem(value: 'block', child: Text('Block @$handle'))],
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: AsyncSection(
        value: author,
        onRetry: () => ref.invalidate(authorProvider(handle)),
        builder: (author) {
          final mine = handle == myHandle;
          // An empty drawer is only of interest to its maker.
          final tabs = mine || author.drawer > 0;
          final drawer = tabs && (_drawer ?? (author.creations == 0 && author.drawer > 0));
          final header = [
            ReadableWidth(
              max: readableRow,
              child: _head(author, muted: muted, mine: mine),
            ),
            if (tabs)
              ReadableWidth(
                max: readableRow,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FilterTabs(
                    labels: const ['Creations', 'Drawer'],
                    counts: [author.creations, author.drawer],
                    selected: drawer ? 1 : 0,
                    onSelected: (index) => setState(() => _drawer = index == 1),
                  ),
                ),
              )
            else
              const Divider(indent: 20, endIndent: 20),
          ];
          return drawer
              ? DrawerView(author: author, header: header, mine: mine)
              : FeedList(
                  query: (segment: FeedSegment.latest, author: handle, tag: null, module: null),
                  myHandle: myHandle,
                  emptyTitle: 'Nothing shared yet',
                  header: header,
                );
        },
      ),
    );
  }

  Widget _head(AuthorProfile author, {required TextStyle? muted, required bool mine}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
        child: Row(
          children: [
            AuthorAvatar(name: author.name, url: author.avatar, size: 64),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(author.name, style: Theme.of(context).textTheme.titleLarge),
                  Text(
                    '${author.followerCount} ${author.followerCount == 1 ? 'follower' : 'followers'}',
                    style: muted,
                  ),
                ],
              ),
            ),
            if (!mine) _FollowButton(handle: handle, following: author.isFollowing),
          ],
        ),
      ),
      if (author.bio.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(author.bio, style: Theme.of(context).textTheme.bodyLarge),
        ),
    ],
  );
}

class _FollowButton extends ConsumerStatefulWidget {
  const _FollowButton({required this.handle, required this.following});

  final String handle;
  final bool following;

  @override
  ConsumerState<_FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<_FollowButton> {
  bool _busy = false;

  Future<void> _toggle() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ref.read(feedActionsProvider).follow(widget.handle, on: !widget.following),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy ? null : _toggle;
    // The theme's buttons are full width; this one sits beside the name.
    const size = Size(96, 44);
    return widget.following
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            child: const Text('Following'),
          )
        : FilledButton(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            child: const Text('Follow'),
          );
  }
}
