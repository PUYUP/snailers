import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../feed/application/feed_providers.dart' show myProfileProvider;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../application/collection_providers.dart';
import 'items_tab.dart';

class MaterialsTab extends StatelessWidget {
  const MaterialsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ItemsTab(
      title: 'Materials',
      addTooltip: 'Add material',
      segments: const [
        TabSegment(
          'In stock',
          ItemQuery(kind: KindEnum.consumable, status: StatusEnum.active),
          emptyTitle: 'No materials yet',
          emptyBody: 'Stickers, washi tape, paper: add what you have.',
        ),
        TabSegment(
          'Used up',
          ItemQuery(kind: KindEnum.consumable, retired: true),
          emptyTitle: 'Nothing used up',
          emptyBody: 'Materials you finish, lose or damage end up here.',
        ),
        TabSegment(
          'Wishlist',
          ItemQuery(kind: KindEnum.consumable, status: StatusEnum.wanted),
          emptyTitle: 'Your wishlist is empty',
          emptyBody:
              'Note what you want to buy next. Recording the purchase moves it to your stock.',
        ),
      ],
      onAdd: (context, segment) => context.push(
        Routes.newItem(KindEnum.consumable, wishlist: segment.query.status == StatusEnum.wanted),
      ),
    );
  }
}

class ToolsTab extends StatelessWidget {
  const ToolsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ItemsTab(
      title: 'Tools',
      addTooltip: 'Add tool',
      segments: const [
        TabSegment(
          'In use',
          ItemQuery(kind: KindEnum.durable, status: StatusEnum.active),
          emptyTitle: 'No tools yet',
          emptyBody: 'Pens, glue, scissors, stamps: the things you use again and again.',
        ),
        TabSegment(
          'Retired',
          ItemQuery(kind: KindEnum.durable, retired: true),
          emptyTitle: 'Nothing retired',
          emptyBody: 'Tools that ran out, broke or got lost end up here.',
        ),
      ],
      onAdd: (context, _) => context.push(Routes.newItem(KindEnum.durable)),
    );
  }
}

/// Your own creations, your archive, your public profile, and the way to settings.
class MeTab extends ConsumerWidget {
  const MeTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider).value;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ItemsTab(
      title: profile == null || profile.name.isEmpty ? 'Me' : profile.name,
      addTooltip: 'New creation',
      actions: [
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => context.push(Routes.profile),
        ),
      ],
      header: profile == null
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AuthorAvatar(name: profile.name, url: profile.avatar, size: 56),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.handle == null ? 'No handle yet' : '@${profile.handle}',
                          style: muted,
                        ),
                        if (profile.bio.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(profile.bio, style: theme.textTheme.bodyMedium),
                        ],
                        TextButton(
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: () => context.push(Routes.editProfile),
                          child: const Text('Edit profile'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      segments: const [
        TabSegment(
          'Creations',
          ItemQuery(kind: KindEnum.creation, draft: false),
          emptyTitle: 'Nothing made yet',
          emptyBody: 'Journal pages, cards, collages: record what you make and what went into it.',
        ),
        TabSegment(
          'Drafts',
          ItemQuery(kind: KindEnum.creation, draft: true),
          emptyTitle: 'No drafts',
          emptyBody: 'Creations you start live stay here until you finish them.',
        ),
        TabSegment(
          'Archive',
          ItemQuery(archived: true),
          emptyTitle: 'Archive is empty',
          emptyBody: 'Archived items are hidden everywhere else; their history is kept.',
        ),
      ],
      onAdd: (context, _) => context.push(Routes.newItem(KindEnum.creation)),
    );
  }
}
