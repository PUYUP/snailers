import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'add_item_page.dart';
import 'collection_widgets.dart';
import 'edit_item_page.dart';
import 'labels.dart';
import 'material_picker.dart';
import 'paper_fields.dart';
import '../../../ui/responsive.dart';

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
    if (id == null) {
      return kind == KindEnum.creation
          ? _CreationForm(module: module)
          : AddItemPage(kind: kind!, module: module, wishlist: wishlist);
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

class _CreationForm extends ConsumerStatefulWidget {
  const _CreationForm({required this.module});

  final ModuleEnum module;

  @override
  ConsumerState<_CreationForm> createState() => _CreationFormState();
}

class _CreationFormState extends ConsumerState<_CreationForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _tags = TextEditingController();
  VisibilityEnum _visibility = VisibilityEnum.private;
  bool _sensitive = false;
  final _usages = <UsageDraft>[];
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _description, _tags]) {
      c.dispose();
    }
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
    String? createdId;
    await runAction(context, () async {
      final item = await ref
          .read(collectionActionsProvider)
          .createItem(
            ItemCreateRequest(
              module: widget.module,
              kind: KindEnum.creation,
              name: _name.text.trim(),
              description: _description.text.trim(),
              tags: parseTags(_tags.text),
              visibility: _visibility,
              sensitive: _sensitive,
              materials: _usages.isEmpty ? null : [for (final draft in _usages) draft.toRequest()],
            ),
          );
      createdId = item.id;
    });
    if (!mounted) return;
    setState(() => _busy = false);
    // It still needs its photos.
    if (createdId case final id?) context.pushReplacement(Routes.manageItem(id));
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('New creation')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 48)),
          children: [
            Text(KindEnum.creation.explanation, style: muted),
            const SizedBox(height: 24),
            TextFormField(
              key: const Key('name'),
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'Tuesday night journal',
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
            ..._madeWithSection(muted),
            const SectionHeader('Sharing'),
            VisibilityPicker(
              value: _visibility,
              onChanged: (value) => setState(() => _visibility = value),
            ),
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
            const SizedBox(height: 40),
            PrimaryButton(label: 'Add', busy: _busy, onPressed: _save),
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
}
