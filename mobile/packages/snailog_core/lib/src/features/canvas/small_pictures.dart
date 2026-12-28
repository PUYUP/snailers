import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;

/// Pictures for lists: read once they're painted, as small as they're shown, and only the last
/// ones that were looked at are kept. Someone can have hundreds of stickers, which would fill
/// the memory of a phone at the size a page needs them.
class SmallPictures extends ChangeNotifier {
  SmallPictures(this._read, {this.longest = 240, this.most = 240});

  /// The file of the picture called this; null when there's none.
  final Future<Uint8List?> Function(String id) _read;

  /// In pixels, of the longest side.
  final int longest;
  final int most;

  /// The one looked at last at the end.
  final Map<String, ui.Image> _here = {};
  final Set<String> _asked = {};
  bool _closed = false;

  int get count => _here.length;

  ui.Image? call(String id) {
    if (_here.remove(id) case final image?) return _here[id] = image;
    if (_asked.add(id)) unawaited(_get(id));
    return null;
  }

  Future<void> _get(String id) async {
    try {
      final bytes = await _read(id);
      if (bytes == null) return;
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (width, height) {
          final scale = longest / math.max(width, height);
          return scale >= 1
              ? const ui.TargetImageSize()
              : ui.TargetImageSize(width: math.max(1, (width * scale).round()));
        },
      );
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      if (_closed || !_asked.contains(id)) return image.dispose();
      _here[id] = image;
      while (_here.length > most) {
        forget(_here.keys.first);
      }
      notifyListeners();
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
    for (final image in _here.values) {
      image.dispose();
    }
    _here.clear();
    super.dispose();
  }
}
