import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../application/collection_providers.dart';
import 'add_item_page.dart';
import 'collection_widgets.dart';
import 'edit_item_page.dart';

/// Add a material, a tool or a creation ([kind]), or edit an item ([itemId]).
class ItemFormPage extends ConsumerWidget {
  /// [wishlist]: something not owned yet (no purchase until it's bought).
  /// [module]: the hobby it's added to.
  const ItemFormPage.create({
    required KindEnum this.kind,
    this.module = ModuleEnum.journaling,
    this.wishlist = false,
    this.answers,
    super.key,
  }) : itemId = null;

  const ItemFormPage.edit({required String this.itemId, super.key})
    : kind = null,
      module = ModuleEnum.journaling,
      wishlist = false,
      answers = null;

  final String? itemId;
  final KindEnum? kind;
  final ModuleEnum module;
  final bool wishlist;

  /// The journal on paper that came back and that it's an answer to.
  final String? answers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = itemId;
    if (id == null) {
      return AddItemPage(
        // Another kind is another form, with other steps.
        key: ValueKey((kind, module, wishlist, answers)),
        kind: kind!,
        module: module,
        wishlist: wishlist,
        answers: answers,
      );
    }
    final item = ref.watch(itemProvider(id));
    if (item.value != null) return EditItemPage(key: ValueKey(id), item: item.value!);
    return Scaffold(
      appBar: AppBar(),
      body: AsyncSection(
        value: item,
        onRetry: () => ref.invalidate(itemProvider(id)),
        builder: (_) => const SizedBox.shrink(),
      ),
    );
  }
}
