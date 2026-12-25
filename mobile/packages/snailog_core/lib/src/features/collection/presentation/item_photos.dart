import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';

/// Asks for a photo to add; tests hand one over instead.
final photoPickerProvider = Provider<Future<XFile?> Function(BuildContext)>((_) => pickItemPhoto);

double _turn(double degrees) => degrees * math.pi / 180;

/// Captions written under photos (by id) that aren't saved yet.
class CaptionDrafts extends ValueNotifier<Map<String, String>> {
  CaptionDrafts() : super(const {});

  /// An upload can finish after its page was left.
  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  /// The ones that differ from what's saved.
  Map<String, String> changed(ItemDetail item) => {
    for (final photo in item.photos)
      if (value[photo.id]?.trim() case final caption? when caption != photo.caption)
        photo.id: caption,
  };

  void write(String photo, String text) => value = {...value, photo: text};

  /// What was written under [from] belongs to [to] (null: to nothing any more).
  void move(String from, String? to) {
    if (_gone || !value.containsKey(from)) return;
    final text = value[from]!;
    value = {
      for (final MapEntry(:key, value: draft) in value.entries)
        if (key != from) key: draft,
      ?to: text,
    };
  }

  void discard() => value = const {};

  Future<void> save(CollectionActions actions, ItemDetail item) async {
    for (final MapEntry(key: photo, value: caption) in changed(item).entries) {
      await actions.updatePhoto(item.id, photo, PatchedPhotoUpdateRequest(caption: caption));
    }
  }
}

/// A photo on its way to the server, shown from the phone meanwhile.
class _Upload {
  _Upload(this.bytes);

  final Uint8List bytes;
  double aspectRatio = 1;

  /// Known once the server has it.
  String? id;

  String get key => id ?? 'upload';
}

/// An item's photos as a taped polaroid, over a strip of small ones to pick, reorder
/// (hold and drag) or add to. These are saved right away; captions wait for Save.
class ItemPhotos extends ConsumerStatefulWidget {
  const ItemPhotos({required this.item, required this.captions, super.key});

  final ItemDetail item;
  final CaptionDrafts captions;

  @override
  ConsumerState<ItemPhotos> createState() => _ItemPhotosState();
}

class _ItemPhotosState extends ConsumerState<ItemPhotos> {
  final _pages = PageController();
  final _thumbs = ScrollController();
  final _caption = TextEditingController();
  late List<Photo> _photos = widget.item.photos;
  int _page = 0;

  /// The pages are on their way to [_page]: the ones passed on the way aren't picked.
  bool _sliding = false;

  /// Comes after [_photos] until it is one of them.
  _Upload? _upload;

  /// Photos added here, by id, so they don't blink while the server's copy loads.
  final _local = <String, Uint8List>{};

  int get _count => _photos.length + (_upload == null ? 0 : 1);
  bool get _uploading => _upload != null;

  @override
  void initState() {
    super.initState();
    _readCaption();
    widget.captions.addListener(_readCaption);
  }

  String? _keyOf(int index) => _photos.elementAtOrNull(index)?.id ?? _upload?.key;

  /// Shows what's written under the current photo: the draft, or what was saved.
  void _readCaption() {
    final text =
        widget.captions.value[_keyOf(_page)] ?? _photos.elementAtOrNull(_page)?.caption ?? '';
    if (_caption.text != text) _caption.text = text;
  }

  void _writeCaption(String text) {
    if (_keyOf(_page) case final key?) widget.captions.write(key, text);
  }

  @override
  void didUpdateWidget(ItemPhotos old) {
    super.didUpdateWidget(old);
    if (identical(old.item, widget.item)) return;
    // Stay on the same photo, wherever it moved to.
    final showing = _keyOf(_page);
    _photos = widget.item.photos;
    if (_photos.any((photo) => photo.id == _upload?.id)) _upload = null;
    var now = _photos.indexWhere((photo) => photo.id == showing);
    if (now < 0 && _upload != null && _upload?.key == showing) now = _photos.length;
    _show(now < 0 ? 0 : now);
  }

  @override
  void dispose() {
    widget.captions.removeListener(_readCaption);
    _caption.dispose();
    _thumbs.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _show(int page) {
    _page = page;
    _readCaption();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pages.hasClients && !_sliding && _pages.page?.round() != _page) {
        _pages.jumpToPage(_page);
      }
      _revealThumb();
    });
  }

  bool get _still => MediaQuery.disableAnimationsOf(context);

  void _slideTo(int page) {
    if (_still) return _show(page);
    _page = page;
    _readCaption();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _revealThumb();
      if (!_pages.hasClients) return;
      _sliding = true;
      // From far away, only the last bit is a slide.
      if ((_pages.page ?? 0) < page - 1) _pages.jumpToPage(page - 1);
      await _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOutCubic,
      );
      _sliding = false;
      // Swiped elsewhere meanwhile.
      if (mounted && _pages.hasClients) setState(() => _show(_pages.page!.round()));
    });
  }

  /// Brings the small print of the current photo into view, in the middle if it can be.
  void _revealThumb() {
    if (!_thumbs.hasClients) return;
    final position = _thumbs.position;
    final offset = (_page * _SmallPrint.extent - (position.viewportDimension - 66) / 2).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if (_still) return _thumbs.jumpTo(offset);
    unawaited(
      _thumbs.animateTo(offset, duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
    );
  }

  /// The new photo is there, picked, as soon as it's chosen; it uploads meanwhile.
  Future<void> _add() async {
    final file = await ref.read(photoPickerProvider)(context);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    final before = _page;
    final upload = _Upload(bytes);
    setState(() {
      _upload = upload;
      _slideTo(_photos.length);
    });
    unawaited(_measure(upload));
    final itemId = widget.item.id;
    final captions = widget.captions;
    final ok = await runAction(context, () async {
      final photo = await ref.read(collectionActionsProvider).addPhoto(itemId, file);
      // Its caption follows it, also when another step is open by now.
      upload.id = photo.id;
      captions.move('upload', photo.id);
      if (!mounted) return;
      _local[photo.id] = bytes;
      await ref.read(itemProvider(itemId).future);
    });
    // Once uploaded, it's swapped for the real one when the item comes in again.
    if (ok) return;
    captions.move('upload', null);
    if (!mounted) return;
    setState(() {
      final showing = _page >= _photos.length;
      if (_upload == upload) _upload = null;
      if (showing) _show(before < _photos.length ? before : 0);
    });
  }

  Future<void> _measure(_Upload upload) async {
    try {
      final image = await decodeImageFromList(upload.bytes);
      final ratio = image.width / image.height;
      image.dispose();
      if (mounted) setState(() => upload.aspectRatio = ratio);
    } on Object {
      // Not an image this device can read: the server has the last word.
    }
  }

  /// A photo as it's stored, or straight from the phone while it's new.
  Widget _image(int index, {bool small = false}) {
    final photo = _photos.elementAtOrNull(index);
    final stored = ItemThumb(
      photoUrl: small ? photo?.thumbnail : photo?.image,
      kind: widget.item.kind,
      iconSize: small ? 18 : 48,
      radius: small ? 3 : 0,
    );
    final bytes = photo == null ? _upload?.bytes : _local[photo.id];
    if (bytes == null) return stored;
    return ClipRRect(
      borderRadius: BorderRadius.circular(small ? 3 : 0),
      child: Image.memory(
        bytes,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: small ? 200 : null,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => stored,
      ),
    );
  }

  Future<void> _move(int from, int to) async {
    // Not past the one still uploading.
    if (to >= _photos.length) to = _photos.length - 1;
    if (from == to) return;
    final before = _photos;
    final moved = [..._photos];
    final photo = moved.removeAt(from);
    moved.insert(to, photo);
    setState(() {
      _photos = moved;
      _show(to);
    });
    final ok = await runAction(
      context,
      () => ref
          .read(collectionActionsProvider)
          .updatePhoto(widget.item.id, photo.id, PatchedPhotoUpdateRequest(position: to)),
    );
    if (!ok && mounted) {
      setState(() {
        _photos = before;
        _show(from);
      });
    }
  }

  Future<void> _makeCover(int index) async {
    final ok = await runAction(
      context,
      () => ref
          .read(collectionActionsProvider)
          .updatePhoto(
            widget.item.id,
            _photos[index].id,
            const PatchedPhotoUpdateRequest(position: 0),
          ),
    );
    if (ok && mounted) _say('This is the cover now');
  }

  Future<void> _remove(int index) async {
    final photo = _photos[index];
    if (!await _confirmRemove(context) || !mounted) return;
    await runAction(
      context,
      () => ref.read(collectionActionsProvider).removePhoto(widget.item.id, photo.id),
    );
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = _page < _count ? _page : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _count == 0 ? _empty() : _polaroid(page),
            ),
          ),
        ),
        if (_count > 0) ...[
          const SizedBox(height: 26),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SizedBox(height: 84, child: _strip(page)),
            ),
          ),
          if (_count > 1) ...[
            const SizedBox(height: 8),
            Text(
              'Hold and drag to reorder. The first one is the cover.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ],
    );
  }

  Widget _empty() => _Polaroid(
    caption: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        'Your first photo goes here',
        textAlign: TextAlign.center,
        style: AppTheme.handwriting.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
    child: AspectRatio(
      aspectRatio: 5 / 4,
      child: Material(
        color: AppTheme.butter,
        child: InkWell(
          onTap: _add,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add_a_photo_outlined, size: 44, color: AppTheme.ink),
              const SizedBox(height: 12),
              Text(
                'Add photo',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _polaroid(int page) {
    final photo = _photos.elementAtOrNull(page);
    final ratio = photo?.aspectRatio.toDouble() ?? _upload?.aspectRatio ?? 1;
    return _Polaroid(
      caption: _CaptionField(controller: _caption, onChanged: _writeCaption),
      menu: photo == null
          ? const _UploadingPill()
          : _PhotoMenu(
              onCover: page == 0 ? null : () => _makeCover(page),
              onRemove: () => _remove(page),
            ),
      piled: _count > 1,
      sticker: page == 0 ? const _CoverSticker() : null,
      // The print takes the shape of the photo it shows.
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: ratio.clamp(4 / 5, 4 / 3)),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        builder: (_, ratio, pages) => AspectRatio(aspectRatio: ratio, child: pages),
        child: PhotoPages(
          controller: _pages,
          count: _count,
          onChanged: (page) {
            if (!_sliding) setState(() => _show(page));
          },
          builder: (_, index) =>
              Semantics(image: true, label: 'Photo ${index + 1} of $_count', child: _image(index)),
        ),
      ),
    );
  }

  Widget _strip(int page) => Row(
    children: [
      Expanded(
        child: ClipRect(
          clipper: const _StripClip(),
          child: ReorderableListView.builder(
            scrollController: _thumbs,
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: _count,
            onReorderItem: _move,
            proxyDecorator: (child, _, _) =>
                Material(type: MaterialType.transparency, child: child),
            itemBuilder: (_, index) => ReorderableDelayedDragStartListener(
              key: ValueKey(_keyOf(index)),
              enabled: index < _photos.length,
              index: index,
              child: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: _SmallPrint(
                  image: _image(index, small: true),
                  busy: index >= _photos.length,
                  label: 'Show photo ${index + 1}',
                  tilt: const [-2.0, 1.5, -1.0][index % 3],
                  chosen: index == page,
                  cover: index == 0,
                  onTap: () => setState(() => _show(index)),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 10),
      SizedBox(
        width: 92,
        height: 76,
        child: DashedButton(
          radius: 14,
          onTap: _uploading ? null : _add,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_uploading)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.add_a_photo_outlined),
              const SizedBox(height: 4),
              Text(
                _uploading ? 'Uploading…' : 'Add photo',
                maxLines: 1,
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// Photos to look at, as the same prints: a strip of small ones, so it's clear at once how
/// many there are, over a taped polaroid with its caption.
class PhotoPrints extends StatefulWidget {
  const PhotoPrints({
    required this.photos,
    required this.kind,
    this.blurred = false,
    this.onReveal,
    super.key,
  });

  final List<({String image, String thumbnail, double aspectRatio, String caption})> photos;
  final KindEnum kind;

  /// Sensitive: not to be seen until [onReveal].
  final bool blurred;
  final VoidCallback? onReveal;

  @override
  State<PhotoPrints> createState() => _PhotoPrintsState();
}

class _PhotoPrintsState extends State<PhotoPrints> {
  final _pages = PageController();
  final _strip = ScrollController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    _strip.dispose();
    super.dispose();
  }

  void _show(int page) {
    setState(() => _page = page);
    // Straight there: the ones in between aren't picked.
    _pages.jumpToPage(page);
  }

  /// Swiped to: its small print comes into view.
  void _onPage(int page) {
    setState(() => _page = page);
    if (!_strip.hasClients) return;
    final strip = _strip.position;
    final to = ((page + 0.5) * _SmallPrint.extent - strip.viewportDimension / 2).clamp(
      0.0,
      strip.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) return _strip.jumpTo(to);
    unawaited(
      _strip.animateTo(to, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
    );
  }

  Widget _blur(Widget child) => ImageFiltered(
    enabled: widget.blurred,
    imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final page = _page < photos.length ? _page : 0;
    final photo = photos.elementAtOrNull(page);
    final caption = photo == null
        ? 'No photos yet'
        : widget.blurred
        ? ''
        : photo.caption;
    final print = _Polaroid(
      piled: photos.length > 1,
      caption: AnimatedSize(
        duration: still ? Duration.zero : const Duration(milliseconds: 200),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            caption,
            textAlign: TextAlign.center,
            style: AppTheme.handwriting.copyWith(
              color: photo == null ? colors.onSurfaceVariant : colors.onSurface,
            ),
          ),
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: (photo?.aspectRatio ?? 5 / 4).clamp(4 / 5, 4 / 3)),
            duration: still ? Duration.zero : const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            builder: (_, ratio, child) => AspectRatio(aspectRatio: ratio, child: child),
            child: photo == null
                ? ItemThumb(photoUrl: null, kind: widget.kind, iconSize: 48, radius: 0)
                : PhotoPages(
                    controller: _pages,
                    count: photos.length,
                    onChanged: _onPage,
                    builder: (_, index) => Semantics(
                      image: true,
                      label: 'Photo ${index + 1} of ${photos.length}',
                      child: _blur(
                        ItemThumb(
                          photoUrl: photos[index].image,
                          kind: widget.kind,
                          iconSize: 48,
                          radius: 0,
                        ),
                      ),
                    ),
                  ),
          ),
          if (widget.blurred && photo != null)
            TextButton.icon(
              onPressed: widget.onReveal,
              style: TextButton.styleFrom(
                backgroundColor: colors.surface.withValues(alpha: 0.88),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              icon: const Icon(Icons.visibility_off_outlined, size: 18),
              label: const Text('Sensitive · Tap to view'),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (photos.length > 1) ...[
          SizedBox(
            height: 84,
            child: ListView.builder(
              controller: _strip,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: photos.length,
              itemBuilder: (_, index) => Padding(
                padding: const EdgeInsets.only(right: 14),
                child: _SmallPrint(
                  image: _blur(
                    ItemThumb(
                      photoUrl: photos[index].thumbnail,
                      kind: widget.kind,
                      iconSize: 18,
                      radius: 3,
                    ),
                  ),
                  busy: false,
                  label: 'Show photo ${index + 1}',
                  tilt: const [-2.0, 1.5, -1.0][index % 3],
                  chosen: index == page,
                  cover: index == 0,
                  onTap: () => _show(index),
                ),
              ),
            ),
          ),
          const SizedBox(height: 34),
        ],
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: print),
          ),
        ),
      ],
    );
  }
}

/// A print with a white border, held by tape, its caption written underneath.
class _Polaroid extends StatelessWidget {
  const _Polaroid({
    required this.child,
    required this.caption,
    this.piled = false,
    this.menu,
    this.sticker,
  });

  final Widget child;
  final Widget caption;

  /// More of them underneath.
  final bool piled;

  /// Floats on the photo.
  final Widget? menu;
  final Widget? sticker;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    BoxDecoration paper(List<BoxShadow> shadow) => BoxDecoration(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      boxShadow: shadow,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (piled)
          Positioned.fill(
            child: Transform.rotate(
              angle: _turn(3),
              child: DecoratedBox(decoration: paper(paperShadow)),
            ),
          ),
        Transform.rotate(
          angle: _turn(-1.2),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                decoration: paper(const [
                  BoxShadow(color: Color(0x294A3420), blurRadius: 24, offset: Offset(0, 9)),
                ]),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        ClipRRect(borderRadius: BorderRadius.circular(4), child: child),
                        if (sticker case final sticker?)
                          Positioned(right: -18, bottom: 14, child: sticker),
                        if (menu case final menu?) Positioned(right: 8, top: 8, child: menu),
                      ],
                    ),
                    caption,
                  ],
                ),
              ),
              Positioned(
                top: -14,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Transform.rotate(
                      angle: _turn(-3),
                      child: const WashiTape(
                        color: Color(0xFFF2937E),
                        pattern: WashiPattern.stripes,
                        width: 112,
                        height: 28,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Written right on the print, like with a pen: no box around it.
class _CaptionField extends StatelessWidget {
  const _CaptionField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        key: const Key('caption'),
        controller: controller,
        onChanged: onChanged,
        textAlign: TextAlign.center,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        keyboardType: TextInputType.text,
        inputFormatters: [LengthLimitingTextInputFormatter(300)],
        minLines: 1,
        maxLines: 4,
        style: AppTheme.handwriting.copyWith(color: colors.onSurface),
        decoration: InputDecoration(
          hintText: 'Add caption (tap here)',
          hintStyle: AppTheme.handwriting.copyWith(color: colors.onSurfaceVariant),
          hintMaxLines: 1,
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}

/// In place of "Edit" until the server has the photo.
class _UploadingPill extends StatelessWidget {
  const _UploadingPill();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 44,
      padding: const EdgeInsets.fromLTRB(14, 0, 16, 0),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        boxShadow: paperShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2.2)),
          const SizedBox(width: 8),
          Text(
            'Uploading…',
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// "Edit" on a photo: what can be done with the picture itself.
class _PhotoMenu extends StatelessWidget {
  const _PhotoMenu({required this.onCover, required this.onRemove});

  /// Null on the cover itself.
  final VoidCallback? onCover;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    PopupMenuItem<VoidCallback> item(IconData icon, String label, VoidCallback action, Color ink) =>
        PopupMenuItem(
          value: action,
          child: Row(
            children: [
              Icon(icon, size: 22, color: ink),
              const SizedBox(width: 12),
              Flexible(
                child: Text(label, style: theme.textTheme.titleSmall?.copyWith(color: ink)),
              ),
            ],
          ),
        );
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Edit photo',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (onCover case final onCover?)
          item(Icons.star_outline_rounded, 'Make it the cover', onCover, colors.onSurface),
        item(Icons.delete_outline_rounded, 'Remove photo', onRemove, colors.error),
      ],
      child: Container(
        height: 44,
        padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [
            BoxShadow(color: Color(0x404A3420), blurRadius: 12, offset: Offset(0, 3)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_outlined, size: 19, color: colors.primary),
            const SizedBox(width: 6),
            Text('Edit', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

/// Whether the photo may really go.
Future<bool> _confirmRemove(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this photo?'),
        content: const Text('Its removal is noted in the history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    ) ??
    false;

class _CoverSticker extends StatelessWidget {
  const _CoverSticker();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: Transform.rotate(
        angle: _turn(5),
        child: Container(
          padding: const EdgeInsets.fromLTRB(9, 6, 13, 6),
          decoration: BoxDecoration(
            color: colors.tertiary,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: paperShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded, size: 18, color: colors.onTertiary),
              const SizedBox(width: 4),
              Text(
                'Cover',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: colors.onTertiary, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Room for the tilt, the ring and the star, but not for prints under "Add photo".
class _StripClip extends CustomClipper<Rect> {
  const _StripClip();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-12, -12, size.width, size.height + 12);

  @override
  bool shouldReclip(_StripClip old) => false;
}

class _SmallPrint extends StatelessWidget {
  const _SmallPrint({
    required this.image,
    required this.busy,
    required this.label,
    required this.tilt,
    required this.chosen,
    required this.cover,
    required this.onTap,
  });

  /// How much of the strip one takes, the space after it included.
  static const extent = 80.0;

  final Widget image;

  /// Still uploading.
  final bool busy;
  final String label;
  final double tilt;
  final bool chosen;
  final bool cover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      label: cover ? '$label, the cover' : label,
      child: GestureDetector(
        onTap: onTap,
        child: Transform.rotate(
          angle: _turn(tilt),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 66,
                height: 76,
                padding: const EdgeInsets.fromLTRB(5, 5, 5, 14),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(7),
                  boxShadow: chosen
                      ? [BoxShadow(color: colors.tertiary, spreadRadius: 3)]
                      : paperShadow,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    image,
                    if (busy)
                      const Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        ),
                      ),
                  ],
                ),
              ),
              if (cover)
                Positioned(
                  left: -6,
                  top: -6,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: colors.tertiary,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: Icon(Icons.star_rounded, size: 15, color: colors.onTertiary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
