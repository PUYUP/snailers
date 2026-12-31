import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../../ui/washi.dart';
import '../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../share/share_look.dart';
import '../share/share_studio.dart';
import 'recaps.dart';

/// A page to look back on, always the same size: what's shared is what's seen.
class RecapSheet extends StatelessWidget {
  const RecapSheet({
    required this.paper,
    required this.signature,
    required this.child,
    this.look = ShareLook.washi,
    super.key,
  });

  final SharePaper paper;
  final String signature;
  final ShareLook look;
  final Widget child;

  @override
  Widget build(BuildContext context) => LookPage(
    look: look,
    size: ShareShape.story.size,
    paper: paper,
    child: Column(
      children: [
        Expanded(
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(width: 308, child: child),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          signature,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

/// One of those pages lying on the screen, as large as fits.
class RecapOnTable extends StatelessWidget {
  const RecapOnTable({required this.sheet, super.key});

  final RecapSheet sheet;

  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: DecoratedBox(
          decoration: const BoxDecoration(boxShadow: paperShadow),
          child: ClipRect(child: sheet),
        ),
      ),
    ),
  );
}

/// One page to share, in the look they choose.
class RecapSharePage extends ConsumerWidget {
  const RecapSharePage({
    required this.paper,
    required this.signature,
    required this.prints,
    required this.child,
    super.key,
  });

  final SharePaper paper;
  final String signature;
  final List<RecapPrint> prints;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ShareStudio(
    photos: [for (final print in prints) ?print.url],
    sample: const SnailSample(),
    picture: RecapSheet(
      paper: paper,
      signature: signature,
      look: ref.watch(shareLookProvider),
      child: child,
    ),
  );
}

Widget recapWritten(String text, {double size = 40}) => Text(
  text,
  style: AppTheme.handwritten(fontSize: size, height: 1, color: AppTheme.ink),
);

Widget recapLarge(String text, {double size = 96}) => FittedBox(
  fit: BoxFit.scaleDown,
  child: Text(
    text,
    style: TextStyle(
      fontSize: size,
      height: 1.05,
      fontWeight: FontWeight.w800,
      color: AppTheme.ink,
    ),
  ),
);

/// Small photo prints lying across each other.
class RecapPrints extends StatelessWidget {
  const RecapPrints({required this.prints, required this.size, super.key});

  final List<RecapPrint> prints;
  final double size;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 6,
    runSpacing: 8,
    children: [
      for (final (index, print) in prints.indexed)
        Transform.rotate(
          angle: const [-5, 3, -2, 6, -4, 2][index % 6] * math.pi / 180,
          child: Container(
            width: size,
            height: size * 1.14,
            padding: const EdgeInsets.fromLTRB(5, 5, 5, 13),
            decoration: const BoxDecoration(color: AppTheme.print, boxShadow: paperShadow),
            child: switch (print.file) {
              final file? => ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: Image.file(
                  file,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorBuilder: (_, _, _) => ItemThumb(photoUrl: null, kind: print.kind, radius: 2),
                ),
              ),
              null => ItemThumb(photoUrl: print.url, kind: print.kind, radius: 2),
            },
          ),
        ),
    ],
  );
}
