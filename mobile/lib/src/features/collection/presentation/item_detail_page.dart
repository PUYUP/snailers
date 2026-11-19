import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';
import 'purchase_fields.dart';

class ItemDetailPage extends ConsumerWidget {
  const ItemDetailPage({required this.itemId, super.key});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(itemProvider(itemId));
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (item.value != null) ...[
            IconButton(
              tooltip: 'History',
              icon: const Icon(Icons.history),
              onPressed: () => context.push(Routes.itemHistory(itemId)),
            ),
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push(Routes.editItem(itemId)),
            ),
          ],
          const SizedBox(width: 12),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(usedInProvider(itemId))
            ..invalidate(materialsProvider(itemId))
            ..invalidate(itemProvider(itemId));
          await ref.read(itemProvider(itemId).future);
        },
        child: AsyncSection(
          value: item,
          onRetry: () => ref.invalidate(itemProvider(itemId)),
          builder: (item) => _ItemBody(item: item),
        ),
      ),
    );
  }
}

class _ItemBody extends ConsumerWidget {
  const _ItemBody({required this.item});

  final ItemDetail item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final isCreation = item.kind == KindEnum.creation;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 64),
      children: [
        _Photos(item: item),
        const SizedBox(height: 28),
        Text(
          [
            item.kind.label,
            if (item.status != StatusEnum.active) item.status.label,
            if (item.archived) 'Archived',
          ].join(' · ').toUpperCase(),
          style: theme.textTheme.labelSmall,
        ),
        const SizedBox(height: 10),
        Text(item.name, style: theme.textTheme.headlineMedium),
        if (item.description.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(item.description, style: theme.textTheme.bodyLarge),
        ],
        if (item.tags.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(item.tags.map((t) => '#$t').join('  '), style: muted),
        ],
        if (item.kind == KindEnum.consumable) _Stock(item: item),
        if (item.kind == KindEnum.durable) ...[
          const SectionHeader('Use'),
          Text(
            item.timesUsed == 1 ? 'Used once' : 'Used ${item.timesUsed} times',
            style: theme.textTheme.titleMedium,
          ),
        ],
        if (isCreation) _Materials(item: item),
        _UsedIn(item: item),
        if (!isCreation) _Purchases(item: item),
      ],
    );
  }
}

// ---------------------------------------------------------------------------- photos ----

class _Photos extends ConsumerStatefulWidget {
  const _Photos({required this.item});

  final ItemDetail item;

  @override
  ConsumerState<_Photos> createState() => _PhotosState();
}

class _PhotosState extends ConsumerState<_Photos> {
  int _page = 0;
  bool _uploading = false;

  Future<void> _add() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from library'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (source == null) return;
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2400, imageQuality: 85);
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    await runAction(
      context,
      () => ref.read(collectionActionsProvider).addPhoto(widget.item.id, file),
    );
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _remove(Photo photo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this photo?'),
        content: const Text('Its removal is noted in the history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await runAction(
      context,
      () => ref.read(collectionActionsProvider).removePhoto(widget.item.id, photo.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.item.photos;
    final colors = Theme.of(context).colorScheme;
    final addButton = TextButton.icon(
      onPressed: _uploading ? null : _add,
      icon: _uploading
          ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.4))
          : const Icon(Icons.add_a_photo_outlined, size: 18),
      label: Text(_uploading ? 'Uploading…' : 'Add photo'),
    );

    if (photos.isEmpty) {
      return AspectRatio(
        aspectRatio: 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ItemThumb(photoUrl: null, kind: widget.item.kind, iconSize: 40),
            Align(alignment: Alignment.bottomCenter, child: addButton),
          ],
        ),
      );
    }
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: PageView.builder(
            itemCount: photos.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: GestureDetector(
                onLongPress: () => _remove(photos[index]),
                child: ItemThumb(photoUrl: photos[index].image, kind: widget.item.kind),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < photos.length; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _page ? colors.onSurface : colors.outline,
                ),
              ),
            const Spacer(),
            addButton,
          ],
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------------------- stock ----

class _Stock extends ConsumerWidget {
  const _Stock({required this.item});

  final ItemDetail item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final single = item.parts.length == 1 && item.parts.first.isDefault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'In stock',
          action: TextButton(onPressed: () => _adjust(context, ref), child: const Text('Correct')),
        ),
        for (final part in item.parts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    single
                        ? (item.unit.isEmpty ? 'Units' : quantityLabel(2, item.unit).substring(2))
                        : part.name,
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
                Text(
                  '${part.quantity}',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w300,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _adjust(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AdjustSheet(item: item),
    );
  }
}

class _AdjustSheet extends ConsumerStatefulWidget {
  const _AdjustSheet({required this.item});

  final ItemDetail item;

  @override
  ConsumerState<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends ConsumerState<_AdjustSheet> {
  late ItemPart _part = widget.item.parts.first;
  int _delta = -1;
  bool _lost = true;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => ref
          .read(collectionActionsProvider)
          .adjustStock(
            widget.item.id,
            AdjustmentRequest(
              part: _part.id,
              delta: _delta,
              reason: _lost && _delta < 0 ? ReasonEnum.lost : ReasonEnum.adjusted,
              note: _note.text.trim(),
            ),
          ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _SheetBody(
      title: 'Correct stock',
      children: [
        if (widget.item.parts.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final part in widget.item.parts)
                ChoiceChip(
                  label: Text(part.name),
                  selected: part.id == _part.id,
                  onSelected: (_) => setState(() => _part = part),
                ),
            ],
          ),
          const SizedBox(height: 24),
        ],
        _Stepper(
          value: _delta,
          min: -_part.quantity,
          max: 9999,
          signed: true,
          onChanged: (value) => setState(() => _delta = value == 0 ? (_delta > 0 ? -1 : 1) : value),
        ),
        const SizedBox(height: 8),
        Text(
          'Now ${_part.quantity}, after ${_part.quantity + _delta}',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (_delta < 0) ...[
          const SizedBox(height: 16),
          SwitchListTile(
            value: _lost,
            onChanged: (value) => setState(() => _lost = value),
            title: const Text('Lost or damaged'),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 32),
        PrimaryButton(label: 'Save', busy: _busy, onPressed: _save),
      ],
    );
  }
}

// ------------------------------------------------------------------------- materials ----

class _Materials extends ConsumerWidget {
  const _Materials({required this.item});

  final ItemDetail item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usages = ref.watch(materialsProvider(item.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Made with',
          action: TextButton(
            onPressed: () => context.push(Routes.useMaterial(item.id)),
            child: const Text('+ Add material'),
          ),
        ),
        AsyncSection(
          value: usages,
          onRetry: () => ref.invalidate(materialsProvider(item.id)),
          builder: (usages) => usages.isEmpty
              ? _Muted('Nothing yet. Add the stickers, pens and paper you used.')
              : Column(
                  children: [
                    for (final usage in usages)
                      _UsageRow(
                        usage: usage,
                        other: usage.material,
                        onUndo: () => _undo(context, ref, usage),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _UsedIn extends ConsumerWidget {
  const _UsedIn({required this.item});

  final ItemDetail item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usages = ref.watch(usedInProvider(item.id));
    final list = usages.value ?? const <Usage>[];
    // Creations rarely go into other creations: only show the section when they did.
    if (item.kind == KindEnum.creation && list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Used in'),
        AsyncSection(
          value: usages,
          onRetry: () => ref.invalidate(usedInProvider(item.id)),
          builder: (usages) => usages.isEmpty
              ? _Muted('Not used in any creation yet.')
              : Column(
                  children: [
                    for (final usage in usages)
                      _UsageRow(
                        usage: usage,
                        other: usage.creation,
                        onUndo: () => _undo(context, ref, usage),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

Future<void> _undo(BuildContext context, WidgetRef ref, Usage usage) async {
  // null = cancelled; otherwise the (possibly empty) reason.
  final note = await showDialog<String>(
    context: context,
    builder: (_) => _UndoDialog(usage: usage),
  );
  if (note == null || !context.mounted) return;
  await runAction(
    context,
    () => ref.read(collectionActionsProvider).reverseUsage(usage, note: note.isEmpty ? null : note),
  );
}

/// Owns its text controller, so it lives until the dialog has fully animated away.
class _UndoDialog extends StatefulWidget {
  const _UndoDialog({required this.usage});

  final Usage usage;

  @override
  State<_UndoDialog> createState() => _UndoDialogState();
}

class _UndoDialogState extends State<_UndoDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final usage = widget.usage;
    return AlertDialog(
      title: const Text('Take it back?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            usage.quantity == null
                ? '“${usage.material.name}” will no longer count as used in “${usage.creation.name}”.'
                : '${usageAmount(usage)} of “${usage.material.name}” goes back into stock. '
                      'The original use stays in the history.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Why (optional)', hintText: 'Peeled off'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, _note.text.trim()),
          child: const Text('Take back'),
        ),
      ],
    );
  }
}

class _UsageRow extends StatelessWidget {
  const _UsageRow({required this.usage, required this.other, required this.onUndo});

  final Usage usage;
  final ItemRef other;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final undone = usage.reversedAt != null;
    final amount = usageAmount(usage);
    final date = MaterialLocalizations.of(context).formatMediumDate(usage.occurredAt.toLocal());
    final style = TextStyle(
      decoration: undone ? TextDecoration.lineThrough : null,
      decorationColor: theme.colorScheme.outline,
    );
    return InkWell(
      onTap: () => context.push(Routes.item(other.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(other.name, style: theme.textTheme.bodyLarge?.merge(style)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (amount.isNotEmpty) amount,
                      date,
                      if (undone) 'taken back',
                      if (usage.note.isNotEmpty) usage.note,
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!undone)
              IconButton(
                tooltip: 'Take back',
                icon: const Icon(Icons.undo, size: 18),
                onPressed: onUndo,
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------- purchases ----

class _Purchases extends ConsumerWidget {
  const _Purchases({required this.item});

  final ItemDetail item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Purchases',
          action: TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => _PurchaseSheet(item: item),
            ),
            child: const Text('+ Add purchase'),
          ),
        ),
        if (item.lots.isEmpty) _Muted('No purchases recorded.'),
        for (final lot in item.lots.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(lotSummary(lot, item.unit), style: theme.textTheme.bodyLarge),
                const SizedBox(height: 2),
                Text(
                  [
                    if (lot.acquiredOn case final date?)
                      MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(date)),
                    if (lot.reason.isNotEmpty) '“${lot.reason}”',
                  ].join(' · '),
                  style: muted,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PurchaseSheet extends ConsumerStatefulWidget {
  const _PurchaseSheet({required this.item});

  final ItemDetail item;

  @override
  ConsumerState<_PurchaseSheet> createState() => _PurchaseSheetState();
}

class _PurchaseSheetState extends ConsumerState<_PurchaseSheet> {
  final _formKey = GlobalKey<FormState>();
  final _draft = PurchaseDraft();
  bool _busy = false;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final ok = await runAction(
      context,
      () => ref.read(collectionActionsProvider).addLot(widget.item.id, _draft.toRequest()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: _SheetBody(
        title: 'Add purchase',
        children: [
          PurchaseFields(draft: _draft, kind: widget.item.kind, unit: widget.item.unit),
          const SizedBox(height: 32),
          PrimaryButton(label: 'Save purchase', busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------------------- helpers ----

class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 24),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// − value + with large tabular digits.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.signed = false,
    super.key,
  });

  final int value;
  final int min;
  final int max;
  final bool signed;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton.outlined(
          tooltip: 'Less',
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 96,
          child: Text(
            signed && value > 0 ? '+$value' : '$value',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        IconButton.outlined(
          tooltip: 'More',
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// Exposed for the material picker, which uses the same control.
class QuantityStepper extends _Stepper {
  const QuantityStepper({
    required super.value,
    required super.max,
    required super.onChanged,
    super.key,
  }) : super(min: 1);
}
