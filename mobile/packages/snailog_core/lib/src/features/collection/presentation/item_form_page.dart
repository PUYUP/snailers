import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/snail.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'item_detail_page.dart' show ItemDetailPage;
import 'labels.dart';
import 'material_picker.dart';
import 'purchase_fields.dart';
import '../../../ui/responsive.dart';

/// "#Washi, cat" -> ["washi", "cat"]
List<String> parseTags(String text) => {
  for (final word in text.split(RegExp(r'[\s,]+')))
    if (word.replaceAll('#', '').trim().toLowerCase() case final tag when tag.isNotEmpty) tag,
}.toList();

/// Add a material, a tool or a creation ([kind]), or edit an item ([itemId]).
class ItemFormPage extends ConsumerWidget {
  /// [wishlist]: something not owned yet (no purchase until it's bought).
  /// [module]: the hobby it's added to.
  const ItemFormPage.create({
    required KindEnum this.kind,
    this.module = ModuleEnum.journaling,
    this.wishlist = false,
    super.key,
  }) : itemId = null;

  const ItemFormPage.edit({required String this.itemId, super.key})
    : kind = null,
      module = ModuleEnum.journaling,
      wishlist = false;

  final String? itemId;
  final KindEnum? kind;
  final ModuleEnum module;
  final bool wishlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = itemId;
    if (id == null) return _ItemForm(kind: kind!, module: module, wishlist: wishlist);
    final item = ref.watch(itemProvider(id));
    // A creation is edited on its own page, in one go.
    if (item.value?.kind == KindEnum.creation) return ItemDetailPage(itemId: id);
    return switch (item) {
      AsyncData(:final value) => _ItemForm(existing: value, kind: value.kind, module: value.module),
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
  const _ItemForm({required this.kind, required this.module, this.existing, this.wishlist = false});

  final KindEnum kind;
  final ModuleEnum module;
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
  final _parts = <_PartDraft>[];
  final _purchase = PurchaseDraft();
  final _usages = <UsageDraft>[];
  bool _busy = false;

  // A new material or tool is a step-by-step flow: basics, purchase (skippable), photos,
  // sharing, so no one page is crowded.
  static const _steps = ['Basics', 'Purchase', 'Photos', 'Sharing'];
  int _step = 0;

  /// Which way the last step change went, so the page slides the right way.
  bool _forward = true;
  bool _withPurchase = true;
  final _photos = <({XFile file, Uint8List bytes})>[];

  bool get _editing => widget.existing != null;
  bool get _wishlist => widget.wishlist || widget.existing?.status == StatusEnum.wanted;

  /// A new material or tool keeps to the essentials (no unit, intro or reason) and goes
  /// step by step.
  bool get _stepped =>
      !_editing && !widget.wishlist && (_kind == KindEnum.consumable || _kind == KindEnum.durable);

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
        .push<Item>(MaterialPageRoute(builder: (_) => PickMaterialPage(module: widget.module)));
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
            sensitive: _kind == KindEnum.creation ? _sensitive : null,
          ),
        );
      } else {
        final item = await actions.createItem(
          ItemCreateRequest(
            module: widget.module,
            kind: _kind,
            status: widget.wishlist ? StatusEnum.wanted : null,
            name: name,
            description: description,
            unit: unit,
            tags: tags,
            visibility: _visibility,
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
                  (_stepped && !_withPurchase) ||
                  (_purchase.isEmpty && _kind == KindEnum.durable)
              ? null
              : _purchase.toRequest(),
        );
        createdId = item.id;
      }
    });
    if (!mounted) return;
    if (!ok) return setState(() => _busy = false);
    // The item exists now: a failed upload is reported, and the photo can be added again there.
    if (createdId case final id? when _photos.isNotEmpty) {
      await runAction(context, () async {
        for (final photo in _photos) {
          await actions.addPhoto(id, photo.file);
        }
      });
      if (!mounted) return;
    }
    setState(() => _busy = false);
    if (createdId case final id?) {
      // A new creation still needs its photos and materials.
      context.pushReplacement(
        widget.kind == KindEnum.creation ? Routes.manageItem(id) : Routes.item(id),
      );
    } else {
      context.pop();
    }
  }

  List<Widget> _sharingSection(TextStyle? muted, {bool header = true}) => [
    if (header) const SectionHeader('Sharing'),
    RadioGroup<VisibilityEnum>(
      groupValue: _visibility,
      onChanged: (value) => setState(() => _visibility = value ?? _visibility),
      child: Column(
        children: [
          for (final visibility in [
            VisibilityEnum.private,
            VisibilityEnum.unlisted,
            VisibilityEnum.public,
          ])
            RadioListTile<VisibilityEnum>(
              value: visibility,
              contentPadding: EdgeInsets.zero,
              title: Text(visibility.label),
              subtitle: Text(visibility.explanation, style: muted),
            ),
        ],
      ),
    ),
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
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final consumable = _kind == KindEnum.consumable;
    if (_stepped) return _stepByStep(theme, muted);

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
          padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 48)),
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

  void _next({bool purchase = true}) {
    final checks = _step == 0 || (_step == 1 && purchase);
    if (checks && !(_formKey.currentState?.validate() ?? false)) return;
    if (_step == 1) _withPurchase = purchase;
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = true;
      _step++;
    });
  }

  Future<void> _addPhoto() async {
    final file = await pickItemPhoto(context);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _photos.add((file: file, bytes: bytes)));
  }

  void _back() => setState(() {
    _forward = false;
    _step--;
  });

  /// The step's page slides in from the side it comes from, fading as it goes.
  Widget _slide(Widget child, Animation<double> animation) {
    final incoming = child.key == ValueKey(_step);
    final from = (incoming == _forward) ? 1.0 : -1.0;
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: Offset(0.15 * from, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
        child: child,
      ),
    );
  }

  Widget _stepByStep(ThemeData theme, TextStyle? muted) {
    final last = _step == _steps.length - 1;
    return PopScope(
      canPop: _step == 0 && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && _step > 0) _back();
      },
      child: Scaffold(
        appBar: AppBar(title: Text('New ${_kind.label.toLowerCase()}')),
        body: Column(
          children: [
            StepProgress(steps: _steps, current: _step),
            Expanded(
              child: Form(
                key: _formKey,
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 280),
                  transitionBuilder: _slide,
                  child: ListView(
                    key: ValueKey(_step),
                    padding: readable(context, const EdgeInsets.fromLTRB(24, 24, 24, 32)),
                    children: [
                      Text(switch (_step) {
                        0 => 'What is it?',
                        1 => 'Where is it from?',
                        2 => 'Add photos',
                        _ => 'Who can see it?',
                      }, style: theme.textTheme.headlineMedium),
                      const SizedBox(height: 6),
                      Text(switch (_step) {
                        0 => 'So you can find it again later.',
                        1 when _kind == KindEnum.durable =>
                          'Optional: when you got it, for how much and where. '
                              'Skip it and record a purchase later.',
                        1 =>
                          'Optional: how many you got, for how much and where. '
                              'Skip it and record a purchase later.',
                        2 => 'Optional. Tall, square or wide: photos keep their shape.',
                        _ => 'You can change this any time.',
                      }, style: muted),
                      const SizedBox(height: 24),
                      ...switch (_step) {
                        0 => _basicFields(muted),
                        1 => [PurchaseFields(draft: _purchase, kind: _kind, showReason: false)],
                        2 => _photosStep(theme),
                        _ => _sharingSection(muted, header: false),
                      },
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 16)),
            child: Row(
              children: [
                if (_step > 0)
                  TextButton(onPressed: _busy ? null : _back, child: const Text('Back')),
                if (_step == 1)
                  TextButton(onPressed: () => _next(purchase: false), child: const Text('Skip')),
                const SizedBox(width: 8),
                Expanded(
                  child: PrimaryButton(
                    label: last ? 'Add' : 'Next',
                    busy: _busy,
                    onPressed: last ? _save : _next,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _basicFields(TextStyle? muted) => [
    TextFormField(
      key: const Key('name'),
      controller: _name,
      decoration: InputDecoration(
        labelText: 'Name',
        hintText: _kind == KindEnum.durable
            ? 'Black gel pen 0.5'
            : 'Sticker sheet “Cats & Friends”',
      ),
      textCapitalization: TextCapitalization.sentences,
      validator: (v) => (v ?? '').trim().isEmpty ? 'Give it a name' : null,
    ),
    const SizedBox(height: 20),
    TextFormField(
      controller: _description,
      decoration: const InputDecoration(labelText: 'Notes (optional)'),
      textCapitalization: TextCapitalization.sentences,
      maxLines: null,
    ),
    const SizedBox(height: 20),
    TextFormField(
      key: const Key('tags'),
      controller: _tags,
      decoration: const InputDecoration(labelText: 'Hashtags', hintText: '#washi #cat'),
      autocorrect: false,
    ),
    // Only materials come in designs (a sheet of several stickers); a tool is one thing.
    if (_kind == KindEnum.consumable) ..._partsSection(muted),
  ];

  List<Widget> _photosStep(ThemeData theme) {
    final colors = theme.colorScheme;
    return [
      Wrap(
        spacing: 16,
        runSpacing: 20,
        children: [
          for (final (index, photo) in _photos.indexed)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(photo.bytes, height: index == 0 ? 150 : 110),
                    ),
                    Positioned(
                      top: -10,
                      right: -10,
                      child: IconButton.filled(
                        tooltip: 'Remove photo',
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _photos.removeAt(index)),
                      ),
                    ),
                  ],
                ),
                if (index == 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('Cover photo', style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
        ],
      ),
      const SizedBox(height: 24),
      InkWell(
        key: const Key('add-photo'),
        borderRadius: BorderRadius.circular(14),
        onTap: _busy ? null : _addPhoto,
        child: Ink(
          height: 108,
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.all(color: colors.outlineVariant, width: 2),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add, size: 28),
              const SizedBox(height: 4),
              Text('Add a photo', style: theme.textTheme.titleMedium),
            ],
          ),
        ),
      ),
    ];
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
