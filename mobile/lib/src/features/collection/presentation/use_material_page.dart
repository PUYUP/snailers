import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'item_detail_page.dart' show QuantityStepper;
import 'labels.dart';

/// Pick a material (and which design, and how many) to add to a creation.
class UseMaterialPage extends ConsumerStatefulWidget {
  const UseMaterialPage({required this.creationId, super.key});

  final String creationId;

  @override
  ConsumerState<UseMaterialPage> createState() => _UseMaterialPageState();
}

class _UseMaterialPageState extends ConsumerState<UseMaterialPage> {
  String? _search;
  Item? _material;
  ItemPart? _part;
  int _quantity = 1;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Items that can go into this creation right now.
  bool _usable(Item item) =>
      item.id != widget.creationId &&
      item.status == StatusEnum.active &&
      (!item.kind.tracksStock || item.parts.any((p) => p.quantity > 0));

  void _select(Item item) => setState(() {
    _material = item;
    final inStock = item.parts.where((p) => p.quantity > 0).toList();
    _part = item.kind.tracksStock && inStock.length == 1 ? inStock.first : null;
    _quantity = 1;
  });

  Future<void> _save() async {
    final material = _material;
    if (material == null || _busy) return;
    final tracks = material.kind.tracksStock;
    if (tracks && _part == null) return;
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => ref
          .read(collectionActionsProvider)
          .useMaterial(
            UsageCreateRequest(
              creation: widget.creationId,
              material: material.id,
              part: tracks ? _part!.id : null,
              quantity: tracks ? _quantity : null,
              note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            ),
          ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final material = _material;
    return Scaffold(
      appBar: AppBar(
        title: Text(material == null ? 'Add material' : material.name),
        leading: material == null
            ? null
            : IconButton(
                tooltip: 'Choose another',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _material = null),
              ),
      ),
      body: material == null ? _picker() : _amount(material),
    );
  }

  Widget _picker() {
    final query = (kind: null, tag: null, search: _search) as ItemQuery;
    final items = ref.watch(itemsProvider(query));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: TextField(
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
              final usable = list.items.where(_usable).toList();
              if (usable.isEmpty) {
                return const QuietMessage(
                  icon: Icons.style_outlined,
                  title: 'Nothing to use',
                  body: 'Materials need stock and tools must be in use.',
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                itemCount: usable.length,
                itemBuilder: (context, index) {
                  final item = usable[index];
                  return InkWell(
                    onTap: () => _select(item),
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
                                Text(item.name, style: Theme.of(context).textTheme.bodyLarge),
                                const SizedBox(height: 2),
                                Text(
                                  stockSummary(item),
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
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

  Widget _amount(Item material) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final tracks = material.kind.tracksStock;
    final part = _part;
    final multiple = material.parts.length > 1;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
      children: [
        if (!tracks)
          Text('A ${material.kind.label.toLowerCase()} is used without counting.', style: muted),
        if (tracks && multiple) ...[
          Text('Which design?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in material.parts)
                ChoiceChip(
                  label: Text('${p.name} · ${p.quantity}'),
                  selected: p.id == part?.id,
                  onSelected: p.quantity > 0
                      ? (_) => setState(() {
                          _part = p;
                          _quantity = 1;
                        })
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 32),
        ],
        if (tracks && part != null) ...[
          Text('How many?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          QuantityStepper(
            value: _quantity,
            max: part.quantity,
            onChanged: (value) => setState(() => _quantity = value),
          ),
          const SizedBox(height: 8),
          Text(
            '${part.quantity - _quantity} left afterwards',
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
        const SizedBox(height: 32),
        TextField(
          controller: _note,
          decoration: const InputDecoration(
            labelText: 'Note (optional)',
            hintText: 'For the title',
          ),
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 40),
        PrimaryButton(label: 'Use', busy: _busy, onPressed: tracks && part == null ? null : _save),
      ],
    );
  }
}
