import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A photo from the server, in memory only as sharp as this screen can show it. As it's
/// stored it takes 17 MB there: a few of them and the phone throws away what was just seen,
/// or the app. A picture that's made for elsewhere wants it [atLeast] this sharp.
ImageProvider netPicture(BuildContext context, String url, {int atLeast = 0}) {
  final across = View.of(context).physicalSize.shortestSide;
  // In steps, so that a window that's made a little larger doesn't read them all again.
  final steps = ((across * 4 / 3) / 480).ceil().clamp(2, 5);
  final longest = math.max(atLeast, steps * 480);
  return ResizeImage(
    pictureAt(context, url),
    width: longest,
    height: longest,
    policy: ResizeImagePolicy.fit,
  );
}

/// As sharp as it is: from the phone if it's kept here, else from the net.
ImageProvider pictureAt(BuildContext context, String url) =>
    PictureScope.maybeOf(context)?.find(url) ?? NetworkImage(url);

/// Knows which pictures this phone has itself.
class PictureScope extends InheritedWidget {
  const PictureScope({required this.find, required super.child, super.key});

  /// Null for one that only the net has.
  final ImageProvider? Function(String url) find;

  static PictureScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PictureScope>();

  @override
  bool updateShouldNotify(PictureScope old) => false;
}
