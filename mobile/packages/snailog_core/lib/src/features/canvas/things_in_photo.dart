import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// Something in a photo, cut out along its own edge; [at] is where it was.
typedef Found = ({Offset at, ui.Image picture});

const _channel = MethodChannel('snailog/things_in_photo');

/// The things in [photo], the largest first. The phone does it itself, the photo goes nowhere.
/// None when there's nothing to find, or when this phone can't.
Future<List<Found>> thingsIn(ui.Image photo, {VoidCallback? onDownloading}) async {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'downloading') onDownloading?.call();
  });
  try {
    // The page it's on can be left in the meantime.
    final (wide, high) = (photo.width, photo.height);
    final pixels = await photo.toByteData();
    if (pixels == null) return const [];
    final found = await _channel
        .invokeListMethod<Map<Object?, Object?>>('find', {
          'width': wide,
          'height': high,
          'pixels': pixels.buffer.asUint8List(),
        })
        .timeout(const Duration(seconds: 60));
    final things = <Found>[];
    for (final one in found ?? const <Map<Object?, Object?>>[]) {
      final (width, height) = (one['width']! as int, one['height']! as int);
      // Crumbs aren't stickers.
      if (width < 30 || height < 30) continue;
      final read = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        one['pixels']! as Uint8List,
        width,
        height,
        ui.PixelFormat.rgba8888,
        read.complete,
      );
      things.add((
        at: Offset((one['x']! as int).toDouble(), (one['y']! as int).toDouble()),
        picture: await read.future,
      ));
    }
    int size(Found one) => one.picture.width * one.picture.height;
    return things..sort((a, b) => size(b).compareTo(size(a)));
  } on PlatformException {
    return const [];
  } on MissingPluginException {
    return const [];
  } on TimeoutException {
    return const [];
  } finally {
    _channel.setMethodCallHandler(null);
  }
}
