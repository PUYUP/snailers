import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:snailog_api/api_v1.dart'
    show KeptVideo, VideoClaimRequest, VideoStartRequest, WholeVideo;

import '../../../core/network/api_providers.dart';
import '../../../core/phone.dart';
import '../../auth/application/auth_controller.dart';
import '../../pro/pro_status.dart';
import '../../sound/cloud/cloud.dart' show keepsSoundProvider;
import '../../sound/sound_piece.dart';
import '../../sound/two/arrivals.dart' show soundFilesProvider;
import '../video_piece.dart';
import '../video_recorder.dart';
import '../video_store.dart';
import '../videos.dart';

/// What's in the way of a video that should be in the cloud.
enum VideoHold {
  /// There's a connection, but not one over Wi-Fi.
  wifi,

  /// One is being recorded: the phone is warm enough by that.
  recording,

  /// There's no connection, most likely.
  stuck,

  /// There's no more room.
  full,

  /// Only with PRO + Recording.
  plan,
}

@immutable
class VideoCloudNow {
  const VideoCloudNow({
    this.usedMs = 0,
    this.mostMs = 100 * 3600000,
    this.all = true,
    this.wifiOnly = true,
    this.gone = const {},
    this.sending,
    this.hold,
  });

  factory VideoCloudNow.fromJson(Map<String, Object?> json) => VideoCloudNow(
    usedMs: json['used']! as int,
    mostMs: json['most']! as int,
    all: json['all']! as bool,
    wifiOnly: json['wifi']! as bool,
    gone: {...(json['gone']! as List).cast<String>()},
  );

  /// How long what's there is together, and how long it can be.
  final int usedMs;
  final int mostMs;

  /// Every video goes there by itself.
  final bool all;

  /// They're large: mobile data is only used for them when they say so.
  final bool wifiOnly;

  /// Thrown out here, by the id of the take, and the server is yet to be told.
  final Set<String> gone;

  /// Which is being sent, and how much of it is there, 0 to 1. Null when none is.
  final ({String take, double part})? sending;
  final VideoHold? hold;

  VideoCloudNow but({
    int? usedMs,
    int? mostMs,
    bool? all,
    bool? wifiOnly,
    Set<String>? gone,
    ({String take, double part})? Function()? sending,
    VideoHold? Function()? hold,
  }) => VideoCloudNow(
    usedMs: usedMs ?? this.usedMs,
    mostMs: mostMs ?? this.mostMs,
    all: all ?? this.all,
    wifiOnly: wifiOnly ?? this.wifiOnly,
    gone: gone ?? this.gone,
    sending: sending == null ? this.sending : sending(),
    hold: hold == null ? this.hold : hold(),
  );

  Map<String, Object?> toJson() => {
    'used': usedMs,
    'most': mostMs,
    'all': all,
    'wifi': wifiOnly,
    'gone': [...gone],
  };
}

/// Videos in the cloud, the same way as whole recordings of sound (`sound/cloud/cloud.dart`):
/// brings them there, knows which of them are, and gets them back on a phone that doesn't have
/// them. They're far larger, so they wait for Wi-Fi, and go piece by piece: what's there needn't
/// be sent again.
class VideoCloud extends Notifier<VideoCloudNow> {
  static const _note = 'cloud';

  /// How often it looks whether there's Wi-Fi by now, while the app is open.
  static const looks = Duration(minutes: 2);

  Future<void>? _going;

  /// Whose it is what's being done.
  VideoStore? _goingWith;
  bool _again = false;
  Timer? _later;
  int _tries = 0;
  late Future<void> _here;

  /// Something was kept or thrown out here before: then it's worth asking what's there.
  bool _known = false;

  Future<VideoStore> get _store => ref.read(videoStoreProvider.future);
  Videos get _videos => ref.read(videosProvider.notifier);

  @override
  VideoCloudNow build() {
    ref
      ..watch(videoStoreProvider.future)
      ..onDispose(() => _later?.cancel())
      ..listen(keepsSoundProvider, (before, now) {
        if (now && !(before ?? false)) unawaited(go());
      })
      // After it, and what waited meanwhile.
      ..listen(videoRecorderProvider.select((now) => now.on), (before, now) {
        if (before == true && !now) unawaited(go());
      });
    // Perhaps of someone else than before.
    _known = false;
    _asked.clear();
    _here = Future.microtask(_load);
    return const VideoCloudNow();
  }

  Future<void> _load() async {
    try {
      final before = await (await _store).noted(of: _note);
      if (!ref.mounted || before == null) return;
      state = VideoCloudNow.fromJson((jsonDecode(before) as Map).cast());
      _known = true;
    } on Object catch (error) {
      debugPrint('Videos in the cloud: $error');
    }
  }

  Future<void> _put(VideoCloudNow next) async {
    state = next;
    _known = true;
    await (await _store).note(jsonEncode(next.toJson()), of: _note);
  }

  Future<void> _keep(VideoPiece piece) async {
    final store = await _store;
    if (_goingWith case final other? when other != store) {
      throw StateError('someone else is signed in by now');
    }
    await store.keep(piece);
    _videos.put(piece);
  }

  Future<void> _drop(VideoPiece piece) async {
    await (await _store).remove(piece.id);
    _videos.drop(piece);
  }

  static String _takeOf(VideoPiece piece) => piece.take.isEmpty ? piece.id : piece.take;

  Future<List<VideoPiece>> _of(String take) async => [
    for (final piece in await ref.read(videosProvider.future))
      if (_takeOf(piece) == take) piece,
  ];

  /// All of them by themselves from now on, or only those that are picked.
  Future<void> keepAll({required bool on}) async {
    await _here;
    await _put(state.but(all: on));
    if (on) return go();
    // What hadn't left yet, doesn't.
    for (final piece in await ref.read(videosProvider.future)) {
      if (piece.cloud == CloudPlace.wanted) await _keep(piece.but(cloud: CloudPlace.none));
    }
    state = state.but(hold: () => null);
  }

  /// Only over Wi-Fi, or over anything there is.
  Future<void> onlyWifi({required bool on}) async {
    await _here;
    await _put(state.but(wifiOnly: on));
    unawaited(go());
  }

  /// This one, whatever happens to the others.
  Future<void> want(VideoTake take) async {
    await _here;
    for (final piece in await _of(take.id)) {
      if (piece.cloud != CloudPlace.kept) await _keep(piece.but(cloud: CloudPlace.wanted));
    }
    if (state.gone.contains(take.id)) {
      await _put(state.but(gone: {...state.gone}..remove(take.id)));
    }
    unawaited(go());
  }

  /// Out of the cloud. What's on this phone stays, and doesn't go there again by itself.
  Future<void> takeOut(VideoTake take) async {
    await _here;
    final pieces = await _of(take.id);
    for (final piece in pieces) {
      piece.here ? await _keep(piece.but(cloud: CloudPlace.never)) : await _drop(piece);
    }
    if (!pieces.any(
      (piece) => piece.cloud == CloudPlace.kept || piece.cloud == CloudPlace.wanted,
    )) {
      return;
    }
    await _put(state.but(gone: {...state.gone, take.id}));
    unawaited(go());
  }

  /// From this phone only.
  Future<void> letGo(VideoTake take) async {
    final store = await _store;
    for (final piece in await _of(take.id)) {
      if (!piece.here || piece.cloud != CloudPlace.kept) continue;
      await store.letGo(piece);
      _videos.put(piece.but(here: false));
    }
  }

  /// Fetches what isn't on this phone. Throws when that can't be done now, or it was cancelled;
  /// the pieces that came until then stay.
  Future<void> bring(
    VideoTake take, {
    void Function(double part)? onProgress,
    CancelToken? cancel,
  }) async {
    final away = [
      for (final piece in await _of(take.id))
        if (!piece.here) piece,
    ];
    if (away.isEmpty) return;
    final there = {for (final one in await _ask(take.id)) one.id: one};
    final (store, files) = (await _store, ref.read(soundFilesProvider));
    final folder = await (await getTemporaryDirectory()).createTemp('video-cloud');
    final all = away.fold(0, (sum, piece) => sum + piece.bytes);
    var done = 0;
    try {
      for (final piece in away) {
        final one = there[piece.id];
        if (one == null) throw StateError('it is not there any more');
        final file = File('${folder.path}/${piece.id}.mp4');
        await files.download(
          one.url,
          file.path,
          cancelToken: cancel,
          onReceiveProgress: (got, _) =>
              onProgress?.call(all == 0 ? 0 : ((done + got) / all).clamp(0, 1)),
        );
        if (await file.length() != one.size) throw StateError('only a part of it came');
        _videos.put(await store.take(piece.but(here: true), file));
        done += piece.bytes;
      }
    } finally {
      await folder.delete(recursive: true);
    }
  }

  final _asked = <String, (DateTime, Future<List<WholeVideo>>)>{};

  Future<List<WholeVideo>> _ask(String take) async =>
      (await ref.read(snailogApiProvider).video.videoCloudRetrieve(take: take)).pieces;

  /// Where a piece that isn't here can be watched. The address is good for some hours.
  Future<Uri?> addressOf(String id) async {
    final piece = (await ref.read(videosProvider.future)).where((one) => one.id == id).firstOrNull;
    if (piece == null) return null;
    final (take, now) = (_takeOf(piece), DateTime.now());
    var asked = _asked[take];
    if (asked == null || now.difference(asked.$1) > const Duration(hours: 4)) {
      _asked[take] = asked = (now, _ask(take));
    }
    try {
      final one = (await asked.$2).where((one) => one.id == id).firstOrNull;
      if (one == null) unawaited(_asked.remove(take)?.$2);
      return one == null ? null : Uri.parse(one.url);
    } on Object {
      unawaited(_asked.remove(take)?.$2.then((_) {}, onError: (_) {}));
      rethrow;
    }
  }

  /// When the app opens, when it's looked at again, and after a video.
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
        if (state.hold == VideoHold.stuck) state = state.but(hold: () => null);
      } on Object catch (error) {
        debugPrint('Videos in the cloud: $error');
        if (!ref.mounted) return;
        state = state.but(hold: () => VideoHold.stuck);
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
    for (final take in {...state.gone}) {
      await ref.read(snailogApiProvider).video.videoCloudDestroy(take: take);
      _asked.remove(take);
      await _put(state.but(gone: {...state.gone}..remove(take)));
    }
  }

  /// What's there now: another phone may have brought something, or thrown something out.
  Future<void> _look() async {
    final mine = await ref.read(videosProvider.future);
    final any = mine.any((piece) => piece.cloud == CloudPlace.kept);
    if (_known && !any && !ref.read(keepsSoundProvider)) return;
    final there = <String, KeptVideo>{};
    String? after;
    var (used, most) = (0, 0);
    do {
      final some = await ref.read(snailogApiProvider).video.videoCloudMine(after: after);
      (used, most, after) = (some.usedMs, some.mostMs, some.next);
      for (final one in some.pieces) {
        there[one.id] = one;
      }
    } while (after != null);
    if (!ref.mounted) return;
    final here = {for (final piece in mine) piece.id};
    for (final piece in mine) {
      if (there.containsKey(piece.id)) {
        if (piece.cloud != CloudPlace.kept && !state.gone.contains(_takeOf(piece))) {
          await _keep(piece.but(cloud: CloudPlace.kept));
        }
      } else if (!piece.here) {
        await _drop(piece);
      } else if (piece.cloud == CloudPlace.kept) {
        await _keep(piece.but(cloud: CloudPlace.never));
      }
    }
    for (final one in there.values) {
      if (here.contains(one.id) || state.gone.contains(one.take)) continue;
      await _keep(
        VideoPiece(
          id: one.id,
          about: aboutLive(one.session),
          take: one.take,
          title: one.title,
          began: one.began,
          ms: one.ms,
          heard: one.heard,
          bytes: one.size,
          cloud: CloudPlace.kept,
          here: false,
        ),
      );
    }
    if (_known || there.isNotEmpty || used > 0) {
      await _put(state.but(usedMs: used, mostMs: most));
    } else {
      state = state.but(mostMs: most);
    }
  }

  /// Why nothing can be sent right now, though it could be otherwise.
  Future<VideoHold?> _held() async {
    if (ref.read(videoRecorderProvider).on) return VideoHold.recording;
    return state.wifiOnly && await ref.read(phoneProvider).isMetered() ? VideoHold.wifi : null;
  }

  Future<void> _send() async {
    if (!ref.read(keepsSoundProvider)) return;
    // What's being recorded goes along once all of it is there.
    final going = ref.read(videoRecorderProvider.notifier).take;
    final waiting = <VideoPiece>[];
    for (final piece in await ref.read(videosProvider.future)) {
      if (!piece.here || piece.about.kind != SoundKind.live || _takeOf(piece) == going) continue;
      if (piece.cloud == CloudPlace.none && state.all) {
        final wanted = piece.but(cloud: CloudPlace.wanted);
        await _keep(wanted);
        waiting.add(wanted);
      } else if (piece.cloud == CloudPlace.wanted) {
        waiting.add(piece);
      }
    }
    if (waiting.isEmpty) {
      if (state.hold != null) state = state.but(hold: () => null);
      return;
    }
    final bytes = <String, int>{}, done = <String, int>{};
    for (final piece in waiting) {
      bytes.update(_takeOf(piece), (sum) => sum + piece.bytes, ifAbsent: () => piece.bytes);
    }
    var full = false;
    for (final piece in waiting) {
      if (await _held() case final held?) {
        if (!ref.mounted) return;
        state = state.but(hold: () => held, sending: () => null);
        if (held == VideoHold.wifi) _later = Timer(looks, go);
        return; // after recording it's called again
      }
      if (!ref.mounted) return;
      final take = _takeOf(piece);
      // It may have been thrown away, or not wanted any more.
      final now = (await _of(take)).where((one) => one.id == piece.id).firstOrNull;
      if (now?.cloud == CloudPlace.wanted) {
        void tell(int sent) {
          if (!ref.mounted) return;
          final (all, before) = (bytes[take]!, done[take] ?? 0);
          state = state.but(
            sending: () => (take: take, part: all == 0 ? 1 : ((before + sent) / all).clamp(0, 1)),
            hold: () => full ? VideoHold.full : null,
          );
        }

        tell(0);
        try {
          await _sendOne(now!, tell);
        } on DioException catch (error) {
          switch (error.response?.statusCode) {
            case 402:
              state = state.but(hold: () => VideoHold.plan, sending: () => null);
              return unawaited(ref.read(proProvider.notifier).refresh());
            case 409:
              state = state.but(hold: () => VideoHold.full, sending: () => null);
              full = true; // something shorter may still fit
            case 400 when error.requestOptions.path.endsWith('/video/cloud/'):
              // It'll never be taken as it is: the others needn't wait for it.
              await _keep(now!.but(cloud: CloudPlace.never));
            default:
              rethrow;
          }
        }
      }
      done.update(take, (sum) => sum + piece.bytes, ifAbsent: () => piece.bytes);
    }
    state = state.but(sending: () => null);
  }

  Future<void> _sendOne(VideoPiece piece, void Function(int sent) tell) async {
    final api = ref.read(snailogApiProvider).video;
    final file = await (await _store).file(piece.id);
    if (!file.existsSync()) return _drop(piece);
    final (size, take) = (await file.length(), _takeOf(piece));
    final there = await api.videoCloudCreate(
      body: VideoStartRequest(id: piece.id, size: size, ms: piece.ms),
    );
    if (there.url case final url?) {
      await ref
          .read(soundFilesProvider)
          .put<void>(
            url,
            data: file.openRead(),
            options: Options(
              contentType: 'video/mp4',
              headers: {Headers.contentLengthHeader: size},
              responseType: ResponseType.plain,
            ),
            onSendProgress: (sent, _) => tell(sent),
          );
      await api.videoCloudClaimCreate(
        body: VideoClaimRequest(
          token: there.token!,
          session: piece.about.id,
          take: take,
          title: String.fromCharCodes(piece.title.runes.take(200)),
          began: piece.began,
          heard: piece.heard,
        ),
      );
    }
    _asked.remove(take);
    final now = (await _of(take)).where((one) => one.id == piece.id).firstOrNull;
    if (now == null || now.cloud == CloudPlace.never) {
      // Thrown away while it was on its way: that's told right away.
      _again = true;
      return _put(state.but(gone: {...state.gone, take}));
    }
    await _keep(now.but(cloud: CloudPlace.kept));
    await _put(state.but(usedMs: state.usedMs + piece.ms));
  }
}

final videoCloudProvider = NotifierProvider<VideoCloud, VideoCloudNow>(VideoCloud.new);

/// Videos that aren't in the cloud yet, or not out of it.
final videoCloudUnsentProvider = Provider<int>((ref) {
  final now = ref.watch(videoCloudProvider.select((now) => (now.gone.length, now.hold)));
  if (!ref.watch(keepsSoundProvider) || now.$2 == VideoHold.full) return now.$1;
  return now.$1 +
      VideoTake.all(ref.watch(videosProvider).value ?? const [])
          .where((take) => take.goesToCloud)
          .length;
});
