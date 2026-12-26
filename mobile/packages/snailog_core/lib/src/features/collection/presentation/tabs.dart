import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../application/collection_providers.dart';
import 'gear_intro.dart';
import 'items_tab.dart';
import 'labels.dart';
import 'running_low.dart';
import '../../drawer/drawer_view.dart' show DrawerStrip;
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
          above: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [const DrawerStrip(), if (!tools) const RunningLow()],
          ),
          empty: hobby == null
              ? null
              : GearIntro(
                  kind: kind,
                  title: title,
                  otherTitle: tools ? hobby.materialsLabel : hobby.toolsLabel,
                  examples: tools ? hobby.toolExamples : hobby.materialExamples,
                  onAdd: () => context.push(Routes.newItem(kind, module: hobby.module)),
                  onOther: () => context.pushReplacement(tools ? Routes.materials : Routes.tools),
                ),
        ),
        TabSegment(
          'Wishlist',
          ItemQuery(kind: kind, wishlist: true),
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
        Routes.newItem(kind, module: hobby?.module, wishlist: segment.query.wishlist ?? false),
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
      title: 'Creations',
      addTooltip: 'New creation',
      segments: const [
        TabSegment(
          'Finished',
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
