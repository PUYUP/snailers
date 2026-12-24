import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../feed/application/feed_providers.dart' show myProfileProvider;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../application/collection_providers.dart';
import 'items_tab.dart';
import 'labels.dart';
import '../../modules/presentation/module_scope.dart';

/// Materials and tools together; "All · Materials · Tools" narrows to one kind.
class InventoryTab extends StatelessWidget {
  const InventoryTab({super.key});

  @override
  Widget build(BuildContext context) {
    final hobby = ModuleScope.maybeOf(context);
    final label = hobby?.inventoryLabel ?? 'Inventory';
    return ItemsTab(
      title: label,
      addTooltip: 'Add to ${label.toLowerCase()}',
      kinds: const [KindEnum.consumable, KindEnum.durable],
      segments: const [
        TabSegment(
          'Owned',
          ItemQuery(inventory: true, status: StatusEnum.active),
          note: 'and counting',
          emptyTitle: 'Nothing here yet',
          emptyBody: 'Stickers and washi tape, pens and scissors: add what you have.',
        ),
        TabSegment(
          'Wishlist',
          ItemQuery(inventory: true, status: StatusEnum.wanted),
          note: 'to hunt down',
          emptyTitle: 'Your wishlist is empty',
          emptyBody:
              'Note what you want to buy next. Recording the purchase moves it to what you own.',
        ),
        TabSegment(
          'Used up',
          ItemQuery(inventory: true, retired: true),
          note: 'well loved',
          emptyTitle: 'Nothing used up',
          emptyBody: 'Materials you finish and tools that break or get lost end up here.',
        ),
      ],
      onAdd: (context, segment, kind) async {
        final adding = kind ?? await _pickKind(context);
        if (adding == null || !context.mounted) return;
        await context.push(
          Routes.newItem(
            adding,
            module: hobby?.module,
            wishlist: segment.query.status == StatusEnum.wanted,
          ),
        );
      },
    );
  }

  /// "All" is selected: ask whether it's a material or a tool (null when dismissed).
  static Future<KindEnum?> _pickKind(BuildContext context) => showModalBottomSheet<KindEnum>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final kind in const [KindEnum.consumable, KindEnum.durable])
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
              leading: Icon(kind.icon),
              title: Text(kind.label),
              subtitle: Text(kind.explanation),
              onTap: () => Navigator.pop(context, kind),
            ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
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
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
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
          note: 'made so far',
          emptyTitle: 'Nothing made yet',
          emptyBody: 'Journal pages, cards, collages: record what you make and what went into it.',
        ),
        TabSegment(
          'Drafts',
          ItemQuery(kind: KindEnum.creation, draft: true),
          note: 'in progress',
          emptyTitle: 'No drafts',
          emptyBody: 'Creations you start live stay here until you finish them.',
        ),
        TabSegment(
          'Archive',
          ItemQuery(archived: true),
          note: 'tucked away',
          emptyTitle: 'Archive is empty',
          emptyBody: 'Archived items are hidden everywhere else; their history is kept.',
        ),
      ],
      onAdd: (context, _, _) =>
          context.push(Routes.newItem(KindEnum.creation, module: ModuleScope.moduleOf(context))),
    );
  }
}
