import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';

double _turn(double degrees) => degrees * math.pi / 180;

/// A creation's photos as a taped polaroid, over a strip of small ones to pick, reorder
/// (hold and drag) or add to. Each change is saved right away.
class CreationPhotos extends ConsumerStatefulWidget {
  const CreationPhotos({required this.item, super.key});

  final ItemDetail item;

  @override
  ConsumerState<CreationPhotos> createState() => _CreationPhotosState();
}

class _CreationPhotosState extends ConsumerState<CreationPhotos> {
  final _pages = PageController();
  late List<Photo> _photos = widget.item.photos;
  int _page = 0;
  bool _uploading = false;

  @override
  void didUpdateWidget(CreationPhotos old) {
    super.didUpdateWidget(old);
    if (identical(old.item, widget.item)) return;
    final showing = _photos.elementAtOrNull(_page)?.id;
    _photos = widget.item.photos;
    // Stay on the same photo, wherever it moved to.
    final now = _photos.indexWhere((photo) => photo.id == showing);
    _show(now < 0 ? 0 : now);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(int page) {
    _page = page;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients && _pages.page?.round() != _page) _pages.jumpToPage(_page);
    });
  }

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

  Future<void> _move(int from, int to) async {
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

  void _open(int index) => unawaited(
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PhotoSheet(
        itemId: widget.item.id,
        photo: _photos[index],
        isCover: index == 0,
        position: '${index + 1} of ${_photos.length}',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = _page < _photos.length ? _page : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _photos.isEmpty ? _empty() : _polaroid(page),
            ),
          ),
        ),
        if (_photos.isNotEmpty) ...[
          const SizedBox(height: 26),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SizedBox(height: 84, child: _strip(page)),
            ),
          ),
          if (_photos.length > 1) ...[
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
    caption: 'Your first photo goes here',
    faint: true,
    child: AspectRatio(
      aspectRatio: 5 / 4,
      child: Material(
        color: AppTheme.butter,
        child: InkWell(
          onTap: _uploading ? null : _add,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_uploading)
                const CircularProgressIndicator(strokeWidth: 2.4)
              else
                const Icon(Icons.add_a_photo_outlined, size: 44, color: AppTheme.ink),
              const SizedBox(height: 12),
              Text(
                _uploading ? 'Uploading…' : 'Add photo',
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
    final photo = _photos[page];
    final caption = photo.caption;
    return _Polaroid(
      caption: caption.isEmpty ? 'Add a caption' : caption,
      faint: caption.isEmpty,
      onCaption: () => _open(page),
      piled: _photos.length > 1,
      sticker: page == 0 ? const _CoverSticker() : null,
      // The print takes the shape of the photo it shows.
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: photo.aspectRatio.toDouble().clamp(4 / 5, 4 / 3)),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        builder: (_, ratio, pages) => AspectRatio(aspectRatio: ratio, child: pages),
        child: PhotoPages(
          controller: _pages,
          count: _photos.length,
          onChanged: (page) => setState(() => _page = page),
          builder: (_, index) => Semantics(
            button: true,
            label: 'Photo ${index + 1} of ${_photos.length}',
            child: GestureDetector(
              onTap: () => _open(index),
              child: ItemThumb(photoUrl: _photos[index].image, kind: widget.item.kind, radius: 0),
            ),
          ),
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
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: _photos.length,
            onReorderItem: _move,
            proxyDecorator: (child, _, _) =>
                Material(type: MaterialType.transparency, child: child),
            itemBuilder: (_, index) => ReorderableDelayedDragStartListener(
              key: ValueKey(_photos[index].id),
              index: index,
              child: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: _SmallPrint(
                  photo: _photos[index],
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

/// A print with a white border, held by tape, its caption written underneath.
class _Polaroid extends StatelessWidget {
  const _Polaroid({
    required this.child,
    required this.caption,
    this.faint = false,
    this.piled = false,
    this.onCaption,
    this.sticker,
  });

  final Widget child;
  final String caption;

  /// Nothing written yet: [caption] is only an invitation.
  final bool faint;

  /// More of them underneath.
  final bool piled;
  final VoidCallback? onCaption;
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
                      ],
                    ),
                    InkWell(
                      onTap: onCaption,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 58),
                        child: Center(
                          heightFactor: 1,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: AppTheme.handwriting.copyWith(
                                color: faint ? colors.onSurfaceVariant : colors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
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
    required this.photo,
    required this.label,
    required this.tilt,
    required this.chosen,
    required this.cover,
    required this.onTap,
  });

  final Photo photo;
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
                child: ItemThumb(
                  photoUrl: photo.thumbnail,
                  kind: KindEnum.creation,
                  iconSize: 18,
                  radius: 3,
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

/// One photo up close: write its caption, make it the cover, remove it.
class PhotoSheet extends ConsumerStatefulWidget {
  const PhotoSheet({
    required this.itemId,
    required this.photo,
    required this.isCover,
    this.position,
    super.key,
  });

  final String itemId;
  final Photo photo;
  final bool isCover;

  /// "2 of 3".
  final String? position;

  @override
  ConsumerState<PhotoSheet> createState() => _PhotoSheetState();
}

class _PhotoSheetState extends ConsumerState<PhotoSheet> {
  late final _caption = TextEditingController(text: widget.photo.caption);
  bool _busy = false;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function(CollectionActions actions) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await runAction(context, () => action(ref.read(collectionActionsProvider)));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  Future<void> _save() => _do(
    (actions) => actions.updatePhoto(
      widget.itemId,
      widget.photo.id,
      PatchedPhotoUpdateRequest(caption: _caption.text.trim()),
    ),
  );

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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final position = widget.position;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 14, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Transform.rotate(
                angle: _turn(-1),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 320,
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: const [
                          BoxShadow(color: Color(0x2E4A3420), blurRadius: 22, offset: Offset(0, 7)),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AspectRatio(
                            aspectRatio: widget.photo.aspectRatio.toDouble().clamp(1.0, 4 / 3),
                            child: ItemThumb(
                              photoUrl: widget.photo.image,
                              kind: KindEnum.creation,
                              radius: 4,
                            ),
                          ),
                          TextField(
                            key: const Key('caption'),
                            controller: _caption,
                            textAlign: TextAlign.center,
                            style: AppTheme.handwriting.copyWith(color: colors.onSurface),
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: TextInputAction.done,
                            minLines: 1,
                            maxLines: 2,
                            onSubmitted: (_) => _save(),
                            decoration: InputDecoration(
                              hintText: 'Write a caption',
                              hintStyle: AppTheme.handwriting.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Positioned(
                      top: -14,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: WashiTape(
                            color: Color(0xFF6FAFB8),
                            pattern: WashiPattern.stripes,
                            width: 104,
                            height: 28,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              [
                'Tap the words to change the caption.',
                if (position != null) 'Photo $position.',
              ].join(' '),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (!widget.isCover) ...[
                  Expanded(
                    child: _BigChoice(
                      icon: Icons.star_outline_rounded,
                      label: 'Make it the cover',
                      color: AppTheme.butter,
                      onTap: () => _do(
                        (actions) => actions.updatePhoto(
                          widget.itemId,
                          widget.photo.id,
                          const PatchedPhotoUpdateRequest(position: 0),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: _BigChoice(
                    icon: Icons.delete_outline_rounded,
                    label: 'Remove photo',
                    color: AppTheme.rose,
                    onTap: _remove,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            PrimaryButton(label: 'Save caption', busy: _busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}

class _BigChoice extends StatelessWidget {
  const _BigChoice({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          child: Column(
            children: [
              Icon(icon, size: 26, color: AppTheme.ink),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
