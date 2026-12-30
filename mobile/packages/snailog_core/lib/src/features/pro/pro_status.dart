import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_providers.dart';
import '../../core/storage/preferences.dart';
import 'pro_store.dart';

final proApiProvider = Provider<ProClient>((ref) => ref.watch(snailogApiProvider).pro);

/// My snailog PRO as the server last told it, remembered on this device: a member's colours
/// are there from the first frame. Null: not known (nobody is held to the free plan then).
class ProController extends Notifier<Pro?> {
  static const _key = 'pro';
  static const _storeKey = 'pro_store_used';

  @override
  Pro? build() {
    try {
      final kept = ref.watch(preferencesProvider)?.getString(_key);
      return kept == null ? null : Pro.fromJson(jsonDecode(kept) as Map<String, Object?>);
    } on Object {
      return null; // written by another version of the app
    }
  }

  void _keep(Pro next) {
    state = next;
    ref.read(preferencesProvider)?.setString(_key, jsonEncode(next.toJson()));
  }

  /// Once someone is signed in, and whenever they come back to the app.
  Future<void> refresh() async {
    try {
      final now = await ref.read(proApiProvider).proRetrieve();
      if (!ref.mounted) return;
      _keep(now);
      // A payment that took its time (cash, at a shop) is only finished with the store open.
      if (now.onSale && (ref.read(preferencesProvider)?.getBool(_storeKey) ?? false)) {
        await ref.read(proStoreProvider)?.open(now.customer);
      }
    } on Object {
      // What was known stays.
    }
  }

  /// Right after buying or restoring: the server asks the store. True once I'm a member, of
  /// PRO + [sound] if that's what it was.
  Future<bool> confirm({bool sound = false, Duration again = const Duration(seconds: 2)}) async {
    for (var tries = 0; tries < 4; tries++) {
      if (tries > 0) await Future<void>.delayed(again);
      try {
        final now = await ref.read(proApiProvider).proRefreshCreate();
        if (!ref.mounted) return false;
        _keep(now);
        if (now.member && (now.sound || !sound)) return true;
      } on DioException {
        // Once more.
      }
    }
    return false;
  }

  void storeUsed() => ref.read(preferencesProvider)?.setBool(_storeKey, true);

  /// Signed out.
  void forget() {
    state = null;
    ref.read(preferencesProvider)
      ?..remove(_key)
      ..remove(_storeKey);
  }
}

final proProvider = NotifierProvider<ProController, Pro?>(ProController.new);

/// Everything is open: they're a member, or snailog PRO isn't sold.
final hasEverythingProvider = Provider<bool>(
  (ref) => ref.watch(proProvider.select((pro) => pro == null || !pro.onSale || pro.member)),
);
