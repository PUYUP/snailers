import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;

/// The picture in the file [bytes], [scale] times as large: that's asked once its size in dots
/// is known.
Future<ui.Image> decoded(Uint8List bytes, double Function(int width, int height) scale) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (width, height) {
      final by = scale(width, height);
      int dots(int side) => math.max(1, (side * by).round());
      return by == 1
          ? const ui.TargetImageSize()
          : ui.TargetImageSize(width: dots(width), height: dots(height));
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// With [longest] dots along its longest side, or as it is when it has fewer.
double Function(int width, int height) upTo(int longest) =>
    (width, height) => math.min(1, longest / math.max(width, height));

/// A photo to work on, [width] dots across. A very long one has fewer: it would fill the memory.
Future<ui.Image> photoOf(Uint8List bytes, int width) =>
    decoded(bytes, (wide, high) => math.min(width / wide, width * 2 / high));

/// Pictures for lists: read once they're painted, as small as they're shown, and only the last
/// ones that were looked at are kept. Someone can have hundreds of stickers, which would fill
/// the memory of a phone at the size a page needs them.
class SmallPictures extends ChangeNotifier {
  SmallPictures(this._read, {this._drawn, this.longest = 240, this.most = 240});

  /// The file of the picture called this; null when there's none.
  final Future<Uint8List?> Function(String id) _read;

  /// Those that come with the app are drawn instead.
  final ui.Image? Function(String id)? _drawn;

  /// In pixels, of the longest side.
  final int longest;
  final int most;

  /// The one looked at last at the end.
  final Map<String, ui.Image> _here = {};
  final Set<String> _asked = {};

  /// Those there was no file of.
  final Set<String> _missing = {};
  bool _closed = false;

  int get count => _here.length;

  ui.Image? call(String id) {
    if (_here.remove(id) case final image?) return _here[id] = image;
    if (_closed || !_asked.add(id)) return null;
    if (_drawn?.call(id) case final image?) {
      _keep(id, image);
      return image;
    }
    unawaited(_get(id));
    return null;
  }

  void _keep(String id, ui.Image image) {
    _here[id] = image;
    while (_here.length > most) {
      forget(_here.keys.first);
    }
  }

  /// Those that [here] says are there by now are read when they're painted the next time.
  void lookAgain(bool Function(String id) here) {
    final came = [..._missing.where(here)];
    if (came.isEmpty || _closed) return;
    _missing.removeAll(came);
    _asked.removeAll(came);
    notifyListeners();
  }

  Timer? _ring;

  /// A list full of them doesn't paint itself again for each.
  void _tell() => _ring ??= Timer(const Duration(milliseconds: 80), () {
    _ring = null;
    notifyListeners();
  });

  Future<void> _get(String id) async {
    try {
      final bytes = await _read(id);
      if (bytes == null) {
        _missing.add(id);
        return;
      }
      final image = await decoded(bytes, upTo(longest));
      if (_closed || !_asked.contains(id)) return image.dispose();
      _keep(id, image);
      _tell();
    } on Object catch (error) {
      debugPrint('A small picture didn’t come: $error');
    }
  }

  /// It's read again when it's needed.
  void forget(String id) {
    _asked.remove(id);
    _here.remove(id)?.dispose();
  }

  @override
  void dispose() {
    _closed = true;
    _ring?.cancel();
    for (final image in _here.values) {
      image.dispose();
    }
    _here.clear();
    super.dispose();
  }
}
