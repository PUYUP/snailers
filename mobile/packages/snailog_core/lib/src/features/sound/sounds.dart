import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_providers.dart' show tokenStorageProvider;
import '../auth/application/auth_controller.dart';
import '../canvas/journal_sync.dart' show accountOf;
import 'sound_piece.dart';
import 'sound_store.dart';

/// Opens the recordings of an account. [runSnailog] gives the phone's own; tests keep them in
/// the memory.
final openSoundsProvider = Provider<SoundStore Function(String account)>((_) {
  final stores = <String, SoundStore>{};
  return (account) => stores[account] ??= MemorySoundStore();
});

/// Those of who is signed in.
final soundStoreProvider = FutureProvider<SoundStore>((ref) async {
  ref.watch(authControllerProvider.select((status) => status.value));
  final open = ref.watch(openSoundsProvider);
  return open(await accountOf(ref.watch(tokenStorageProvider)) ?? 'nobody');
});

/// Everything recorded that's on this phone, the oldest first.
class Sounds extends AsyncNotifier<List<SoundPiece>> {
  @override
  Future<List<SoundPiece>> build() async {
    final store = await ref.watch(soundStoreProvider.future);
    final all = <SoundPiece>[];
    for (final piece in await store.load()) {
      if (!piece.open || _going.contains(piece.id)) {
        if (!piece.open) all.add(piece);
        continue;
      }
      // The app was gone while it was recording.
      try {
        if (await store.seal(piece) case final whole?) all.add(whole);
      } on Object catch (error) {
        debugPrint('Sounds: $error');
      }
    }
    return all;
  }

  /// Being recorded right now.
  static final _going = <String>{};
  static void going(String id) => _going.add(id);

  /// It's complete now; null: there was nothing to it.
  void put(String id, SoundPiece? piece) {
    _going.remove(id);
    final now = state.value;
    if (now == null) {
      ref.invalidateSelf();
      return;
    }
    state = AsyncData(
      [
        for (final one in now)
          if (one.id != id) one,
        ?piece,
      ]..sort((a, b) => a.began.compareTo(b.began)),
    );
  }

  /// What there is with [about], once it's known what there is.
  Future<SoundOf?> of(SoundAbout about) async {
    final own = [
      for (final piece in await future)
        if (piece.about == about) piece,
    ];
    return own.isEmpty ? null : SoundOf(about, own);
  }

  /// From this phone; out of the cloud it goes with [Cloud.takeOut].
  Future<void> remove(SoundOf sound) async {
    final store = await ref.read(soundStoreProvider.future);
    for (final piece in sound.pieces) {
      await store.remove(piece.id);
      put(piece.id, null);
    }
  }
}

final soundsProvider = AsyncNotifierProvider<Sounds, List<SoundPiece>>(Sounds.new);

/// What was recorded with [about] and is on this phone; null when that's nothing.
final soundOfProvider = Provider.autoDispose.family<SoundOf?, SoundAbout>((ref, about) {
  final own = [
    for (final piece in ref.watch(soundsProvider).value ?? const <SoundPiece>[])
      if (piece.about == about) piece,
  ];
  return own.isEmpty ? null : SoundOf(about, own);
});
