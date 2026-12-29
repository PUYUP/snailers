import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/washi.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import '../../../i18n/tr.dart';

/// Asks for a photo to add; tests hand one over instead.
final photoPickerProvider = Provider<Future<XFile?> Function(BuildContext)>((_) => pickItemPhoto);

/// The same for a few of them at once.
final photosPickerProvider = Provider<Future<List<XFile>> Function(BuildContext, int most)>(
  (_) =>
      (context, most) => pickPhotos(context, most: most),
);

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

  /// Known once the server has it.
  String? id;

  String get key => id ?? 'upload';
}

/// An item's photos: a strip of small ones to pick, reorder (hold and drag) or add to, then
/// the picked one as a taped polaroid. These are saved right away; captions wait for Save.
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

  /// A photo as it's stored, or straight from the phone while it's new.
  Widget _image(int index, {bool small = false, BoxFit fit = BoxFit.cover}) {
    final photo = _photos.elementAtOrNull(index);
    final stored = ItemThumb(
      photoUrl: small ? photo?.thumbnail : photo?.image,
      kind: widget.item.kind,
      iconSize: small ? 18 : 48,
      radius: small ? 3 : 0,
      fit: fit,
    );
    final bytes = photo == null ? _upload?.bytes : _local[photo.id];
    if (bytes == null) return stored;
    return ClipRRect(
      borderRadius: BorderRadius.circular(small ? 3 : 0),
      child: Image.memory(
        bytes,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: small ? 200 : 1200,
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
    if (ok && mounted) _say(tr('This is the cover now'));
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
        // First of all: how many there are, and where to add one.
        if (_count > 0) ...[
          _Strip(adding: _uploading, onAdd: _add, prints: _prints(page)),
          const SizedBox(height: 34),
        ],
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _count == 0 ? _FirstPhoto(onAdd: _add) : _polaroid(page),
            ),
          ),
        ),
        if (_count > 1) ...[
          const SizedBox(height: 22),
          Text(
            tr('Hold and drag a small one to reorder.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  Widget _polaroid(int page) {
    final photo = _photos.elementAtOrNull(page);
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
      child: AspectRatio(
        aspectRatio: _printRatio,
        child: PhotoPages(
          controller: _pages,
          count: _count,
          onChanged: (page) {
            if (!_sliding) setState(() => _show(page));
          },
          builder: (_, index) => Semantics(
            image: true,
            label: tr('Photo {x} of {count}', {'x': index + 1, 'count': _count}),
            child: _Whole(
              photo: _image(index, fit: BoxFit.contain),
              behind: _image(index, small: true),
            ),
          ),
        ),
      ),
    );
  }

  Widget _prints(int page) => ReorderableListView.builder(
    scrollController: _thumbs,
    scrollDirection: Axis.horizontal,
    shrinkWrap: true,
    buildDefaultDragHandles: false,
    clipBehavior: Clip.none,
    padding: const EdgeInsets.symmetric(vertical: 4),
    itemCount: _count,
    onReorderItem: _move,
    proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
    itemBuilder: (_, index) => ReorderableDelayedDragStartListener(
      key: ValueKey(_keyOf(index)),
      enabled: index < _photos.length,
      index: index,
      child: Padding(
        padding: const EdgeInsets.only(right: 14),
        child: _SmallPrint(
          image: _image(index, small: true),
          busy: index >= _photos.length,
          label: tr('Show photo {x}', {'x': index + 1}),
          tilt: _tilts[index % 3],
          chosen: index == page,
          cover: index == 0,
          onTap: () => setState(() => _show(index)),
        ),
      ),
    ),
  );
}

/// An empty print to put the first photo on.
class _FirstPhoto extends StatelessWidget {
  const _FirstPhoto({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => _Polaroid(
    caption: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        tr('Your first photo goes here'),
        textAlign: TextAlign.center,
        style: AppTheme.handwritten(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
    child: AspectRatio(
      aspectRatio: _printRatio,
      child: Material(
        color: AppTheme.butter.of(context),
        child: InkWell(
          onTap: onAdd,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add_a_photo_outlined, size: 44, color: AppTheme.ink),
              const SizedBox(height: 12),
              Text(
                tr('Add photo'),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The shape of the big print while photos are put in order.
const _printRatio = 4 / 3;

/// Small prints lie a little askew.
const _tilts = [-2.0, 1.5, -1.0];

/// All of a photo, whatever its shape; what's left of the print is filled with a blur of it.
class _Whole extends StatelessWidget {
  const _Whole({required this.photo, required this.behind});

  final Widget photo;
  final Widget behind;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            // Larger than the print: the blur fades out past its edges.
            child: Transform.scale(scale: 1.35, child: ExcludeSemantics(child: behind)),
          ),
        ),
        photo,
      ],
    ),
  );
}

/// The small prints, then "Add photo": right after the last one, and always in view however
/// many there are.
class _Strip extends StatelessWidget {
  const _Strip({required this.prints, required this.onAdd, this.adding = false});

  /// A list that scrolls sideways, as wide as what's in it.
  final Widget prints;
  final VoidCallback onAdd;
  final bool adding;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 84,
    child: Row(
      children: [
        Flexible(
          child: ClipRect(clipper: const _StripClip(), child: prints),
        ),
        SizedBox(
          // Three small ones and this fit side by side on a common phone.
          width: 80,
          height: 76,
          child: DashedButton(
            key: const Key('add-photo'),
            radius: 14,
            onTap: adding ? null : onAdd,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (adding)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(Icons.add_a_photo_outlined),
                const SizedBox(height: 4),
                Text(
                  adding ? tr('Uploading…') : tr('Add photo'),
                  maxLines: 1,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// The photos of an item that's still being added, in the same places: the small ones and
/// "Add photo" on top, the picked one big. Only on the phone until the item is saved.
class NewPhotos extends StatefulWidget {
  const NewPhotos({
    required this.photos,
    required this.onAdd,
    required this.onCover,
    required this.onRemove,
    super.key,
  });

  final List<Uint8List> photos;
  final VoidCallback onAdd;
  final ValueChanged<int> onCover;
  final ValueChanged<int> onRemove;

  @override
  State<NewPhotos> createState() => _NewPhotosState();
}

class _NewPhotosState extends State<NewPhotos> {
  final _pages = PageController();
  final _thumbs = ScrollController();
  late int _count = widget.photos.length;
  int _page = 0;

  @override
  void didUpdateWidget(NewPhotos old) {
    super.didUpdateWidget(old);
    final count = widget.photos.length;
    // The one just added is picked.
    if (count > _count) _show(count - 1);
    if (count < _count) _show(math.max(0, math.min(_page, count - 1)));
    _count = count;
  }

  @override
  void dispose() {
    _pages.dispose();
    _thumbs.dispose();
    super.dispose();
  }

  void _show(int page) {
    _page = page;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pages.hasClients && _pages.page?.round() != page) _pages.jumpToPage(page);
      if (!_thumbs.hasClients) return;
      final strip = _thumbs.position;
      _thumbs.jumpTo(
        ((page + 0.5) * _SmallPrint.extent - strip.viewportDimension / 2).clamp(
          0.0,
          strip.maxScrollExtent,
        ),
      );
    });
  }

  Widget _image(int index, {bool small = false, BoxFit fit = BoxFit.cover}) => Image.memory(
    widget.photos[index],
    fit: fit,
    width: double.infinity,
    height: double.infinity,
    cacheWidth: small ? 200 : 1200,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => ColoredBox(color: AppTheme.sand.of(context)),
  );

  @override
  Widget build(BuildContext context) {
    final count = widget.photos.length;
    if (count == 0) return _FirstPhoto(onAdd: widget.onAdd);
    final page = math.min(_page, count - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Strip(
          onAdd: widget.onAdd,
          prints: ListView.builder(
            controller: _thumbs,
            scrollDirection: Axis.horizontal,
            shrinkWrap: true,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: count,
            itemBuilder: (_, index) => Padding(
              padding: const EdgeInsets.only(right: 14),
              child: _SmallPrint(
                image: _image(index, small: true),
                busy: false,
                label: tr('Show photo {x}', {'x': index + 1}),
                tilt: _tilts[index % 3],
                chosen: index == page,
                cover: index == 0,
                onTap: () => setState(() => _show(index)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 34),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _Polaroid(
                piled: count > 1,
                caption: const SizedBox(height: 30),
                sticker: page == 0 ? const _CoverSticker() : null,
                menu: _PhotoMenu(
                  onCover: page == 0
                      ? null
                      : () {
                          setState(() => _show(0)); // it goes to the front
                          widget.onCover(page);
                        },
                  onRemove: () => widget.onRemove(page),
                ),
                child: AspectRatio(
                  aspectRatio: _printRatio,
                  child: PhotoPages(
                    controller: _pages,
                    count: count,
                    onChanged: (page) => setState(() => _show(page)),
                    builder: (_, index) => Semantics(
                      image: true,
                      label: tr('Photo {x} of {count}', {'x': index + 1, 'count': count}),
                      child: _Whole(
                        photo: _image(index, fit: BoxFit.contain),
                        behind: _image(index, small: true),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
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
        ? tr('No photos yet')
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
            style: AppTheme.handwritten(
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
                      label: tr('Photo {x} of {length}', {'x': index + 1, 'length': photos.length}),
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
              label: Text(tr('Sensitive · Tap to view')),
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
                  label: tr('Show photo {x}', {'x': index + 1}),
                  tilt: _tilts[index % 3],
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
        style: AppTheme.handwritten(color: colors.onSurface),
        decoration: InputDecoration(
          hintText: tr('Add caption (tap here)'),
          hintStyle: AppTheme.handwritten(color: colors.onSurfaceVariant),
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
            tr('Uploading…'),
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
      tooltip: tr('Edit photo'),
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (onCover case final onCover?)
          item(Icons.star_outline_rounded, tr('Make it the cover'), onCover, colors.onSurface),
        item(Icons.delete_outline_rounded, tr('Remove photo'), onRemove, colors.error),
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
            Text(
              tr('Edit'),
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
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
        title: Text(tr('Remove this photo?')),
        content: Text(tr('Its removal is noted in the history.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Remove'))),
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
                tr('Cover'),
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
      label: cover ? tr('{label}, the cover', {'label': label}) : label,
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
