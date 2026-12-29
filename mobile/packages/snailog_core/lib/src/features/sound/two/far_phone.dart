import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../notifications/application/push_service.dart';
import '../sound_piece.dart';
import '../sound_recorder.dart' show soundClockProvider;
import 'room_line.dart';
import 'room_log.dart';

enum FarPhase {
  /// Nobody came yet.
  asking,
  listening,
  paused,

  /// It was there, and isn't heard now. It goes on by itself.
  silent,

  /// Someone stopped it over there.
  over,
}

/// How the other phone is doing.
class FarNow {
  const FarNow(this.phase, {this.battery, this.ms = 0});

  final FarPhase phase;

  /// In percent.
  final int? battery;

  /// How long it has listened.
  final int ms;
}

/// On the main phone: another one that listens in its place. What it's told here are wishes
/// (go, pause, stop) that the server remembers, so it hears them whenever it can be reached;
/// what's paused here is left out in any case.
class FarPhone {
  FarPhone(this._ref, this.log, {required this.keep, required this.onChange, required this.onWave})
    : _about = log.stretches.last.about,
      _title = log.title {
    _line = RoomLine(_ref, onHeard: _hear, onLinked: _linked, onLost: _lost);
    _still = Timer.periodic(_every, (_) => _invite());
    _quiet = Timer.periodic(const Duration(seconds: 3), (_) => _listenForSilence());
  }

  final Ref _ref;
  final RoomLog log;

  /// Writes [log] down.
  final Future<void> Function(RoomLog log) keep;
  final void Function(FarNow now) onChange;
  final void Function(List<double> levels) onWave;

  late final RoomLine _line;
  late final Timer _still, _quiet;
  SoundAbout _about;
  String _title;
  FarNow now = const FarNow(FarPhase.asking);

  /// Which one came first; another that comes as well has nothing to do here.
  String? _phone;
  bool _wantsPause = false;

  /// When it was last heard, and since when it does something else than what's wanted here.
  int _heardAt = 0;
  int? _differs;

  static const _every = Duration(seconds: 30);
  static const _silence = 12000;
  static const _patience = 6000;

  int get _now => _ref.read(soundClockProvider)().millisecondsSinceEpoch;

  void _linked() {
    _want();
    _invite();
  }

  void _lost() {
    if (_phone != null) _become(FarNow(FarPhase.silent, battery: now.battery, ms: now.ms));
  }

  void _invite() {
    if (_phone != null || !_line.isLinked) return;
    _line.send({
      'type': 'open',
      'room': {
        'id': log.id,
        'title': _title,
        'ahead': _line.ahead,
        'push': ?_ref.read(pushServiceProvider).token,
      },
    });
  }

  void _want() =>
      _line.send({'type': 'want', 'room': log.id, 'want': _wantsPause ? 'pause' : 'go'});

  void _hear(Said message) {
    if (message
        case {'type': 'said', 'from': final String from, 'say': final Map<dynamic, dynamic> say}
        when say['room'] == log.id) {
      if (_phone == null) {
        _phone = from;
        log.joined = true;
        unawaited(keep(log));
        _line.send({'type': 'close', 'room': log.id});
      }
      if (from != _phone) return _line.say({'room': log.id, 'full': from});
      _heardAt = _now;
      _told(say.cast());
    } else if (message case {'type': 'left', 'from': final String from} when from == _phone) {
      _lost();
    }
  }

  void _told(Said say) {
    final battery = say['battery'] as int? ?? now.battery;
    final ms = say['ms'] as int? ?? now.ms;
    if (say['over'] == true) {
      if (say['total'] case final int total) log.total = total;
      return _become(FarNow(FarPhase.over, battery: battery, ms: ms));
    }
    final listens = say['on'] == true;
    if (listens == _wantsPause) {
      // The word is on its way; or someone tapped it over there.
      final since = _differs ??= _now;
      if (_now - since >= _patience) {
        _differs = null;
        listens ? resume() : pause();
      }
    } else {
      _differs = null;
    }
    _become(FarNow(listens ? FarPhase.listening : FarPhase.paused, battery: battery, ms: ms));
    if (say['levels'] case final List<Object?> levels) {
      onWave([for (final one in levels.whereType<num>()) (one / 100).clamp(0, 1).toDouble()]);
    }
  }

  void _listenForSilence() {
    if (_phone != null && now.phase != FarPhase.over && _now - _heardAt > _silence) _lost();
  }

  void _become(FarNow next) {
    now = next;
    onChange(next);
  }

  void moveTo(SoundAbout about, String title) {
    _about = about;
    _title = title;
    if (_wantsPause) return;
    log.begin(about, title, _now);
    unawaited(keep(log));
  }

  void pause() {
    _wantsPause = true;
    log.pause(_now);
    unawaited(keep(log));
    _want();
  }

  void resume() {
    _wantsPause = false;
    log.begin(_about, _title, _now);
    unawaited(keep(log));
    _want();
  }

  void end() {
    log.end(_now);
    close();
  }

  void close() {
    _still.cancel();
    _quiet.cancel();
    if (_phone == null) _line.send({'type': 'close', 'room': log.id});
    _line.close();
  }
}
