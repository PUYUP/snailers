import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../application/collection_providers.dart';
import '../../canvas/canvas_page.dart' show PaperComingBack;
import 'gear_intro.dart';
import 'items_tab.dart';
import 'labels.dart';
import 'running_low.dart';
import '../../drawer/drawer_view.dart' show DrawerStrip;
import '../../modules/presentation/module_scope.dart';
import '../../../i18n/tr.dart';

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
      addTooltip: tr('Add to {toLowerCase}', {'toLowerCase': small(title)}),
      segments: [
        TabSegment(
          tr('Owned'),
          ItemQuery(kind: kind, status: StatusEnum.active),
          emptyTitle: tr('Nothing here yet'),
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
          tr('Wishlist'),
          ItemQuery(kind: kind, wishlist: true),
          emptyTitle: tr('Your wishlist is empty'),
          emptyBody: tr(
            'Note what you want to buy next. Recording the purchase moves it to what you own.',
          ),
        ),
        TabSegment(
          tools ? tr('Retired') : tr('Used up'),
          ItemQuery(kind: kind, retired: true),
          emptyTitle: tools ? tr('Nothing retired') : tr('Nothing used up'),
          emptyBody: tools
              ? tr('Tools that break or get lost end up here.')
              : tr('Materials you finish end up here.'),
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
      title: tr('Paper journal'),
      addTooltip: tr('New paper journal'),
      segments: [
        TabSegment(
          tr('Finished'),
          ItemQuery(kind: KindEnum.creation, draft: false),
          emptyTitle: tr('Nothing made yet'),
          emptyBody: tr(
            'Journal pages, cards, collages you make on paper: take a photo, and note what went into it.',
          ),
          above: const PaperComingBack(),
        ),
        TabSegment(
          tr('Drafts'),
          ItemQuery(kind: KindEnum.creation, draft: true),
          emptyTitle: tr('No drafts'),
          emptyBody: tr('Creations you start live stay here until you finish them.'),
        ),
        TabSegment(
          tr('Archive'),
          ItemQuery(archived: true),
          emptyTitle: tr('Archive is empty'),
          emptyBody: tr('Archived items are hidden everywhere else; their history is kept.'),
        ),
      ],
      onAdd: (context, _) =>
          context.push(Routes.newItem(KindEnum.creation, module: ModuleScope.moduleOf(context))),
    );
  }
}
