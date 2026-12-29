import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What only the phone knows (`Phone.kt`, `Phone.swift`).
class Phone {
  const Phone();

  static const _line = MethodChannel('snailog/phone');

  /// The name of the time zone it's in, like `Asia/Jakarta`; empty when it doesn't tell.
  Future<String> zone() async => await _ask<String>('zone') ?? '';

  /// Opens the phone's own page about the notifications of this app.
  Future<void> notificationSettings() => _ask<void>('notifications');

  static Future<T?> _ask<T>(String what) async {
    if (kIsWeb) return null;
    try {
      return await _line.invokeMethod<T>(what);
    } on Object catch (error) {
      debugPrint('The phone doesn’t say its $what: $error');
      return null;
    }
  }
}

final phoneProvider = Provider<Phone>((_) => const Phone());
