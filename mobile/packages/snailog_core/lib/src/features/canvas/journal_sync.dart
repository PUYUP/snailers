import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../core/network/api_providers.dart';
import '../../core/network/auth_interceptor.dart' show claimsOf;
import '../../core/storage/token_storage.dart';
import '../home/home_order.dart' show hasDigitalProvider;
import 'coming_back.dart';
import 'journal_keeper.dart';
import 'journal_stock.dart';
import 'plan_rings.dart';
import 'shelf.dart';
import 'showing.dart';
import '../../core/network/line.dart';

/// How far the journals are with going to the server.
enum JournalKept { saving, saved, waiting }

/// The way to where the pictures are: without our sign-in, the address itself is the key.
final journalStorageProvider = Provider<Dio>((ref) {
  final storage = Dio(
    BaseOptions(
      connectTimeout: AppConfig.connectTimeout,
      sendTimeout: const Duration(minutes: 2),
      receiveTimeout: const Duration(minutes: 2),
    ),
  )..httpClientAdapter = sharedLine;
  return storage;
});

/// Brings the journals of whoever is signed in to the server by itself: a moment after
/// something was written, when the app is opened, and again later when it didn't work.
class JournalSync extends Notifier<JournalKept> {
  static const _soon = Duration(seconds: 3), _latest = Duration(seconds: 20);
  static const _fresh = Duration(minutes: 1);

  JournalKeeper? _keeper;
  Timer? _next;
  DateTime? _first;
  DateTime _done = DateTime(0);
  int _failed = 0;
  int _turn = 0;
  bool _busy = false;
  bool _again = false;

  @override
  JournalKept build() {
    ref.onDispose(_stop);
    return JournalKept.saving;
  }

  /// Someone is signed in, or came back to the app.
  Future<void> start() async {
    if (!ref.read(hasDigitalProvider)) return;
    final turn = ++_turn;
    try {
      final shelf = await Shelf.open();
      if (turn != _turn || !ref.mounted) return;
      if (_keeper?.shelf != shelf) {
        _keeper?.close();
        final storage = ref.read(journalStorageProvider);
        _keeper = JournalKeeper(shelf, ref.read(snailogApiProvider).journal, storage);
        shelf.onWritten = _written;
      }
    } on Object catch (error) {
      debugPrint('journal: no shelf: $error');
      return;
    }
    _ring();
    if (DateTime.now().difference(_done) > _fresh || state != JournalKept.saved) await _run();
  }

  /// Signed out: the journals stay on the phone for when they're back.
  void stop() {
    _stop();
    state = JournalKept.saving;
    ref.read(journalStockProvider.notifier).tell(null);
    ref.read(comingBackProvider.notifier).look(null);
    unawaited(ref.read(planRingsProvider).stop());
  }

  void _stop() {
    _turn++;
    _next?.cancel();
    _next = null;
    _keeper?.shelf.onWritten = null;
    _keeper?.close();
    _keeper = null;
    _failed = 0;
    _done = DateTime(0);
  }

  /// Not at every line that's drawn, but it doesn't wait until someone's finished either.
  void _written() {
    _ring();
    if (_busy) {
      _again = true;
      return;
    }
    final now = DateTime.now();
    final first = _first ??= now;
    if (_next != null && now.difference(first) > _latest) return;
    _in(_soon);
  }

  /// What's planned may be another by now.
  void _ring() {
    final shelf = _keeper?.shelf;
    if (shelf == null) return;
    ref.read(comingBackProvider.notifier).look(shelf);
    unawaited(ref.read(planRingsProvider).look(shelf));
  }

  /// Everything that isn't there yet goes to the server right now.
  Future<void> now() async {
    if (_next != null || state != JournalKept.saved) await _run();
  }

  void _in(Duration time) {
    _next?.cancel();
    _next = Timer(time, () => unawaited(_run()));
  }

  /// Finds out how much there is, and what of it only this phone has: [journalStockProvider].
  Future<void> count() async {
    final keeper = _keeper;
    if (keeper == null) return;
    try {
      final unsent = await keeper.unsent();
      if (keeper != _keeper || !ref.mounted) return;
      ref.read(journalStockProvider.notifier).tell(JournalStock.of(keeper.shelf, unsent));
    } on Object catch (error) {
      debugPrint('journal: not counted: $error');
    }
  }

  Future<void> _run() async {
    final keeper = _keeper;
    if (keeper == null || _busy) return;
    _next?.cancel();
    _next = null;
    _first = null;
    _busy = true;
    _again = false;
    if (state != JournalKept.saved || _failed > 0) state = JournalKept.saving;
    // What was made is counted right away, however long it takes to reach the server.
    unawaited(count());
    var after = JournalKept.waiting;
    try {
      if (await keeper.run()) after = JournalKept.saved;
      _failed = keeper.left ? _failed + 1 : 0;
      _done = DateTime.now();
      // Pages others see that were changed since, wherever that was done. What that makes is
      // brought the next time.
      if (keeper == _keeper) await keeper.shelf.renewAll();
      _ring();
    } on Object catch (error) {
      if (error is! DioException) debugPrint('journal: $error');
      _failed++;
    } finally {
      _busy = false;
    }
    if (!ref.mounted) return;
    if (keeper != _keeper) {
      // Someone else signed in while this was still going.
      if (_keeper != null) unawaited(_run());
      return;
    }
    state = after;
    unawaited(count());
    if (_failed > 0) {
      _in(Duration(seconds: 15 * (1 << (_failed - 1).clamp(0, 5))));
    } else if (_again) {
      _in(_soon);
    }
  }
}

final journalSyncProvider = NotifierProvider<JournalSync, JournalKept>(JournalSync.new);

/// Who is signed in, as their journals are called on this phone; from the sign-in itself, so
/// it's known without internet.
Future<String?> accountOf(TokenStorage storage) async {
  final token = (await storage.read())?.access;
  final id = token == null ? null : claimsOf(token)?['sub'];
  return id != null && RegExp(r'^[A-Za-z0-9_-]+$').hasMatch('$id') ? '$id' : null;
}
