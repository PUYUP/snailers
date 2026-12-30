import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../kept/errand.dart';
import '../kept/kept_collection.dart';
import '../sound/sound_piece.dart';
import 'footage.dart';
import 'video_piece.dart';
import 'video_store.dart';

/// Every piece of video on this phone, the oldest first.
class Videos extends AsyncNotifier<List<VideoPiece>> {
  /// What was recorded or deleted while they're being read.
  final _new = <String, VideoPiece>{};
  final _gone = <String>{};

  @override
  Future<List<VideoPiece>> build() async {
    // What was before this is in the store already.
    _new.clear();
    _gone.clear();
    final store = await ref.watch(videoStoreProvider.future);
    final read = {for (final piece in await store.load()) piece.id: piece, ..._new};
    return _sorted([
      for (final piece in read.values)
        if (!_gone.contains(piece.id)) piece,
    ]);
  }

  static List<VideoPiece> _sorted(List<VideoPiece> pieces) =>
      pieces..sort((a, b) => a.began.compareTo(b.began));

  void put(VideoPiece piece) {
    _gone.remove(piece.id);
    _new[piece.id] = piece;
    if (state.value case final all?) {
      state = AsyncData(
        _sorted([
          for (final one in all)
            if (one.id != piece.id) one,
          piece,
        ]),
      );
    }
  }

  /// It isn't on this phone any more, nor anywhere this phone knows of.
  void drop(VideoPiece piece) {
    _new.remove(piece.id);
    _gone.add(piece.id);
    if (state.value case final all?) {
      state = AsyncData([
        for (final one in all)
          if (one.id != piece.id) one,
      ]);
    }
  }

  Future<void> remove(VideoTake take) async {
    final store = await ref.read(videoStoreProvider.future);
    for (final piece in take.pieces) {
      _new.remove(piece.id);
      _gone.add(piece.id);
      await store.remove(piece.id);
    }
    if (!ref.mounted) return;
    if (state.value case final all?) {
      state = AsyncData([
        for (final piece in all)
          if (!_gone.contains(piece.id)) piece,
      ]);
    }
  }
}

final videosProvider = AsyncNotifierProvider<Videos, List<VideoPiece>>(Videos.new);

/// Those of one thing that was made, the newest first.
final videosOfProvider = Provider.autoDispose.family<List<VideoTake>, SoundAbout>((ref, about) {
  final all = ref.watch(videosProvider).value ?? const [];
  return VideoTake.all([
    for (final piece in all)
      if (piece.about == about) piece,
  ]).reversed.toList();
});

/// How often a picture of a video became another one, under the same name. What shows one takes
/// this as its key, and so looks at it again.
class PictureTurns extends Notifier<int> {
  @override
  int build() => 0;

  void turn() {
    imageCache
      ..clear()
      ..clearLiveImages();
    ref
      ..invalidate(videoStillProvider)
      ..invalidate(chosenCoverProvider);
    state++;
  }
}

final pictureTurnsProvider = NotifierProvider<PictureTurns, int>(PictureTurns.new);

/// The cover that was chosen out of the video with this take, while the server doesn't have it yet.
final chosenCoverProvider = FutureProvider.autoDispose.family<File?, String>((ref, take) async {
  final waits = ref.watch(
    keptProvider.select(
      (now) => now.acts.any(
        (act) => act.waiting && act.errand?.kind == ErrandKind.cover && act.body['moment'] == take,
      ),
    ),
  );
  if (!waits) return null;
  final file = await (await ref.watch(videoStoreProvider.future)).cover(take);
  return file.existsSync() ? file : null;
});

/// How a video looks: a small picture, made once and kept with it. Null when that can't be done.
final videoStillProvider = FutureProvider.autoDispose.family<File?, String>((ref, id) async {
  final footage = ref.watch(footageProvider);
  final store = await ref.watch(videoStoreProvider.future);
  final still = await store.still(id);
  if (still.existsSync()) return still;
  if (!(await store.file(id)).existsSync()) return null; // it's in the cloud
  try {
    // Not the very first: the hand that began it is still over the page then.
    await footage.still(await store.file(id), still, at: 1500);
    return still.existsSync() ? still : null;
  } on Object catch (error) {
    debugPrint('Video: $error');
    return null;
  }
});
