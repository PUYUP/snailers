import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Pictures out of a recorded video (`Footage.kt`, `Footage.swift`).
class Footage {
  const Footage();

  static const _line = MethodChannel('snailog/footage');

  /// How [video] looked [at] milliseconds, its longest side [side], as a JPEG in [to].
  Future<void> still(File video, File to, {int at = 0, int side = 480}) => _line.invokeMethod<void>(
    'still',
    {'from': video.path, 'to': to.path, 'at': at, 'side': side},
  );
}

final footageProvider = Provider<Footage>((_) => const Footage());
