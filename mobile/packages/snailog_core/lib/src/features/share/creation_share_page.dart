import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/packs/pack.dart';
import 'share_page.dart';
import 'share_studio.dart' show sharedPhoto;

typedef SharedPhoto = ({String image, String thumbnail, double aspectRatio});

/// Something of mine to send on: photos of it, as they are or framed, or its video.
class CreationSharePage extends StatelessWidget {
  const CreationSharePage({
    required this.name,
    required this.photos,
    this.made,
    this.first = 0,
    this.pack,
    this.onVideo,
    super.key,
  });

  final String name;

  /// At least one.
  final List<SharedPhoto> photos;

  /// When: an old album says so under the photo.
  final DateTime? made;

  /// The photo to start with.
  final int first;

  /// What it's dressed in: the first paper to choose. Null, or the everyday one: the papers
  /// everything can be shared on.
  final WashiPack? pack;

  /// To the video of how it was made: only what was made live has one.
  final void Function(BuildContext context)? onVideo;

  static Future<void> open(
    BuildContext context, {
    required String name,
    required List<SharedPhoto> photos,
    DateTime? made,
    int first = 0,
    WashiPack? pack,
    void Function(BuildContext context)? onVideo,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => CreationSharePage(
        name: name,
        photos: photos,
        made: made,
        first: first,
        pack: pack,
        onVideo: onVideo,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SharePage(
    name: name,
    made: made,
    first: first,
    pack: pack,
    onVideo: switch (onVideo) {
      final to? => (context, _) => to(context),
      null => null,
    },
    aboutVideo: tr('A short video of how it was made, photo after photo.'),
    items: [
      for (final (index, photo) in photos.indexed)
        ShareItem(
          label: tr('Photo {x}', {'x': index + 1}),
          aspectRatio: photo.aspectRatio,
          thumb: (context) => Image(
            image: sharedPhoto(context, photo.thumbnail),
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
          picture: (context) => sharedPhoto(context, photo.image),
        ),
    ],
  );
}
