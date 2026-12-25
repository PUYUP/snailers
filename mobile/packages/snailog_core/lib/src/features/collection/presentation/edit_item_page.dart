import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/responsive.dart';
import '../../../ui/washi.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'edit_creation_materials.dart';
import 'item_detail_page.dart' show UsedInSection;
import 'item_photos.dart';
import 'labels.dart';
import 'paper_fields.dart';
import 'savable_page.dart';

/// Where an item is changed: a page of a scrapbook, written on directly. Photos and a
/// creation's materials are saved as they change; words (captions too), sharing and the
/// switches wait for Save.
class EditItemPage extends ConsumerStatefulWidget {
  const EditItemPage({required this.item, super.key});

  final ItemDetail item;

  @override
  ConsumerState<EditItemPage> createState() => _EditItemPageState();
}

class _EditItemPageState extends ConsumerState<EditItemPage> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _notes = TextEditingController(text: widget.item.description);
  late List<String> _tags = widget.item.tags;
  late VisibilityEnum _visibility = widget.item.visibility;
  late bool _sensitive = widget.item.sensitive;
  late bool _archived = widget.item.archived;
  late final _unit = TextEditingController(text: widget.item.unit);
  late StatusEnum _status = widget.item.status;
  final _captions = CaptionDrafts();
  bool _busy = false;

  bool get _creation => widget.item.kind == KindEnum.creation;

  bool _nameChanged(ItemDetail item) => _name.text.trim() != item.name;
  bool _notesChanged(ItemDetail item) => _notes.text.trim() != item.description.trim();
  bool _unitChanged(ItemDetail item) => _unit.text.trim() != item.unit;
  bool _tagsChanged(ItemDetail item) => !setEquals(_tags.toSet(), item.tags.toSet());

  int get _detailChanges => [
    _nameChanged(widget.item),
    _notesChanged(widget.item),
    _unitChanged(widget.item),
    _tagsChanged(widget.item),
    _status != widget.item.status,
    _visibility != widget.item.visibility,
    _sensitive != widget.item.sensitive,
    _archived != widget.item.archived,
  ].where((changed) => changed).length;

  int get _changes => _detailChanges + _captions.changed(widget.item).length;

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
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _unit.dispose();
    _captions.dispose();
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
  });

  Future<void> _save() async {
    if (_busy) return;
    final item = widget.item;
    final messenger = ScaffoldMessenger.of(context);
    if (_name.text.trim().isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Give it a name')));
      return;
    }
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
          ),
        );
      }
      // Until the new version is here, the page would still count changes.
      await ref.read(itemProvider(item.id).future);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) messenger.showSnackBar(const SnackBar(content: Text('Saved')));
  }

  Future<void> _refresh() async {
    final id = widget.item.id;
    ref
      ..invalidate(usedInProvider(id))
      ..invalidate(materialsProvider(id))
      ..invalidate(itemProvider(id));
    await ref.read(itemProvider(id).future);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.item;
    return SavablePage(
      appBar: _bar(context),
      edits: Listenable.merge([_name, _notes, _unit, _captions]),
      changes: () => _changes,
      busy: _busy,
      onSave: _save,
      onDiscard: _discard,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: readable(context, const EdgeInsets.fromLTRB(20, 26, 20, saveBarRoom)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ItemPhotos(item: item, captions: _captions),
              const SizedBox(height: 44),
              _words(),
              const SizedBox(height: 44),
              if (_creation) ...[
                MadeWith(creationId: item.id),
                UsedInSection(item: item),
              ] else if (item.status != StatusEnum.wanted)
                _condition(theme),
              const SizedBox(height: 48),
              _sharing(theme),
              const SizedBox(height: 20),
              if (_creation)
                _toggle(
                  theme,
                  icon: Icons.visibility_off_outlined,
                  title: 'Sensitive content',
                  body: 'Blurred in the feed until tapped.',
                  value: _sensitive,
                  onChanged: (value) => setState(() => _sensitive = value),
                ),
              _toggle(
                theme,
                icon: Icons.inventory_2_outlined,
                title: 'Archived',
                body: 'Hidden from the collection; its history is kept.',
                value: _archived,
                onChanged: (value) => setState(() => _archived = value),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _bar(BuildContext context) {
    final round = IconButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      fixedSize: const Size.square(44),
    );
    final canPop = ModalRoute.canPopOf(context) ?? false;
    return AppBar(
      toolbarHeight: 64,
      leadingWidth: 72,
      titleSpacing: canPop ? 4 : 20,
      leading: canPop
          ? Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Center(child: BackButton(style: round)),
            )
          : null,
      title: Text('Edit ${widget.item.kind.label.toLowerCase()}'),
      actions: [
        IconButton(
          tooltip: 'History',
          style: round,
          icon: const Icon(Icons.history),
          onPressed: () => context.push(Routes.itemHistory(widget.item.id)),
        ),
        const SizedBox(width: 16),
      ],
    );
  }

  Widget _words() => TapedSheet(
    tape: const Color(0xFFA08BE0),
    pattern: WashiPattern.dots,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NameField(controller: _name),
        const SizedBox(height: 18),
        NotesField(
          controller: _notes,
          hint: _creation ? 'What is it, and how did it go?' : 'What is it good for?',
        ),
        const SizedBox(height: 18),
        if (widget.item.kind == KindEnum.consumable) ...[
          PaperField(
            fieldKey: const Key('unit'),
            label: 'Counted in',
            hint: 'sheet, roll, pack',
            controller: _unit,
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
        Text('How is it doing?', style: theme.textTheme.titleLarge?.copyWith(fontSize: 20)),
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
        Text('Only items in use can be added to creations.', style: theme.textTheme.bodySmall),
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
          Text('Who can see it', style: theme.textTheme.titleLarge?.copyWith(fontSize: 20)),
          const SizedBox(height: 14),
          VisibilityPicker(
            value: _visibility,
            onChanged: (value) => setState(() => _visibility = value),
            action: url == null
                ? null
                : TextButton.icon(
                    onPressed: () => _copy(url),
                    style: TextButton.styleFrom(
                      backgroundColor: AppTheme.peach,
                      foregroundColor: AppTheme.ink,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      minimumSize: const Size(0, 44),
                      shape: const StadiumBorder(),
                      textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Copy link'),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(String url) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: url));
    messenger.showSnackBar(const SnackBar(content: Text('Link copied')));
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
