import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Window widths where the layout changes (Material's window size classes).
abstract final class Breakpoints {
  /// From here up (tablets, and phones on their side): navigation rail, wider grids.
  static const medium = 600.0;
}

/// The widest a column of text, a form or a feed gets before margins take over.
const readableWidth = 720.0;

/// The same for a row that has the usual 20 on either side inside it.
const readableRow = readableWidth + 40;

/// [base] plus side margins that keep the content within [max] on a wide screen of
/// [width] (the window's, unless given). The margins stay part of the scroll view.
EdgeInsets readable(
  BuildContext context,
  EdgeInsets base, {
  double max = readableWidth,
  double? width,
}) {
  final available = width ?? MediaQuery.sizeOf(context).width;
  final extra = math.max(0.0, (available - max - base.horizontal) / 2);
  return base.copyWith(left: base.left + extra, right: base.right + extra);
}

/// Somebody reads with letters so large that what stands side by side goes below each other.
bool largeLetters(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 13;

/// Keeps [child] at most [max] wide, centred: for a card in a list.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({required this.child, this.max = readableWidth, super.key});

  final Widget child;
  final double max;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: max),
      child: child,
    ),
  );
}
