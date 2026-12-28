import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/confetti.dart';
import '../../../ui/responsive.dart';
import '../../../ui/snail_trail.dart';
import '../../../ui/washi.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'item_photos.dart' show NewPhotos, photoPickerProvider;
import 'item_steps.dart';
import 'labels.dart';
import 'material_picker.dart';
import 'paper_fields.dart';
import 'purchase_fields.dart';
import 'time_taken.dart';
import 'savable_page.dart';
import '../../../ui/packs/pack.dart';
import '../../packs/pack_choice.dart';
import '../../packs/pack_picker.dart';
import '../../packs/pack_views.dart';
import '../../../i18n/tr.dart';

typedef _NewPhoto = ({XFile file, Uint8List bytes});

/// One design on a sheet, being filled in: "Cat", 2 on each.
class _Design {
  final name = TextEditingController();
  final perUnit = TextEditingController(text: '1');

  void dispose() {
    name.dispose();
    perUnit.dispose();
  }
}

/// A new material, tool or creation, a step at a time. The label it will hang under in the
/// collection takes shape at the top while it's filled in.
class AddItemPage extends ConsumerStatefulWidget {
  const AddItemPage({
    required this.kind,
    required this.module,
    this.wishlist = false,
    this.name = '',
    this.photo,
    this.onAdded,
    super.key,
  });

  final KindEnum kind;
  final ModuleEnum module;

  /// Not owned yet: no purchase to record.
  final bool wishlist;

  /// To begin with: a page of a digital journal has both already.
  final String name;
  final ({XFile file, Uint8List bytes})? photo;

  /// Called with its id in place of opening it, if someone waits for it.
  final Future<void> Function(String id)? onAdded;

  @override
  ConsumerState<AddItemPage> createState() => _AddItemPageState();
}

class _AddItemPageState extends ConsumerState<AddItemPage> {
  final _formKey = GlobalKey<FormState>();
  final _scroll = ScrollController();
  late final _name = TextEditingController(text: widget.name);
  final _notes = TextEditingController();
  final _purchase = PurchaseDraft();
  final _designs = <_Design>[];
  late final _photos = <_NewPhoto>[?widget.photo];
  final _usages = <UsageDraft>[];
  List<String> _tags = const [];
  VisibilityEnum _visibility = VisibilityEnum.private;
  late WashiPack _pack = ref.read(packProvider);

  late final _steps = [
    ItemStep.basics,
    if (_creation) ItemStep.materials else if (!widget.wishlist) ItemStep.purchase,
    ItemStep.photos,
    if (_creation) ItemStep.dress,
    ItemStep.sharing,
  ];
  int _at = 0;

  /// Which way the last step went, so the page slides the right way.
  bool _forward = true;
  bool _withPurchase = true;
  bool _sensitive = false;
  int _minutes = 0;
  bool _nameMissing = false;
  bool _busy = false;

  ItemStep get _step => _steps[_at];
  bool get _tool => widget.kind == KindEnum.durable;
  bool get _creation => widget.kind == KindEnum.creation;

  bool get _started =>
      _name.text.trim().isNotEmpty ||
      _notes.text.trim().isNotEmpty ||
      _photos.isNotEmpty ||
      _minutes > 0 ||
      _usages.isNotEmpty;

  @override
  void dispose() {
    _scroll.dispose();
    _name.dispose();
    _notes.dispose();
    _purchase.dispose();
    for (final design in _designs) {
      design.dispose();
    }
    super.dispose();
  }

  void _goTo(int step) {
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _forward = step > _at;
      _at = step;
    });
  }

  Future<void> _next({bool purchase = true}) async {
    if (_step == ItemStep.dress && !canWear(ref, _pack)) {
      // Everything filled in is still here when they're back.
      if (!await offerPack(context, ref, _pack) || !mounted) return;
    }
    if (_step == ItemStep.basics && _name.text.trim().isEmpty) {
      return setState(() => _nameMissing = true);
    }
    if (_step == ItemStep.materials && _usages.any((draft) => !draft.isComplete)) {
      return _say(tr('Choose which design of each material you used.'));
    }
    final skipped = _step == ItemStep.purchase && !purchase;
    if (!skipped && !(_formKey.currentState?.validate() ?? false)) return;
    if (_step == ItemStep.purchase) _withPurchase = purchase;
    _goTo(_at + 1);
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
          _say(
            tr('No more {x} left.', {
              'x': existing.part!.isDefault ? item.name : existing.part!.name,
            }),
          );
        }
        return;
      }
    } else if (_usages.any((d) => d.material.id == item.id)) {
      _say(tr('{name} is already in the list.', {'name': item.name}));
      return;
    }
    setState(() => _usages.add(draft));
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _addPhoto() async {
    if (_busy) return;
    final file = await ref.read(photoPickerProvider)(context);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _photos.add((file: file, bytes: bytes)));
  }

  void _makeCover(int index) => setState(() => _photos.insert(0, _photos.removeAt(index)));

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final actions = ref.read(collectionActionsProvider);
    String? createdId;
    final ok = await runAction(context, () async {
      final item = await actions.createItem(
        ItemCreateRequest(
          module: widget.module,
          kind: widget.kind,
          status: widget.wishlist ? StatusEnum.wanted : null,
          name: _name.text.trim(),
          description: _notes.text.trim(),
          tags: _tags,
          visibility: _visibility,
          sensitive: _creation ? _sensitive : null,
          minutesSpent: _minutes == 0 ? null : _minutes,
          pack: _creation ? _pack.id : null,
          materials: _usages.isEmpty ? null : [for (final draft in _usages) draft.toRequest()],
          parts: _designs.isEmpty
              ? null
              : [
                  for (final design in _designs)
                    ItemPartInputRequest(
                      name: design.name.text.trim(),
                      perUnit: int.tryParse(design.perUnit.text) ?? 1,
                    ),
                ],
        ),
        firstPurchase:
            _creation || widget.wishlist || !_withPurchase || (_tool && _purchase.isEmpty)
            ? null
            : _purchase.toRequest(),
      );
      createdId = item.id;
    });
    if (!mounted) return;
    // It exists now: a failed upload is reported, and the photo can be added again there.
    if (createdId case final id? when _photos.isNotEmpty) {
      await runAction(context, () async {
        for (final photo in _photos) {
          await actions.addPhoto(id, photo.file);
        }
      });
      if (!mounted) return;
    }
    setState(() => _busy = false);
    if (createdId case final id? when ok) {
      celebrate(context);
      if (widget.onAdded case final onAdded?) return onAdded(id);
      // A creation without photos opens where they can still be added.
      context.pushReplacement(
        _creation && _photos.isEmpty ? Routes.manageItem(id) : Routes.item(id),
      );
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_at > 0) return _goTo(_at - 1);
    if (!await confirmLeave(context, tr('What you filled in will be lost.')) || !mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _name,
      _notes,
      _purchase.units,
      _purchase.price,
      _purchase.currency,
      _purchase.place,
    ]),
    builder: (context, _) {
      final last = _at == _steps.length - 1;
      return PopScope(
        canPop: _at == 0 && !_busy && !_started,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_leave());
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              widget.wishlist
                  ? tr('Add to wishlist')
                  : tr('New {toLowerCase}', {'toLowerCase': small(widget.kind.label)}),
            ),
          ),
          body: DottedPage(
            child: SizedBox.expand(
              child: Form(key: _formKey, child: _body(context)),
            ),
          ),
          bottomNavigationBar: _buttons(context, last),
        ),
      );
    },
  );

  /// "3 × IDR 15,000", then the shop: what a price tag says.
  String _labelNote() {
    if (widget.wishlist) return tr('On the wishlist');
    if (_creation) {
      final tools = _usages.where((draft) => !draft.tracksStock).length;
      return [
        for (final (count, one) in [(_usages.length - tools, 'material'), (tools, 'tool')])
          if (count > 0) counted(count, one, '${one}s'),
      ].join(', ');
    }
    if (_at == 0 || !_withPurchase) return '';
    final units = int.tryParse(_purchase.units.text) ?? 0;
    final price = formatPrice(
      parsePrice(_purchase.price.text, _purchase.currency.text),
      _purchase.currency.text.trim().toUpperCase(),
    );
    return [
      if (!_tool && units > 0) price.isEmpty ? '×$units' : '$units × $price' else price,
      _purchase.place.text.trim(),
    ].where((part) => part.isNotEmpty).join('\n');
  }

  Widget _buttons(BuildContext context, bool last) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: colors.surface),
      child: SafeArea(
        child: Padding(
          padding: readable(context, const EdgeInsets.fromLTRB(20, 8, 20, 16), max: 560),
          child: Row(
            children: [
              if (_at > 0) ...[
                TextButton(onPressed: _busy ? null : () => _goTo(_at - 1), child: Text(tr('Back'))),
                const SizedBox(width: 8),
              ],
              if (_step == ItemStep.purchase) ...[
                TextButton(
                  onPressed: () => unawaited(_next(purchase: false)),
                  child: Text(tr('Skip')),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: PrimaryButton(
                  label: last
                      ? tr('Add')
                      : _step == ItemStep.dress && !ref.watch(packOpenProvider)(_pack)
                      ? tr('Use {label} with PRO', {'label': _pack.label})
                      : tr('Next'),
                  busy: _busy,
                  onPressed: last ? _save : () => unawaited(_next()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    return StepBody(
      steps: _steps,
      current: _at,
      forward: _forward,
      onGoTo: _busy ? null : _goTo,
      onNext: _busy || _at == _steps.length - 1 ? null : () => unawaited(_next()),
      controller: _scroll,
      label: _step == ItemStep.dress
          ? _dressed(context)
          : HangingLabel(
              kind: widget.kind,
              // Up to the trail, unless a stop sits right above.
              string: _steps.length.isEven ? SnailTrail.underLine : 0,
              name: _name.text.trim(),
              photo: switch (_photos.firstOrNull) {
                null => null,
                final photo => Image.memory(
                  photo.bytes,
                  fit: BoxFit.cover,
                  cacheWidth: 260,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Icon(widget.kind.icon, color: AppTheme.ink),
                ),
              },
              tags: _tags,
              note: _labelNote(),
              stamp: _visibility,
              kick: Object.hash(
                _at,
                _purchase.units.text,
                _photos.length,
                _tags.length,
                _usages.length,
              ),
              photoLabel: _photos.isEmpty ? tr('Add a photo') : tr('Add another photo'),
              onPhoto: _addPhoto,
            ),
      children: switch (_step) {
        ItemStep.basics => _basics(theme),
        ItemStep.purchase => [
          ReceiptPaper(
            child: PurchaseFields(draft: _purchase, kind: widget.kind, showReason: false),
          ),
        ],
        ItemStep.materials => _madeWith(theme),
        ItemStep.dress => [
          PackPicker(value: _pack, onChanged: (pack) => setState(() => _pack = pack)),
          const SizedBox(height: 14),
          Text(
            tr('It stays with this creation.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
        ItemStep.photos => [
          NewPhotos(
            photos: [for (final photo in _photos) photo.bytes],
            onAdd: _addPhoto,
            onCover: _makeCover,
            onRemove: (index) => setState(() => _photos.removeAt(index)),
          ),
        ],
        _ => [
          TapedSheet(
            tape: const Color(0xFF8DB36B),
            pattern: WashiPattern.gingham,
            tapeAt: Alignment.topRight,
            padding: const EdgeInsets.fromLTRB(16, 30, 16, 18),
            child: VisibilityPicker(
              value: _visibility,
              onChanged: (value) => setState(() => _visibility = value),
            ),
          ),
          if (_creation) ...[
            const SizedBox(height: 20),
            SwitchListTile(
              value: _sensitive,
              onChanged: (value) => setState(() => _sensitive = value),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              secondary: Icon(Icons.visibility_off_outlined, color: theme.colorScheme.primary),
              title: Text(
                tr('Sensitive content'),
                style: theme.textTheme.titleMedium?.copyWith(fontSize: 16),
              ),
              subtitle: Text(
                tr('Blurred in the feed until tapped.'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ],
      },
    );
  }

  /// How it will look: its first photo on the paper of the pack.
  Widget _dressed(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: SizedBox(
      height: 260,
      child: PackPreview(
        pack: _pack,
        caption: _name.text.trim(),
        photo: switch (_photos.firstOrNull) {
          null => null,
          final photo => Image.memory(
            photo.bytes,
            fit: BoxFit.cover,
            cacheWidth: 700,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        },
      ),
    ),
  );

  List<Widget> _madeWith(ThemeData theme) => [
    for (final (index, draft) in _usages.indexed) ...[
      UsageDraftCard(
        key: ObjectKey(draft),
        draft: draft,
        index: index,
        maxQuantity: draft.part == null ? 1 : available(draft.part!, _usages, draft),
        onChanged: () => setState(() {}),
        onRemove: () => setState(() => _usages.remove(draft)),
      ),
      const SizedBox(height: 22),
    ],
    DashedButton(
      onTap: _addMaterial,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: _usages.isEmpty ? 44 : 18, horizontal: 20),
        child: Column(
          children: [
            Icon(
              _usages.isEmpty ? Icons.interests_outlined : Icons.add_rounded,
              size: _usages.isEmpty ? 44 : 24,
            ),
            const SizedBox(height: 8),
            Text(tr('Add material or tool')),
            if (_usages.isEmpty) ...[
              const SizedBox(height: 4),
              Text(
                tr('The stickers, paper and pens you used'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    ),
  ];

  List<Widget> _basics(ThemeData theme) => [
    TapedSheet(
      tape: const Color(0xFFA08BE0),
      pattern: WashiPattern.dots,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NameField(
            controller: _name,
            hint: switch (widget.kind) {
              KindEnum.creation => tr('Tuesday night journal'),
              KindEnum.durable => tr('Black gel pen 0.5'),
              _ => tr('Cats & Friends stickers'),
            },
            error: _nameMissing && _name.text.trim().isEmpty ? tr('Give it a name') : null,
          ),
          const SizedBox(height: 18),
          NotesField(
            controller: _notes,
            hint: _creation
                ? tr('How did it go? (optional)')
                : widget.wishlist
                ? tr('Where to find it, the price you saw…')
                : tr('What is it good for? (optional)'),
          ),
          const SizedBox(height: 18),
          TagStickers(tags: _tags, onChanged: (tags) => setState(() => _tags = tags)),
        ],
      ),
    ),
    if (_creation) ...[
      const SizedBox(height: 40),
      TimeTaken(minutes: _minutes, onChanged: (minutes) => setState(() => _minutes = minutes)),
    ],
    // Only materials come in designs (a sheet of several stickers); a tool is one thing.
    if (!_tool && !_creation) ...[const SizedBox(height: 40), _designSheet(theme)],
  ];

  static const _dots = [AppTheme.butter, AppTheme.lilac, AppTheme.rose, AppTheme.sage];

  Widget _designSheet(ThemeData theme) => TapedSheet(
    tape: const Color(0xFFF2937E),
    pattern: WashiPattern.stripes,
    tapeAt: Alignment.topRight,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Designs'), style: theme.textTheme.titleLarge?.copyWith(fontSize: 20)),
        const SizedBox(height: 4),
        Text(
          _designs.isEmpty
              ? tr(
                  'Does one hold different designs, like a cat and two dogs? Add them to track each one.',
                )
              : tr('And how many of each are on one.'),
          style: theme.textTheme.bodySmall,
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              for (final (index, design) in _designs.indexed)
                Padding(
                  key: ObjectKey(design),
                  padding: const EdgeInsets.only(top: 14),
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
                        child: Text(
                          '${index + 1}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppTheme.ink,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          key: Key('part-$index'),
                          controller: design.name,
                          textCapitalization: TextCapitalization.sentences,
                          style: theme.textTheme.titleMedium,
                          decoration: paperInput(context, tr('Cat')),
                          validator: (v) => (v ?? '').trim().isEmpty ? tr('Name it') : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      CountField(controller: design.perUnit, onChanged: () => setState(() {})),
                      IconButton(
                        tooltip: tr('Remove design'),
                        style: IconButton.styleFrom(
                          minimumSize: const Size(34, 40),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          final removed = _designs[index];
                          setState(() => _designs.removeAt(index));
                          // Its fields let go of it first.
                          WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        DashedButton(
          radius: 14,
          onTap: () => setState(() => _designs.add(_Design())),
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
