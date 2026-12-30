import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:snailog_api/api_v1.dart'
    show CloudRecording, KeptClaimRequest, KeptStartRequest, SoundKindEnum, WholeSound;

import '../../../core/network/api_providers.dart';
import '../../auth/application/auth_controller.dart';
import '../../pro/pro_status.dart';
import '../share/my_shares.dart';
import '../share/sharing.dart';
import '../sound_piece.dart';
import '../sound_store.dart';
import '../sounds.dart';
import '../two/arrivals.dart' show soundFilesProvider;

/// What's in the way of a recording that should be in the cloud.
enum CloudStop {
  /// There's no connection, most likely.
  stuck,

  /// There's no more room.
  full,

  /// Only with PRO + Recording.
  plan,
}

@immutable
class CloudNow {
  const CloudNow({
    this.usedMs = 0,
    this.mostMs = 500 * 3600000,
    this.all = true,
    this.gone = const {},
    this.gonePieces = const {},
    this.sending,
    this.stop,
  });

  factory CloudNow.fromJson(Map<String, Object?> json) => CloudNow(
    usedMs: json['used']! as int,
    mostMs: json['most']! as int,
    all: json['all']! as bool,
    gone: {
      for (final one in (json['gone']! as List).cast<List<Object?>>())
        (kind: SoundKind.values.byName(one[0]! as String), id: one[1]! as String),
    },
    gonePieces: {
      for (final one in (json['gone_pieces'] as List? ?? const []).cast<List<Object?>>())
        one[2]! as String: (
          kind: SoundKind.values.byName(one[0]! as String),
          id: one[1]! as String,
        ),
    },
  );

  /// How long what's there is together, and how long it can be.
  final int usedMs;
  final int mostMs;

  /// Every recording goes there by itself.
  final bool all;

  /// Thrown out here, and the server is yet to be told.
  final Set<SoundAbout> gone;

  /// The same of single stretches, by their id, with what they're of.
  final Map<String, SoundAbout> gonePieces;

  /// Of what's being sent, 0 to 1. Null when nothing is.
  final double? sending;
  final CloudStop? stop;

  CloudNow but({
    int? usedMs,
    int? mostMs,
    bool? all,
    Set<SoundAbout>? gone,
    Map<String, SoundAbout>? gonePieces,
    double? Function()? sending,
    CloudStop? Function()? stop,
  }) => CloudNow(
    usedMs: usedMs ?? this.usedMs,
    mostMs: mostMs ?? this.mostMs,
    all: all ?? this.all,
    gone: gone ?? this.gone,
    gonePieces: gonePieces ?? this.gonePieces,
    sending: sending == null ? this.sending : sending(),
    stop: stop == null ? this.stop : stop(),
  );

  Map<String, Object?> toJson() => {
    'used': usedMs,
    'most': mostMs,
    'all': all,
    'gone': [
      for (final (:kind, :id) in gone) [kind.name, id],
    ],
    'gone_pieces': [
      for (final MapEntry(:key, value: (:kind, :id)) in gonePieces.entries) [kind.name, id, key],
    ],
  };
}

/// PRO + Recording: they can put whole recordings in the cloud.
final keepsSoundProvider = Provider<bool>(
  (ref) => ref.watch(proProvider.select((pro) => pro?.sound ?? false)),
);

/// They have it, or can get it. Otherwise nobody is told about it.
final soundPlanIsThereProvider = Provider<bool>(
  (ref) => ref.watch(proProvider.select((pro) => pro != null && (pro.sound || pro.soundOnSale))),
);

/// Whole recordings in the cloud: brings them there, knows which of them are, and gets them back
/// on a phone that doesn't have them. What's in the cloud and not here is in [soundsProvider]
/// as well, only without its file.
class Cloud extends Notifier<CloudNow> {
  static const _note = 'cloud';

  Future<void>? _going;

  /// Whose it is what's being done.
  SoundStore? _goingWith;
  bool _again = false;
  Timer? _later;
  int _tries = 0;
  late Future<void> _here;

  /// Something was kept or thrown out here before: then it's worth asking what's there.
  bool _known = false;

  Future<SoundStore> get _store => ref.read(soundStoreProvider.future);
  Sounds get _sounds => ref.read(soundsProvider.notifier);

  @override
  CloudNow build() {
    ref
      ..watch(soundStoreProvider.future)
      ..onDispose(() => _later?.cancel())
      ..listen(keepsSoundProvider, (before, now) {
        if (now && !(before ?? false)) unawaited(go());
      });
    // Perhaps of someone else than before.
    _known = false;
    _asked.clear();
    _here = Future.microtask(_load);
    return const CloudNow();
  }

  Future<void> _load() async {
    try {
      final before = await (await _store).note(_note);
      if (!ref.mounted || before == null) return;
      state = CloudNow.fromJson((jsonDecode(before) as Map).cast());
      _known = true;
    } on Object catch (error) {
      debugPrint('Sound in the cloud: $error');
    }
  }

  Future<void> _put(CloudNow next) async {
    state = next;
    _known = true;
    await (await _store).keepNote(jsonEncode(next.toJson()), _note);
  }

  Future<void> _keep(SoundPiece piece) async {
    final store = await _store;
    if (_goingWith case final other? when other != store) {
      throw StateError('someone else is signed in by now');
    }
    await store.keep(piece);
    _sounds.put(piece.id, piece);
  }

  Future<List<SoundPiece>> _of(SoundAbout about) async => [
    for (final piece in await ref.read(soundsProvider.future))
      if (piece.about == about) piece,
  ];

  /// All of them by themselves from now on, or only those that are picked.
  Future<void> keepAll({required bool on}) async {
    await _here;
    await _put(state.but(all: on));
    if (on) return go();
    // What hadn't left yet, doesn't.
    for (final piece in await ref.read(soundsProvider.future)) {
      if (piece.cloud == CloudPlace.wanted) await _keep(piece.but(cloud: CloudPlace.none));
    }
  }

  /// This one, whatever happens to the others.
  Future<void> want(SoundAbout about) async {
    await _here;
    for (final piece in await _of(about)) {
      if (piece.cloud != CloudPlace.kept) await _keep(piece.but(cloud: CloudPlace.wanted));
    }
    if (state.gone.contains(about)) await _put(state.but(gone: {...state.gone}..remove(about)));
    unawaited(go());
  }

  /// Out of the cloud. What's on this phone stays, and doesn't go there again by itself.
  Future<void> takeOut(SoundAbout about) async {
    await _here;
    final pieces = await _of(about);
    for (final piece in pieces) {
      if (piece.here) {
        await _keep(piece.but(cloud: CloudPlace.never));
      } else {
        await (await _store).remove(piece.id);
        _sounds.put(piece.id, null);
      }
    }
    if (!pieces.any((piece) => piece.cloud != CloudPlace.none && piece.cloud != CloudPlace.never)) {
      return;
    }
    await _put(state.but(gone: {...state.gone, about}));
    unawaited(go());
  }

  /// Only this stretch of it, from everywhere.
  Future<void> throwAway(SoundPiece piece) async {
    await _here;
    final there = piece.cloud == CloudPlace.kept;
    if (there) await _put(state.but(gonePieces: {...state.gonePieces, piece.id: piece.about}));
    await _sounds.removePiece(piece);
    if (there) unawaited(go());
  }

  /// From this phone only.
  Future<void> letGo(SoundAbout about) async {
    final store = await _store;
    for (final piece in await _of(about)) {
      if (!piece.here || piece.cloud != CloudPlace.kept) continue;
      final away = piece.but(here: false);
      await store.letGo(away);
      _sounds.put(piece.id, away);
    }
  }

  /// Fetches what isn't on this phone. Throws when that can't be done now.
  Future<void> bring(SoundAbout about) async {
    final away = [
      for (final piece in await _of(about))
        if (!piece.here) piece,
    ];
    if (away.isEmpty) return;
    final there = {for (final one in (await _ask(about)).pieces) one.id: one};
    final (store, files) = (await _store, ref.read(soundFilesProvider));
    final folder = await (await getTemporaryDirectory()).createTemp('cloud');
    try {
      for (final piece in away) {
        final one = there[piece.id];
        if (one == null) throw StateError('it is not there any more');
        final file = File('${folder.path}/${piece.id}.m4a');
        await files.download(one.url, file.path);
        if (await file.length() != one.size) throw StateError('only a part of it came');
        final here = piece.but(here: true);
        await store.take(here, file);
        _sounds.put(piece.id, here);
      }
    } finally {
      await folder.delete(recursive: true);
    }
  }

  final _asked = <SoundAbout, (DateTime, Future<CloudRecording>)>{};

  Future<CloudRecording> _ask(SoundAbout about) =>
      ref.read(snailogApiProvider).sound.soundCloudRetrieve(kind: about.kind.name, about: about.id);

  /// Where a piece that isn't here can be heard. The address is good for some hours.
  Future<Uri?> addressOf(SoundPiece piece) async {
    final now = DateTime.now();
    var asked = _asked[piece.about];
    if (asked == null || now.difference(asked.$1) > const Duration(hours: 4)) {
      _asked[piece.about] = asked = (now, _ask(piece.about));
    }
    try {
      final all = await asked.$2;
      final one = all.pieces.where((one) => one.id == piece.id).firstOrNull;
      if (one == null) unawaited(_asked.remove(piece.about)?.$2);
      return one == null ? null : Uri.parse(one.url);
    } on Object {
      unawaited(_asked.remove(piece.about)?.$2.then((_) {}, onError: (_) {}));
      rethrow;
    }
  }

  /// When the app opens, when it's looked at again, and after a recording.
  Future<void> go() {
    if (_going case final going?) {
      _again = true;
      return going;
    }
    _later?.cancel();
    return _going = () async {
      try {
        await _here;
        if (await ref.read(authControllerProvider.future) != AuthStatus.signedIn) return;
        _goingWith = await _store;
        do {
          _again = false;
          await _tell();
          await _look();
          await _send();
        } while (_again);
        _tries = 0;
        if (state.stop == CloudStop.stuck) state = state.but(stop: () => null);
      } on Object catch (error) {
        debugPrint('Sound in the cloud: $error');
        if (!ref.mounted) return;
        state = state.but(stop: () => CloudStop.stuck);
        // Asked for once more in the meantime: there may be a connection by now.
        _later = Timer(
          _again ? Duration.zero : Duration(seconds: 5 * (1 << (_tries++).clamp(0, 6))),
          go,
        );
      } finally {
        _going = _goingWith = null;
        if (ref.mounted && state.sending != null) state = state.but(sending: () => null);
      }
    }();
  }

  /// Which are thrown out.
  Future<void> _tell() async {
    final api = ref.read(snailogApiProvider).sound;
    for (final about in {...state.gone}) {
      await api.soundCloudDestroy(kind: about.kind.name, about: about.id);
      _asked.remove(about);
      await _put(state.but(gone: {...state.gone}..remove(about)));
      ref.invalidate(mySharesProvider); // what was shared in full went along
    }
    for (final MapEntry(key: id, value: about) in {...state.gonePieces}.entries) {
      await api.soundCloudDestroy(kind: about.kind.name, about: about.id, piece: id);
      _asked.remove(about);
      await _put(state.but(gonePieces: {...state.gonePieces}..remove(id)));
      ref.invalidate(mySharesProvider);
    }
  }

  /// What's there now: another phone may have brought something, or thrown something out.
  Future<void> _look() async {
    final mine = await ref.read(soundsProvider.future);
    final any = mine.any((piece) => piece.cloud == CloudPlace.kept);
    if (_known && !any && !ref.read(keepsSoundProvider)) return;
    final api = ref.read(snailogApiProvider).sound;
    final there = <String, SoundAbout>{};
    String? after;
    var (used, most) = (0, 0);
    do {
      final some = await api.soundCloudMine(after: after);
      (used, most, after) = (some.usedMs, some.mostMs, some.next);
      for (final one in some.pieces) {
        there[one.id] = (kind: SoundKind.values.byName(one.kind.toJson()), id: one.about);
      }
    } while (after != null);
    if (!ref.mounted) return;
    final here = {for (final piece in mine) piece.id};
    for (final piece in mine) {
      if (state.gonePieces.containsKey(piece.id)) continue;
      if (there.containsKey(piece.id)) {
        if (piece.cloud != CloudPlace.kept && !state.gone.contains(piece.about)) {
          await _keep(piece.but(cloud: CloudPlace.kept));
        }
      } else if (!piece.here) {
        await (await _store).remove(piece.id);
        _sounds.put(piece.id, null);
      } else if (piece.cloud == CloudPlace.kept) {
        await _keep(piece.but(cloud: CloudPlace.never));
      }
    }
    final others = {
      for (final MapEntry(:key, value: about) in there.entries)
        if (!here.contains(key) && !_isGone(key, about)) about,
    };
    for (final about in others) {
      for (final one in (await _ask(about)).pieces) {
        if (!here.contains(one.id) && !_isGone(one.id, about)) await _keep(_away(one, about));
      }
    }
    if (_known || there.isNotEmpty || used > 0) {
      await _put(state.but(usedMs: used, mostMs: most));
    } else {
      await _put(state.but(mostMs: most));
    }
  }

  bool _isGone(String id, SoundAbout about) =>
      state.gone.contains(about) || state.gonePieces.containsKey(id);

  static SoundPiece _away(WholeSound one, SoundAbout about) => SoundPiece(
    id: one.id,
    about: about,
    title: one.title,
    began: one.began,
    ms: one.ms,
    bytes: one.size,
    levels: base64Decode(one.levels),
    cloud: CloudPlace.kept,
    here: false,
  );

  Future<void> _send() async {
    if (!ref.read(keepsSoundProvider)) return;
    final waiting = <SoundPiece>[];
    for (final piece in await ref.read(soundsProvider.future)) {
      if (!piece.here || !canBeKept(piece.about)) continue;
      if (piece.cloud == CloudPlace.none && state.all) {
        final wanted = piece.but(cloud: CloudPlace.wanted);
        await _keep(wanted);
        waiting.add(wanted);
      } else if (piece.cloud == CloudPlace.wanted) {
        waiting.add(piece);
      }
    }
    if (waiting.isEmpty) {
      if (state.stop != null) state = state.but(stop: () => null);
      return;
    }
    final bytes = waiting.fold(0, (sum, piece) => sum + piece.bytes);
    var (done, full) = (0, false);
    for (final piece in waiting) {
      // It may have been thrown away, or not wanted any more.
      final now = (await _of(piece.about)).where((one) => one.id == piece.id).firstOrNull;
      if (now?.cloud == CloudPlace.wanted) {
        void tell(int sent) => state = state.but(
          sending: () => bytes == 0 ? 1 : ((done + sent) / bytes).clamp(0, 1),
          stop: () => full ? CloudStop.full : null,
        );
        tell(0);
        try {
          await _sendOne(now!, tell);
        } on DioException catch (error) {
          final stop = switch (error.response?.statusCode) {
            402 => CloudStop.plan,
            409 => CloudStop.full,
            _ => null,
          };
          if (stop == null) rethrow;
          state = state.but(stop: () => stop, sending: () => null);
          if (stop == CloudStop.plan) {
            unawaited(ref.read(sharingProvider.notifier).go()); // what waits for it knows why
            return unawaited(ref.read(proProvider.notifier).refresh());
          }
          full = true; // something shorter may still fit
        }
      }
      done += piece.bytes;
    }
    state = state.but(sending: () => null);
    // Those that others may hear in full had to be there first.
    unawaited(ref.read(sharingProvider.notifier).go());
  }

  Future<void> _sendOne(SoundPiece piece, void Function(int sent) tell) async {
    final api = ref.read(snailogApiProvider).sound;
    final file = await (await _store).file(piece.id);
    if (file == null) return _sounds.put(piece.id, null);
    final size = await file.length();
    final there = await api.soundCloudCreate(
      body: KeptStartRequest(id: piece.id, size: size, ms: piece.ms),
    );
    if (there.url case final url?) {
      await ref
          .read(soundFilesProvider)
          .put<void>(
            url,
            data: file.openRead(),
            options: Options(
              contentType: 'audio/mp4',
              headers: {Headers.contentLengthHeader: size},
              responseType: ResponseType.plain,
            ),
            onSendProgress: (sent, _) => tell(sent),
          );
      await api.soundCloudClaimCreate(
        body: KeptClaimRequest(
          token: there.token!,
          kind: SoundKindEnum.fromJson(piece.about.kind.name),
          about: piece.about.id,
          title: String.fromCharCodes(piece.title.runes.take(200)),
          began: piece.began,
          levels: base64Encode(piece.levels),
        ),
      );
    }
    _asked.remove(piece.about);
    final now = (await _of(piece.about)).where((one) => one.id == piece.id).firstOrNull;
    if (now == null) {
      // Thrown away while it was on its way.
      return _put(state.but(gonePieces: {...state.gonePieces, piece.id: piece.about}));
    }
    if (now.cloud == CloudPlace.never) {
      // The same, only from the cloud.
      return _put(state.but(gone: {...state.gone, piece.about}));
    }
    await _keep(now.but(cloud: CloudPlace.kept));
    await _put(state.but(usedMs: state.usedMs + piece.ms));
  }

  /// What another phone recorded belongs to the other phone.
  static bool canBeKept(SoundAbout about) =>
      about.kind == SoundKind.live || about.kind == SoundKind.page;
}

final cloudProvider = NotifierProvider<Cloud, CloudNow>(Cloud.new);

/// Recordings that aren't in the cloud yet, or not out of it, for lack of a connection.
final cloudUnsentProvider = Provider<int>((ref) {
  final now = ref.watch(
    cloudProvider.select((now) => (now.gone.length + now.gonePieces.length, now.stop)),
  );
  if (!ref.watch(keepsSoundProvider) || now.$2 == CloudStop.full) return now.$1;
  return now.$1 +
      (ref.watch(soundsProvider).value ?? const <SoundPiece>[])
          .where((piece) => piece.cloud == CloudPlace.wanted)
          .map((piece) => piece.about)
          .toSet()
          .length;
});
