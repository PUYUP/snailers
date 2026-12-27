import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Bark, cloth, a wall: a photo made into paper. [pixels] are its dots (rgba). Light that falls
/// unevenly over it is evened out, so that a corner isn't dark and the grain stays.
@visibleForTesting
({Uint8List pixels, int average}) evened(({Uint8List pixels, int width, int height}) photo) {
  final (:pixels, :width, :height) = photo;
  // How light each part is, on a coarse grid.
  final cell = math.max(8, math.max(width, height) ~/ 14);
  final (across, down) = ((width / cell).ceil(), (height / cell).ceil());
  final sums = Float64List(across * down * 3);
  final counts = Int32List(across * down);
  for (var y = 0; y < height; y += 2) {
    for (var x = 0; x < width; x += 2) {
      final (from, to) = ((y * width + x) * 4, (y ~/ cell) * across + x ~/ cell);
      for (var c = 0; c < 3; c++) {
        sums[to * 3 + c] += pixels[from + c];
      }
      counts[to]++;
    }
  }
  final all = [0.0, 0.0, 0.0];
  for (var i = 0; i < counts.length; i++) {
    for (var c = 0; c < 3; c++) {
      sums[i * 3 + c] /= math.max(1, counts[i]);
      all[c] += sums[i * 3 + c] / counts.length;
    }
  }
  final out = Uint8List(pixels.length);
  for (var y = 0; y < height; y++) {
    final v = (y / cell - 0.5).clamp(0.0, down - 1.0);
    final (y0, fy) = (v.floor(), v - v.floor());
    final y1 = math.min(down - 1, y0 + 1);
    for (var x = 0; x < width; x++) {
      final u = (x / cell - 0.5).clamp(0.0, across - 1.0);
      final (x0, fx) = (u.floor(), u - u.floor());
      final x1 = math.min(across - 1, x0 + 1);
      final at = (y * width + x) * 4;
      for (var c = 0; c < 3; c++) {
        final top =
            sums[(y0 * across + x0) * 3 + c] * (1 - fx) + sums[(y0 * across + x1) * 3 + c] * fx;
        final low =
            sums[(y1 * across + x0) * 3 + c] * (1 - fx) + sums[(y1 * across + x1) * 3 + c] * fx;
        final around = top * (1 - fy) + low * fy;
        // The grain whole, of the light around it a little.
        out[at + c] = (all[c] + (pixels[at + c] - around) + (around - all[c]) * 0.3).round().clamp(
          0,
          255,
        );
      }
      out[at + 3] = 255;
    }
  }
  final [r, g, b] = [for (final one in all) one.round().clamp(0, 255)];
  return (pixels: out, average: 0xFF000000 | r << 16 | g << 8 | b);
}

/// [photo] as paper, and the colour it has from afar.
Future<({ui.Image image, ui.Color average})> paperOf(ui.Image photo) async {
  final bytes = (await photo.toByteData())!.buffer.asUint8List();
  final made = await compute(evened, (pixels: bytes, width: photo.width, height: photo.height));
  final read = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    made.pixels,
    photo.width,
    photo.height,
    ui.PixelFormat.rgba8888,
    read.complete,
  );
  return (image: await read.future, average: ui.Color(made.average));
}

/// The part of [picture] that fills [page]; from nearer with [zoom], and moved to [middle]
/// (0 to 1 across and down the picture).
ui.Rect paperPart(
  ui.Size picture,
  ui.Size page, {
  double zoom = 1,
  ui.Offset middle = const ui.Offset(0.5, 0.5),
}) {
  final fit = math.min(picture.width / page.width, picture.height / page.height) / zoom;
  final (w, h) = (page.width * fit, page.height * fit);
  // Where it just fits, the room left can come out a hair below nothing.
  return ui.Rect.fromLTWH(
    (middle.dx * picture.width - w / 2).clamp(0.0, math.max(0.0, picture.width - w)),
    (middle.dy * picture.height - h / 2).clamp(0.0, math.max(0.0, picture.height - h)),
    w,
    h,
  );
}
