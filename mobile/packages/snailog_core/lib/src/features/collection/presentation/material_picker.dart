import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';
import '../../../ui/responsive.dart';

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
  String? _search;

  @override
  Widget build(BuildContext context) {
    final query = ItemQuery(module: widget.module, status: StatusEnum.active).searching(_search);
    final items = ref.watch(itemsProvider(query));
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: readable(context, const EdgeInsets.fromLTRB(24, 0, 24, 8)),
          child: TextField(
            key: const Key('material-search'),
            decoration: const InputDecoration(
              labelText: 'Search',
              suffixIcon: Icon(Icons.search, size: 20),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: (text) =>
                setState(() => _search = text.trim().isEmpty ? null : text.trim()),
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
              if (usable.isEmpty) {
                return const QuietMessage(
                  title: 'Nothing to use',
                  body: 'Materials need stock and tools must be in use.',
                );
              }
              return ListView.builder(
                padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 32)),
                itemCount: usable.length,
                itemBuilder: (context, index) {
                  final item = usable[index];
                  return InkWell(
                    onTap: () => widget.onPicked(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          SizedBox.square(
                            dimension: 52,
                            child: ItemThumb(
                              photoUrl: item.coverPhoto,
                              kind: item.kind,
                              iconSize: 20,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.name, style: theme.textTheme.bodyLarge),
                                const SizedBox(height: 2),
                                Text(
                                  '${item.kind.label} · ${stockSummary(item)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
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
      appBar: AppBar(title: const Text('Add material or tool')),
      body: MaterialPickerList(
        excludeId: excludeId,
        module: module,
        onPicked: (item) => Navigator.of(context).pop(item),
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

/// A planned material: name, design (when it has several), quantity, remove.
class UsageDraftRow extends StatelessWidget {
  const UsageDraftRow({
    required this.draft,
    required this.maxQuantity,
    required this.onChanged,
    required this.onRemove,
    super.key,
  });

  final UsageDraft draft;
  final int maxQuantity;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final designs = draft.designs;
    final named = designs.length > 1 || (designs.length == 1 && !designs.first.isDefault);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 44,
                child: ItemThumb(
                  photoUrl: draft.material.coverPhoto,
                  kind: draft.material.kind,
                  iconSize: 18,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(draft.material.name, style: theme.textTheme.bodyLarge),
                    Text(
                      draft.tracksStock
                          ? (draft.part == null
                                ? 'Choose a design'
                                : '${maxQuantity - draft.quantity} left afterwards')
                          : draft.material.kind.label,
                      style: muted,
                    ),
                  ],
                ),
              ),
              if (draft.tracksStock && draft.part != null)
                _CompactStepper(
                  value: draft.quantity,
                  max: maxQuantity,
                  onChanged: (value) {
                    draft.quantity = value;
                    onChanged();
                  },
                ),
              IconButton(
                tooltip: 'Remove ${draft.material.name}',
                icon: const Icon(Icons.close, size: 18),
                onPressed: onRemove,
              ),
            ],
          ),
          if (draft.tracksStock && named)
            Padding(
              padding: const EdgeInsets.only(left: 58, top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final part in designs)
                    ChoiceChip(
                      label: Text('${part.name} · ${part.quantity}'),
                      selected: draft.part?.id == part.id,
                      onSelected: (_) {
                        draft
                          ..part = part
                          ..quantity = 1;
                        onChanged();
                      },
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CompactStepper extends StatelessWidget {
  const _CompactStepper({required this.value, required this.max, required this.onChanged});

  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Less',
          visualDensity: VisualDensity.compact,
          onPressed: value > 1 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove, size: 18),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
        IconButton(
          tooltip: 'More',
          visualDensity: VisualDensity.compact,
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add, size: 18),
        ),
      ],
    );
  }
}
