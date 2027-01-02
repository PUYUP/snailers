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
/// to be told. [sent]: the server has it, but the session as it was last read doesn't yet; without
/// it the moment would be gone from the timeline for a while. [offline]: the last try found no
/// connection.
typedef Outbox = ({
  List<PendingMoment> waiting,
  List<PendingMoment> refused,
  List<PendingMoment> sent,
  bool offline,
});

/// Photos and notes of a live session go through here: kept on the device first, then
/// sent one by one in the order they were made. Without a connection they wait, and are
/// tried again by themselves, also after the app was closed.
class LiveOutbox extends Notifier<Outbox> {
  final _settled = <String, Completer<void>>{};
  Future<void>? _sending;
  Timer? _retry;
  int _attempts = 0;

  /// The one being tried: made ready once, however often it has to be sent.
  ({PendingMoment moment, PreparedPhoto photo})? _ready;

  /// The one the server hears of right now, and whether it was taken back meanwhile.
  String? _telling;
  bool _unwanted = false;

  /// How much of the one that's being sent is there, 0 to 1.
  final sending = ValueNotifier<double>(0);

  OutboxStore get _store => ref.read(outboxStoreProvider);

  @override
  Outbox build() {
    ref.onDispose(() => _retry?.cancel());
    return (waiting: const [], refused: const [], sent: const [], offline: false);
  }

  /// The videos the server has heard of since the app was opened.
  final _there = <String>{};

  /// A video of a live session, by the time it was recorded: from when it begins, and again each
  /// time it's longer, with a newer [still] of it. Ends once it's kept here. [there]: the server
  /// had it before.
  Future<void> film(
    String sessionId, {
    required String id,
    required DateTime at,
    required MomentVideo video,
    Uint8List? still,
    bool there = false,
  }) async {
    final me = await _me();
    final before = state.waiting.where((moment) => moment.id == id).firstOrNull;
    final moment = PendingMoment(
      id: id,
      sessionId: sessionId,
      at: at,
      video: video,
      photoName: still == null ? before?.photoName : 'still.jpg',
      there: there || _there.contains(id) || (before?.there ?? false),
      account: me,
    );
    if (!ref.mounted) return;
    _now(
      waiting: state.waiting.any((one) => one.id == id)
          ? [for (final one in state.waiting) one.id == id ? moment : one]
          : [...state.waiting, moment],
      refused: _without(id, state.refused),
    );
    await _inTurn(() => _store.save(moment, still));
    unawaited(send());
  }

  /// A video is kept again and again, also while it's being sent: its files are written and
  /// deleted one after the other.
  Future<void> _files = Future.value();

  Future<void> _inTurn(Future<void> Function() what) {
    final done = _files.then((_) => what());
    _files = done.then((_) {}, onError: (_) {});
    return done;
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

  void _now({
    List<PendingMoment>? waiting,
    List<PendingMoment>? refused,
    List<PendingMoment>? sent,
    bool? offline,
  }) => state = (
    waiting: waiting ?? state.waiting,
    refused: refused ?? state.refused,
    sent: sent ?? state.sent,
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
    state = (waiting: const [], refused: const [], sent: const [], offline: false);
    for (final moment in left) {
      _settled.remove(moment.id)?.complete();
      if (forGood) await _store.remove(moment.id);
    }
  }

  /// Taken back before the server had it. False when the server has it: it isn't here (any more),
  /// or only what's new of it.
  Future<bool> takeBack(String id) async {
    if (state.sent.any((moment) => moment.id == id)) _now(sent: _without(id, state.sent));
    final moment = [
      ...state.waiting,
      ...state.refused,
    ].where((moment) => moment.id == id).firstOrNull;
    if (moment == null) return false;
    if (_telling == id) _unwanted = true;
    _now(waiting: _without(id, state.waiting), refused: _without(id, state.refused));
    _settled.remove(id)?.complete();
    await _store.remove(id);
    return !moment.there;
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
      await _files;
      if (!ref.mounted || state.waiting.isEmpty) return;
      final moment = state.waiting.first;
      Object? refused;
      _telling = moment.id;
      sending.value = 0;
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
                videoMs: moment.video?.ms,
                videoHeard: moment.video?.heard ?? false,
                videoGoing: moment.video?.going ?? false,
                videoParts: moment.video?.parts,
              ),
            );
      } on Object catch (error) {
        if (_worthRetrying(error)) return _park();
        refused = error;
      } finally {
        _telling = null;
        sending.value = 0;
      }
      if (!ref.mounted) return;
      _attempts = 0;
      _ready = null;
      final (settled, unwanted) = (_settled.remove(moment.id), _unwanted);
      if (refused == null && moment.video != null) _there.add(moment.id);
      if (state.waiting.where((one) => one.id == moment.id).firstOrNull case final newer?
          when !identical(newer, moment)) {
        // It grew while it was sent: that goes there now.
        if (refused == null && !newer.there) {
          final known = newer.known();
          _now(waiting: [for (final one in state.waiting) identical(one, newer) ? known : one]);
          await _inTurn(() => _store.save(known, null));
        }
        continue;
      }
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
      final stays = refused == null && !unwanted;
      _now(
        waiting: _without(moment.id, state.waiting),
        sent: stays ? [..._without(moment.id, state.sent), moment] : null,
        offline: false,
      );
      await _inTurn(() => _store.remove(moment.id));
      if (!ref.mounted) return;
      refused == null ? settled?.complete() : settled?.completeError(refused);
      final live = ref.read(liveActionsProvider);
      if (unwanted && refused == null) {
        live.removeUpdate(moment.sessionId, moment.id).ignore();
      } else {
        live.refresh(moment.sessionId);
        if (stays) unawaited(_read(moment));
      }
    }
  }

  /// The session is read again: from then on it's in there, and not needed from here any more.
  Future<void> _read(PendingMoment moment) async {
    final session = liveSessionProvider(moment.sessionId);
    if (ref.read(session.exists)) {
      try {
        await ref.read(session.future);
      } on Object {
        return; // still the one from before: it stays, until it's taken back
      }
    }
    if (ref.mounted) _now(sent: _without(moment.id, state.sent));
  }

  /// Names its photo for the server, or null if it has none.
  Future<String?> _upload(PendingMoment moment) async {
    if (moment.photoName == null) return null;
    final uploader = ref.read(photoUploaderProvider);
    if (!identical(_ready?.moment, moment)) {
      final file = await _store.photo(moment);
      if (file == null) return null;
      final films = moment.video?.going ?? false;
      final asIs = films ? await asItIs(file) : null;
      _ready = (moment: moment, photo: asIs ?? await uploader.prepare(file));
    }
    return uploader.send(_ready!.photo, onProgress: (sent) => sending.value = sent);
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
