import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:snailog_api/api_v1.dart'
    show PartRequest, ShareFullRequest, ShareKeptRequest, ShareStartRequest, SoundKindEnum;

import '../../../core/network/api_providers.dart';
import '../../../core/uuid.dart';
import '../../canvas/journal_stock.dart' show journalStockProvider;
import '../../feed/application/feed_providers.dart' show feedItemProvider;
import '../../kept/kept_collection.dart' show keptProvider;
import '../aac.dart';
import '../cloud/cloud.dart';
import '../sound_piece.dart';
import '../sound_store.dart';
import '../sounds.dart';
import '../two/arrivals.dart' show soundFilesProvider;
import 'heard_with.dart';
import 'my_shares.dart';
import 'share_wish.dart';

/// Cuts [parts] out of what's on this phone, one behind the other into [to].
typedef SoundScissors = Future<List<SharePart>> Function(
  SoundStore store,
  List<SoundPiece> parts,
  File to,
);

final soundScissorsProvider = Provider<SoundScissors>((_) => _cut);

Future<List<SharePart>> _cut(SoundStore store, List<SoundPiece> parts, File to) async {
  final (files, out) = (<File>[], <SharePart>[]);
  var at = 0;
  for (final (n, part) in parts.indexed) {
    final whole = await store.file((part.whole ?? part).id);
    if (whole == null) continue;
    final file = File('${to.path}.$n');
    final size = await partOf(whole, file, begin: part.offset, end: part.offset + part.ms);
    if (size == null) continue;
    files.add(file);
    out.add((at: at, began: part.began, ms: size.ms));
    at += size.ms;
  }
  // They were all recorded alike; anything else would be left out, and nothing be where it's
  // said to be.
  final all = await joined(files, to);
  if (all == null || (all.ms - at).abs() > 100) throw StateError('not all of it could be cut');
  return out;
}

/// Lets others hear what was chosen, or takes it back. It's kept until the server has it, so it
/// doesn't matter whether there's a connection; nor whether the page it belongs to is in the
/// feed already.
class Sharing extends Notifier<List<ShareWish>> {
  Future<void>? _going;
  bool _again = false;
  Timer? _later;
  int _tries = 0;
  late Future<void> _here;

  Future<SoundStore> get _store => ref.read(soundStoreProvider.future);

  @override
  List<ShareWish> build() {
    ref
      ..watch(soundStoreProvider.future)
      ..onDispose(() => _later?.cancel())
      // A session or a page that was finished offline is there now: its sound can follow.
      ..listen(keptProvider.select((now) => now.waiting), (before, now) {
        if (now == 0 && (before ?? 0) > 0) _follow();
      })
      ..listen(journalStockProvider.select((stock) => stock?.left ?? 0), (before, now) {
        if (now == 0 && (before ?? 0) > 0) _follow();
      });
    _here = Future.microtask(_load);
    return const [];
  }

  void _follow() {
    if (state.isNotEmpty) unawaited(go());
  }

  Future<void> _load() async {
    try {
      final wishes = await (await _store).wishes();
      if (!ref.mounted) return;
      final newer = {for (final wish in state) wish.about};
      state = [
        for (final wish in wishes)
          if (!newer.contains(wish.about)) wish,
        ...state,
      ];
    } on Object catch (error) {
      debugPrint('Shared sounds: $error');
    }
  }

  /// Others hear [parts] of one thing from now on, and nothing else of it.
  Future<void> share(SoundAbout about, List<SoundPiece> parts) async {
    // What's only in the cloud can't be cut here.
    await ref.read(cloudProvider.notifier).bring(about);
    final store = await _store;
    final folder = await (await getTemporaryDirectory()).createTemp('share');
    try {
      final file = File('${folder.path}/all.m4a');
      final cut = await ref.read(soundScissorsProvider)(store, parts, file);
      if (cut.isEmpty) throw StateError('there is nothing of it here');
      final levels = BytesBuilder();
      for (final part in parts) {
        levels.add(part.levels);
      }
      await _wish(
        ShareWish(id: newUuid(), about: about, parts: cut, levels: levels.takeBytes()),
        file,
      );
    } finally {
      if (folder.existsSync()) await folder.delete(recursive: true);
    }
  }

  /// Others hear all of [sound] from now on, as it is now.
  Future<void> shareFull(SoundOf sound) => _wish(
    ShareWish(
      id: newUuid(),
      about: sound.about,
      full: [for (final piece in sound.pieces) piece.id],
    ),
  );

  /// Only I hear it from now on.
  Future<void> takeBack(SoundAbout about) => _wish(ShareWish(id: newUuid(), about: about));

  Future<void> _wish(ShareWish wish, [File? from]) async {
    await _here;
    final store = await _store;
    await store.keepWish(wish, from: from);
    final before = state.where((one) => one.about == wish.about).toList();
    state = [
      for (final one in state)
        if (one.about != wish.about) one,
      wish,
    ];
    for (final one in before) {
      await store.dropWish(one.id);
    }
    unawaited(go());
  }

  /// When the app opens, when it's looked at again, and after something was chosen.
  Future<void> go() {
    if (_going case final going?) {
      _again = true;
      return going;
    }
    _later?.cancel();
    return _going = () async {
      try {
        await _here;
        do {
          _again = false;
          for (final wish in [...state]) {
            if (state.contains(wish)) await _send(wish);
          }
        } while (_again);
        _tries = 0;
      } on Object catch (error) {
        debugPrint('Shared sounds: $error');
        if (ref.mounted) {
          // Asked for once more in the meantime: there may be a connection by now.
          _later = Timer(
            _again ? Duration.zero : Duration(seconds: 5 * (1 << (_tries++).clamp(0, 6))),
            go,
          );
        }
      } finally {
        _going = null;
      }
    }();
  }

  Future<void> _send(ShareWish wish) async {
    final api = ref.read(snailogApiProvider).sound;
    final (:kind, :id) = wish.about;
    if (wish.takesBack) {
      await api.soundSharesDestroy(kind: kind.name, about: id);
      return _done(wish, null);
    }
    if (wish.full.isNotEmpty) return _sendFull(wish);
    final now = await _brought(wish);
    if (now == null) return _done(wish, null);
    try {
      final share = await api.soundSharesKeptCreate(
        body: ShareKeptRequest(
          token: now.token!,
          kind: SoundKindEnum.fromJson(kind.name),
          about: id,
          parts: [
            for (final part in now.parts) PartRequest(at: part.at, began: part.began, ms: part.ms),
          ],
          levels: base64Encode(now.levels),
        ),
      );
      await _done(now, share.creation);
    } on DioException catch (error) {
      switch (error.response?.statusCode) {
        case 404:
          await _put(now.but(held: () => ShareHold.notSeen));
        case 402:
          await _put(now.but(held: () => ShareHold.usedUp));
          ref.invalidate(mySharesProvider);
        case 400 || 413 || 422:
          // Brought anew the next time.
          await _put(now.but(token: () => null, held: () => ShareHold.refused));
        case _:
          rethrow;
      }
    }
  }

  Future<void> _sendFull(ShareWish wish) async {
    final about = wish.about;
    final pieces = [
      for (final piece
          in (await ref.read(soundsProvider.notifier).of(about))?.pieces ?? const <SoundPiece>[])
        if (wish.full.contains(piece.id)) piece,
    ];
    if (pieces.isEmpty) return _done(wish, null);
    if (pieces.any((piece) => piece.cloud != CloudPlace.kept)) {
      // It says so itself once they're there, or can't get there.
      final held = switch (ref.read(cloudProvider).stop) {
        CloudStop.plan => ShareHold.noPlan,
        _ when !ref.read(keepsSoundProvider) => ShareHold.noPlan,
        _ => ShareHold.uploading,
      };
      if (wish.held != held) await _put(wish.but(held: () => held));
      if (pieces.any(
        (piece) => piece.cloud != CloudPlace.kept && piece.cloud != CloudPlace.wanted,
      )) {
        await ref.read(cloudProvider.notifier).want(about);
      }
      return;
    }
    try {
      final share = await ref
          .read(snailogApiProvider)
          .sound
          .soundSharesFullCreate(
            body: ShareFullRequest(
              kind: SoundKindEnum.fromJson(about.kind.name),
              about: about.id,
              pieces: [for (final piece in pieces) piece.id],
            ),
          );
      await _done(wish, share.creation);
    } on DioException catch (error) {
      final held = switch (error.response?.statusCode) {
        404 => ShareHold.notSeen,
        402 => ShareHold.noPlan,
        400 || 413 || 422 => ShareHold.refused,
        _ => null,
      };
      if (held == null) rethrow;
      await _put(wish.but(held: () => held));
    }
  }

  static const _tokenLasts = Duration(hours: 20);

  /// With its file in the storage; that's done once, however long it has to wait after. Null:
  /// there's no file any more.
  Future<ShareWish?> _brought(ShareWish wish) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (wish.token != null && now - wish.sentAt < _tokenLasts.inMilliseconds) return wish;
    final file = await (await _store).wishFile(wish.id);
    if (file == null) return null;
    final size = await file.length();
    final there = await ref
        .read(snailogApiProvider)
        .sound
        .soundSharesCreate(body: ShareStartRequest(size: size));
    await ref
        .read(soundFilesProvider)
        .put<void>(
          there.url,
          data: file.openRead(),
          options: Options(
            contentType: 'audio/mp4',
            headers: {Headers.contentLengthHeader: size},
            responseType: ResponseType.plain,
          ),
        );
    final brought = wish.but(token: () => there.token, sentAt: now);
    await _put(brought);
    return brought;
  }

  Future<void> _put(ShareWish wish) async {
    // Something else was chosen in the meantime.
    if (!state.any((one) => one.id == wish.id)) return;
    await (await _store).keepWish(wish);
    state = [for (final one in state) one.id == wish.id ? wish : one];
  }

  Future<void> _done(ShareWish wish, String? creation) async {
    // First what's known of it, so it doesn't look as if nothing was shared for a moment.
    ref.invalidate(mySharesProvider);
    try {
      await ref.read(mySharesProvider.future).timeout(const Duration(seconds: 10));
    } on Object catch (error) {
      debugPrint('Shared sounds: $error');
    }
    await (await _store).dropWish(wish.id);
    state = [
      for (final one in state)
        if (one.id != wish.id) one,
    ];
    if (creation == null) {
      ref.invalidate(heardWithProvider);
    } else {
      ref
        ..invalidate(heardWithProvider(creation))
        ..invalidate(feedItemProvider(creation));
    }
  }
}

final sharingProvider = NotifierProvider<Sharing, List<ShareWish>>(Sharing.new);

/// Those the server wasn't told yet, for lack of a connection.
final sharesUnsentProvider = Provider<int>(
  (ref) => ref.watch(sharingProvider).where((wish) => wish.held == null).length,
);

/// Who hears a recording: only its maker, or others the excerpts of it, or all of it.
typedef HeardBy = ({bool others, bool waits, ShareHold? held, bool full});

final heardByProvider = Provider.autoDispose.family<HeardBy, SoundAbout>((ref, about) {
  final wish = ref.watch(
    sharingProvider.select((all) => all.where((one) => one.about == about).firstOrNull),
  );
  if (wish != null) {
    return (others: !wish.takesBack, waits: true, held: wish.held, full: wish.full.isNotEmpty);
  }
  final share = ref.watch(mySharesProvider.select((mine) => mine.value?.by[about]));
  return (others: share != null, waits: false, held: null, full: share?.heard.toJson() == 'full');
});
