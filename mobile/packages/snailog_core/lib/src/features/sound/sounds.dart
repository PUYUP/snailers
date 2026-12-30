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
  /// What changed while they're being read, which can be from before that; and what was read,
  /// as long as nobody has it yet.
  var _since = <String, SoundPiece?>{};
  List<SoundPiece>? _read;

  static void _change(List<SoundPiece> all, String id, SoundPiece? piece) => all
    ..removeWhere((one) => one.id == id)
    ..addAll([?piece])
    ..sort((a, b) => a.began.compareTo(b.began));

  @override
  Future<List<SoundPiece>> build() async {
    final since = _since = {};
    _read = null;
    listenSelf((_, next) {
      if (identical(next.value, _read)) _read = null;
    });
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
    since.forEach((id, piece) => _change(all, id, piece));
    if (identical(since, _since)) _read = all;
    return all;
  }

  /// Being recorded right now.
  static final _going = <String>{};
  static void going(String id) => _going.add(id);

  /// It's complete now; null: there was nothing to it.
  void put(String id, SoundPiece? piece) {
    _going.remove(id);
    _since[id] = piece;
    if (_read case final read?) _change(read, id, piece);
    if (state.value case final now?) {
      final all = [...now];
      _change(all, id, piece);
      state = AsyncData(all);
    } else if (!state.isLoading) {
      ref.invalidateSelf();
    }
  }

  /// What there is with [about], once it's known what there is.
  Future<SoundOf?> of(SoundAbout about) async {
    final own = [
      for (final piece in await future)
        if (piece.about == about) piece,
    ];
    return own.isEmpty ? null : SoundOf(about, own);
  }

  /// One stretch of it, from this phone.
  Future<void> removePiece(SoundPiece piece) async {
    await (await ref.read(soundStoreProvider.future)).remove(piece.id);
    put(piece.id, null);
  }

  /// From this phone; out of the cloud it goes with [Cloud.takeOut].
  Future<void> remove(SoundOf sound) async {
    for (final piece in sound.pieces) {
      await removePiece(piece);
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
