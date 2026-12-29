import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// `loud`: over the screen, and not only in the list.
typedef NewsKind = ({String id, String name, bool loud});

/// What only the phone knows (`Phone.kt`, `Phone.swift`).
class Phone {
  const Phone();

  static const _line = MethodChannel('snailog/phone');

  /// The name of the time zone it's in, like `Asia/Jakarta`; empty when it doesn't tell.
  Future<String> zone() async => await _ask<String>('zone') ?? '';

  /// Whether what's loaded now may cost something, as with mobile data. When the phone doesn't
  /// tell, it may.
  Future<bool> isMetered() async => await _ask<bool>('metered') ?? true;

  /// Opens the phone's own page about the notifications of this app.
  Future<void> notificationSettings() => _ask<void>('notifications');

  /// The kinds of news that have a switch of their own there; only Android has them.
  Future<void> newsKinds(List<NewsKind> kinds) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await _ask<void>('kinds', [
      for (final kind in kinds) {'id': kind.id, 'name': kind.name, 'loud': kind.loud},
    ]);
  }

  static Future<T?> _ask<T>(String what, [Object? about]) async {
    if (kIsWeb) return null;
    try {
      return await _line.invokeMethod<T>(what, about);
    } on Object catch (error) {
      debugPrint('The phone doesn’t say its $what: $error');
      return null;
    }
  }
}

final phoneProvider = Provider<Phone>((_) => const Phone());
