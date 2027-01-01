import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// `loud`: over the screen, and not only in the list.
typedef NewsKind = ({String id, String name, bool loud});

/// How the phone is doing; null is what it doesn't tell. [heat] goes from 0, nothing special, to 6,
/// about to turn itself off. [free] is the room it has left, in bytes.
class PhoneState {
  const PhoneState({this.heat, this.celsius, this.battery, this.charging, this.free});

  final int? heat;
  final double? celsius;
  final int? battery;
  final bool? charging;
  final int? free;
}

/// What only the phone knows (`Phone.kt`, `Phone.swift`).
class Phone {
  const Phone();

  static const _line = MethodChannel('snailog/phone');

  /// The name of the time zone it's in, like `Asia/Jakarta`; empty when it doesn't tell.
  Future<String> zone() async => await _ask<String>('zone') ?? '';

  /// Whether what's loaded now may cost something, as with mobile data. When the phone doesn't
  /// tell, it may.
  Future<bool> isMetered() async => await _ask<bool>('metered') ?? true;

  Future<PhoneState> state() async {
    final now = await _ask<Map<Object?, Object?>>('state') ?? const {};
    return PhoneState(
      heat: now['heat'] as int?,
      celsius: (now['celsius'] as num?)?.toDouble(),
      battery: now['battery'] as int?,
      charging: now['charging'] as bool?,
      free: now['free'] as int?,
    );
  }

  /// Opens the phone's own page about the notifications of this app.
  Future<void> notificationSettings() => _ask<void>('notifications');

  /// Android sets the reminders it was given once more, as after it was turned off. What it
  /// should have rung for meanwhile rings now.
  Future<void> bells() async {
    if (defaultTargetPlatform == TargetPlatform.android) await _ask<void>('bells');
  }

  /// Inside [at], in dots of the screen, a stroke can begin at the very side of it: Android would
  /// take that for a swipe back. Null when that's nowhere any more. An iPhone doesn't swipe back
  /// from a page that isn't to be left.
  Future<void> edges(Rect? at) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await _ask<void>('edges', [
      if (at != null)
        for (final side in [at.left, at.top, at.right, at.bottom]) side.round(),
    ]);
  }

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
