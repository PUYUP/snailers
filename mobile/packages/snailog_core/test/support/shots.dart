import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where to leave pictures of the screen, to look at: `--dart-define=SHOTS=/some/folder`.
/// Without that nothing is drawn.
const shots = String.fromEnvironment('SHOTS');

/// The letters of the app, for a picture that's looked at; [always] where it matters how wide
/// words are.
Future<void> loadLetters({bool always = false}) async {
  if (shots.isEmpty && !always) return;
  for (final file in ['Caveat', 'PlusJakartaSans']) {
    final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
    await (FontLoader(
      'packages/snailog_core/$file',
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
  final icons = File(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (!icons.existsSync()) return;
  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

/// What's on the screen now, as `name.png`.
Future<void> shot(WidgetTester tester, String name) async {
  if (shots.isEmpty) return;
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(view.paintBounds, pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}
