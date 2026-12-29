import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../../core/network/api_providers.dart' show tokenStorageProvider;
import '../../../core/network/photo_upload.dart';
import '../../../core/uuid.dart';
import '../../../i18n/tr.dart';
import '../../canvas/journal_sync.dart' show accountOf;
import 'live_providers.dart';
import 'outbox_store.dart';

/// [runSnailog] gives the device's own; tests keep it in memory.
final outboxStoreProvider = Provider<OutboxStore>((_) => MemoryOutboxStore());

/// What's still on this device. [refused]: what the server doesn't take, after nobody was there
/// to be told. [offline]: the last try found no connection.
typedef Outbox = ({List<PendingMoment> waiting, List<PendingMoment> refused, bool offline});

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

  /// The one the server hears of right now, and whether it was taken back meanwhile.
  String? _telling;
  bool _unwanted = false;

  OutboxStore get _store => ref.read(outboxStoreProvider);

  @override
  Outbox build() {
    ref.onDispose(() => _retry?.cancel());
    return (waiting: const [], refused: const [], offline: false);
  }

  /// Ends once it's sent, or safely waiting here for a connection. Throws what the
  /// server said if it doesn't want it.
  Future<void> add(String sessionId, {String? note, XFile? photo}) async {
    final at = DateTime.now();
    final moment = PendingMoment(
      id: newUuid(),
      sessionId: sessionId,
      at: at,
      note: note,
      photoName: photo?.name,
      account: await _me(),
    );
    await _store.save(moment, await photo?.readAsBytes());
    final settled = _settled[moment.id] = Completer<void>();
    _now(waiting: [...state.waiting, moment]);
    unawaited(send());
    await settled.future;
  }

  void _now({List<PendingMoment>? waiting, List<PendingMoment>? refused, bool? offline}) =>
      state = (
        waiting: waiting ?? state.waiting,
        refused: refused ?? state.refused,
        offline: offline ?? state.offline,
      );

  static List<PendingMoment> _without(String id, List<PendingMoment> moments) => [
    for (final moment in moments)
      if (moment.id != id) moment,
  ];

  Future<String?> _me() async {
    try {
      return await accountOf(ref.read(tokenStorageProvider));
    } on Object {
      return null;
    }
  }

  /// What an earlier run of the app left behind, or they themselves when they signed out.
  Future<void> resume() async {
    try {
      final (left, me) = (await _store.load(), await _me());
      final mine = <PendingMoment>[];
      for (final moment in left) {
        if (moment.account == null && me != null) {
          // From before there was one with each.
          final its = moment.but(account: me);
          await _store.save(its, null);
          mine.add(its);
        } else if (moment.account == me) {
          mine.add(moment);
        }
      }
      if (!ref.mounted) return;
      final known = {
        for (final moment in [...state.waiting, ...state.refused]) moment.id,
      };
      final others = mine.where((moment) => !known.contains(moment.id));
      _now(
        waiting: [...others.where((moment) => moment.refused == null), ...state.waiting],
        refused: [...others.where((moment) => moment.refused != null), ...state.refused],
      );
      await send();
    } on Object catch (error) {
      debugPrint('Live outbox: $error');
    }
  }

  /// Signed out. What's still here waits for when they're back, unless they're gone [forGood].
  Future<void> signedOut({bool forGood = false}) async {
    _retry?.cancel();
    final left = [...state.waiting, ...state.refused];
    state = (waiting: const [], refused: const [], offline: false);
    for (final moment in left) {
      _settled.remove(moment.id)?.complete();
      if (forGood) await _store.remove(moment.id);
    }
  }

  /// Taken back before the server had it. False: it isn't here (any more).
  Future<bool> takeBack(String id) async {
    if (![...state.waiting, ...state.refused].any((moment) => moment.id == id)) return false;
    if (_telling == id) _unwanted = true;
    _now(waiting: _without(id, state.waiting), refused: _without(id, state.refused));
    _settled.remove(id)?.complete();
    await _store.remove(id);
    return true;
  }

  /// Tells the server once more what it didn't take.
  Future<void> tryAgain(PendingMoment refused) async {
    final moment = refused.but(refused: () => null);
    await _store.save(moment, null);
    if (!ref.mounted) return;
    _now(waiting: [...state.waiting, moment], refused: _without(moment.id, state.refused));
    await send();
  }

  /// The photo of one that's here, as it was taken.
  Future<Uint8List?> photoOf(String id) async {
    final moment = [
      ...state.waiting,
      ...state.refused,
    ].where((moment) => moment.id == id).firstOrNull;
    return moment == null ? null : _store.photo(moment);
  }

  /// Sends what's waiting, as far as the connection goes.
  Future<void> send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    _retry?.cancel();
    while (state.waiting.isNotEmpty) {
      final moment = state.waiting.first;
      Object? refused;
      _telling = moment.id;
      _unwanted = false;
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
      } finally {
        _telling = null;
      }
      if (!ref.mounted) return;
      _attempts = 0;
      _ready = null;
      final (settled, unwanted) = (_settled.remove(moment.id), _unwanted);
      if (refused != null && settled == null && state.waiting.contains(moment)) {
        // Nobody is waiting to be told: it stays, with why.
        final why = describeApiError(refused), after = moment.but(refused: () => why);
        await _store.save(after, null);
        if (!ref.mounted) return;
        _now(
          waiting: _without(moment.id, state.waiting),
          refused: [...state.refused, after],
          offline: false,
        );
        continue;
      }
      await _store.remove(moment.id);
      if (!ref.mounted) return;
      _now(waiting: _without(moment.id, state.waiting), offline: false);
      refused == null ? settled?.complete() : settled?.completeError(refused);
      final live = ref.read(liveActionsProvider);
      if (unwanted && refused == null) {
        live.removeUpdate(moment.sessionId, moment.id).ignore();
      } else {
        live.refresh(moment.sessionId);
      }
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
    _now(offline: true);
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
}

final liveOutboxProvider = NotifierProvider<LiveOutbox, Outbox>(LiveOutbox.new);

/// Said to the maker who wants to end a session that isn't all there yet.
class StillWaiting implements Exception {
  const StillWaiting(this.count);

  final int count;

  @override
  String toString() => tr(
    'Still waiting for a connection: {count}. Finish once everything is sent.',
    {'count': count},
  );
}
