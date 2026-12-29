import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:snailog_api/api_v1.dart' show Handover;

import '../../../config/app_config.dart';
import '../../../core/network/api_providers.dart';
import '../aac.dart';
import '../sound_piece.dart';
import '../sound_store.dart';
import '../sounds.dart';
import 'room_line.dart';
import 'room_log.dart';

/// To and from the storage itself, without our sign-in: the address is the key.
final soundFilesProvider = Provider<Dio>((ref) {
  final files = Dio(
    BaseOptions(
      connectTimeout: AppConfig.connectTimeout,
      sendTimeout: const Duration(minutes: 30),
      receiveTimeout: const Duration(minutes: 2),
    ),
  );
  ref.onDispose(files.close);
  return files;
});

/// On the main phone: what another one recorded for it and isn't here yet. It's fetched, cut
/// into what belongs to which page, and gone from everywhere else then.
class Arrivals extends Notifier<List<RoomLog>> {
  /// Nobody comes any more: the other phone keeps it as its own by then.
  static const _patience = Duration(days: 32);

  RoomLine? _line;
  Future<void>? _fetching;
  bool _again = false;
  Timer? _later;

  Future<SoundStore> get _store => ref.read(soundStoreProvider.future);

  @override
  List<RoomLog> build() {
    ref
      ..watch(soundStoreProvider)
      ..onDispose(_hangUp);
    return const [];
  }

  void _hangUp() {
    _later?.cancel();
    _line?.close();
    _line = null;
  }

  /// Someone is signed in and looks at the app.
  Future<void> start() async {
    final store = await _store;
    final known = {for (final log in state) log.id};
    final oldest = DateTime.now().subtract(_patience).millisecondsSinceEpoch;
    for (final log in await store.rooms()) {
      if (known.contains(log.id) || going == log.id) continue;
      // The app was gone in the middle: it's over since then.
      if (log.ended == null) log.end(DateTime.now().millisecondsSinceEpoch);
      if (!log.joined || log.isWhole || log.ended! < oldest) {
        await store.dropRoom(log.id);
      } else {
        state = [...state, log];
      }
    }
    _listen();
    await fetch();
  }

  /// The one that's being recorded right now.
  String? going;

  Future<void> add(RoomLog log) async {
    final store = await _store;
    if (!log.joined || log.isWhole) return store.dropRoom(log.id);
    await store.keepRoom(log);
    state = [...state, log];
    _listen();
    unawaited(fetch());
  }

  /// Not wanted any more. What the other phone has stays there.
  Future<void> forget(RoomLog log) => _drop(log);

  Future<void> _drop(RoomLog log) async {
    state = [
      for (final one in state)
        if (one.id != log.id) one,
    ];
    if (state.isEmpty) _hangUp();
    await (await _store).dropRoom(log.id);
  }

  void _listen() {
    if (state.isEmpty) return _hangUp();
    if (_line case final line?) return line.now();
    _line = RoomLine(
      ref,
      onHeard: (message) {
        if (message['type'] == 'handed') unawaited(fetch());
        if (message case {'type': 'said', 'say': final Map<dynamic, dynamic> say}) {
          final log = state.where((one) => one.id == say['room']).firstOrNull;
          if (log == null) return;
          if (say['total'] case final int total) log.total = total;
          if (log.isWhole) unawaited(_drop(log));
        }
      },
      onLinked: () {
        // It may not have heard that it's over.
        for (final log in state) {
          _line?.send({'type': 'want', 'room': log.id, 'want': 'stop'});
        }
        unawaited(fetch());
      },
    );
  }

  /// Gets what's waiting. Asked for once more meanwhile, it looks once more after.
  Future<void> fetch() {
    if (_fetching case final fetching?) {
      _again = true;
      return fetching;
    }
    return _fetching = () async {
      try {
        do {
          _again = false;
          await _fetch();
        } while (_again);
      } on Object catch (error) {
        debugPrint('From the other phone: $error');
        _later?.cancel();
        _later = Timer(const Duration(seconds: 30), fetch);
      } finally {
        _fetching = null;
      }
    }();
  }

  static const _rooms = 50; // the server looks for no more at once

  Future<void> _fetch() async {
    final api = ref.read(snailogApiProvider).sound;
    for (var i = 0; i < state.length; i += _rooms) {
      final rooms = [for (final log in state.skip(i).take(_rooms)) log.id];
      while (true) {
        final some = await api.soundHandoversWaiting(rooms: rooms.join(','));
        for (final one in some.handovers) {
          await _take(one);
        }
        if (!some.more || some.handovers.isEmpty) break;
      }
    }
  }

  Future<void> _take(Handover one) async {
    final log = state.where((log) => log.id == one.room).firstOrNull;
    final api = ref.read(snailogApiProvider).sound;
    if (log == null || one.url == null) return;
    if (!log.got.contains(one.id)) {
      final store = await _store;
      final folder = await (await getTemporaryDirectory()).createTemp('sound');
      try {
        final whole = File('${folder.path}/whole.m4a');
        await ref.read(soundFilesProvider).download(one.url!, whole.path);
        if (await whole.length() != one.size) throw StateError('only a part of it came');
        final levels = base64Decode(one.levels);
        final cuts = log.cuts(one.began, one.ms);
        for (final (n, cut) in cuts.indexed) {
          final all = cut.begin == 0 && cut.end == one.ms;
          final part = all ? whole : File('${folder.path}/$n.m4a');
          final size = all
              ? (ms: one.ms, bytes: one.size)
              : await partOf(whole, part, begin: cut.begin, end: cut.end);
          if (size == null) continue;
          final piece = SoundPiece(
            id: partId(one.id, n),
            about: cut.of.about,
            title: cut.of.title,
            began: one.began + cut.begin,
            ms: size.ms,
            bytes: size.bytes,
            levels: levelsIn(levels, cut.begin, cut.end),
          );
          await store.take(piece, part);
          ref.read(soundsProvider.notifier).put(piece.id, piece);
        }
      } finally {
        await folder.delete(recursive: true);
      }
      log.got.add(one.id);
      log.total = one.total;
      await store.keepRoom(log);
    }
    // Only now: it's here.
    await api.soundHandoversDestroy(id: one.id);
    log.isWhole ? await _drop(log) : state = [...state];
  }

  /// Of a recording's [levels], those from [begin] to [end] in milliseconds.
  static Uint8List levelsIn(Uint8List levels, int begin, int end) {
    int at(int ms) => math.min(levels.length, ms * SoundPiece.levelsASecond ~/ 1000);
    return levels.sublist(at(begin), math.max(at(begin), at(end)));
  }
}

final arrivalsProvider = NotifierProvider<Arrivals, List<RoomLog>>(Arrivals.new);

/// How long that is what's on its way with something, in milliseconds; null when nothing is. A
/// recording that's partly here already is counted there.
final comingOfProvider = Provider.autoDispose.family<int?, SoundAbout>((ref, about) {
  final logs = ref.watch(arrivalsProvider).where((log) => log.isOf(about));
  if (logs.isEmpty) return null;
  return logs.fold<int>(0, (sum, log) => sum + (log.got.isEmpty ? log.msOf(about) : 0));
});
