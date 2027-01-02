import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whoever asked for it doesn't want it any more.
class FootageStopped implements Exception {
  const FootageStopped();
}

/// Pictures out of a recorded video, and one file of its pieces (`Footage.kt`, `Footage.swift`).
class Footage {
  const Footage();

  static const _line = MethodChannel('snailog/footage');

  /// How [video] looked [at] milliseconds, its longest side [side], as a JPEG in [to]. Near that is
  /// near enough, and much faster, unless it's to be [exact]. [light] while the camera records: it
  /// keeps away from the chip for video, which has its hands full then.
  Future<void> still(
    File video,
    File to, {
    int at = 0,
    int side = 480,
    bool exact = false,
    bool light = false,
  }) => _line.invokeMethod<void>('still', {
    'from': video.path,
    'to': to.path,
    'at': at,
    'side': side,
    'exact': exact,
    'light': light,
  });

  /// All of [pieces] behind one another in one mp4 called [name], as they are, in the gallery of the
  /// phone. False when it can't go there by itself (before Android 10): then it's in [to].
  Future<bool> join(
    List<File> pieces, {
    required String name,
    required File to,
    ValueChanged<int>? onProgress,
  }) async {
    _line.setMethodCallHandler((call) async {
      if (call.method == 'joined') onProgress?.call(call.arguments as int);
    });
    try {
      return await _line.invokeMethod<bool>('join', {
            'from': [for (final piece in pieces) piece.path],
            'name': name,
            'to': to.path,
          }) ??
          false;
    } on PlatformException catch (error) {
      if (error.code == 'stopped') throw const FootageStopped();
      rethrow;
    } finally {
      _line.setMethodCallHandler(null);
    }
  }

  /// What's being joined isn't wanted any more.
  Future<void> stop() => _line.invokeMethod<void>('stop');
}

final footageProvider = Provider<Footage>((_) => const Footage());
