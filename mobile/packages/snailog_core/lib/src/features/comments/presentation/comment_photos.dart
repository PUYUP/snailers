import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/network/photo_upload.dart' show PreparedPhoto;
import '../../../i18n/tr.dart';
import '../../../ui/near.dart';
import '../../../ui/net_picture.dart';

typedef LookPhoto = ({String image, String thumbnail, double aspectRatio});

/// The photos that go with something said: one as it is, or a few side by side to push along.
/// They can be past the edge on the left, over the line to who answers.
class PhotoStrip extends StatelessWidget {
  const PhotoStrip({
    required this.photos,
    this.meanwhile = const [],
    this.height = 210,
    this.onTap,
    super.key,
  });

  final List<LookPhoto> photos;

  /// The same ones, from this phone, until they're here.
  final List<PreparedPhoto> meanwhile;
  final double height;

  /// Instead of showing them over the whole screen.
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) => _strip(
    [for (final photo in photos) photo.aspectRatio],
    (index) => _Print(
      image: pictureAt(context, photos[index].thumbnail),
      meanwhile: meanwhile.elementAtOrNull(index),
      onTap: () => switch (onTap) {
        null => unawaited(PhotoLook.open(context, photos, index)),
        final open => open(index),
      },
    ),
    height,
  );
}

/// The same for photos that are only on this phone yet.
class WaitingPhotos extends StatelessWidget {
  const WaitingPhotos(this.photos, {this.height = 210, super.key});

  final List<PreparedPhoto> photos;
  final double height;

  @override
  Widget build(BuildContext context) => _strip(
    [for (final photo in photos) photo.aspectRatio],
    (index) => _Print(meanwhile: photos[index]),
    height,
  );
}

Widget _strip(List<double> shapes, Widget Function(int index) print, double height) {
  const margin = EdgeInsets.only(right: 16);
  if (shapes case [final shape]) {
    return Padding(
      padding: margin,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * 1.35),
          child: AspectRatio(aspectRatio: shape.clamp(0.6, 2.2), child: print(0)),
        ),
      ),
    );
  }
  return SizedBox(
    height: height,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      padding: margin,
      itemCount: shapes.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, index) =>
          AspectRatio(aspectRatio: shapes[index].clamp(0.6, 1.5), child: print(index)),
    ),
  );
}

class _Print extends StatelessWidget {
  const _Print({this.image, this.meanwhile, this.onTap});

  final ImageProvider? image;
  final PreparedPhoto? meanwhile;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(
          color: colors.surfaceContainerLow,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (meanwhile case final photo?)
                Image.memory(
                  photo.thumbnail,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => const SizedBox(),
                ),
              if (image case final image?)
                Image(
                  image: image,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => const SizedBox(),
                ),
              Semantics(
                image: true,
                label: tr('Photo'),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Photos over the whole screen: to swipe through, and to look at from close by. Pulled up or
/// down they go away again.
class PhotoLook extends StatefulWidget {
  const PhotoLook({required this.photos, this.first = 0, super.key});

  final List<LookPhoto> photos;
  final int first;

  static Future<void> open(BuildContext context, List<LookPhoto> photos, int first) =>
      Navigator.of(context, rootNavigator: true).push<void>(
        PageRouteBuilder(
          opaque: false,
          fullscreenDialog: true,
          pageBuilder: (_, _, _) => PhotoLook(photos: photos, first: first),
          transitionsBuilder: (_, coming, _, child) =>
              FadeTransition(opacity: coming, child: child),
        ),
      );

  @override
  State<PhotoLook> createState() => _PhotoLookState();
}

class _PhotoLookState extends State<PhotoLook> {
  late final _pages = PageController(initialPage: widget.first);
  late int _page = widget.first;
  bool _near = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    final look = Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pages,
            physics: _near ? const NeverScrollableScrollPhysics() : null,
            onPageChanged: (page) => setState(() => _page = page),
            itemCount: photos.length,
            itemBuilder: (context, index) => Near(
              onNear: (near) => setState(() => _near = near),
              child: AspectRatio(
                aspectRatio: photos[index].aspectRatio,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // The small one is here already.
                    Image(
                      image: pictureAt(context, photos[index].thumbnail),
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => const SizedBox(),
                    ),
                    Image(
                      image: netPicture(context, photos[index].image),
                      fit: BoxFit.cover,
                      semanticLabel: tr('Photo'),
                      errorBuilder: (_, _, _) => const SizedBox(),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    IconButton.filled(
                      tooltip: tr('Close'),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                    const Spacer(),
                    if (photos.length > 1)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          '${_page + 1} / ${photos.length}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Dismissible(
      key: const Key('photo-look'),
      direction: _near ? DismissDirection.none : DismissDirection.vertical,
      resizeDuration: null,
      onDismissed: (_) => Navigator.pop(context),
      child: look,
    );
  }
}
