import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/in_parts.dart';
import '../../../ui/list_end.dart';
import '../../../ui/snail.dart';
import '../../../ui/snail_trail.dart';
import '../../../ui/washi.dart';
import 'use_by_month.dart';
import '../application/collection_providers.dart';
import '../application/currency.dart';
import 'collection_widgets.dart';
import 'designs.dart';
import 'edit_item_page.dart';
import 'item_photos.dart';
import 'item_steps.dart';
import 'labels.dart';
import 'running_low.dart';
import 'paper_fields.dart';
import 'purchase_fields.dart';
import 'receipts.dart';
import 'savable_page.dart';
import '../../../i18n/tr.dart';
import '../../../ui/limits.dart';

/// Everything about an item of mine, to look at and change. A creation's readers, its
/// maker included, see `CreationPage`; this is where the maker changes it.
class ItemDetailPage extends ConsumerWidget {
  const ItemDetailPage({required this.itemId, this.usageId, super.key});

  final String itemId;

  /// Of a creation: the use of a material or tool to open it at.
  final String? usageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(itemProvider(itemId));
    if (item.value case final creation? when creation.kind == KindEnum.creation) {
      return EditItemPage(key: ValueKey(creation.id), item: creation, usageId: usageId);
    }
    if (item.value case final item?) return _ItemView(key: ValueKey(item.id), item: item);
    return Scaffold(
      appBar: AppBar(),
      body: AsyncSection(
        value: item,
        onRetry: () => ref.invalidate(itemProvider(itemId)),
        builder: (_) => const SizedBox.shrink(),
      ),
    );
  }
}

/// A material or a tool.
class _ItemView extends ConsumerStatefulWidget {
  const _ItemView({required this.item, super.key});

  final ItemDetail item;

  @override
  ConsumerState<_ItemView> createState() => _ItemViewState();
}

class _ItemViewState extends ConsumerState<_ItemView> {
  final _captions = CaptionDrafts();
  final _scroll = ScrollController();
  bool _busy = false;
  int _at = 0;
  bool _forward = true;

  void _goTo(int step) {
    if (step == _at) return;
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _forward = step > _at;
      _at = step;
    });
  }

  @override
  void dispose() {
    _captions.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final id = widget.item.id;
    ref
      ..invalidate(usedInProvider(id))
      ..invalidate(useByMonthProvider(id));
    await runAction(context, () => ref.refresh(itemProvider(id).future));
  }

  Future<void> _save() async {
    if (_busy) return;
    final item = widget.item;
    final messenger = ScaffoldMessenger.of(context);
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final ok = await runAction(context, () async {
      await _captions.save(ref.read(collectionActionsProvider), item);
      // Until the new version is here, the page would still count changes.
      await ref.read(itemProvider(item.id).future);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) messenger.showSnackBar(SnackBar(content: Text(tr('Saved'))));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final wanted = item.status == StatusEnum.wanted;
    final steps = [
      ItemStep.overview,
      if (!wanted) ...[ItemStep.usedIn, ItemStep.purchase],
      ItemStep.photos,
    ];
    // Once bought it has more steps than it had on the wishlist.
    final at = math.min(_at, steps.length - 1);
    final tool = item.kind == KindEnum.durable;
    return SavablePage(
      appBar: itemBar(
        context,
        title: item.kind.label,
        actions: [
          (
            tip: tr('History'),
            icon: Icons.history,
            onTap: () => context.push(Routes.itemHistory(item.id)),
          ),
          (
            tip: tr('Edit details'),
            icon: Icons.edit_outlined,
            onTap: () => context.push(Routes.editItem(item.id)),
          ),
        ],
      ),
      edits: _captions,
      changes: () => _captions.changed(item).length,
      busy: _busy,
      onSave: _save,
      onDiscard: _captions.discard,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: StepBody(
          steps: steps,
          current: at,
          forward: _forward,
          anyOrder: true,
          onGoTo: _goTo,
          onNext: at == steps.length - 1 ? null : () => _goTo(at + 1),
          controller: _scroll,
          bottom: saveBarRoom,
          label: HangingLabel(
            kind: item.kind,
            string: SnailTrail.underLine,
            name: item.name,
            photo: coverOf(item),
            tags: item.tags,
            note: stockNote(item, item.status),
            stamp: item.visibility,
            kick: Object.hash(at, item.status, item.photos.length, item.lots.length),
            photoLabel: tr('Photos'),
            onPhoto: () => _goTo(steps.indexOf(ItemStep.photos)),
          ),
          children: switch (steps[at]) {
            ItemStep.usedIn => [UsedInSection(item: item, titled: false)],
            ItemStep.purchase => [Receipts(item: item)],
            ItemStep.photos => [ItemPhotos(item: item, captions: _captions)],
            _ => _overview(context, wanted: wanted, tool: tool),
          },
        ),
      ),
    );
  }

  List<Widget> _overview(BuildContext context, {required bool wanted, required bool tool}) {
    final theme = Theme.of(context);
    final item = widget.item;
    return [
      if (wanted)
        TapedSheet(
          tape: const Color(0xFFF5B63F),
          pattern: WashiPattern.zigzag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Record the purchase and it moves from your wishlist to your stock.'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: tr('I bought it'),
                onPressed: () => _sheet(context, _PurchaseSheet(item: item)),
              ),
            ],
          ),
        )
      else if (tool)
        TapedSheet(
          tape: const Color(0xFF6FAFB8),
          pattern: WashiPattern.stripes,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${item.timesUsed}',
                style: theme.textTheme.displaySmall?.copyWith(
                  fontSize: 46,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.timesUsed == 1 ? tr('time used') : tr('times used'),
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
        )
      else
        _Stock(item: item),
      if (!wanted) ...[BuyAgain(item: item), UseByMonth(itemId: item.id)],
      if (item.description.isNotEmpty) ...[
        const SizedBox(height: 40),
        TapedSheet(
          tape: const Color(0xFFA08BE0),
          pattern: WashiPattern.dots,
          tapeAt: Alignment.topRight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PaperLabel(tr('Notes')),
              const SizedBox(height: 4),
              Text(item.description, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      ],
      if (item.shareUrl case final url?) ...[
        const SizedBox(height: 40),
        TapedSheet(
          tape: const Color(0xFF8DB36B),
          pattern: WashiPattern.gingham,
          child: _ShareRow(visibility: item.visibility, url: url),
        ),
      ],
    ];
  }
}

/// "Public", what that means, and its link.
class _ShareRow extends StatelessWidget {
  const _ShareRow({required this.visibility, required this.url});

  final VisibilityEnum visibility;
  final String url;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(visibility.label, style: theme.textTheme.titleMedium),
              Text(visibility.explanation, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _PeachButton(
          icon: Icons.copy_rounded,
          label: tr('Copy link'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Link copied'))));
          },
        ),
      ],
    );
  }
}

class _PeachButton extends StatelessWidget {
  const _PeachButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      backgroundColor: AppTheme.peach.of(context),
      foregroundColor: AppTheme.ink,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      minimumSize: const Size(0, 44),
      shape: const StadiumBorder(),
      textStyle: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    ),
    icon: Icon(icon, size: 17),
    label: Text(label),
  );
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
    if (_bought == 0 || _remaining > _bought) {
      return tr('{remaining} left', {'remaining': _remaining});
    }
    final total = single && item.unit.isNotEmpty ? quantityLabel(_bought, item.unit) : '$_bought';
    return tr('{remaining} of {total} left', {'remaining': _remaining, 'total': total});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final single = item.parts.length == 1 && item.parts.first.isDefault;
    const dots = [AppTheme.butter, AppTheme.lilac, AppTheme.rose, AppTheme.sage];
    return TapedSheet(
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.stripes,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _left(),
            style: theme.textTheme.titleLarge?.copyWith(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          if (_bought case final bought when bought > 0) StockMeter(used: 1 - _remaining / bought),
          const SizedBox(height: 8),
          if (!single)
            InParts(
              count: item.parts.length,
              builder: (context, shown) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, part) in item.parts.take(shown).indexed)
                    _design(context, part, dots[index % dots.length].of(context)),
                ],
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _PeachButton(
                icon: Icons.add_rounded,
                label: tr('Add design'),
                onPressed: () => _sheet(context, _DesignSheet(item: item)),
              ),
              _PeachButton(
                icon: Icons.tune_rounded,
                label: tr('Correct'),
                onPressed: () => _sheet(context, _AdjustSheet(item: item)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _design(BuildContext context, ItemPart part, Color color) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => _sheet(context, _DesignSheet(item: item, part: part)),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(part.name, style: theme.textTheme.titleMedium),
                  if (part.perUnit > 1)
                    Text(
                      tr('{perUnit} per {x}', {
                        'perUnit': part.perUnit,
                        'x': item.unit.isEmpty ? tr('unit') : item.unit,
                      }),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              constraints: const BoxConstraints(minWidth: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
              child: Text(
                '${part.quantity}',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: AppTheme.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _sheet(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => sheet);

/// Adds a design, or renames [part].
Future<void> showDesignSheet(BuildContext context, ItemDetail item, [ItemPart? part]) =>
    _sheet(context, _DesignSheet(item: item, part: part));

/// Records a purchase, or changes [lot].
Future<void> showPurchaseSheet(BuildContext context, ItemDetail item, [Lot? lot]) =>
    _sheet(context, _PurchaseSheet(item: item, lot: lot));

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
    final unit = widget.item.unit.isEmpty ? tr('unit') : widget.item.unit;
    final bought = widget.item.lots.fold(0, (sum, lot) => sum + lot.units);
    return Form(
      key: _formKey,
      child: SheetBody(
        title: adding ? tr('Add a design') : tr('Rename design'),
        children: [
          if (adding) ...[
            Text(
              bought == 0
                  ? tr(
                      'Track one design on each {unit} separately, like a cat on a sticker sheet.',
                      {'unit': unit},
                    )
                  : tr(
                      'The {bought} {last} you bought already carry it, so they are added to stock.',
                      {'bought': bought, 'last': unitWord(bought, unit)},
                    ),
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
            inputFormatters: atMost(Limits.design),
            decoration: InputDecoration(labelText: tr('Design'), hintText: tr('Cat')),
            textCapitalization: TextCapitalization.sentences,
            validator: (v) => (v ?? '').trim().isEmpty ? tr('Name it') : null,
          ),
          if (adding) ...[
            const SizedBox(height: 20),
            TextFormField(
              controller: _perUnit,
              decoration: InputDecoration(labelText: tr('How many on each {unit}', {'unit': unit})),
              keyboardType: TextInputType.number,
              validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? tr('At least 1') : null,
            ),
          ],
          const SizedBox(height: 32),
          PrimaryButton(
            label: adding ? tr('Add design') : tr('Rename'),
            busy: _busy,
            onPressed: _save,
          ),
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
  late int _delta = _start;
  bool _lost = true;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// One less; of what's gone there can only be more.
  int get _start => _part.quantity > 0 ? -1 : 1;

  Future<void> _save() async {
    if (_busy) return;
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
      title: tr('Correct stock'),
      children: [
        if (widget.item.parts.length > 1) ...[
          DesignChips(
            designs: widget.item.parts,
            chosen: _part.id,
            anyStock: true,
            onChosen: (part) => setState(() {
              _part = part;
              if (_part.quantity + _delta < 0) _delta = _start;
            }),
          ),
          const SizedBox(height: 24),
        ],
        _Stepper(
          value: _delta,
          min: _part.quantity > 0 ? -_part.quantity : 1,
          max: 9999,
          signed: true,
          onChanged: (value) => setState(() => _delta = value == 0 ? (_delta > 0 ? -1 : 1) : value),
        ),
        const SizedBox(height: 8),
        Text(
          tr('Now {quantity}, after {x}', {
            'quantity': _part.quantity,
            'x': _part.quantity + _delta,
          }),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (_delta < 0) ...[
          const SizedBox(height: 16),
          SwitchListTile(
            value: _lost,
            onChanged: (value) => setState(() => _lost = value),
            title: Text(tr('Lost or damaged')),
          ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _note,
          maxLines: null,
          inputFormatters: atMost(Limits.text),
          decoration: InputDecoration(labelText: tr('Note (optional)')),
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: 32),
        PrimaryButton(label: tr('Save'), busy: _busy, onPressed: _save),
      ],
    );
  }
}

// --------------------------------------------------------------------------- used in ----

/// The creations an item went into.
class UsedInSection extends ConsumerWidget {
  const UsedInSection({required this.item, this.titled = true, super.key});

  final ItemDetail item;

  /// Under its own heading, or on a page about nothing else.
  final bool titled;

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
        if (titled) SectionHeader(tr('Used in')),
        AsyncSection(
          value: usages,
          onRetry: () => ref.invalidate(provider),
          builder: (page) => _UsageList(
            page: page,
            empty: tr('Not used in any creation yet.'),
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
        for (final (index, usage) in page.items.indexed)
          _UsageCard(
            usage: usage,
            other: other(usage),
            tilt: index.isEven ? -0.04 : 0.04,
            onUndo: () => _undo(context, ref, usage),
          ),
        if (page.failed)
          ListEnd(page: page, onMore: onMore)
        else if (page.hasMore)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: page.loadingMore ? null : onMore,
              child: Text(page.loadingMore ? tr('Loading…') : tr('Show more')),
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
      title: Text(tr('Take it back?')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            usage.quantity == null
                ? tr('“{name}” will no longer count as used in “{name2}”.', {
                    'name': usage.material.name,
                    'name2': usage.creation.name,
                  })
                : tr(
                    '{usageAmount} of “{name}” goes back into stock. The original use stays in the history.',
                    {'usageAmount': usageAmount(usage), 'name': usage.material.name},
                  ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            inputFormatters: atMost(Limits.text),
            decoration: InputDecoration(
              labelText: tr('Why (optional)'),
              hintText: tr('Peeled off'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        TextButton(
          onPressed: () => Navigator.pop(context, _note.text.trim()),
          child: Text(tr('Take back')),
        ),
      ],
    );
  }
}

class _UsageCard extends StatelessWidget {
  const _UsageCard({
    required this.usage,
    required this.other,
    required this.tilt,
    required this.onUndo,
  });

  final Usage usage;
  final ItemRef other;
  final double tilt;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final undone = usage.reversedAt != null;
    final amount = usageAmount(usage);
    final date = MaterialLocalizations.of(context).formatMediumDate(usage.occurredAt.toLocal());
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: paperShadow),
        child: Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push(Routes.item(other.id, usage: usage.id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
              child: Row(
                children: [
                  Transform.rotate(
                    angle: tilt,
                    child: SizedBox.square(
                      dimension: 66,
                      child: ItemThumb(photoUrl: other.thumbnail, kind: other.kind, iconSize: 26),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          other.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: undone ? colors.onSurfaceVariant : null,
                            decoration: undone ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (amount.isNotEmpty) amount,
                            date,
                            if (undone) tr('taken back'),
                            if (usage.note.isNotEmpty) usage.note,
                          ].join(' · '),
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (!undone)
                    IconButton(
                      tooltip: tr('Take back'),
                      icon: const Icon(Icons.undo_rounded, size: 20),
                      onPressed: onUndo,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------- purchases ----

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
    null => PurchaseDraft(currency: ref.read(currencyProvider)),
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
    if (ok && lot == null) ref.read(currencyProvider.notifier).paidWith(_draft.currency.text);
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
        title: lot == null ? tr('Add purchase') : tr('Edit purchase'),
        children: [
          if (lot != null) ...[
            Text(
              tr('{unitsLabel} bought. To change how many, correct the stock instead.', {
                'unitsLabel': unitsLabel(lot.units, widget.item.unit),
              }),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
          ],
          PurchaseFields(draft: _draft, kind: widget.item.kind, unit: widget.item.unit),
          const SizedBox(height: 32),
          PrimaryButton(
            label: lot == null ? tr('Save purchase') : tr('Save changes'),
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
          tooltip: tr('Less'),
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
          tooltip: tr('More options'),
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
