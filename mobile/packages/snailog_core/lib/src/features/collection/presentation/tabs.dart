import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../application/collection_providers.dart';
import 'items_tab.dart';
import 'labels.dart';
import '../../modules/presentation/module_scope.dart';

/// The materials, or the tools: each its own part of the app.
class GearTab extends StatelessWidget {
  const GearTab({required this.kind, super.key});

  final KindEnum kind;

  @override
  Widget build(BuildContext context) {
    final hobby = ModuleScope.maybeOf(context);
    final tools = kind == KindEnum.durable;
    final title = (tools ? hobby?.toolsLabel : hobby?.materialsLabel) ?? kind.plural;
    return ItemsTab(
      title: title,
      addTooltip: 'Add to ${title.toLowerCase()}',
      segments: [
        TabSegment(
          'Owned',
          ItemQuery(kind: kind, status: StatusEnum.active),
          emptyTitle: 'Nothing here yet',
          emptyBody: tools
              ? 'What you use again and again, such as pens and scissors: add what you have.'
              : 'What gets used up, such as stickers and washi tape: add what you have.',
        ),
        TabSegment(
          'Wishlist',
          ItemQuery(kind: kind, status: StatusEnum.wanted),
          emptyTitle: 'Your wishlist is empty',
          emptyBody:
              'Note what you want to buy next. Recording the purchase moves it to what you own.',
        ),
        TabSegment(
          tools ? 'Retired' : 'Used up',
          ItemQuery(kind: kind, retired: true),
          emptyTitle: tools ? 'Nothing retired' : 'Nothing used up',
          emptyBody: tools
              ? 'Tools that break or get lost end up here.'
              : 'Materials you finish end up here.',
        ),
      ],
      onAdd: (context, segment) => context.push(
        Routes.newItem(
          kind,
          module: hobby?.module,
          wishlist: segment.query.status == StatusEnum.wanted,
        ),
      ),
    );
  }
}

/// Your own creations, drafts and archive. Who you are is on the Account page.
class MeTab extends StatelessWidget {
  const MeTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ItemsTab(
      title: 'My creations',
      addTooltip: 'New creation',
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
      onAdd: (context, _) =>
          context.push(Routes.newItem(KindEnum.creation, module: ModuleScope.moduleOf(context))),
    );
  }
}
