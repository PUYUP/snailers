import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';
import 'material_picker.dart';
import 'purchase_fields.dart';

/// "#Washi, cat" -> ["washi", "cat"]
List<String> parseTags(String text) => {
  for (final word in text.split(RegExp(r'[\s,]+')))
    if (word.replaceAll('#', '').trim().toLowerCase() case final tag when tag.isNotEmpty) tag,
}.toList();

/// Add a material, a tool or a creation ([kind]), or edit an item ([itemId]).
class ItemFormPage extends ConsumerWidget {
  /// [wishlist]: something not owned yet (no purchase until it's bought).
  const ItemFormPage.create({required KindEnum this.kind, this.wishlist = false, super.key})
    : itemId = null;

  const ItemFormPage.edit({required String this.itemId, super.key}) : kind = null, wishlist = false;

  final String? itemId;
  final KindEnum? kind;
  final bool wishlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = itemId;
    if (id == null) return _ItemForm(kind: kind!, wishlist: wishlist);
    final item = ref.watch(itemProvider(id));
    return switch (item) {
      AsyncData(:final value) => _ItemForm(existing: value, kind: value.kind),
      _ => Scaffold(
        appBar: AppBar(),
        body: AsyncSection(
          value: item,
          onRetry: () => ref.invalidate(itemProvider(id)),
          builder: (_) => const SizedBox.shrink(),
        ),
      ),
    };
  }
}

class _PartDraft {
  _PartDraft() : name = TextEditingController(), perUnit = TextEditingController(text: '1');

  final TextEditingController name;
  final TextEditingController perUnit;

  void dispose() {
    name.dispose();
    perUnit.dispose();
  }
}

class _ItemForm extends ConsumerStatefulWidget {
  const _ItemForm({required this.kind, this.existing, this.wishlist = false});

  final KindEnum kind;
  final bool wishlist;
  final ItemDetail? existing;

  @override
  ConsumerState<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends ConsumerState<_ItemForm> {
  final _formKey = GlobalKey<FormState>();
  late final KindEnum _kind = widget.kind;
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _description = TextEditingController(text: widget.existing?.description);
  late final _unit = TextEditingController(text: widget.existing?.unit);
  late final _tags = TextEditingController(text: widget.existing?.tags.map((t) => '#$t').join(' '));
  late StatusEnum _status = widget.existing?.status ?? StatusEnum.active;
  late bool _archived = widget.existing?.archived ?? false;
  late VisibilityEnum _visibility = widget.existing?.visibility ?? VisibilityEnum.private;
  late bool _sensitive = widget.existing?.sensitive ?? false;
  late final Set<SharedAcquisitionFieldsEnum> _shared = {
    ...?widget.existing?.sharedAcquisitionFields,
  };
  final _parts = <_PartDraft>[];
  final _purchase = PurchaseDraft();
  final _usages = <UsageDraft>[];
  bool _busy = false;

  bool get _editing => widget.existing != null;
  bool get _wishlist => widget.wishlist || widget.existing?.status == StatusEnum.wanted;

  @override
  void dispose() {
    for (final c in [_name, _description, _unit, _tags]) {
      c.dispose();
    }
    for (final part in _parts) {
      part.dispose();
    }
    _purchase.dispose();
    super.dispose();
  }

  Future<void> _addMaterial() async {
    final item = await Navigator.of(context)
        .push<Item>(MaterialPageRoute(builder: (_) => const PickMaterialPage()));
    if (item == null || !mounted) return;
    final draft = UsageDraft(item);
    if (draft.tracksStock) {
      final designs = draft.designs;
      if (designs.length == 1) draft.part = designs.single;
      // Same item and design again: one more of it, if there is one.
      final same = _usages.where((d) => d.material.id == item.id && d.part?.id == draft.part?.id);
      if (draft.part != null && same.isNotEmpty) {
        final existing = same.first;
        if (available(existing.part!, _usages, existing) > existing.quantity) {
          setState(() => existing.quantity++);
        } else {
          _say('No more ${existing.part!.isDefault ? item.name : existing.part!.name} left.');
        }
        return;
      }
    } else if (_usages.any((d) => d.material.id == item.id)) {
      _say('${item.name} is already in the list.');
      return;
    }
    setState(() => _usages.add(draft));
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    if (_usages.any((d) => !d.isComplete)) {
      _say('Choose which design of each material you used.');
      return;
    }
    setState(() => _busy = true);
    final actions = ref.read(collectionActionsProvider);
    final name = _name.text.trim();
    final description = _description.text.trim();
    final unit = _kind == KindEnum.consumable ? _unit.text.trim() : '';
    final tags = parseTags(_tags.text);

    String? createdId;
    final ok = await runAction(context, () async {
      final existing = widget.existing;
      if (existing != null) {
        await actions.updateItem(
          existing.id,
          PatchedItemUpdateRequest(
            name: name,
            description: description,
            unit: unit,
            tags: tags,
            status: _status,
            archived: _archived,
            visibility: _visibility,
            sharedAcquisitionFields: _sharedList,
            sensitive: _kind == KindEnum.creation ? _sensitive : null,
          ),
        );
      } else {
        final item = await actions.createItem(
          ItemCreateRequest(
            kind: _kind,
            status: widget.wishlist ? StatusEnum.wanted : null,
            name: name,
            description: description,
            unit: unit,
            tags: tags,
            visibility: _visibility,
            sharedAcquisitionFields: _sharedList,
            sensitive: _kind == KindEnum.creation ? _sensitive : null,
            materials: _usages.isEmpty ? null : [for (final draft in _usages) draft.toRequest()],
            parts: _parts.isEmpty
                ? null
                : [
                    for (final part in _parts)
                      ItemPartInputRequest(
                        name: part.name.text.trim(),
                        perUnit: int.tryParse(part.perUnit.text) ?? 1,
                      ),
                  ],
          ),
          firstPurchase:
              _wishlist ||
                  _kind == KindEnum.creation ||
                  (_purchase.isEmpty && _kind == KindEnum.durable)
              ? null
              : _purchase.toRequest(),
        );
        createdId = item.id;
      }
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;
    if (createdId case final id?) {
      context.pushReplacement(Routes.item(id));
    } else {
      context.pop();
    }
  }

  List<SharedAcquisitionFieldsEnum> get _sharedList => [
    for (final field in _acquisitionFields)
      if (_shared.contains(field) && _kind != KindEnum.creation) field,
  ];

  static const _acquisitionFields = [
    SharedAcquisitionFieldsEnum.price,
    SharedAcquisitionFieldsEnum.place,
    SharedAcquisitionFieldsEnum.date,
    SharedAcquisitionFieldsEnum.reason,
  ];

  List<Widget> _sharingSection(TextStyle? muted) => [
    const SectionHeader('Sharing'),
    SegmentedButton<VisibilityEnum>(
      segments: [
        for (final visibility in [
          VisibilityEnum.private,
          VisibilityEnum.unlisted,
          VisibilityEnum.public,
        ])
          ButtonSegment(value: visibility, label: Text(visibility.label)),
      ],
      selected: {_visibility},
      onSelectionChanged: (selection) => setState(() => _visibility = selection.first),
    ),
    const SizedBox(height: 8),
    Text(_visibility.explanation, style: muted),
    if (_kind == KindEnum.creation) ...[
      const SizedBox(height: 16),
      SwitchListTile(
        value: _sensitive,
        onChanged: (value) => setState(() => _sensitive = value),
        title: const Text('Sensitive content'),
        subtitle: Text(
          'Adult or otherwise sensitive: blurred in the feed until tapped.',
          style: muted,
        ),
      ),
    ],
    if (_kind != KindEnum.creation) ...[
      const SizedBox(height: 24),
      Text('Purchase details others may see', style: Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final field in _acquisitionFields)
            FilterChip(
              label: Text(field.label),
              selected: _shared.contains(field),
              onSelected: (selected) =>
                  setState(() => selected ? _shared.add(field) : _shared.remove(field)),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        _visibility == VisibilityEnum.private
            ? 'Only used once the item is shared.'
            : _shared.isEmpty
            ? 'None: purchases stay private.'
            : 'Everything else about your purchases stays private.',
        style: muted,
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final consumable = _kind == KindEnum.consumable;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.wishlist
              ? 'Add to wishlist'
              : '${_editing ? 'Edit' : 'New'} ${_kind.label.toLowerCase()}',
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
          children: [
            if (!_editing) ...[
              Text(
                widget.wishlist
                    ? 'Something you want to get. Record the purchase when you do, and it '
                          'moves to your stock.'
                    : _kind.explanation,
                style: muted,
              ),
              const SizedBox(height: 24),
            ],
            TextFormField(
              key: const Key('name'),
              controller: _name,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: switch (_kind) {
                  KindEnum.consumable => 'Sticker sheet “Cats & Friends”',
                  KindEnum.durable => 'Black gel pen 0.5',
                  _ => 'Tuesday night journal',
                },
              ),
              textCapitalization: TextCapitalization.sentences,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Give it a name' : null,
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _description,
              decoration: InputDecoration(
                labelText: 'Notes (optional)',
                hintText: _wishlist ? 'Where to find it, the price you saw…' : null,
              ),
              textCapitalization: TextCapitalization.sentences,
              maxLines: null,
            ),
            if (consumable) ...[
              const SizedBox(height: 20),
              TextFormField(
                controller: _unit,
                decoration: const InputDecoration(
                  labelText: 'Counted in (optional)',
                  hintText: 'sheet, roll, pack',
                ),
                autocorrect: false,
              ),
            ],
            const SizedBox(height: 20),
            TextFormField(
              key: const Key('tags'),
              controller: _tags,
              decoration: const InputDecoration(labelText: 'Hashtags', hintText: '#washi #cat'),
              autocorrect: false,
            ),
            if (consumable && !_editing) ..._partsSection(muted),
            if (_kind == KindEnum.creation && !_editing) ..._madeWithSection(muted),
            if (_kind != KindEnum.creation && !_editing && !_wishlist) ...[
              SectionHeader(consumable ? 'First purchase' : 'Purchase (optional)'),
              PurchaseFields(draft: _purchase, kind: _kind, unit: _unit.text.trim()),
            ],
            ..._sharingSection(muted),
            if (_editing && _kind != KindEnum.creation && !_wishlist) ...[
              const SectionHeader('Status'),
              SegmentedButton<StatusEnum>(
                segments: [
                  for (final status in [
                    StatusEnum.active,
                    StatusEnum.usedUp,
                    StatusEnum.broken,
                    StatusEnum.lost,
                  ])
                    ButtonSegment(value: status, label: Text(status.label)),
                ],
                selected: {_status},
                onSelectionChanged: (selection) => setState(() => _status = selection.first),
              ),
              const SizedBox(height: 8),
              Text('Only items in use can be added to creations.', style: muted),
            ],
            if (_editing) ...[
              const SizedBox(height: 24),
              SwitchListTile(
                value: _archived,
                onChanged: (value) => setState(() => _archived = value),
                title: const Text('Archived'),
                subtitle: Text('Hidden from the collection; its history is kept.', style: muted),
              ),
            ],
            const SizedBox(height: 40),
            PrimaryButton(label: _editing ? 'Save changes' : 'Add', busy: _busy, onPressed: _save),
          ],
        ),
      ),
    );
  }

  List<Widget> _madeWithSection(TextStyle? muted) => [
    SectionHeader(
      'Made with',
      action: TextButton(onPressed: _addMaterial, child: const Text('+ Add')),
    ),
    if (_usages.isEmpty)
      Text(
        'The stickers, paper and tools you used. Materials are taken from your stock.',
        style: muted,
      ),
    for (final draft in _usages)
      UsageDraftRow(
        key: ObjectKey(draft),
        draft: draft,
        maxQuantity: draft.part == null ? 1 : available(draft.part!, _usages, draft),
        onChanged: () => setState(() {}),
        onRemove: () => setState(() => _usages.remove(draft)),
      ),
  ];

  List<Widget> _partsSection(TextStyle? muted) => [
    SectionHeader(
      'Designs',
      action: TextButton(
        onPressed: () => setState(() => _parts.add(_PartDraft())),
        child: const Text('+ Add design'),
      ),
    ),
    Text(
      _parts.isEmpty
          ? 'Does one ${_unit.text.trim().isEmpty ? 'unit' : _unit.text.trim()} hold different '
                'designs (a cat, two dogs…)? Add them to track each one.'
          : 'How many of each design one ${_unit.text.trim().isEmpty ? 'unit' : _unit.text.trim()} holds.',
      style: muted,
    ),
    for (final (index, part) in _parts.indexed)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                key: Key('part-$index'),
                controller: part.name,
                decoration: const InputDecoration(labelText: 'Design', hintText: 'Cat'),
                textCapitalization: TextCapitalization.sentences,
                validator: (v) => (v ?? '').trim().isEmpty ? 'Name it' : null,
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 56,
              child: TextFormField(
                controller: part.perUnit,
                decoration: const InputDecoration(labelText: 'Each'),
                keyboardType: TextInputType.number,
                validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? '≥ 1' : null,
              ),
            ),
            IconButton(
              tooltip: 'Remove design',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => _parts.removeAt(index).dispose()),
            ),
          ],
        ),
      ),
  ];
}
