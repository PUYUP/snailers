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
import '../../../ui/snail.dart';
import '../../../ui/washi.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'edit_creation_materials.dart';
import 'edit_creation_photos.dart';
import 'item_detail_page.dart' show UsedInSection;
import 'item_form_page.dart' show parseTags;
import 'labels.dart';

/// Where a maker changes a creation: a page of a scrapbook, written on directly. Photos
/// and materials are saved as they change; words (captions too), sharing and the switches
/// wait for Save.
class EditCreationPage extends ConsumerStatefulWidget {
  const EditCreationPage({required this.item, super.key});

  final ItemDetail item;

  @override
  ConsumerState<EditCreationPage> createState() => _EditCreationPageState();
}

class _EditCreationPageState extends ConsumerState<EditCreationPage> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _notes = TextEditingController(text: widget.item.description);
  late List<String> _tags = widget.item.tags;
  late VisibilityEnum _visibility = widget.item.visibility;
  late bool _sensitive = widget.item.sensitive;
  late bool _archived = widget.item.archived;
  final _captions = ValueNotifier<Map<String, String>>(const {});
  bool _busy = false;

  /// Photos with another caption than the saved one.
  Map<String, String> _newCaptions(ItemDetail item) => {
    for (final photo in item.photos)
      if (_captions.value[photo.id]?.trim() case final caption? when caption != photo.caption)
        photo.id: caption,
  };

  bool _nameChanged(ItemDetail item) => _name.text.trim() != item.name;
  bool _notesChanged(ItemDetail item) => _notes.text.trim() != item.description.trim();
  bool _tagsChanged(ItemDetail item) => !setEquals(_tags.toSet(), item.tags.toSet());

  int get _detailChanges => [
    _nameChanged(widget.item),
    _notesChanged(widget.item),
    _tagsChanged(widget.item),
    _visibility != widget.item.visibility,
    _sensitive != widget.item.sensitive,
    _archived != widget.item.archived,
  ].where((changed) => changed).length;

  int get _changes => _detailChanges + _newCaptions(widget.item).length;

  /// Read again (a photo added, a save): what isn't being changed here follows.
  @override
  void didUpdateWidget(EditCreationPage old) {
    super.didUpdateWidget(old);
    final (before, now) = (old.item, widget.item);
    if (identical(before, now)) return;
    if (!_nameChanged(before)) _name.text = now.name;
    if (!_notesChanged(before)) _notes.text = now.description;
    if (!_tagsChanged(before)) _tags = now.tags;
    if (_visibility == before.visibility) _visibility = now.visibility;
    if (_sensitive == before.sensitive) _sensitive = now.sensitive;
    if (_archived == before.archived) _archived = now.archived;
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    _captions.dispose();
    super.dispose();
  }

  void _discard() => setState(() {
    final item = widget.item;
    _name.text = item.name;
    _notes.text = item.description;
    _captions.value = const {};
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
    setState(() => _busy = true);
    final actions = ref.read(collectionActionsProvider);
    final captions = _newCaptions(item);
    final details = _detailChanges > 0;
    final ok = await runAction(context, () async {
      for (final MapEntry(key: photo, value: caption) in captions.entries) {
        await actions.updatePhoto(item.id, photo, PatchedPhotoUpdateRequest(caption: caption));
      }
      if (details) {
        await actions.updateItem(
          item.id,
          PatchedItemUpdateRequest(
            name: _nameChanged(item) ? _name.text.trim() : null,
            description: _notesChanged(item) ? _notes.text.trim() : null,
            tags: _tagsChanged(item) ? _tags : null,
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

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('Your changes on this page will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    _discard();
    // Popping is allowed once the page has rebuilt without changes.
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) unawaited(Navigator.of(context).maybePop());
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
    // Typing only rebuilds what counts the changes.
    return ListenableBuilder(
      listenable: Listenable.merge([_name, _notes, _captions]),
      builder: (context, page) {
        final changes = _changes;
        return PopScope(
          canPop: changes == 0,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && !_busy) unawaited(_confirmLeave());
          },
          child: Scaffold(
            appBar: _bar(context),
            body: Stack(
              children: [
                page!,
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: SafeArea(
                    top: false,
                    child: ReadableWidth(
                      child: _SaveBar(
                        changes: changes,
                        busy: _busy,
                        onSave: _save,
                        onDiscard: _discard,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
      child: CustomPaint(
        painter: const PaperPrintPainter(PaperPrint.dots),
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: readable(context, const EdgeInsets.fromLTRB(20, 26, 20, 150)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CreationPhotos(item: item, captions: _captions),
                const SizedBox(height: 44),
                _words(theme),
                const SizedBox(height: 44),
                MadeWith(creationId: item.id),
                UsedInSection(item: item),
                const SizedBox(height: 48),
                _sharing(theme),
                const SizedBox(height: 20),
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
      title: const Text('Edit creation'),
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

  Widget _words(ThemeData theme) {
    final colors = theme.colorScheme;
    final label = theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700);
    InputDecoration plain(String hint, {InputBorder border = InputBorder.none}) => InputDecoration(
      hintText: hint,
      filled: false,
      isDense: true,
      contentPadding: border == InputBorder.none
          ? EdgeInsets.zero
          : const EdgeInsets.only(top: 4, bottom: 8),
      border: border,
      enabledBorder: border,
      focusedBorder: border,
    );
    final notes = theme.textTheme.bodyMedium!.copyWith(fontSize: 16, height: 30 / 16);
    return TapedSheet(
      tape: const Color(0xFFA08BE0),
      pattern: WashiPattern.dots,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Name', style: label),
          Semantics(
            label: 'Name',
            child: TextField(
              key: const Key('name'),
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 3,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.done,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontSize: 25,
                fontWeight: FontWeight.w800,
              ),
              decoration: plain(
                'Give it a name',
                border: UnderlineInputBorder(
                  borderSide: BorderSide(color: colors.onSurface, width: 2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text('Notes', style: label),
          CustomPaint(
            painter: _RuledLines(
              color: colors.outline,
              step: MediaQuery.textScalerOf(context).scale(16) * 30 / 16,
            ),
            child: Semantics(
              label: 'Notes',
              child: TextField(
                key: const Key('notes'),
                controller: _notes,
                textCapitalization: TextCapitalization.sentences,
                minLines: 3,
                maxLines: null,
                style: notes,
                strutStyle: StrutStyle.fromTextStyle(notes, forceStrutHeight: true),
                decoration: plain('What is it, and how did it go?')
                    .copyWith(hintStyle: notes.copyWith(color: colors.onSurfaceVariant)),
              ),
            ),
          ),
          const SizedBox(height: 18),
          _TagStickers(tags: _tags, onChanged: (tags) => setState(() => _tags = tags)),
        ],
      ),
    );
  }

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
          Row(
            children: [
              for (final (index, (option, icon)) in const [
                (VisibilityEnum.private, Icons.lock_outline_rounded),
                (VisibilityEnum.unlisted, Icons.link_rounded),
                (VisibilityEnum.public, Icons.public_rounded),
              ].indexed) ...[
                if (index > 0) const SizedBox(width: 8),
                Expanded(
                  child: _VisibilityTile(
                    label: option.label,
                    icon: icon,
                    chosen: option == _visibility,
                    onTap: () => setState(() => _visibility = option),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: Text(_visibility.explanation, style: theme.textTheme.bodySmall)),
              if (url != null) ...[
                const SizedBox(width: 10),
                TextButton.icon(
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
              ],
            ],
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

/// The lines of a notebook, one under each line of text.
class _RuledLines extends CustomPainter {
  const _RuledLines({required this.color, required this.step});

  final Color color;
  final double step;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    for (var y = step - 1; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_RuledLines old) => old.color != color || old.step != step;
}

/// Hashtags as stickers, each peeled off with its ✕; "+ Hashtag" turns into a field.
class _TagStickers extends StatefulWidget {
  const _TagStickers({required this.tags, required this.onChanged});

  final List<String> tags;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_TagStickers> createState() => _TagStickersState();
}

class _TagStickersState extends State<_TagStickers> {
  static const _colors = [AppTheme.sage, AppTheme.lilac, AppTheme.butter, AppTheme.rose];

  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _typing) _add(done: true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add({bool done = false}) {
    final added = parseTags(_text.text);
    _text.clear();
    if (added.isNotEmpty) widget.onChanged({...widget.tags, ...added}.toList());
    if (done || added.isEmpty) {
      setState(() => _typing = false);
    } else {
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700);
    return Wrap(
      spacing: 8,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, tag) in widget.tags.indexed)
          Transform.rotate(
            angle: (index.isEven ? -1.5 : 1) * 3.1416 / 180,
            child: Material(
              color: _colors[index % _colors.length],
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text(
                      '#$tag',
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(color: AppTheme.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove #$tag',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(38, 38),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: AppTheme.ink,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    onPressed: () => widget.onChanged([
                      for (final other in widget.tags)
                        if (other != tag) other,
                    ]),
                  ),
                ],
              ),
            ),
          ),
        if (_typing)
          SizedBox(
            width: 150,
            child: TextField(
              key: const Key('new-tag'),
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              autocorrect: false,
              style: style,
              textInputAction: TextInputAction.done,
              // Keeps the field open for the next one.
              onEditingComplete: _add,
              decoration: const InputDecoration(
                hintText: '#washi',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          )
        else
          DashedButton(
            radius: 20,
            onTap: () => setState(() => _typing = true),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(10, 8, 14, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(Icons.add_rounded, size: 18), SizedBox(width: 4), Text('Hashtag')],
              ),
            ),
          ),
      ],
    );
  }
}

class _VisibilityTile extends StatelessWidget {
  const _VisibilityTile({
    required this.label,
    required this.icon,
    required this.chosen,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = chosen ? colors.onTertiary : colors.onSurface;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      child: AnimatedRotation(
        turns: chosen ? -1.5 / 360 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        child: Material(
          color: chosen ? colors.tertiary : colors.surface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
              child: Column(
                children: [
                  Icon(icon, size: 26, color: ink),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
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

/// Slides up once something changed. The snail on it gets further with every change.
class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.changes,
    required this.busy,
    required this.onSave,
    required this.onDiscard,
  });

  final int changes;
  final bool busy;
  final VoidCallback onSave;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final shown = changes > 0 || busy;
    return IgnorePointer(
      ignoring: !shown,
      child: ExcludeSemantics(
        excluding: !shown,
        child: AnimatedSlide(
          offset: Offset(0, shown ? 0 : 1.4),
          duration: still ? Duration.zero : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: AnimatedAlign(
                  alignment: Alignment(-1 + 2 * (changes - 1).clamp(0, 5) / 5, 1),
                  duration: still ? Duration.zero : const Duration(milliseconds: 900),
                  curve: Curves.easeInOut,
                  heightFactor: 1,
                  child: const ExcludeSemantics(child: Snail(width: 48)),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(32),
                  boxShadow: const [
                    BoxShadow(color: Color(0x334A3420), blurRadius: 28, offset: Offset(0, 9)),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        changes == 1 ? '1 change' : '$changes changes',
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: busy ? null : onDiscard,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      child: const Text('Discard'),
                    ),
                    FilledButton(
                      onPressed: busy ? null : onSave,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(92, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                      ),
                      child: Text(busy ? 'Saving…' : 'Save'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
