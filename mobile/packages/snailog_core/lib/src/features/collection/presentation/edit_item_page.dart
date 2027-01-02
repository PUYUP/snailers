import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/in_parts.dart';
import '../../../ui/limits.dart';
import '../../../ui/list_end.dart';
import '../../../ui/snail_trail.dart';
import '../../../ui/surely.dart';
import '../../../ui/unfinished.dart';
import '../../../ui/washi.dart';
import '../../canvas/canvas_page.dart' show RemindButton, paperRenamed;
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'edit_creation_materials.dart';
import 'item_detail_page.dart' show UsedInSection, showDesignSheet;
import 'item_photos.dart';
import 'item_steps.dart';
import 'labels.dart';
import 'paper_fields.dart';
import 'receipts.dart';
import 'savable_page.dart';
import 'time_taken.dart';
import '../../../ui/packs/pack.dart';
import '../../packs/pack_picker.dart';
import '../../packs/pack_views.dart';
import '../../../i18n/tr.dart';

/// Where an item is changed, in the steps it was added in. Photos, purchases, designs and a creation's materials are
/// saved as they change; words (captions too), sharing and the
/// switches wait for Save.
class EditItemPage extends ConsumerStatefulWidget {
  const EditItemPage({required this.item, this.usageId, super.key});

  final ItemDetail item;

  /// Opens at the material or tool of this use.
  final String? usageId;

  @override
  ConsumerState<EditItemPage> createState() => _EditItemPageState();
}

class _EditItemPageState extends ConsumerState<EditItemPage> with KeepsUnfinished<EditItemPage> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _notes = TextEditingController(text: widget.item.description);
  late List<String> _tags = widget.item.tags;
  late VisibilityEnum _visibility = widget.item.visibility;
  late bool _sensitive = widget.item.sensitive;
  late bool _archived = widget.item.archived;
  late int _minutes = widget.item.minutesSpent;
  late WashiPack _pack = WashiPack.of(widget.item.pack);
  late final _unit = TextEditingController(text: widget.item.unit);
  late StatusEnum _status = widget.item.status;
  final _captions = CaptionDrafts();
  bool _busy = false;

  final _scroll = ScrollController();
  late bool _pointing = widget.usageId != null && _creation;
  late int _at = _pointing ? _steps.indexOf(ItemStep.materials) : 0;
  bool _forward = true;
  bool _nameMissing = false;

  /// Something still on the wishlist has no purchases.
  List<ItemStep> get _steps => [
    ItemStep.basics,
    if (_creation)
      ItemStep.materials
    else if (widget.item.status != StatusEnum.wanted)
      ItemStep.purchase,
    ItemStep.photos,
    if (_creation) ItemStep.dress,
    ItemStep.sharing,
  ];

  void _goTo(int step) {
    if (step == _at) return;
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _forward = step > _at;
      _pointing = false;
      _at = step;
    });
  }

  bool get _creation => widget.item.kind == KindEnum.creation;

  bool _nameChanged(ItemDetail item) => _name.text.trim() != item.name;
  bool _notesChanged(ItemDetail item) => _notes.text.trim() != item.description.trim();
  bool _unitChanged(ItemDetail item) => _unit.text.trim() != item.unit;
  bool _tagsChanged(ItemDetail item) => !setEquals(_tags.toSet(), item.tags.toSet());

  bool _packChanged(ItemDetail item) => _pack != WashiPack.of(item.pack);

  int get _detailChanges => [
    _nameChanged(widget.item),
    _notesChanged(widget.item),
    _unitChanged(widget.item),
    _tagsChanged(widget.item),
    _status != widget.item.status,
    _visibility != widget.item.visibility,
    _sensitive != widget.item.sensitive,
    _archived != widget.item.archived,
    _minutes != widget.item.minutesSpent,
    _packChanged(widget.item),
  ].where((changed) => changed).length;

  int get _changes => _detailChanges + _captions.changed(widget.item).length;

  @override
  String get form =>
      _creation ? Routes.manageItem(widget.item.id) : Routes.editItem(widget.item.id);

  /// Only what was changed: the rest is read from the server again.
  @override
  Map<String, Object?>? get filledIn {
    if (_changes == 0) return null;
    final item = widget.item;
    return {
      'step': _at,
      if (_nameChanged(item)) 'name': _name.text,
      if (_notesChanged(item)) 'notes': _notes.text,
      if (_unitChanged(item)) 'unit': _unit.text,
      if (_tagsChanged(item)) 'tags': _tags,
      if (_status != item.status) 'status': _status.toJson(),
      if (_visibility != item.visibility) 'visibility': _visibility.toJson(),
      if (_sensitive != item.sensitive) 'sensitive': _sensitive,
      if (_archived != item.archived) 'archived': _archived,
      if (_minutes != item.minutesSpent) 'minutes': _minutes,
      if (_packChanged(item)) 'pack': _pack.id,
      'captions': _captions.changed(item),
    };
  }

  @override
  bool fillIn(Map<String, Object?> filled) {
    if (filled['name'] case final String name) _name.text = name;
    if (filled['notes'] case final String notes) _notes.text = notes;
    if (filled['unit'] case final String unit) _unit.text = unit;
    if (filled['tags'] case final List<Object?> tags) _tags = tags.cast<String>().toList();
    if (filled['status'] case final String status) _status = StatusEnum.fromJson(status);
    if (filled['visibility'] case final String who) _visibility = VisibilityEnum.fromJson(who);
    if (filled['sensitive'] case final bool sensitive) _sensitive = sensitive;
    if (filled['archived'] case final bool archived) _archived = archived;
    if (filled['minutes'] case final int minutes) _minutes = minutes;
    if (filled['pack'] case final String pack) _pack = WashiPack.of(pack);
    if (filled['captions'] case final Map<String, Object?> captions) {
      for (final MapEntry(key: photo, value: text) in captions.entries) {
        _captions.write(photo, '$text');
      }
    }
    if (filled['step'] case final int step when !_pointing) {
      _at = step.clamp(0, _steps.length - 1);
    }
    return false; // the bar with Save says it
  }

  /// Read again (a photo added, a save): what isn't being changed here follows.
  @override
  void didUpdateWidget(EditItemPage old) {
    super.didUpdateWidget(old);
    final (before, now) = (old.item, widget.item);
    if (identical(before, now)) return;
    if (!_nameChanged(before)) _name.text = now.name;
    if (!_notesChanged(before)) _notes.text = now.description;
    if (!_unitChanged(before)) _unit.text = now.unit;
    if (!_tagsChanged(before)) _tags = now.tags;
    if (_status == before.status) _status = now.status;
    if (_visibility == before.visibility) _visibility = now.visibility;
    if (_sensitive == before.sensitive) _sensitive = now.sensitive;
    if (_archived == before.archived) _archived = now.archived;
    if (_minutes == before.minutesSpent) _minutes = now.minutesSpent;
    if (!_packChanged(before)) _pack = WashiPack.of(now.pack);
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _unit.dispose();
    _captions.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _discard() => setState(() {
    final item = widget.item;
    _name.text = item.name;
    _notes.text = item.description;
    _unit.text = item.unit;
    _status = item.status;
    _captions.discard();
    _tags = item.tags;
    _visibility = item.visibility;
    _sensitive = item.sensitive;
    _archived = item.archived;
    _minutes = item.minutesSpent;
    _pack = WashiPack.of(item.pack);
  });

  /// Whether it's meant that way when others see it from now on, or no longer do.
  Future<bool> _sureOfSight() async {
    final before = widget.item.visibility;
    if (_visibility == before) return true;
    if (_visibility == VisibilityEnum.public) {
      return surely(
        context,
        title: tr('Show it to everyone?'),
        action: tr('Make it public'),
        points: [
          (Icons.public_rounded, tr('Everyone sees it right away.')),
          (Icons.lock_outline_rounded, tr('Private materials stay hidden.')),
        ],
      );
    }
    if (_visibility != VisibilityEnum.private) return true;
    return surely(
      context,
      title: tr('Make it private?'),
      action: tr('Make it private'),
      points: [
        (Icons.public_off_rounded, tr('Others no longer see it.')),
        (Icons.favorite_outline_rounded, tr('Its likes and comments stay for when it’s back.')),
      ],
    );
  }

  Future<void> _save() async {
    if (_busy) return;
    final item = widget.item;
    final messenger = ScaffoldMessenger.of(context);
    if (_name.text.trim().isEmpty) {
      _goTo(0);
      return setState(() => _nameMissing = true);
    }
    if (!canWear(ref, _pack, had: WashiPack.of(item.pack))) {
      // What was changed is still here when they're back.
      if (!await offerPack(context, ref, _pack) || !mounted) return;
    }
    if (!await _sureOfSight() || !mounted) return;
    FocusScope.of(context).unfocus();
    // A hashtag still being typed joins the others as its field loses focus.
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    setState(() => _busy = true);
    final actions = ref.read(collectionActionsProvider);
    final details = _detailChanges > 0;
    final ok = await runAction(context, () async {
      await _captions.save(actions, item);
      if (details) {
        await actions.updateItem(
          item.id,
          PatchedItemUpdateRequest(
            name: _nameChanged(item) ? _name.text.trim() : null,
            description: _notesChanged(item) ? _notes.text.trim() : null,
            unit: _unitChanged(item) ? _unit.text.trim() : null,
            tags: _tagsChanged(item) ? _tags : null,
            status: _status == item.status ? null : _status,
            visibility: _visibility == item.visibility ? null : _visibility,
            sensitive: _sensitive == item.sensitive ? null : _sensitive,
            archived: _archived == item.archived ? null : _archived,
            minutesSpent: _minutes == item.minutesSpent ? null : _minutes,
            pack: _packChanged(item) ? _pack.id : null,
          ),
        );
        if (_creation && _nameChanged(item)) unawaited(paperRenamed(item.id, _name.text));
      }
      // Until the new version is here, the page would still count changes.
      await ref.read(itemProvider(item.id).future);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) forgetIt();
    if (ok) messenger.showSnackBar(SnackBar(content: Text(tr('Saved'))));
  }

  Future<void> _refresh() async {
    final id = widget.item.id;
    ref
      ..invalidate(usedInProvider(id))
      ..invalidate(materialsProvider(id))
      ..invalidate(itemProvider(id));
    await runAction(context, () => ref.read(itemProvider(id).future));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SavablePage(
      appBar: itemBar(
        context,
        title: tr('Edit {toLowerCase}', {'toLowerCase': small(widget.item.kind.label)}),
        actions: [
          (
            tip: tr('History'),
            // The clock that goes back is for what comes back.
            icon: _creation ? Icons.receipt_long_outlined : Icons.history,
            onTap: () => context.push(Routes.itemHistory(widget.item.id)),
          ),
        ],
        trailing: _creation
            ? RemindButton(
                item: widget.item.id,
                name: widget.item.name,
                day: widget.item.publishedAt ?? widget.item.createdAt,
              )
            : null,
      ),
      edits: Listenable.merge([_name, _notes, _unit, _captions]),
      changes: () => _changes,
      busy: _busy,
      onSave: _save,
      onDiscard: _discard,
      child: RefreshIndicator(onRefresh: _refresh, child: _stepped(theme)),
    );
  }

  /// The same steps it was added in, in any order.
  Widget _stepped(ThemeData theme) {
    final item = widget.item;
    final step = _steps[_at];
    final note = _creation ? _madeOf() : stockNote(item, _status);
    return StepBody(
      steps: _steps,
      current: _at,
      forward: _forward,
      anyOrder: true,
      onGoTo: _goTo,
      onNext: _at == _steps.length - 1 ? null : () => _goTo(_at + 1),
      controller: _scroll,
      bottom: saveBarRoom,
      label: ListenableBuilder(
        listenable: _name,
        builder: (_, _) => step == ItemStep.dress
            ? _dressed()
            : HangingLabel(
                kind: item.kind,
                string: _steps.length.isEven ? SnailTrail.underLine : 0,
                name: _name.text.trim(),
                photo: coverOf(item),
                tags: _tags,
                note: note,
                stamp: _visibility,
                kick: Object.hash(_at, _status, _tags.length, item.photos.length, item.lots.length),
                photoLabel: tr('Photos'),
                onPhoto: () => _goTo(_steps.indexOf(ItemStep.photos)),
              ),
      ),
      children: switch (step) {
        ItemStep.basics => [
          _words(),
          if (_creation) ...[
            const SizedBox(height: 40),
            TimeTaken(
              minutes: _minutes,
              measured: item.liveMinutes,
              onChanged: (minutes) => setState(() => _minutes = minutes),
            ),
          ],
          if (item.kind == KindEnum.consumable) ...[const SizedBox(height: 40), _designs(theme)],
          if (!_creation && item.status != StatusEnum.wanted) ...[
            const SizedBox(height: 40),
            _condition(theme),
          ],
          const SizedBox(height: 20),
          _archivedToggle(theme),
        ],
        ItemStep.dress => [
          PackPicker(value: _pack, onChanged: (pack) => setState(() => _pack = pack)),
        ],
        ItemStep.photos => [ItemPhotos(item: item, captions: _captions)],
        ItemStep.materials => [
          MadeWith(creationId: item.id, usageId: _pointing ? widget.usageId : null),
          UsedInSection(item: item),
        ],
        ItemStep.sharing => [
          _sharing(theme),
          if (_creation) ...[
            const SizedBox(height: 20),
            _toggle(
              theme,
              icon: Icons.visibility_off_outlined,
              title: tr('Sensitive content'),
              body: tr('Blurred in the feed until tapped.'),
              value: _sensitive,
              onChanged: (value) => setState(() => _sensitive = value),
            ),
          ],
        ],
        _ => [Receipts(item: item)],
      },
    );
  }

  Widget _dressed() => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: SizedBox(
      height: 260,
      child: PackPreview(
        pack: _pack,
        caption: _name.text.trim(),
        photo: switch (widget.item.photos.firstOrNull) {
          null => null,
          final photo => ItemThumb(photoUrl: photo.image, kind: widget.item.kind, radius: 0),
        },
      ),
    ),
  );

  /// "3 materials, 1 tool", once all of them are here to be counted.
  String _madeOf() {
    final provider = materialsProvider(widget.item.id);
    final page = ref.watch(provider).value;
    if (page == null) return '';
    if (page.hasMore) {
      nearEnd(page, page.items.length, () => ref.read(provider.notifier).loadMore());
      return '';
    }
    final kept = UsedMaterial.group(page.items).where((used) => !used.takenBack);
    final tools = kept.where((used) => used.ref.kind == KindEnum.durable).length;
    return [
      for (final (count, one) in [(kept.length - tools, 'material'), (tools, 'tool')])
        if (count > 0) counted(count, one, '${one}s'),
    ].join(', ');
  }

  static const _dots = [AppTheme.butter, AppTheme.lilac, AppTheme.rose, AppTheme.sage];

  /// Designs are saved as they're added or renamed: they carry stock.
  Widget _designs(ThemeData theme) {
    final item = widget.item;
    final named = [
      for (final part in item.parts)
        if (!part.isDefault) part,
    ];
    return TapedSheet(
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.stripes,
      tapeAt: Alignment.topRight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Designs'), style: theme.textTheme.titleLarge?.copyWith(fontSize: 20)),
          const SizedBox(height: 4),
          Text(
            named.isEmpty
                ? tr(
                    'Does one hold different designs, like a cat and two dogs? Add them to track each one.',
                  )
                : tr('Tap one to rename it.'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          InParts(
            count: named.length,
            builder: (_, shown) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, part) in named.take(shown).indexed) _design(theme, part, index),
              ],
            ),
          ),
          const SizedBox(height: 8),
          DashedButton(
            radius: 14,
            onTap: () => showDesignSheet(context, item),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [Icon(Icons.add_rounded), SizedBox(width: 6), Text(tr('Add design'))],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _design(ThemeData theme, ItemPart part, int index) => InkWell(
    onTap: () => showDesignSheet(context, widget.item, part),
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _dots[index % _dots.length].of(context),
              shape: BoxShape.circle,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${index + 1}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppTheme.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(part.name, style: theme.textTheme.titleMedium)),
          const SizedBox(width: 12),
          Text(
            tr('{quantity} left', {'quantity': part.quantity}),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );

  Widget _archivedToggle(ThemeData theme) => _toggle(
    theme,
    icon: Icons.inventory_2_outlined,
    title: tr('Archived'),
    body: tr('Hidden from the collection; its history is kept.'),
    value: _archived,
    onChanged: (value) => setState(() => _archived = value),
  );

  Widget _words() => TapedSheet(
    tape: const Color(0xFFA08BE0),
    pattern: WashiPattern.dots,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: _name,
          builder: (_, _) => NameField(
            controller: _name,
            error: _nameMissing && _name.text.trim().isEmpty ? tr('Give it a name') : null,
          ),
        ),
        const SizedBox(height: 18),
        NotesField(
          controller: _notes,
          hint: _creation ? tr('What is it, and how did it go?') : tr('What is it good for?'),
        ),
        const SizedBox(height: 18),
        if (widget.item.kind == KindEnum.consumable) ...[
          PaperField(
            fieldKey: const Key('unit'),
            label: tr('Counted in'),
            hint: tr('sheet, roll, pack'),
            controller: _unit,
            maxLength: Limits.unit,
          ),
          const SizedBox(height: 20),
        ],
        TagStickers(tags: _tags, onChanged: (tags) => setState(() => _tags = tags)),
      ],
    ),
  );

  /// How a material or tool is doing.
  Widget _condition(ThemeData theme) => TapedSheet(
    tape: const Color(0xFF6FAFB8),
    pattern: WashiPattern.stripes,
    padding: const EdgeInsets.fromLTRB(16, 28, 16, 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('How is it doing?'), style: theme.textTheme.titleLarge?.copyWith(fontSize: 20)),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final (index, (status, icon)) in const [
              (StatusEnum.active, Icons.auto_awesome_outlined),
              (StatusEnum.usedUp, Icons.hourglass_empty_rounded),
              (StatusEnum.broken, Icons.heart_broken_outlined),
              (StatusEnum.lost, Icons.search_off_rounded),
            ].indexed) ...[
              if (index > 0) const SizedBox(width: 8),
              Expanded(
                child: ChoiceTile(
                  label: status.label,
                  icon: icon,
                  chosen: status == _status,
                  onTap: () => setState(() => _status = status),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Text(tr('Only items in use can be added to creations.'), style: theme.textTheme.bodySmall),
      ],
    ),
  );

  Widget _sharing(ThemeData theme) {
    // The link belongs to what's saved, not to what's only been picked.
    final url = _visibility == widget.item.visibility ? widget.item.shareUrl : null;
    return TapedSheet(
      tape: const Color(0xFF8DB36B),
      pattern: WashiPattern.gingham,
      tapeAt: Alignment.topRight,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          VisibilityPicker(
            value: _visibility,
            onChanged: (value) => setState(() => _visibility = value),
            action: url == null
                ? null
                : TextButton.icon(
                    onPressed: () => _copy(url),
                    style: TextButton.styleFrom(
                      backgroundColor: AppTheme.peach.of(context),
                      foregroundColor: AppTheme.ink,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      minimumSize: const Size(0, 44),
                      shape: const StadiumBorder(),
                      textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: Text(tr('Copy link')),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: url));
    messenger.showSnackBar(SnackBar(content: Text(tr('Link copied'))));
  }

  Widget _toggle(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String body,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => SwitchListTile(
    value: value,
    onChanged: onChanged,
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    secondary: Icon(icon, color: theme.colorScheme.primary),
    title: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontSize: 16)),
    subtitle: Text(body, style: theme.textTheme.bodySmall),
  );
}
