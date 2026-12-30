import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import 'share_look.dart';

/// A photo or a page in its frame, on its paper, with whose it is.
class SharedPicture extends StatelessWidget {
  const SharedPicture({
    required this.look,
    required this.shape,
    required this.paper,
    required this.name,
    required this.aspectRatio,
    required this.photo,
    required this.made,
    required this.signature,
    super.key,
  });

  final ShareLook look;
  final ShareShape shape;
  final SharePaper paper;
  final String name;
  final double aspectRatio;
  final Widget photo;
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
        final ratio = aspectRatio.clamp(0.6, 1.8);
        final width = math.min(room.width, room.height * ratio);
        return Center(
          heightFactor: 1,
          child: FramedPhoto(
            look: look,
            size: Size(width, width / ratio),
            tape: paper.$2,
            caption: _written(name, size: 31, ink: AppTheme.ink, lines: 1),
            child: photo,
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
