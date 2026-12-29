import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/uuid.dart';
import '../../i18n/tr.dart';
import 'aac.dart';
import 'microphone.dart';
import 'sound_piece.dart';
import 'sound_store.dart';
import 'sounds.dart';

enum SoundPhase { idle, starting, recording, paused }

/// What the recorder is at.
class SoundNow {
  const SoundNow({
    this.phase = SoundPhase.idle,
    this.about,
    this.title = '',
    this.done = const [],
    this.problem,
  });

  final SoundPhase phase;

  /// What it's of now. In a journal that changes with the page.
  final SoundAbout? about;
  final String title;

  /// The pieces of this time that are complete.
  final List<SoundPiece> done;

  /// Why it stopped by itself, or couldn't begin.
  final String? problem;

  /// Someone began it, and didn't stop it yet.
  bool get on => phase != SoundPhase.idle;
  bool get listens => phase == SoundPhase.recording;

  SoundNow but({
    SoundPhase? phase,
    SoundAbout? about,
    String? title,
    List<SoundPiece>? done,
    String? Function()? problem,
  }) => SoundNow(
    phase: phase ?? this.phase,
    about: about ?? this.about,
    title: title ?? this.title,
    done: done ?? this.done,
    problem: problem == null ? this.problem : problem(),
  );
}

/// The piece that's being recorded.
class _Take {
  _Take(this.piece, this.writer);

  SoundPiece piece;
  final SoundWriter writer;
  final levels = BytesBuilder();
  int frames = 0;
  int ms = 0;
  int kept = 0;

  int get ends => piece.began + ms;

  SoundPiece get now => piece.but(ms: ms, levels: levels.toBytes());
}

/// Records what's to be heard while someone is at their journal, from when they say so until
/// they stop, on whichever screen they are in between. There's one microphone, so there's one
/// of this.
class SoundRecorder extends Notifier<SoundNow> {
  /// How long it's been recording this time, without the pauses, in milliseconds. It goes by
  /// what was heard and not by the clock: when nothing comes in, it stands still.
  final heard = ValueNotifier(0);

  /// How loud it was lately, the newest last, 0 to 1.
  final wave = ValueNotifier<List<double>>(const []);
  static const _waveLength = 56;

  static const _everyLevel = Duration(milliseconds: 200);

  /// To set in tests.
  static DateTime Function() clock = DateTime.now;

  /// How far this phone's clock is behind the one of the phone with the pictures.
  int behind = 0;

  /// Less came in than time went by: some of it was never heard. It's another piece from there,
  /// so what follows isn't heard too early. That's only so when it doesn't come after all.
  static const _gap = 1500;
  static const _patience = 1000;

  static const _keepEvery = 10000;

  /// What's being recorded; null when nothing is.
  SoundAbout? get of => state.on ? state.about : null;

  Microphone get _mic => ref.read(microphoneProvider);

  SoundStore? _store;
  _Take? _take;
  AdtsCutter _cutter = AdtsCutter();
  Completer<void>? _ended;
  StreamSubscription<Uint8List>? _listening;
  Timer? _levels;
  int _loudest = 0;
  int _ticks = 0;

  /// What came in is worked off one after the other.
  Future<void> _work = Future.value();
  final _sealing = <Future<void>>[];

  /// The page was turned here: what follows belongs to the next one, without a gap.
  int? _from;

  /// What came in late, until it's clear whether that's a gap.
  final _late = <Uint8List>[];
  int? _lateSince;
  int _lateBegan = 0;

  /// Someone dictates: the microphone is theirs for a moment.
  bool _away = false;

  int get _now => clock().millisecondsSinceEpoch + behind;

  @override
  SoundNow build() {
    ref.onDispose(() {
      _levels?.cancel();
      unawaited(_listening?.cancel());
    });
    return const SoundNow();
  }

  /// False when it can't: [SoundNow.problem] says why.
  Future<bool> start(SoundAbout about, {String title = ''}) async {
    if (state.on) return true;
    state = SoundNow(phase: SoundPhase.starting, about: about, title: title);
    heard.value = 0;
    wave.value = const [];
    _from = null;
    try {
      if (!await _mic.isAllowed()) {
        return _cant(tr('Allow the microphone for this app to record your sound.'));
      }
      _store = await ref.read(soundStoreProvider.future);
      await _mic.stayAwake(on: true, title: tr('Recording your sound'), text: title);
      await _open();
    } on Object catch (error) {
      debugPrint('Recording: $error');
      await _mic.stayAwake(on: false);
      return _cant(tr('The microphone can’t be used now. Another app may be using it.'));
    }
    state = state.but(phase: SoundPhase.recording);
    return true;
  }

  bool _cant(String why) {
    state = SoundNow(problem: why);
    return false;
  }

  Future<void> _open() async {
    _cutter = AdtsCutter();
    final ended = _ended = Completer<void>();
    final sound = await _mic.open();
    _listening = sound.listen(
      (bytes) {
        final at = _now;
        _then(() => _hear(bytes, at));
      },
      onError: (Object error) => debugPrint('Recording: $error'),
      onDone: () {
        if (!ended.isCompleted) ended.complete();
        // Nobody asked for it: the phone took the microphone away.
        if (identical(_ended, ended) && state.listens && !_away) {
          unawaited(_lost(tr('The microphone stopped. Tap Resume to go on.')));
        }
      },
      cancelOnError: false,
    );
    _levels = Timer.periodic(_everyLevel, (_) => unawaited(_measure()));
  }

  void _then(Future<void> Function() what) =>
      _work = _work.then((_) => what()).catchError((Object error) {
        debugPrint('Recording: $error');
        if (state.listens) {
          unawaited(_lost(tr('This phone has no room left for sound. What was recorded is kept.')));
        }
      });

  Future<void> _measure() async {
    final level = await _mic.level();
    if (!state.listens) return;
    final now = wave.value;
    wave.value = [...now.skip(math.max(0, now.length + 1 - _waveLength)), level];
    _loudest = math.max(_loudest, (level * 255).round());
    // Five times a second it's looked at, and twice a second it's written down.
    final due = ++_ticks * _everyLevel.inMilliseconds * SoundPiece.levelsASecond ~/ 1000;
    final take = _take;
    if (take == null) {
      _ticks = 0;
      return;
    }
    while (take.levels.length < math.min(due, take.ms * SoundPiece.levelsASecond ~/ 1000 + 1)) {
      take.levels.addByte(_loudest);
      _loudest = 0;
    }
  }

  Future<void> _hear(Uint8List bytes, int at) async {
    final frames = _cutter.add(bytes);
    if (frames.isEmpty) return;
    final lasts = _cutter.kind!.lasting(frames.length);
    final take = _take;
    if (take != null) {
      final waiting = _cutter.kind!.lasting(_late.length);
      if (at - take.ends - waiting - lasts > _gap) {
        if (_lateSince == null) {
          _lateSince = at;
          _lateBegan = at - lasts;
        }
        _late.addAll(frames);
        if (at - _lateSince! < _patience) return;
        await _close();
        _from = _lateBegan;
      } else {
        _late.addAll(frames);
      }
      final all = [..._late];
      _forgetLate();
      return _write(all, at);
    }
    return _write(frames, at);
  }

  void _forgetLate() {
    _late.clear();
    _lateSince = null;
  }

  Future<void> _write(List<Uint8List> frames, int at) async {
    final kind = _cutter.kind!;
    var take = _take;
    if (take == null) {
      final began = at - kind.lasting(frames.length);
      final from = _from;
      _from = null;
      final piece = SoundPiece(
        id: newUuid(),
        about: state.about!,
        title: state.title,
        began: from != null && (began - from).abs() < _gap + _patience ? from : began,
        open: true,
      );
      _ticks = 0;
      _loudest = 0;
      Sounds.going(piece.id);
      take = _take = _Take(piece, await _store!.begin(piece));
    }
    await take.writer.add(
      frames.length == 1 ? frames.single : (BytesBuilder(copy: false)..also(frames)).takeBytes(),
    );
    take.frames += frames.length;
    take.ms = kind.lasting(take.frames);
    heard.value = state.done.fold(0, (sum, piece) => sum + piece.ms) + take.ms;
    if (take.ms - take.kept > _keepEvery) {
      take.kept = take.ms;
      await _store!.keep(take.now);
    }
  }

  /// The piece ends here.
  Future<void> _close() async {
    final take = _take;
    if (take == null) return;
    _take = null;
    final store = _store!;
    final piece = take.now;
    state = state.but(done: [...state.done, piece.but(open: false)]);
    try {
      await take.writer.close();
    } on Object catch (error) {
      debugPrint('Recording: $error'); // what's there already is kept
    }
    await store.keep(piece);
    // An hour of it takes a moment, and meanwhile it goes on.
    late final Future<void> sealing;
    sealing = () async {
      try {
        final whole = await store.seal(piece);
        ref.read(soundsProvider.notifier).put(piece.id, whole);
        state = state.but(
          done: [
            for (final one in state.done)
              if (one.id != piece.id) one else ?whole,
          ],
        );
      } on Object catch (error) {
        // It's still here as it was recorded: tried again when the app starts.
        debugPrint('Recording: $error');
      }
    }();
    _sealing.add(sealing);
    unawaited(sealing.whenComplete(() => _sealing.remove(sealing)));
  }

  /// The microphone is given back, and all that was heard is written.
  Future<void> _shut() async {
    _levels?.cancel();
    _levels = null;
    final ended = _ended;
    _ended = null;
    try {
      await _mic.close();
      await ended?.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    } on Object catch (error) {
      debugPrint('Recording: $error');
    }
    unawaited(_listening?.cancel());
    _listening = null;
    await _work;
    if (_late.isNotEmpty) {
      final late = [..._late];
      _forgetLate();
      try {
        await _close();
        _from = _lateBegan;
        await _write(late, _now);
      } on Object catch (error) {
        debugPrint('Recording: $error');
      }
    }
    try {
      await _close();
    } on Object catch (error) {
      debugPrint('Recording: $error');
    }
    _work = Future.value();
    _from = null;
  }

  Future<void> _lost(String why) async {
    if (!state.listens) return;
    state = state.but(phase: SoundPhase.paused, problem: () => why);
    await _shut();
  }

  Future<void> pause() async {
    if (!state.listens) return;
    state = state.but(phase: SoundPhase.paused, problem: () => null);
    await _shut();
    await _mic.stayAwake(on: true, title: tr('Recording is paused'), text: state.title);
  }

  Future<bool> resume() async {
    if (state.phase != SoundPhase.paused) return state.listens;
    state = state.but(phase: SoundPhase.starting, problem: () => null);
    try {
      await _open();
      await _mic.stayAwake(on: true, title: tr('Recording your sound'), text: state.title);
    } on Object catch (error) {
      debugPrint('Recording: $error');
      state = state.but(
        phase: SoundPhase.paused,
        problem: () => tr('The microphone can’t be used now. Another app may be using it.'),
      );
      return false;
    }
    state = state.but(phase: SoundPhase.recording);
    return true;
  }

  /// Done. What was recorded this time, by what it belongs to; empty when nothing was heard.
  Future<List<SoundOf>> stop() async {
    if (!state.on) return const [];
    state = state.but(phase: SoundPhase.starting, problem: () => null);
    await _shut();
    await _mic.stayAwake(on: false);
    await Future.wait([..._sealing]);
    final done = SoundOf.all(state.done);
    state = const SoundNow();
    _store = null;
    _away = false;
    return done;
  }

  /// Another page is open now: what's heard from here on belongs to that one.
  void moveTo(SoundAbout about, {String title = ''}) {
    if (!state.on || state.about == about) return;
    if (!state.listens) {
      state = state.but(about: about, title: title);
      return;
    }
    _then(() async {
      final from = _take?.ends;
      await _close();
      state = state.but(about: about, title: title);
      _from = from;
    });
  }

  /// Someone speaks a note instead of typing it, and that needs the microphone.
  Future<void> makeWay() async {
    if (!state.listens) return;
    _away = true;
    await _shut();
  }

  Future<void> comeBack() async {
    if (!_away) return;
    _away = false;
    if (!state.listens) return;
    try {
      await _open();
    } on Object catch (error) {
      debugPrint('Recording: $error');
      state = state.but(
        phase: SoundPhase.paused,
        problem: () => tr('The microphone can’t be used now. Another app may be using it.'),
      );
    }
  }
}

extension on BytesBuilder {
  void also(List<Uint8List> all) => all.forEach(add);
}

final soundRecorderProvider = NotifierProvider<SoundRecorder, SoundNow>(SoundRecorder.new);
