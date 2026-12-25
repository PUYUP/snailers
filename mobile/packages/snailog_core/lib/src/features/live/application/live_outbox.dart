import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/photo_upload.dart';
import 'live_providers.dart';
import 'outbox_store.dart';

/// [runSnailog] gives the device's own; tests keep it in memory.
final outboxStoreProvider = Provider<OutboxStore>((_) => MemoryOutboxStore());

/// What's still on this device. [offline]: the last try found no connection.
typedef Outbox = ({List<PendingMoment> waiting, bool offline});

/// Photos and notes of a live session go through here: kept on the device first, then
/// sent one by one in the order they were made. Without a connection they wait, and are
/// tried again by themselves, also after the app was closed.
class LiveOutbox extends Notifier<Outbox> {
  final _settled = <String, Completer<void>>{};
  Future<void>? _sending;
  Timer? _retry;
  int _attempts = 0;

  /// The one being tried: made ready once, however often it has to be sent.
  ({String id, PreparedPhoto photo})? _ready;

  OutboxStore get _store => ref.read(outboxStoreProvider);

  @override
  Outbox build() {
    ref.onDispose(() => _retry?.cancel());
    return (waiting: const [], offline: false);
  }

  /// Ends once it's sent, or safely waiting here for a connection. Throws what the
  /// server said if it doesn't want it.
  Future<void> add(String sessionId, {String? note, XFile? photo}) async {
    final at = DateTime.now();
    final moment = PendingMoment(
      id: _uuid(),
      sessionId: sessionId,
      at: at,
      note: note,
      photoName: photo?.name,
    );
    await _store.save(moment, await photo?.readAsBytes());
    final settled = _settled[moment.id] = Completer<void>();
    state = (waiting: [...state.waiting, moment], offline: state.offline);
    unawaited(send());
    await settled.future;
  }

  /// What an earlier run of the app left behind.
  Future<void> resume() async {
    try {
      final left = await _store.load();
      final known = {for (final moment in state.waiting) moment.id};
      state = (
        waiting: [
          for (final moment in left)
            if (!known.contains(moment.id)) moment,
          ...state.waiting,
        ],
        offline: state.offline,
      );
      await send();
    } on Object catch (error) {
      debugPrint('Live outbox: $error');
    }
  }

  /// Signed out: they were this person's.
  Future<void> clear() async {
    _retry?.cancel();
    final left = state.waiting;
    state = (waiting: const [], offline: false);
    for (final moment in left) {
      _settled.remove(moment.id)?.complete();
      await _store.remove(moment.id);
    }
  }

  /// Sends what's waiting, as far as the connection goes.
  Future<void> send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    _retry?.cancel();
    while (state.waiting.isNotEmpty) {
      final moment = state.waiting.first;
      Object? refused;
      try {
        final photo = await _upload(moment);
        await ref
            .read(liveApiProvider)
            .liveUpdatesCreate(
              id: moment.sessionId,
              body: UpdateRequest(
                note: moment.note,
                photo: photo,
                clientId: moment.id,
                takenAt: moment.at,
              ),
            );
      } on Object catch (error) {
        if (_worthRetrying(error)) return _park();
        refused = error;
      }
      if (!ref.mounted) return;
      _attempts = 0;
      _ready = null;
      await _store.remove(moment.id);
      if (!ref.mounted) return;
      state = (
        waiting: [
          for (final other in state.waiting)
            if (other.id != moment.id) other,
        ],
        offline: false,
      );
      final settled = _settled.remove(moment.id);
      refused == null ? settled?.complete() : settled?.completeError(refused);
      ref.read(liveActionsProvider).refresh(moment.sessionId);
    }
  }

  /// Names its photo for the server, or null if it has none.
  Future<String?> _upload(PendingMoment moment) async {
    if (moment.photoName == null) return null;
    final uploader = ref.read(photoUploaderProvider);
    if (_ready?.id != moment.id) {
      final file = await _store.photo(moment);
      if (file == null) return null;
      _ready = (id: moment.id, photo: await uploader.prepare(file));
    }
    return uploader.send(_ready!.photo);
  }

  void _park() {
    if (!ref.mounted) return;
    state = (waiting: state.waiting, offline: true);
    for (final settled in _settled.values) {
      settled.complete();
    }
    _settled.clear();
    final wait = Duration(seconds: math.min(30, 3 << math.min(_attempts, 4)));
    _attempts++;
    _retry = Timer(wait, send);
  }

  /// No connection, or a server that's busy or restarting; not one that says no.
  static bool _worthRetrying(Object error) {
    if (error is! DioException) return false;
    final status = error.response?.statusCode;
    return status == null || status >= 500 || const {401, 408, 429}.contains(status);
  }

  static String _uuid() {
    final random = math.Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    final hex = [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
  }
}

final liveOutboxProvider = NotifierProvider<LiveOutbox, Outbox>(LiveOutbox.new);

/// Said to the maker who wants to end a session that isn't all there yet.
class StillWaiting implements Exception {
  const StillWaiting(this.count);

  final int count;

  @override
  String toString() =>
      '$count ${count == 1 ? 'moment is' : 'moments are'} still waiting for a connection. '
      'Finish once they’re sent.';
}
