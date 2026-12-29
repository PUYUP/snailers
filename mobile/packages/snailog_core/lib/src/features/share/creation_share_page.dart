import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/hobbies.dart';
import 'share_look.dart';
import 'share_studio.dart';
import '../../ui/packs/pack.dart';
import '../../i18n/tr.dart';

typedef SharedPhoto = ({String image, String thumbnail, double aspectRatio});

/// A creation of mine as a picture to share: one of its photos, framed.
class CreationSharePage extends ConsumerStatefulWidget {
  const CreationSharePage({
    required this.name,
    required this.photos,
    this.made,
    this.first = 0,
    this.pack,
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

  static Future<void> open(
    BuildContext context, {
    required String name,
    required List<SharedPhoto> photos,
    DateTime? made,
    int first = 0,
    WashiPack? pack,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          CreationSharePage(name: name, photos: photos, made: made, first: first, pack: pack),
    ),
  );

  @override
  ConsumerState<CreationSharePage> createState() => _CreationSharePageState();
}

class _CreationSharePageState extends ConsumerState<CreationSharePage> {
  late int _photo = widget.first;
  int _paper = 0;
  ShareShape _shape = ShareShape.story;

  @override
  Widget build(BuildContext context) {
    final photo = widget.photos[_photo];
    final handle = ref.watch(myProfileProvider).value?.handle;
    final pack = widget.pack ?? WashiPack.everyday;
    final papers = [if (!pack.isEveryday) (pack.paper, pack.tapes.first.color), ...sharePapers];
    return ShareStudio(
      photo: photo.image,
      sample: _Photo(photo.thumbnail),
      picture: PackScope(
        pack: pack,
        paper: _paper == 0,
        child: _Picture(
          look: ref.watch(shareLookProvider),
          shape: _shape,
          paper: papers[_paper],
          name: widget.name,
          photo: photo,
          made: widget.made,
          signature: [ref.watch(hobbyProvider).appName, if (handle != null) '@$handle'].join(' · '),
        ),
      ),
      options: [
        if (widget.photos.length > 1)
          SizedBox(
            height: 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => Semantics(
                button: true,
                selected: index == _photo,
                label: tr('Photo {x}', {'x': index + 1}),
                child: GestureDetector(
                  onTap: () => setState(() => _photo = index),
                  child: Container(
                    width: 52,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: index == _photo
                            ? Theme.of(context).colorScheme.onSurface
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: _Photo(widget.photos[index].thumbnail),
                    ),
                  ),
                ),
              ),
            ),
          ),
        PaperAndShape(
          pack: pack.isEveryday ? null : pack,
          paper: _paper,
          shape: _shape,
          onPaper: (paper) => setState(() => _paper = paper),
          onShape: (shape) => setState(() => _shape = shape),
        ),
      ],
    );
  }
}

/// The photo from its [url], over a smaller one that's there sooner.
class _Photo extends StatelessWidget {
  const _Photo(this.url, {this.sooner});

  final String url;
  final String? sooner;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: AppTheme.sand),
      for (final one in [?sooner, url])
        Image(
          image: sharedPhoto(context, one),
          key: ValueKey(one),
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
    ],
  );
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.look,
    required this.shape,
    required this.paper,
    required this.name,
    required this.photo,
    required this.made,
    required this.signature,
  });

  final ShareLook look;
  final ShareShape shape;
  final SharePaper paper;
  final String name;
  final SharedPhoto photo;
  final DateTime? made;
  final String signature;

  Widget _written(String text, {required double size, Color? ink, int lines = 2}) => Text(
    text,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.center,
    style: AppTheme.handwritten(
      fontSize: size,
      height: 1.05,
      color: ink ?? LookBackdrop.inkOf(look),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tall = shape == ShareShape.story;
    final vintage = look == ShareLook.vintage;
    // As large as fits with its frame, a little askew, in its own proportions unless
    // it's a very long one.
    final framed = LayoutBuilder(
      builder: (context, box) {
        final edge = FramedPhoto.edge(look);
        final lean = look == ShareLook.vintage ? 0.0 : 18.0;
        final room = Size(
          math.max(40, box.maxWidth - edge.horizontal - lean),
          math.max(40, box.maxHeight - edge.vertical - lean),
        );
        final ratio = photo.aspectRatio.clamp(0.6, 1.8);
        final width = math.min(room.width, room.height * ratio);
        return Center(
          heightFactor: 1,
          child: FramedPhoto(
            look: look,
            size: Size(width, width / ratio),
            tape: paper.$2,
            caption: _written(name, size: 31, ink: AppTheme.ink, lines: 1),
            child: _Photo(photo.image, sooner: photo.thumbnail),
          ),
        );
      },
    );
    final words = [
      if (look != ShareLook.polaroid) ...[
        SizedBox(height: tall ? 26 : 16),
        _written(name, size: tall ? 38 : 31, lines: tall ? 2 : 1),
      ],
      if (made case final made? when vintage)
        _written(
          MaterialLocalizations.of(context).formatShortDate(made.toLocal()),
          size: tall ? 24 : 21,
          lines: 1,
        ),
    ];
    final signed = LookSignature(signature, ink: LookBackdrop.inkOf(look));
    return LookBackdrop(
      look: look,
      size: shape.size,
      paper: paper,
      child: Padding(
        padding: vintage
            ? EdgeInsets.fromLTRB(20, tall ? 34 : 18, 20, 14)
            : EdgeInsets.fromLTRB(22, tall ? 40 : 22, 22, 18),
        child: Column(
          children: [
            Expanded(
              child: vintage
                  ? AgedSheet(
                      padding: EdgeInsets.fromLTRB(14, 14, 14, tall ? 12 : 6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(child: framed),
                          ...words,
                        ],
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(child: framed),
                        ...words,
                      ],
                    ),
            ),
            SizedBox(height: tall ? 18 : 12),
            signed,
          ],
        ),
      ),
    );
  }
}
