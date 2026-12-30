import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart' show HandoverKeptRequest, HandoverStartRequest;

import '../../../core/network/api_providers.dart';
import '../sound_piece.dart';
import '../sounds.dart';
import 'arrivals.dart' show soundFilesProvider;

/// How far what this phone recorded for the main one is.
typedef PassingNow = ({
  /// Of what's being sent, 0 to 1. Null when nothing is.
  double? sending,

  /// The last try didn't work: no connection, most likely.
  bool stuck,
});

/// On the phone that listened: brings what it heard to the storage, from where the main phone
/// gets it. It's thrown away here once it's there, and not before.
class Passing extends Notifier<PassingNow> {
  Future<void>? _going;
  bool _again = false;
  Timer? _later;
  int _tries = 0;

  @override
  PassingNow build() {
    ref
      ..watch(soundStoreProvider.future)
      ..onDispose(() => _later?.cancel());
    return (sending: null, stuck: false);
  }

  /// Those of a room, or of all of them.
  Future<List<SoundPiece>> _pieces([String? room]) async => [
    for (final piece in await ref.read(soundsProvider.future))
      if (piece.about.kind == SoundKind.passing && (room == null || piece.about.id == room)) piece,
  ];

  /// When the app opens, when it's looked at again, and after a recording.
  Future<void> go() {
    if (_going case final going?) {
      _again = true;
      return going;
    }
    _later?.cancel();
    return _going = () async {
      try {
        do {
          _again = false;
          await _send();
        } while (_again);
        _tries = 0;
        state = (sending: null, stuck: false);
      } on Object catch (error) {
        debugPrint('To the other phone: $error');
        state = (sending: null, stuck: true);
        _later = Timer(Duration(seconds: 5 * (1 << (_tries++).clamp(0, 6))), go);
      } finally {
        _going = null;
      }
    }();
  }

  Future<void> _send() async {
    final all = await _pieces();
    final waiting = [
      for (final piece in all)
        if (!piece.sent) piece,
    ];
    final bytes = waiting.fold(0, (sum, piece) => sum + piece.bytes);
    var done = 0;
    for (final piece in waiting) {
      void tell(int sent) =>
          state = (sending: bytes == 0 ? 1 : ((done + sent) / bytes).clamp(0, 1), stuck: false);
      tell(0);
      final total = all.where((one) => one.about == piece.about).length;
      await _sendOne(piece, total, tell);
      done += piece.bytes;
    }
    for (final piece in all) {
      if (piece.sent) await _look(piece);
    }
  }

  Future<void> _sendOne(SoundPiece piece, int total, void Function(int sent) tell) async {
    final api = ref.read(snailogApiProvider).sound;
    final store = await ref.read(soundStoreProvider.future);
    final file = await store.file(piece.id);
    if (file == null) return ref.read(soundsProvider.notifier).put(piece.id, null);
    final size = await file.length();
    final there = await api.soundHandoversCreate(
      body: HandoverStartRequest(id: piece.id, size: size),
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
      await api.soundHandoversKeptCreate(
        body: HandoverKeptRequest(
          token: there.token!,
          room: piece.about.id,
          began: piece.began,
          ms: piece.ms,
          total: total,
          levels: base64Encode(piece.levels),
        ),
      );
    }
    final sent = piece.but(sent: true);
    await store.keep(sent);
    ref.read(soundsProvider.notifier).put(piece.id, sent);
  }

  /// Whether the main phone has it by now.
  Future<void> _look(SoundPiece piece) async {
    final api = ref.read(snailogApiProvider).sound;
    try {
      if ((await api.soundHandoversRetrieve(id: piece.id)).taken) await taken(piece.id);
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
      // It never came for it. Then it stays here, for whoever recorded it.
      final own = piece.but(sent: false, about: (kind: SoundKind.left, id: piece.about.id));
      await (await ref.read(soundStoreProvider.future)).keep(own);
      ref.read(soundsProvider.notifier).put(piece.id, own);
    }
  }

  /// The main phone has it.
  Future<void> taken(String id) async {
    await (await ref.read(soundStoreProvider.future)).remove(id);
    // Nobody waits for this: they may have signed out by now.
    if (ref.mounted) ref.read(soundsProvider.notifier).put(id, null);
  }
}

final passingProvider = NotifierProvider<Passing, PassingNow>(Passing.new);

/// What this phone recorded for another and still has.
final passingPiecesProvider = Provider<List<SoundPiece>>(
  (ref) => [
    for (final piece in ref.watch(soundsProvider).value ?? const <SoundPiece>[])
      if (piece.about.kind == SoundKind.passing) piece,
  ],
);

/// Those that weren't brought to where it gets them yet.
final passingUnsentProvider = Provider<int>(
  (ref) => ref.watch(passingPiecesProvider).where((piece) => !piece.sent).length,
);
