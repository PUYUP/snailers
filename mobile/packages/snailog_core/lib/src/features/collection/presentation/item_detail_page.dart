import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../live/application/live_providers.dart';
import '../../live/presentation/made_live.dart';
import '../../../ui/snail.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';
import 'purchase_fields.dart';
import '../../../ui/responsive.dart';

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
          if (item.value?.liveSessionId case final session?) {
            ref.invalidate(liveSessionProvider(session));
          }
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
    final wanted = item.status == StatusEnum.wanted;

    return ListView(
      padding: readable(context, const EdgeInsets.fromLTRB(24, 12, 24, 64)),
      children: [
        _Photos(item: item),
        const SizedBox(height: 28),
        Text(
          [
            item.kind.label,
            if (item.status != StatusEnum.active) item.status.label,
            if (item.archived) 'Archived',
          ].join(' · '),
          style: theme.textTheme.labelSmall?.copyWith(fontSize: 15),
        ),
        const SizedBox(height: 4),
        Text(item.name, style: theme.textTheme.headlineMedium),
        if (item.description.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(item.description, style: theme.textTheme.bodyLarge),
        ],
        if (item.tags.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(item.tags.map((t) => '#$t').join('  '), style: muted),
        ],
        if (item.shareUrl case final url?) _ShareRow(visibility: item.visibility, url: url),
        if (wanted) ...[
          const SizedBox(height: 32),
          PrimaryButton(
            label: 'I bought it',
            onPressed: () => _sheet(context, _PurchaseSheet(item: item)),
          ),
          const SizedBox(height: 8),
          Text(
            'Record the purchase and it moves from your wishlist to your stock.',
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
        if (item.kind == KindEnum.consumable && !wanted) _Stock(item: item),
        if (item.kind == KindEnum.durable) ...[
          const SectionHeader('Use'),
          Text(
            item.timesUsed == 1 ? 'Used once' : 'Used ${item.timesUsed} times',
            style: theme.textTheme.titleMedium,
          ),
        ],
        if (item.liveSessionId case final session?) MadeLive(sessionId: session),
        if (isCreation) _Materials(item: item),
        if (!wanted) _UsedIn(item: item),
        if (!isCreation && !wanted) _Purchases(item: item),
      ],
    );
  }
}

/// "Public · Copy link" under the title of a shared item.
class _ShareRow extends StatelessWidget {
  const _ShareRow({required this.visibility, required this.url});

  final VisibilityEnum visibility;
  final String url;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        children: [
          Icon(Icons.link, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              visibility.label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Link copied')));
            },
            child: const Text('Copy link'),
          ),
        ],
      ),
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
    final file = await pickItemPhoto(context);
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    await runAction(
      context,
      () => ref.read(collectionActionsProvider).addPhoto(widget.item.id, file),
    );
    if (mounted) setState(() => _uploading = false);
  }

  Future<void> _edit(Photo photo, int index) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PhotoSheet(itemId: widget.item.id, photo: photo, isCover: index == 0),
    );
    if (mounted) setState(() => _page = 0);
  }

  /// Wider than in a grid: here there's room for the whole photo.
  static double _ratio(Photo photo) => photo.aspectRatio.toDouble().clamp(2 / 3, 16 / 9);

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
            ItemThumb(photoUrl: null, kind: widget.item.kind, iconSize: 48),
            Align(alignment: Alignment.bottomCenter, child: addButton),
          ],
        ),
      );
    }
    final caption = photos[_page.clamp(0, photos.length - 1)].caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The page takes the shape of the photo it shows.
        TweenAnimationBuilder<double>(
          tween: Tween(end: _ratio(photos[_page.clamp(0, photos.length - 1)])),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          builder: (context, ratio, pages) => AspectRatio(aspectRatio: ratio, child: pages),
          child: PageView.builder(
            itemCount: photos.length,
            clipBehavior: Clip.none,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) => Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: AspectRatio(
                  aspectRatio: _ratio(photos[index]),
                  child: GestureDetector(
                    onTap: () => _edit(photos[index], index),
                    child: ItemThumb(photoUrl: photos[index].image, kind: widget.item.kind),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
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
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            addButton,
          ],
        ),
      ],
    );
  }
}

/// Caption, "make cover", remove.
class _PhotoSheet extends ConsumerStatefulWidget {
  const _PhotoSheet({required this.itemId, required this.photo, required this.isCover});

  final String itemId;
  final Photo photo;
  final bool isCover;

  @override
  ConsumerState<_PhotoSheet> createState() => _PhotoSheetState();
}

class _PhotoSheetState extends ConsumerState<_PhotoSheet> {
  late final _caption = TextEditingController(text: widget.photo.caption);
  bool _busy = false;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function(CollectionActions actions) action) async {
    setState(() => _busy = true);
    final ok = await runAction(context, () => action(ref.read(collectionActionsProvider)));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  Future<void> _remove() async {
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
    if (confirmed == true && mounted) {
      await _do((actions) => actions.removePhoto(widget.itemId, widget.photo.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetBody(
      title: 'Photo',
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: AspectRatio(
              aspectRatio: printRatio(widget.photo.aspectRatio.toDouble()),
              child: ItemThumb(photoUrl: widget.photo.thumbnail, kind: KindEnum.creation),
            ),
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _caption,
          decoration: const InputDecoration(labelText: 'Caption'),
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 32),
        PrimaryButton(
          label: 'Save caption',
          busy: _busy,
          onPressed: () => _do(
            (actions) => actions.updatePhoto(
              widget.itemId,
              widget.photo.id,
              PatchedPhotoUpdateRequest(caption: _caption.text.trim()),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (!widget.isCover)
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _do(
                    (actions) => actions.updatePhoto(
                      widget.itemId,
                      widget.photo.id,
                      const PatchedPhotoUpdateRequest(position: 0),
                    ),
                  ),
            child: const Text('Make it the cover'),
          ),
        TextButton(
          onPressed: _busy ? null : _remove,
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: const Text('Remove photo'),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------------------- stock ----

class _Stock extends ConsumerWidget {
  const _Stock({required this.item});

  final ItemDetail item;

  int get _remaining => item.parts.fold(0, (sum, part) => sum + part.quantity);

  /// Everything the purchases brought in, counted like [_remaining].
  int get _bought =>
      item.lots.fold(0, (sum, lot) => sum + lot.units) *
      item.parts.fold(0, (sum, part) => sum + part.perUnit);

  /// "5 of 8 rolls left"; just "5 left" when corrections make the total meaningless.
  String _left() {
    final single = item.parts.length == 1 && item.parts.first.isDefault;
    if (_bought == 0 || _remaining > _bought) return '$_remaining left';
    final total = single && item.unit.isNotEmpty ? quantityLabel(_bought, item.unit) : '$_bought';
    return '$_remaining of $total left';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final single = item.parts.length == 1 && item.parts.first.isDefault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          _left(),
          action: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () => _sheet(context, _DesignSheet(item: item)),
                child: const Text('+ Design'),
              ),
              TextButton(
                onPressed: () => _sheet(context, _AdjustSheet(item: item)),
                child: const Text('Correct'),
              ),
            ],
          ),
        ),
        if (_bought case final bought when bought > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: StockMeter(used: 1 - _remaining / bought),
          ),
        if (!single)
          for (final part in item.parts)
            InkWell(
              onTap: () => _sheet(context, _DesignSheet(item: item, part: part)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(part.name, style: theme.textTheme.bodyLarge)),
                    if (part.perUnit > 1)
                      Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: Text(
                          '${part.perUnit} per ${item.unit.isEmpty ? 'unit' : item.unit}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    Text('${part.quantity}', style: theme.textTheme.titleMedium),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

Future<void> _sheet(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => sheet);

/// Add a design (when [part] is null) or rename one.
class _DesignSheet extends ConsumerStatefulWidget {
  const _DesignSheet({required this.item, this.part});

  final ItemDetail item;
  final ItemPart? part;

  @override
  ConsumerState<_DesignSheet> createState() => _DesignSheetState();
}

class _DesignSheetState extends ConsumerState<_DesignSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.part?.name);
  final _perUnit = TextEditingController(text: '1');
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _perUnit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final actions = ref.read(collectionActionsProvider);
    final part = widget.part;
    final ok = await runAction(
      context,
      () => part == null
          ? actions.addPart(
              widget.item.id,
              PartCreateRequest(name: _name.text.trim(), perUnit: int.tryParse(_perUnit.text) ?? 1),
            )
          : actions.renamePart(widget.item.id, part.id, _name.text.trim()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final adding = widget.part == null;
    final theme = Theme.of(context);
    final unit = widget.item.unit.isEmpty ? 'unit' : widget.item.unit;
    final bought = widget.item.lots.fold(0, (sum, lot) => sum + lot.units);
    return Form(
      key: _formKey,
      child: SheetBody(
        title: adding ? 'Add a design' : 'Rename design',
        children: [
          if (adding) ...[
            Text(
              bought == 0
                  ? 'Track one design on each $unit separately, like a cat on a sticker sheet.'
                  : 'The $bought ${quantityLabel(bought, unit).split(' ').last} you bought '
                        'already carry it, so they are added to stock.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
          ],
          TextFormField(
            key: const Key('design-name'),
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Design', hintText: 'Cat'),
            textCapitalization: TextCapitalization.sentences,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Name it' : null,
          ),
          if (adding) ...[
            const SizedBox(height: 20),
            TextFormField(
              controller: _perUnit,
              decoration: InputDecoration(labelText: 'How many on each $unit'),
              keyboardType: TextInputType.number,
              validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? 'At least 1' : null,
            ),
          ],
          const SizedBox(height: 32),
          PrimaryButton(label: adding ? 'Add design' : 'Rename', busy: _busy, onPressed: _save),
        ],
      ),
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
              reason: _lost && _delta < 0
                  ? AdjustmentReasonEnum.lost
                  : AdjustmentReasonEnum.adjusted,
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
    return SheetBody(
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
    final provider = materialsProvider(item.id);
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
          value: ref.watch(provider),
          onRetry: () => ref.invalidate(provider),
          builder: (page) => _UsageList(
            page: page,
            empty: 'Nothing yet. Add the stickers, pens and paper you used.',
            other: (usage) => usage.material,
            onMore: () => ref.read(provider.notifier).loadMore(),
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
    final provider = usedInProvider(item.id);
    final usages = ref.watch(provider);
    // Creations rarely go into other creations: only show the section when they did.
    if (item.kind == KindEnum.creation && (usages.value?.items.isEmpty ?? true)) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Used in'),
        AsyncSection(
          value: usages,
          onRetry: () => ref.invalidate(provider),
          builder: (page) => _UsageList(
            page: page,
            empty: 'Not used in any creation yet.',
            other: (usage) => usage.creation,
            onMore: () => ref.read(provider.notifier).loadMore(),
          ),
        ),
      ],
    );
  }
}

class _UsageList extends ConsumerWidget {
  const _UsageList({
    required this.page,
    required this.empty,
    required this.other,
    required this.onMore,
  });

  final Paged<Usage> page;
  final String empty;
  final ItemRef Function(Usage usage) other;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (page.items.isEmpty) return _Muted(empty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final usage in page.items)
          _UsageRow(usage: usage, other: other(usage), onUndo: () => _undo(context, ref, usage)),
        if (page.hasMore)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: page.loadingMore ? null : onMore,
              child: Text(page.loadingMore ? 'Loading…' : 'Show more'),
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
          'Bought',
          action: TextButton(
            onPressed: () => _sheet(context, _PurchaseSheet(item: item)),
            child: const Text('+ Add purchase'),
          ),
        ),
        if (item.lots.isEmpty) const _Muted('No purchases recorded.'),
        for (final lot in item.lots.reversed)
          InkWell(
            onTap: () => _sheet(context, _PurchaseSheet(item: item, lot: lot)),
            child: Padding(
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
          ),
      ],
    );
  }
}

/// Record a purchase, or edit one ([lot]): its units can't change, only the details.
class _PurchaseSheet extends ConsumerStatefulWidget {
  const _PurchaseSheet({required this.item, this.lot});

  final ItemDetail item;
  final Lot? lot;

  @override
  ConsumerState<_PurchaseSheet> createState() => _PurchaseSheetState();
}

class _PurchaseSheetState extends ConsumerState<_PurchaseSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _draft = switch (widget.lot) {
    final lot? => PurchaseDraft.of(lot),
    null => PurchaseDraft(),
  };
  bool _busy = false;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final actions = ref.read(collectionActionsProvider);
    final lot = widget.lot;
    final ok = await runAction(
      context,
      () => lot == null
          ? actions.addLot(widget.item.id, _draft.toRequest())
          : actions.updateLot(widget.item.id, lot.id, _draft.toPatch()),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final lot = widget.lot;
    final theme = Theme.of(context);
    return Form(
      key: _formKey,
      child: SheetBody(
        title: lot == null ? 'Add purchase' : 'Edit purchase',
        children: [
          if (lot != null) ...[
            Text(
              '${quantityLabel(lot.units, widget.item.unit).replaceAll(' left', '')} bought. '
              'To change how many, correct the stock instead.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
          ],
          PurchaseFields(draft: _draft, kind: widget.item.kind, unit: widget.item.unit),
          const SizedBox(height: 32),
          PrimaryButton(
            label: lot == null ? 'Save purchase' : 'Save changes',
            busy: _busy,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------------------- helpers ----

class SheetBody extends StatelessWidget {
  const SheetBody({required this.title, required this.children, super.key});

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
