import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/confetti.dart';
import '../../../ui/responsive.dart';
import '../../../ui/snail_trail.dart';
import '../../../ui/washi.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'item_photos.dart' show photoPickerProvider;
import 'labels.dart';
import 'paper_fields.dart';
import 'purchase_fields.dart';
import 'savable_page.dart';

double _turn(double degrees) => degrees * math.pi / 180;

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

enum _Step {
  basics('Basics', Icons.edit_outlined),
  purchase('Purchase', Icons.shopping_bag_outlined),
  photos('Photos', Icons.photo_camera_outlined),
  sharing('Sharing', Icons.visibility_outlined);

  const _Step(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// A new material or tool, a step at a time. The label it will hang under in the
/// collection takes shape at the top while it's filled in.
class AddItemPage extends ConsumerStatefulWidget {
  const AddItemPage({required this.kind, required this.module, this.wishlist = false, super.key});

  final KindEnum kind;
  final ModuleEnum module;

  /// Not owned yet: no purchase to record.
  final bool wishlist;

  @override
  ConsumerState<AddItemPage> createState() => _AddItemPageState();
}

class _AddItemPageState extends ConsumerState<AddItemPage> {
  final _formKey = GlobalKey<FormState>();
  final _scroll = ScrollController();
  final _name = TextEditingController();
  final _notes = TextEditingController();
  final _purchase = PurchaseDraft();
  final _designs = <_Design>[];
  final _photos = <_NewPhoto>[];
  List<String> _tags = const [];
  VisibilityEnum _visibility = VisibilityEnum.private;

  late final _steps = [
    for (final step in _Step.values)
      if (step != _Step.purchase || !widget.wishlist) step,
  ];
  int _at = 0;

  /// Which way the last step went, so the page slides the right way.
  bool _forward = true;
  bool _withPurchase = true;
  bool _nameMissing = false;
  bool _busy = false;

  _Step get _step => _steps[_at];
  bool get _tool => widget.kind == KindEnum.durable;

  bool get _started =>
      _name.text.trim().isNotEmpty || _notes.text.trim().isNotEmpty || _photos.isNotEmpty;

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

  void _next({bool purchase = true}) {
    if (_step == _Step.basics && _name.text.trim().isEmpty) {
      return setState(() => _nameMissing = true);
    }
    final skipped = _step == _Step.purchase && !purchase;
    if (!skipped && !(_formKey.currentState?.validate() ?? false)) return;
    if (_step == _Step.purchase) _withPurchase = purchase;
    _goTo(_at + 1);
  }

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
        firstPurchase: widget.wishlist || !_withPurchase || (_tool && _purchase.isEmpty)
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
      context.pushReplacement(Routes.item(id));
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_at > 0) return _goTo(_at - 1);
    if (!await confirmLeave(context, 'What you filled in will be lost.') || !mounted) return;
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
              widget.wishlist ? 'Add to wishlist' : 'New ${widget.kind.label.toLowerCase()}',
            ),
          ),
          body: CustomPaint(
            painter: const PaperPrintPainter(PaperPrint.dots),
            child: SizedBox.expand(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: readable(context, const EdgeInsets.fromLTRB(20, 0, 20, 32), max: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: SnailTrail(
                          steps: [for (final step in _steps) (name: step.label, icon: step.icon)],
                          current: _at,
                          onBackTo: _busy ? null : _goTo,
                        ),
                      ),
                      _HangingLabel(
                        kind: widget.kind,
                        // Up to the trail, unless a stop sits right above.
                        string: _steps.length.isEven ? 20 : 0,
                        name: _name.text.trim(),
                        photo: _photos.firstOrNull?.bytes,
                        tags: _tags,
                        note: _labelNote(),
                        stamp: _step == _Step.sharing ? _visibility : null,
                        kick: Object.hash(_at, _purchase.units.text, _photos.length, _tags.length),
                        onPhoto: _addPhoto,
                      ),
                      const SizedBox(height: 26),
                      AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 320),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topCenter,
                          clipBehavior: Clip.none,
                          children: [...previous, ?current],
                        ),
                        transitionBuilder: _slide,
                        child: KeyedSubtree(key: ValueKey(_at), child: _page(context)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          bottomNavigationBar: _buttons(context, last),
        ),
      );
    },
  );

  /// "3 × IDR 15,000", then the shop: what a price tag says.
  String _labelNote() {
    if (widget.wishlist) return 'On the wishlist';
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

  /// The step's page slides in from the side it comes from, fading as it goes.
  Widget _slide(Widget child, Animation<double> animation) {
    final incoming = child.key == ValueKey(_at);
    final from = incoming == _forward ? 1.0 : -1.0;
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(
          begin: Offset(0.2 * from, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
        child: child,
      ),
    );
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
                TextButton(
                  onPressed: _busy ? null : () => _goTo(_at - 1),
                  child: const Text('Back'),
                ),
                const SizedBox(width: 8),
              ],
              if (_step == _Step.purchase) ...[
                TextButton(onPressed: () => _next(purchase: false), child: const Text('Skip')),
                const SizedBox(width: 8),
              ],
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
    );
  }

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    final (title, body) = switch (_step) {
      _Step.basics => (
        'What is it?',
        widget.wishlist
            ? 'Something you want to get. Record the purchase when you do.'
            : 'So you can find it again later.',
      ),
      _Step.purchase => ('Where is it from?', 'Optional: skip it and record a purchase later.'),
      _Step.photos => ('Add photos', 'Optional. The first one becomes the cover.'),
      _Step.sharing => ('Who can see it?', 'You can change this any time.'),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 4),
        Text(
          body,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 32),
        ...switch (_step) {
          _Step.basics => _basics(theme),
          _Step.purchase => [
            ReceiptPaper(
              child: PurchaseFields(draft: _purchase, kind: widget.kind, showReason: false),
            ),
          ],
          _Step.photos => [_prints()],
          _Step.sharing => [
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
          ],
        },
      ],
    );
  }

  List<Widget> _basics(ThemeData theme) => [
    TapedSheet(
      tape: const Color(0xFFA08BE0),
      pattern: WashiPattern.dots,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NameField(
            controller: _name,
            hint: _tool ? 'Black gel pen 0.5' : 'Cats & Friends stickers',
            error: _nameMissing && _name.text.trim().isEmpty ? 'Give it a name' : null,
          ),
          const SizedBox(height: 18),
          NotesField(
            controller: _notes,
            hint: widget.wishlist
                ? 'Where to find it, the price you saw…'
                : 'What is it good for? (optional)',
          ),
          const SizedBox(height: 18),
          TagStickers(tags: _tags, onChanged: (tags) => setState(() => _tags = tags)),
        ],
      ),
    ),
    // Only materials come in designs (a sheet of several stickers); a tool is one thing.
    if (!_tool) ...[const SizedBox(height: 40), _designSheet(theme)],
  ];

  static const _dots = [AppTheme.butter, AppTheme.lilac, AppTheme.rose, AppTheme.sage];

  Widget _designSheet(ThemeData theme) => TapedSheet(
    tape: const Color(0xFFF2937E),
    pattern: WashiPattern.stripes,
    tapeAt: Alignment.topRight,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Designs', style: theme.textTheme.titleLarge?.copyWith(fontSize: 20)),
        const SizedBox(height: 4),
        Text(
          _designs.isEmpty
              ? 'Does one hold different designs, like a cat and two dogs? '
                    'Add them to track each one.'
              : 'And how many of each are on one.',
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
                          color: _dots[index % _dots.length],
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
                          decoration: paperInput(context, 'Cat'),
                          validator: (v) => (v ?? '').trim().isEmpty ? 'Name it' : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      CountField(controller: design.perUnit, onChanged: () => setState(() {})),
                      IconButton(
                        tooltip: 'Remove design',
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
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [Icon(Icons.add_rounded), SizedBox(width: 6), Text('Add design')],
            ),
          ),
        ),
      ],
    ),
  );

  static const _tapes = [
    (Color(0xFFF2937E), WashiPattern.stripes),
    (Color(0xFF6FAFB8), WashiPattern.gingham),
    (Color(0xFFF5B63F), WashiPattern.zigzag),
    (Color(0xFFE5766F), WashiPattern.hearts),
  ];

  Widget _prints() => LayoutBuilder(
    builder: (context, box) {
      final width = (box.maxWidth - 20) / 2;
      return Wrap(
        spacing: 20,
        runSpacing: 30,
        children: [
          for (final (index, photo) in _photos.indexed)
            _DroppedPrint(
              key: ObjectKey(photo.bytes),
              width: width,
              bytes: photo.bytes,
              tilt: const [-2.5, 2.0, 1.5, -1.5][index % 4],
              tape: _tapes[index % _tapes.length],
              cover: index == 0,
              onCover: () => _makeCover(index),
              onRemove: () => setState(() => _photos.removeAt(index)),
            ),
          SizedBox(
            width: _photos.isEmpty ? box.maxWidth : width,
            height: _photos.isEmpty ? 200 : width * 1.2,
            child: DashedButton(
              key: const Key('add-photo'),
              onTap: _addPhoto,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_a_photo_outlined, size: _photos.isEmpty ? 44 : 30),
                  const SizedBox(height: 10),
                  Text(_photos.isEmpty ? 'Add a photo' : 'Another one'),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// A photo that has just been dropped on the page and taped down.
class _DroppedPrint extends StatelessWidget {
  const _DroppedPrint({
    required this.width,
    required this.bytes,
    required this.tilt,
    required this.tape,
    required this.cover,
    required this.onCover,
    required this.onRemove,
    super.key,
  });

  final double width;
  final Uint8List bytes;
  final double tilt;
  final (Color, WashiPattern) tape;
  final bool cover;
  final VoidCallback onCover;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      builder: (_, t, print) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.rotate(
          angle: _turn(tilt + (1 - t) * 12),
          child: Transform.scale(scale: 1.35 - 0.35 * t, child: print),
        ),
      ),
      child: SizedBox(
        width: width,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(6),
                boxShadow: paperShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.cover,
                        cacheWidth: 500,
                        errorBuilder: (_, _, _) => const ColoredBox(color: AppTheme.sand),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 40,
                    child: cover
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.star_rounded, size: 18, color: colors.primary),
                              const SizedBox(width: 4),
                              Text('Cover', style: theme.textTheme.titleSmall),
                            ],
                          )
                        : TextButton(
                            onPressed: onCover,
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              textStyle: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            child: const FittedBox(child: Text('Make it the cover')),
                          ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: -10,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: WashiTape(color: tape.$1, pattern: tape.$2, width: 70, height: 20),
                ),
              ),
            ),
            Positioned(
              top: -12,
              right: -12,
              child: IconButton(
                tooltip: 'Remove photo',
                style: IconButton.styleFrom(
                  backgroundColor: colors.onSurface,
                  foregroundColor: colors.surface,
                  minimumSize: const Size.square(34),
                  padding: EdgeInsets.zero,
                ),
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: onRemove,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The label of what's being added: hanging from a string, it shows what's known so far
/// and swings when something is added to it.
class _HangingLabel extends StatefulWidget {
  const _HangingLabel({
    required this.kind,
    required this.name,
    required this.photo,
    required this.tags,
    required this.note,
    required this.stamp,
    required this.kick,
    required this.onPhoto,
    required this.string,
  });

  final KindEnum kind;

  /// How far the string goes on above it.
  final double string;
  final String name;
  final Uint8List? photo;
  final List<String> tags;

  /// Written by hand: the price, the shop.
  final String note;
  final VisibilityEnum? stamp;

  /// Another value: another swing.
  final Object kick;
  final VoidCallback onPhoto;

  @override
  State<_HangingLabel> createState() => _HangingLabelState();
}

class _HangingLabelState extends State<_HangingLabel> with SingleTickerProviderStateMixin {
  late final _swing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  bool _greeted = false;

  void _push() {
    if (!MediaQuery.disableAnimationsOf(context)) unawaited(_swing.forward(from: 0));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_greeted) {
      _greeted = true;
      _push();
    }
  }

  @override
  void didUpdateWidget(_HangingLabel old) {
    super.didUpdateWidget(old);
    if (old.kick != widget.kick || old.stamp != widget.stamp) _push();
  }

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = AppTheme.ink.withValues(alpha: 0.62);
    final photo = widget.photo;
    final label = DecoratedBox(
      decoration: const BoxDecoration(boxShadow: paperShadow),
      child: ClipPath(
        clipper: const _LabelClipper(),
        child: CustomPaint(
          foregroundPainter: const _LabelEdge(),
          child: ColoredBox(
            color: widget.kind.tint,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 34, 16, 16),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: photo == null ? 'Add a photo' : 'Add another photo',
                    child: GestureDetector(
                      onTap: widget.onPhoto,
                      child: Transform.rotate(
                        angle: _turn(-3),
                        child: Container(
                          width: 86,
                          height: 86,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: paperShadow,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: photo == null
                                ? const ColoredBox(
                                    color: AppTheme.butter,
                                    child: Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 28,
                                      color: AppTheme.ink,
                                    ),
                                  )
                                : Image.memory(
                                    photo,
                                    fit: BoxFit.cover,
                                    cacheWidth: 260,
                                    gaplessPlayback: true,
                                    errorBuilder: (_, _, _) =>
                                        Icon(widget.kind.icon, color: AppTheme.ink),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.name.isEmpty
                                ? 'Your ${widget.kind.label.toLowerCase()}'
                                : widget.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: widget.name.isEmpty ? faint : AppTheme.ink,
                            ),
                          ),
                          if (widget.note.isNotEmpty)
                            Text(
                              widget.note,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.handwriting.copyWith(
                                fontSize: 23,
                                height: 1.05,
                                color: AppTheme.ink,
                              ),
                            ),
                          if (widget.tags.isNotEmpty)
                            Text(
                              widget.tags.map((tag) => '#$tag').join(' '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AppTheme.ink.withValues(alpha: 0.75),
                              ),
                            ),
                        ],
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: AnimatedBuilder(
        animation: _swing,
        builder: (_, hanging) {
          final t = _swing.value;
          final fade = math.pow(1 - t, 2).toDouble();
          return Transform.rotate(
            angle: _swing.isAnimating ? _turn(3.4 * fade * math.sin(t * math.pi * 6)) : 0,
            alignment: Alignment.topCenter,
            child: hanging,
          );
        },
        child: CustomPaint(
          painter: _StringPainter(theme.colorScheme.primary, widget.string),
          child: Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                label,
                Positioned(
                  right: 12,
                  bottom: 10,
                  child: IgnorePointer(child: _Stamp(visibility: widget.stamp)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "PUBLIC", pressed on the label.
class _Stamp extends StatelessWidget {
  const _Stamp({required this.visibility});

  final VisibilityEnum? visibility;

  @override
  Widget build(BuildContext context) {
    final visibility = this.visibility;
    final ink = switch (visibility) {
      VisibilityEnum.public => const Color(0xFF2F6B3A),
      VisibilityEnum.unlisted => const Color(0xFF5B43A8),
      _ => const Color(0xFFA33A2C),
    };
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      reverseDuration: Duration.zero,
      switchInCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween(begin: 2.4, end: 1.0).animate(animation), child: child),
      ),
      child: visibility == null
          ? const SizedBox.shrink()
          : Transform.rotate(
              key: ValueKey(visibility.label),
              angle: _turn(-9),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.55),
                  border: Border.all(color: ink, width: 2.4),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: ExcludeSemantics(
                  child: Text(
                    visibility.label.toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// The two halves of the string, from the top to the hole.
class _StringPainter extends CustomPainter {
  const _StringPainter(this.color, this.reach);

  final Color color;
  final double reach;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawPath(
      Path()
        ..moveTo(x - 9, -reach)
        ..quadraticBezierTo(x - 8, 20, x, 38)
        ..quadraticBezierTo(x + 8, 20, x + 9, -reach),
      line,
    );
  }

  @override
  bool shouldRepaint(_StringPainter old) => old.color != color || old.reach != reach;
}

const _hole = 7.0;
const _holeAt = 17.0;

/// A label with its top corners cut off and a hole for the string.
class _LabelClipper extends CustomClipper<Path> {
  const _LabelClipper();

  @override
  Path getClip(Size size) {
    const cut = 20.0;
    final shape = Path()
      ..addPolygon([
        const Offset(cut, 0),
        Offset(size.width - cut, 0),
        Offset(size.width, cut),
        Offset(size.width, size.height),
        Offset(0, size.height),
        const Offset(0, cut),
      ], true);
    return Path.combine(
      PathOperation.difference,
      shape,
      Path()..addOval(Rect.fromCircle(center: Offset(size.width / 2, _holeAt), radius: _hole)),
    );
  }

  @override
  bool shouldReclip(_LabelClipper old) => false;
}

/// The ring around the hole, and a stitched edge.
class _LabelEdge extends CustomPainter {
  const _LabelEdge();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      Offset(size.width / 2, _holeAt),
      _hole + 2.5,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    final stitch = Paint()
      ..color = AppTheme.ink.withValues(alpha: 0.22)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var x = 10.0; x < size.width - 10; x += 9) {
      canvas.drawLine(Offset(x, size.height - 7), Offset(x + 4.5, size.height - 7), stitch);
    }
  }

  @override
  bool shouldRepaint(_LabelEdge old) => false;
}
