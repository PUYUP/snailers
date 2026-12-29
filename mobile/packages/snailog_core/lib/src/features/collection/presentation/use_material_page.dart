import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'designs.dart';
import 'item_detail_page.dart' show QuantityStepper;
import 'labels.dart';
import 'material_picker.dart';
import '../../../ui/responsive.dart';
import '../../../i18n/tr.dart';
import '../../../ui/limits.dart';

/// Pick a material (and which design, and how many) to add to a creation.
class UseMaterialPage extends ConsumerStatefulWidget {
  const UseMaterialPage({required this.creationId, this.materialId, super.key});

  final String creationId;

  /// Chosen before coming here ("Use more"); another can still be picked.
  final String? materialId;

  @override
  ConsumerState<UseMaterialPage> createState() => _UseMaterialPageState();
}

class _UseMaterialPageState extends ConsumerState<UseMaterialPage> {
  Item? _material;
  ItemPart? _part;
  int _quantity = 1;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.materialId case final id?) unawaited(_preselect(id));
  }

  Future<void> _preselect(String id) async {
    try {
      final item = Item.fromJson((await ref.read(itemProvider(id).future)).toJson());
      final usable =
          item.status == StatusEnum.active &&
          (!item.kind.tracksStock || item.parts.any((p) => p.quantity > 0));
      if (!mounted || _material != null) return;
      if (usable) return _select(item);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('No more {name} left.', {'name': item.name}))));
    } on Object {
      // The list to pick from is there anyway.
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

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
    return PopScope(
      // Back to the list they picked it from, as the arrow does.
      canPop: material == null || material.id == widget.materialId,
      onPopInvokedWithResult: (left, _) {
        if (!left) setState(() => _material = null);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(material == null ? tr('Add material') : material.name),
          leading: material == null
              ? null
              : IconButton(
                  tooltip: tr('Choose another'),
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => setState(() => _material = null),
                ),
        ),
        body: material == null ? _picker() : _amount(material),
      ),
    );
  }

  Widget _picker() => MaterialPickerList(
    excludeId: widget.creationId,
    module: ref.watch(itemProvider(widget.creationId)).value?.module,
    onPicked: _select,
  );

  Widget _amount(Item material) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final tracks = material.kind.tracksStock;
    final part = _part;
    final multiple = material.parts.length > 1;
    return ListView(
      padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 48)),
      children: [
        if (!tracks)
          Text(
            tr('A {toLowerCase} is used without counting.', {
              'toLowerCase': small(material.kind.label),
            }),
            style: muted,
          ),
        if (tracks && multiple) ...[
          Text(tr('Which design?'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          DesignChips(
            designs: material.parts,
            chosen: part?.id,
            onChosen: (part) => setState(() {
              _part = part;
              _quantity = 1;
            }),
          ),
          const SizedBox(height: 32),
        ],
        if (tracks && part != null) ...[
          Text(tr('How many?'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 16),
          QuantityStepper(
            value: _quantity,
            max: part.quantity,
            onChanged: (value) => setState(() => _quantity = value),
          ),
          const SizedBox(height: 8),
          Text(
            tr('{x} left afterwards', {'x': part.quantity - _quantity}),
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
        const SizedBox(height: 32),
        TextField(
          controller: _note,
          maxLines: null,
          inputFormatters: atMost(Limits.text),
          decoration: InputDecoration(
            labelText: tr('Note (optional)'),
            hintText: tr('For the title'),
          ),
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 40),
        PrimaryButton(
          label: tr('Use'),
          busy: _busy,
          onPressed: tracks && part == null ? null : _save,
        ),
      ],
    );
  }
}
