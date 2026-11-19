import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../routing/router.dart';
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

/// Your own creations, your archive, and the way to settings.
class MeTab extends StatelessWidget {
  const MeTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ItemsTab(
      title: 'Me',
      addTooltip: 'New creation',
      actions: [
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: () => context.push(Routes.profile),
        ),
      ],
      segments: const [
        TabSegment(
          'Creations',
          ItemQuery(kind: KindEnum.creation),
          emptyTitle: 'Nothing made yet',
          emptyBody: 'Journal pages, cards, collages: record what you make and what went into it.',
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
