import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../collection/presentation/collection_widgets.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart';
import 'feed_tab.dart';

/// A maker's public profile and their public creations.
class AuthorPage extends ConsumerWidget {
  const AuthorPage({required this.handle, super.key});

  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final author = ref.watch(authorProvider(handle));
    final myHandle = ref.watch(myProfileProvider).value?.handle;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(
        title: Text('@$handle'),
        actions: [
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
        builder: (author) => FeedList(
          query: (segment: FeedSegment.latest, author: handle, tag: null, module: null),
          myHandle: myHandle,
          emptyTitle: 'Nothing shared yet',
          header: [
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
                        Text(author.name, style: theme.textTheme.titleLarge),
                        Text(
                          [
                            '${author.creations} ${author.creations == 1 ? 'creation' : 'creations'}',
                            '${author.followerCount} ${author.followerCount == 1 ? 'follower' : 'followers'}',
                          ].join('  ·  '),
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  if (handle != myHandle)
                    _FollowButton(handle: handle, following: author.isFollowing),
                ],
              ),
            ),
            if (author.bio.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(author.bio, style: theme.textTheme.bodyLarge),
              ),
            const Divider(indent: 20, endIndent: 20),
          ],
        ),
      ),
    );
  }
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
