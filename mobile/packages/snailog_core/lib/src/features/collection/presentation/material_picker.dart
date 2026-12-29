import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'designs.dart';
import 'labels.dart';
import '../../../ui/controls.dart';
import '../../../ui/list_end.dart';
import '../../../ui/responsive.dart';
import '../../../ui/search_box.dart';
import '../../../ui/washi.dart';
import '../../../i18n/tr.dart';

/// Whether [item] can go into a creation right now: in use, and with something left.
bool isUsable(Item item) =>
    item.status == StatusEnum.active &&
    (!item.kind.tracksStock || item.parts.any((part) => part.quantity > 0));

/// Searchable list of the items that can be used in a creation.
class MaterialPickerList extends ConsumerStatefulWidget {
  const MaterialPickerList({required this.onPicked, this.excludeId, this.module, super.key});

  final ValueChanged<Item> onPicked;

  /// The creation's hobby: materials come from the same one.
  final ModuleEnum? module;

  /// The creation itself, which can't be one of its own materials.
  final String? excludeId;

  @override
  ConsumerState<MaterialPickerList> createState() => _MaterialPickerListState();
}

class _MaterialPickerListState extends ConsumerState<MaterialPickerList> {
  static const List<KindEnum?> _kinds = [null, KindEnum.consumable, KindEnum.durable];

  String _search = '';
  KindEnum? _kind;

  @override
  Widget build(BuildContext context) {
    final query = ItemQuery(
      module: widget.module,
      kind: _kind,
      inventory: true, // materials and tools, no creations
      usable: true,
    ).searching(_search);
    final items = ref.watch(itemsProvider(query));
    void more() => ref.read(itemsProvider(query).notifier).loadMore();
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: readable(context, const EdgeInsets.fromLTRB(24, 0, 24, 4)),
          child: SearchBox(
            fieldKey: const Key('material-search'),
            hint: tr('Search, or #hashtag'),
            onChanged: (text) => setState(() => _search = text),
          ),
        ),
        ReadableWidth(
          max: readableRow,
          child: FilterTabs(
            labels: [for (final kind in _kinds) kind?.plural ?? tr('All')],
            selected: _kinds.indexOf(_kind),
            onSelected: (index) => setState(() => _kind = _kinds[index]),
          ),
        ),
        Expanded(
          child: AsyncSection(
            value: items,
            onRetry: () => ref.invalidate(itemsProvider(query)),
            builder: (list) {
              final usable = [
                for (final item in list.items)
                  if (item.id != widget.excludeId && isUsable(item)) item,
              ];
              if (usable.isEmpty && !list.hasMore) {
                return SingleChildScrollView(
                  child: query.isSearching
                      ? QuietMessage(title: tr('Nothing matches'), body: tr('Try other words.'))
                      : QuietMessage(
                          title: tr('Nothing to use'),
                          body: tr('Materials need stock and tools must be in use.'),
                        ),
                );
              }
              return ListView.builder(
                padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 32)),
                itemCount: usable.length + (list.hasMore ? 1 : 0),
                itemBuilder: (context, index) {
                  nearEnd(list, index + list.items.length - usable.length, more);
                  if (index == usable.length) return ListEnd(page: list, onMore: more);
                  final item = usable[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: paperShadow,
                      ),
                      child: Material(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => widget.onPicked(item),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
                            child: Row(
                              children: [
                                Transform.rotate(
                                  angle: index.isEven ? -0.04 : 0.04,
                                  child: SizedBox.square(
                                    dimension: 60,
                                    child: ItemThumb(
                                      photoUrl: item.coverPhoto,
                                      kind: item.kind,
                                      iconSize: 24,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        // Without stock the summary is the kind already.
                                        {item.kind.label, stockSummary(item)}.join(' · '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.add_rounded, size: 22),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Full screen picker; pops with the chosen [Item].
class PickMaterialPage extends StatelessWidget {
  const PickMaterialPage({this.excludeId, this.module, super.key});

  final String? excludeId;
  final ModuleEnum? module;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Add material or tool'))),
      body: DottedPage(
        child: MaterialPickerList(
          excludeId: excludeId,
          module: module,
          onPicked: (item) => Navigator.of(context).pop(item),
        ),
      ),
    );
  }
}

/// One material or tool planned for a new creation.
class UsageDraft {
  UsageDraft(this.material, {this.part, this.quantity = 1});

  final Item material;
  ItemPart? part;
  int quantity;

  bool get tracksStock => material.kind.tracksStock;

  /// Designs that still have stock.
  List<ItemPart> get designs => [
    for (final part in material.parts)
      if (part.quantity > 0) part,
  ];

  /// Ready to send: a tool, or a material with a chosen design.
  bool get isComplete => !tracksStock || part != null;

  MaterialInputRequest toRequest() => MaterialInputRequest(
    material: material.id,
    part: tracksStock ? part?.id : null,
    quantity: tracksStock ? quantity : null,
  );
}

/// How many of [part] are still free, given what the other drafts already take.
int available(ItemPart part, Iterable<UsageDraft> drafts, UsageDraft self) =>
    part.quantity -
    drafts
        .where((d) => !identical(d, self) && d.part?.id == part.id)
        .fold(0, (sum, d) => sum + d.quantity);

/// A planned material on its own piece of paper: design (when it has several) and how many.
class UsageDraftCard extends StatelessWidget {
  const UsageDraftCard({
    required this.draft,
    required this.index,
    required this.maxQuantity,
    required this.onChanged,
    required this.onRemove,
    super.key,
  });

  final UsageDraft draft;

  /// Its place in the list: neighbours are taped differently.
  final int index;
  final int maxQuantity;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  static const _tapes = [
    (Color(0xFFF2937E), WashiPattern.stripes),
    (Color(0xFF6FAFB8), WashiPattern.gingham),
    (Color(0xFFA08BE0), WashiPattern.dots),
    (Color(0xFFF5B63F), WashiPattern.zigzag),
  ];

  void _set(int quantity) {
    draft.quantity = quantity;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final designs = draft.designs;
    final named = designs.length > 1 || (designs.length == 1 && !designs.first.isDefault);
    final (tape, pattern) = _tapes[index % _tapes.length];
    Widget step(IconData icon, String tooltip, Color fill, Color ink, VoidCallback? onTap) =>
        IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          style: IconButton.styleFrom(
            backgroundColor: fill,
            foregroundColor: ink,
            fixedSize: const Size.square(44),
            minimumSize: const Size.square(44),
            padding: EdgeInsets.zero,
          ),
          icon: Icon(icon, size: 22),
        );
    return TapedSheet(
      tape: tape,
      pattern: pattern,
      tapeAt: index.isEven ? Alignment.topLeft : Alignment.topRight,
      padding: const EdgeInsets.fromLTRB(16, 26, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Transform.rotate(
                angle: index.isEven ? -0.05 : 0.05,
                child: SizedBox.square(
                  dimension: 68,
                  child: ItemThumb(
                    photoUrl: draft.material.coverPhoto,
                    kind: draft.material.kind,
                    iconSize: 26,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft.material.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      draft.tracksStock
                          ? (draft.part == null
                                ? tr('Choose a design')
                                : tr('{x} left afterwards', {'x': maxQuantity - draft.quantity}))
                          : draft.material.kind.label,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Remove {name}', {'name': draft.material.name}),
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: onRemove,
              ),
            ],
          ),
          if (draft.tracksStock && named) ...[
            const SizedBox(height: 14),
            DesignChips(
              designs: designs,
              chosen: draft.part?.id,
              onChosen: (part) {
                draft.part = part;
                _set(1);
              },
            ),
          ],
          if (draft.tracksStock && draft.part != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text(tr('How many'), style: theme.textTheme.bodySmall)),
                step(
                  Icons.remove_rounded,
                  tr('Less'),
                  colors.surface,
                  colors.onSurface,
                  draft.quantity > 1 ? () => _set(draft.quantity - 1) : null,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 48),
                  child: Text(
                    '${draft.quantity}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                step(
                  Icons.add_rounded,
                  tr('More'),
                  colors.tertiary,
                  colors.onTertiary,
                  draft.quantity < maxQuantity ? () => _set(draft.quantity + 1) : null,
                ),
                const SizedBox(width: 4),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
