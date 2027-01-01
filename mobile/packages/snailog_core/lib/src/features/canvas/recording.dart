import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui';

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart' show debugPrint, listEquals, mapEquals;

import 'editor.dart';
import 'plan_page.dart' show forOthers;
import 'rolls.dart';
import 'shelf.dart';
import 'things.dart';
import 'thumbs.dart' show picturesOn;
import '../../core/json.dart';

/// Writes down how a page is made while it's being made: every strip that's pulled, all that's
/// moved, turned, thrown away, undone and done again. Not a film but what happened to each
/// thing, so it's small, and as sharp as the page when it's played ([Recording]).
///
/// A piece is written for each time a page is open. In it `events`, each at its `t` in
/// milliseconds since the piece `began`, says what's another than before:
///
/// What it began on is the piece's own `paper`.
///
///     all: true    from here on it's only what is said here
///     s: [thing]   new, or changed otherwise than below
///     p: {id: pose}, l: {id: line}   moved, turned or sized
///     k: {id: stroke}   one more line in a drawing, where it is on the page
///     r: [id]      gone
///     o: [id]      the order, if it isn't that of before with the new ones on top
///     paper        other paper
///     w            how long the hand was at it, for a line or a strip that was drawn
///     end: true    nothing changed; the page was left, or left alone for a while
class Recorder {
  Recorder(this._editor) {
    _editor
      ..addListener(_look)
      ..hand.addListener(_look);
  }

  final CanvasEditor _editor;
  Shelf get _shelf => _editor.shelf;

  /// To set in tests.
  static DateTime Function() clock = DateTime.now;

  /// Often enough for a movement; in between it's made up.
  static const _every = 80;
  static const _longest = 600000;
  static const _toDisk = Duration(seconds: 15);

  String _page = '';
  String _key = '';
  int _began = 0;
  int _last = 0;

  /// When something last changed in this piece, and how long someone was at it until then.
  int? _changed;
  int _spent = 0;
  final _events = StringBuffer();
  DateTime _written = DateTime(0);
  int _writtenLength = 0;

  List<Thing> _things = const [];

  /// The same with what's from other planners, as the page has it: that isn't written down, or
  /// others would see it when it's played.
  List<Thing> _all = const [];
  Paper _paper = const Paper();
  Paper _first = const Paper();
  int? _handDown;

  final Set<String> _pictures = {};
  final Set<String> _washi = {};
  final Set<String> _papers = {};

  /// [page] is open now, with [leaf] on it.
  void begin(String page, Leaf all) {
    close();
    final leaf = forOthers(all);
    _page = page;
    _all = all.things;
    _things = leaf.things;
    _paper = leaf.paper;
    _anew();
    final before = _shelf.recordedUntil(page);
    // Something was on it before there were recordings, or came from another phone.
    if (before == null ? !leaf.isEmpty : before != markOf(leaf)) {
      _say({
        'all': true,
        's': [for (final thing in _things) thing.toJson()],
        'paper': _paper.toJson(),
      });
      _seen(_things);
      // Only looking at it is nothing to keep.
      _writtenLength = _events.length;
    }
  }

  void _anew() {
    _began = clock().millisecondsSinceEpoch;
    _key = _keyOf(_page, _began);
    _last = 0;
    _changed = null;
    _spent = 0;
    _handDown = null;
    _writtenLength = 0;
    _events.clear();
    _pictures.clear();
    _washi.clear();
    _papers.clear();
    _first = _paper;
    _seen(const []);
    _shelf.recording.add(_key);
  }

  void _say(Map<String, Object?> event, [int? at]) {
    if (_events.isNotEmpty) _events.write(',');
    _events.write(jsonEncode({'t': at ?? _last, ...event}));
  }

  /// What's needed to paint them, wherever it's played.
  void _seen(Iterable<Thing> things) {
    _pictures.addAll(picturesOn(Leaf(paper: _paper, things: [...things])));
    for (final thing in things) {
      if (thing is Tape && ownWashi.containsKey(thing.roll)) _washi.add(thing.roll);
    }
    if (_paper.photo case final photo?) _papers.add(photo);
  }

  void _look() {
    if (_page.isEmpty || !_editor.ready) return;
    final now = clock().millisecondsSinceEpoch - _began;
    final busy = _editor.busy;
    if (!busy) {
      _take(now);
      _handDown = null;
      return;
    }
    _handDown ??= now;
    if (now - _last >= _every) _take(now);
  }

  void _take(int now) {
    // A straight strip is seen while it's pulled; a bent one is drawn like a line.
    final pulled = switch (_editor.pulled) {
      final tape? when tape.line.length == 2 && tape.length > 1 => tape,
      _ => null,
    };
    final all = pulled == null ? _editor.things : [..._editor.things, pulled];
    final paper = _editor.paper;
    if (identical(all, _all) && identical(paper, _paper)) return;
    _all = all;
    final things = forOthers(Leaf(paper: paper, things: all)).things;
    final (event, fresh) = changesOf(_things, things);
    if (!identical(paper, _paper) && !mapEquals(paper.toJson(), _paper.toJson())) {
      event['paper'] = paper.toJson();
    }
    _things = things;
    _paper = paper;
    if (event.isEmpty) return;
    if (_handDown case final down? when event.containsKey('k') || fresh.any(_isDrawn)) {
      if (now - down > 120) event['w'] = now - down;
    }
    _seen(fresh);
    _count(now, event['w'] as int? ?? 0);
    _last = now;
    _say(event, now);
    if (_events.length > _longest) {
      // Long enough for one file: the next one goes on from here.
      final page = _page;
      close();
      _page = page;
      _anew();
    }
  }

  /// Nothing changed for this long: whoever was at it isn't any more. Choosing a sticker or
  /// thinking about where to put it takes less.
  static const pause = 60000;

  /// The server counts the same way (`seconds_in` in recordings.py).
  void _count(int now, int hand) {
    if (_changed case final before?) {
      final gap = math.max(0, now - before);
      final drawn = math.min(hand, gap);
      _spent += drawn + math.min(gap - drawn, pause);
    } else {
      _spent += math.min(hand, now);
    }
    _changed = now;
  }

  int get _since => switch (_changed) {
    final at? => clock().millisecondsSinceEpoch - _began - at,
    null => pause,
  };

  /// Someone is at it now. Only looking at a page doesn't count.
  bool get running => _page.isNotEmpty && (_since < pause || (_changed != null && _editor.busy));

  /// How long someone was at this page, all times it was open together.
  Duration get spent => Duration(
    milliseconds:
        _shelf.secondsOn(_page, but: _key) * 1000 +
        _spent +
        (_changed == null ? 0 : math.min(_since, pause)),
  );

  static bool _isDrawn(Thing thing) =>
      thing is Tape && thing.line.length > 2 || thing is Ink && thing.strokes.length == 1;

  /// What was said till now is on the phone. Not at every line: it's only lost with the app.
  void keep() {
    if (clock().difference(_written) > _toDisk) _write();
  }

  /// The page is left: this piece is done.
  void close() {
    if (_page.isEmpty) return;
    if (_editor.ready && !_editor.busy) _take(clock().millisecondsSinceEpoch - _began);
    if (_changed case final changed?) {
      final end = changed + math.min<int>(_since, pause);
      if (end > changed) {
        _count(end, 0);
        _say({'end': true}, end);
      }
    }
    final key = _key;
    unawaited(_write().whenComplete(() => _shelf.recording.remove(key)));
    _page = '';
  }

  void dispose() {
    close();
    _editor
      ..removeListener(_look)
      ..hand.removeListener(_look);
  }

  Future<void> _write() {
    _written = clock();
    if (_events.length == _writtenLength) return Future.value();
    _writtenLength = _events.length;
    return _shelf.keepRecording(
      _page,
      _key,
      _asWritten(
        page: _page,
        began: _began,
        size: _editor.book,
        paper: _first,
        // Of paper it's the picture it has by now.
        pictures: {..._pictures, for (final id in _papers) ?photoPaperOf(id)?.picture},
        washi: _washi,
        papers: _papers,
        events: '$_events',
      ),
      until: markOf(Leaf(paper: _paper, things: _things)),
      seconds: _spent ~/ 1000,
    );
  }
}

String _keyOf(String page, int began) => '${page}_${began.toRadixString(36)}';

/// As it's written down; [events] is what's between the brackets.
String _asWritten({
  required String page,
  required int began,
  required BookSize size,
  required Paper paper,
  required Iterable<String> pictures,
  required Iterable<String> washi,
  required Iterable<String> papers,
  required String events,
}) {
  final head = jsonEncode({
    'v': 1,
    'page': page,
    'began': began,
    'size': [size.width, size.height],
    'paper': paper.toJson(),
    'pictures': [...pictures],
    'washi': [for (final id in washi) ?ownWashi[id]?.toJson()],
    'papers': [for (final id in papers) ?photoPapers[id]?.toJson()],
  });
  return '${head.substring(0, head.length - 1)},"events":[$events]}';
}

/// What's on a page, in a few letters.
String markOf(Leaf leaf) => sha1.convert(utf8.encode(leaf.text)).toString().substring(0, 16);

/// What has to be done to [old] to get [now], as [Recorder] writes it; and which of [now] are
/// new or look otherwise.
(Map<String, Object?>, List<Thing>) changesOf(List<Thing> old, List<Thing> now) {
  final before = {for (final thing in old) thing.id: thing};
  final here = {for (final thing in now) thing.id};
  final all = <Object?>[];
  final (poses, lines, strokes) = (<String, Object?>{}, <String, Object?>{}, <String, Object?>{});
  final fresh = <Thing>[];
  for (final thing in now) {
    final was = before[thing.id];
    if (identical(was, thing)) continue;
    switch ((was, thing)) {
      case (final Ink was, final Ink ink) when identical(was.strokes, ink.strokes):
        if (_sameMarks(was, ink)) {
          poses[ink.id] = ink.pose.toJson();
        } else {
          all.add(ink.toJson());
        }
      case (final Ink was, final Ink ink)
          when was.isDrawn &&
              ink.isDrawn &&
              _sameMarks(was, ink) &&
              ink.strokes.length == was.strokes.length + 1:
        strokes[ink.id] = ink.strokes.last.shifted(ink.pose.at).toJson();
        fresh.add(ink);
      case (final Tape was, final Tape tape)
          when was.width == tape.width && was.roll == tape.roll && _sameMarks(was, tape):
        lines[tape.id] = tape.toJson()['line'];
      case (final Boxed was, final Boxed boxed)
          when was is! Ink && boxed is! Ink && _sameButPose(was, boxed):
        poses[boxed.id] = boxed.pose.toJson();
      default:
        all.add(thing.toJson());
        fresh.add(thing);
    }
  }
  final gone = [
    for (final id in before.keys)
      if (!here.contains(id)) id,
  ];
  final order = [for (final thing in now) thing.id];
  final expected = [
    for (final thing in old)
      if (here.contains(thing.id)) thing.id,
    for (final thing in now)
      if (!before.containsKey(thing.id)) thing.id,
  ];
  return (
    {
      if (all.isNotEmpty) 's': all,
      if (poses.isNotEmpty) 'p': poses,
      if (lines.isNotEmpty) 'l': lines,
      if (strokes.isNotEmpty) 'k': strokes,
      if (gone.isNotEmpty) 'r': gone,
      if (!listEquals(order, expected)) 'o': order,
    },
    fresh,
  );
}

bool _sameMarks(Thing a, Thing b) =>
    a.locked == b.locked && a.printed == b.printed && a.group == b.group;

bool _sameButPose(Boxed a, Boxed b) =>
    jsonEncode(a.toJson()..remove('pose')) == jsonEncode(b.toJson()..remove('pose'));

/// Recordings on the phone, a file for each piece.
extension Recordings on Shelf {
  Future<void> keepRecording(
    String page,
    String key,
    String json, {
    required String until,
    int seconds = 0,
  }) {
    recordedMarks[page] = until;
    if (seconds > 0) {
      times[key] = seconds;
      timesOnPages = null;
    }
    return keeping = keeping.then((_) => _keepRecording(page, key, json));
  }

  /// For a page from before there were recordings, with [leaf] on it: then it's played thing
  /// by thing, as sharp as the others.
  Future<void> recordAsItIs(String page, Leaf leaf, BookSize size) {
    final began = Recorder.clock().millisecondsSinceEpoch;
    return keepRecording(
      page,
      _keyOf(page, began),
      _asWritten(
        page: page,
        began: began,
        size: size,
        paper: leaf.paper,
        pictures: picturesOn(leaf),
        washi: {
          for (final thing in leaf.things)
            if (thing is Tape && ownWashi.containsKey(thing.roll)) thing.roll,
        },
        papers: [?leaf.paper.photo],
        events: jsonEncode({
          't': 0,
          'all': true,
          's': [for (final thing in leaf.things) thing.toJson()],
          'paper': leaf.paper.toJson(),
        }),
      ),
      until: markOf(leaf),
    );
  }

  Future<void> _keepRecording(String page, String key, String json) async {
    final file = recordingFile(key);
    try {
      final bytes = await Isolate.run(() => gzip.encode(utf8.encode(json)));
      // Torn out in the meantime.
      if (!allPages.contains(page)) return;
      final fresh = File('${file.path}.new');
      await fresh.writeAsBytes(bytes, flush: true);
      await fresh.rename(file.path);
      pieces.add(key);
      await recordedFile.writeAsString(jsonEncode(recordedMarks), flush: true);
      await _writeTimes();
    } on Object catch (error) {
      debugPrint('journal: recording not kept: $error'); // full? the page itself comes first
    }
  }

  /// How long someone was at [page], as far as it was recorded; [but] without that piece.
  int secondsOn(String page, {String? but}) {
    final all = timesOnPages ??= () {
      final sum = <String, int>{};
      for (final MapEntry(:key, :value) in times.entries) {
        final page = pageOfPiece(key);
        sum[page] = (sum[page] ?? 0) + value;
      }
      return sum;
    }();
    return (all[page] ?? 0) - (but != null && pageOfPiece(but) == page ? times[but] ?? 0 : 0);
  }

  /// Those of pieces made on other phones, or before it was counted, as the server says.
  Future<void> learnTimes(Map<String, int> told) {
    times.addAll({...told}..removeWhere((key, _) => recording.contains(key)));
    timesOnPages = null;
    return keeping = keeping.then((_) => _writeTimes());
  }

  Future<void> _writeTimes() async {
    try {
      await timesFile.writeAsString(jsonEncode(times), flush: true);
    } on Object catch (error) {
      debugPrint('journal: times not kept: $error');
    }
  }

  /// The mark of what was on [page] when it was last recorded; null if it never was.
  String? recordedUntil(String page) => recordedMarks[page];

  /// The pieces of [page] on this phone, or of all pages, the oldest first.
  List<String> recordedPieces([String? page]) => [
    for (final key in pieces)
      if (page == null || pageOfPiece(key) == page) key,
  ]..sort();
}

final _piece = RegExp(r'^recording_(.+)\.gz$');

/// Which piece is in the file called [name]; null if it's another kind of file.
String? pieceNamed(String name) => _piece.firstMatch(name)?[1];

/// Which page a piece is of, going by its key.
String pageOfPiece(String key) => key.substring(0, math.max(0, key.lastIndexOf('_')));

/// When it was begun, going by the same.
DateTime? pieceBegan(String key) {
  final at = int.tryParse(key.substring(key.lastIndexOf('_') + 1), radix: 36);
  return at == null || at > 8640000000000000 ? null : DateTime.fromMillisecondsSinceEpoch(at);
}

/// One moment of a [Recording]: from [at] on it's like this.
class _Moment {
  _Moment(
    this.at,
    this.things,
    this.paper, {
    required this.when,
    this.took = 0,
    this.hand = 0,
    this.drawn,
    this.moved = const {},
  });

  /// In milliseconds of the time it's played in, without the pauses.
  double at;

  /// The same by the clock: milliseconds since 1970.
  final int when;
  final List<Thing> things;
  final Paper paper;

  /// How long before that the hand was at [drawn]; [hand] in the time it really took.
  final double took;
  final int hand;
  final Thing? drawn;

  /// Those that came here from where they were the moment before.
  final Set<String> moved;
}

/// Something came on the page, or a few of the same after each other.
typedef MakingStep = ({int when, Type kind});

/// What's on the page at some moment while it's played.
typedef Seen = ({List<Thing> things, Paper paper});

/// How a page was made, to play and to go through. Pauses are left out, and the longer it
/// took, the faster it goes.
class Recording {
  Recording._(
    this._moments,
    this.size,
    this.pictures,
    this.washi,
    this.papers,
    this.fonts,
    this.steps,
  );

  /// [of], beside what's on the screen when there's much to read.
  static Future<Recording?> read(Iterable<List<int>> pieces) {
    final all = [...pieces];
    final size = all.fold(0, (sum, one) => sum + one.length);
    return size < _much ? Future.sync(() => of(all)) : Isolate.run(() => of(all));
  }

  static const _much = 40000;

  /// From the pieces of a page as they were written; null when there's nothing in them.
  static Recording? of(Iterable<List<int>> pieces) {
    final all = <Map<String, Object?>>[];
    for (final piece in pieces) {
      try {
        all.add(jsonOf(gzip.decode(piece)) as Map<String, Object?>);
      } on Object catch (error) {
        debugPrint('journal: piece not to be read: $error');
      }
    }
    int began(Map<String, Object?> piece) => (piece['began'] as num?)?.toInt() ?? 0;
    all.sort((a, b) => began(a).compareTo(began(b)));

    final moments = <_Moment>[];
    var things = <Thing>[];
    var paper = _firstPaper(all);
    var (at, last) = (0.0, 0);
    Size? size;
    // Which moments are of a page of another size: it went to another journal since.
    final sizes = <(int, Size)>[];
    final pictures = <String>{};
    final (washi, papers) = (<String, OwnWashi>{}, <String, PhotoPaper>{});
    final fonts = <(String, bool)>{};
    final came = <MakingStep>[];
    for (final piece in all) {
      if (piece['size'] case [final num width, final num height] when width > 0 && height > 0) {
        size = Size(width.toDouble(), height.toDouble());
        if (sizes.lastOrNull?.$2 != size) sizes.add((moments.length, size));
      }
      for (final name in _list(piece['pictures'])) {
        if (name is String) pictures.add(name);
      }
      for (final one in _list(piece['washi'])) {
        if (_made(one, OwnWashi.fromJson) case final own?) washi[own.id] = own;
      }
      for (final one in _list(piece['papers'])) {
        if (_made(one, PhotoPaper.fromJson) case final own?) papers[own.id] = own;
      }
      if (_made(piece['paper'], Paper.fromJson) case final own?) paper = own;
      for (final event in _list(piece['events'])) {
        if (event is! Map<String, Object?> || event['end'] == true) continue;
        try {
          final before = things;
          final (now, drawn, moved) = _after(things, event);
          things = now;
          if (_made(event['paper'], Paper.fromJson) case final other?) paper = other;
          for (final thing in things) {
            if (thing is Words) fonts.add((thing.style.font, thing.style.bold));
          }
          final when = began(piece) + ((event['t'] as num?)?.toInt() ?? 0);
          if (event['all'] != true) {
            final known = {for (final thing in before) thing.id};
            final fresh = things.where((thing) => !known.contains(thing.id)).lastOrNull;
            final kind = fresh?.runtimeType ?? (event.containsKey('k') ? Ink : null);
            if (kind != null) {
              came.add((when: when - ((event['w'] as num?)?.toInt() ?? 0), kind: kind));
            }
          }
          if (event['all'] == true && moments.isEmpty) {
            // What was there before it was recorded comes one by one, a drawing line by line.
            // When that's all there is, there's more time to look at it.
            final alone = all.length == 1 && _list(piece['events']).length == 1;
            final steps = [
              for (final (index, thing) in things.indexed) ...[
                if (thing is Ink)
                  for (var lines = 1; lines < thing.strokes.length; lines++)
                    [...things.take(index), thing.keeping(thing.strokes.sublist(0, lines))],
                things.sublist(0, index + 1),
              ],
            ];
            final step = math.min(
              alone ? 400.0 : 140.0,
              (alone ? 6000 : 2600) / math.max(1, steps.length),
            );
            moments.add(_Moment(at, const [], paper, when: when));
            for (final now in steps) {
              moments.add(_Moment(at += step, now, paper, when: when));
            }
            last = when;
            continue;
          }
          final hand = math.max(0, (event['w'] as num?)?.toInt() ?? 0);
          final rest = math.max(0, when - last - hand);
          final took = drawn == null ? 0.0 : (hand > 500 ? 500 + (hand - 500) * 0.4 : hand * 1.0);
          at += math.min(rest, _pause) + took;
          last = when;
          if (moments.isEmpty) moments.add(_Moment(0, before, paper, when: when - hand));
          moments.add(
            _Moment(
              at,
              things,
              paper,
              when: when,
              took: took,
              hand: hand,
              drawn: drawn,
              // Only as long as the hand didn't let go in between.
              moved: rest <= 260 ? moved : const {},
            ),
          );
        } on Object catch (error) {
          // Of a newer app, perhaps: the rest can still be seen.
          debugPrint('journal: event left out: $error');
        }
      }
    }
    if (sizes.length > 1) _fitAll(moments, sizes);
    return moments.isEmpty || size == null
        ? null
        : Recording._(moments, size, pictures, washi, papers, fonts, _bunched(came));
  }

  /// All of it on a page as large as the last one.
  static void _fitAll(List<_Moment> moments, List<(int, Size)> sizes) {
    final to = sizes.last.$2;
    for (final (index, (from, size)) in sizes.indexed) {
      if (size == to) continue;
      final until = index + 1 < sizes.length ? sizes[index + 1].$1 : moments.length;
      // Each is on many moments; it's the same one on all of them.
      final done = Map<Thing, Thing>.identity();
      Thing fit(Thing one) => done[one] ??= fittedThing(one, size, to);
      for (var i = from; i < until; i++) {
        final one = moments[i];
        moments[i] = _Moment(
          one.at,
          [...one.things.map(fit)],
          one.paper,
          when: one.when,
          took: one.took,
          hand: one.hand,
          drawn: one.drawn == null ? null : fit(one.drawn!),
          moved: one.moved,
        );
      }
    }
  }

  /// What the page was on from the start. The first pieces ever written don't say; if the
  /// paper was never changed after that, it's the only one they name.
  static Paper _firstPaper(List<Map<String, Object?>> pieces) {
    for (final piece in pieces) {
      if (piece['paper'] != null) break;
      if (_list(piece['events']).any((one) => one is Map && one['paper'] != null)) break;
      if (_list(piece['papers']) case [{'id': final String photo}]) return Paper(photo: photo);
    }
    return const Paper();
  }

  static const _pause = 350;

  static List<Object?> _list(Object? value) => value is List<Object?> ? value : const [];

  static T? _made<T>(Object? json, T Function(Map<String, Object?>) read) {
    if (json is! Map<String, Object?>) return null;
    try {
      return read(json);
    } on Object {
      return null;
    }
  }

  static (List<Thing>, Thing?, Set<String>) _after(List<Thing> old, Map<String, Object?> event) {
    final things = {
      if (event['all'] != true)
        for (final thing in old) thing.id: thing,
    };
    Thing? drawn;
    final moved = <String>{};
    for (final json in _list(event['s'])) {
      final thing = Thing.fromJson(json! as Map<String, Object?>);
      if (thing == null) continue;
      things[thing.id] = thing;
      drawn = thing;
    }
    for (final MapEntry(:key, :value) in _map(event['p'])) {
      if (things[key] case final Boxed thing) {
        things[key] = thing.posed(Pose.fromJson(value));
        moved.add(key);
      }
    }
    for (final MapEntry(:key, :value) in _map(event['l'])) {
      if (things[key] case final Tape tape) {
        things[key] = tape.along(pointsOf(value));
        moved.add(key);
      }
    }
    for (final MapEntry(:key, :value) in _map(event['k'])) {
      if (things[key] case final Ink ink) {
        final stroke = Stroke.fromJson(value! as Map<String, Object?>);
        things[key] = Ink.drawn(key, [...ink.onPage, stroke]);
        drawn = Ink.drawn(key, [stroke]);
      }
    }
    _list(event['r']).forEach(things.remove);
    final order = {..._list(event['o'])};
    return (
      order.isEmpty
          ? [...things.values]
          : [
              for (final id in order) ?things[id],
              for (final thing in things.values)
                if (!order.contains(thing.id)) thing,
            ],
      event.containsKey('w') ? drawn : null,
      moved,
    );
  }

  static Iterable<MapEntry<String, Object?>> _map(Object? value) =>
      value is Map<String, Object?> ? value.entries : const [];

  /// A page can have hundreds of things on it: those that go together are one step, and there
  /// are never more than can be told apart on a line across a phone.
  static List<MakingStep> _bunched(List<MakingStep> came) {
    const near = 20000;
    const most = 12;
    final out = <MakingStep>[];
    int? last;
    for (final one in came..sort((a, b) => a.when.compareTo(b.when))) {
      final goesOn = last != null && one.when - last < near && out.last.kind == one.kind;
      if (!goesOn) out.add(one);
      last = one.when;
    }
    while (out.length > most) {
      var closest = 1;
      for (var i = 2; i < out.length; i++) {
        if (out[i].when - out[i - 1].when < out[closest].when - out[closest - 1].when) closest = i;
      }
      out.removeAt(closest);
    }
    return out;
  }

  final List<_Moment> _moments;

  /// What can be stopped at, the oldest first.
  final List<MakingStep> steps;

  /// When something changed on it, in milliseconds since 1970.
  Iterable<int> get moments sync* {
    for (final one in _moments) {
      if (one.hand > 0) yield one.when - one.hand;
      yield one.when;
    }
  }

  /// Of the page, in millimetres.
  final Size size;
  final Set<String> pictures;
  final Map<String, OwnWashi> washi;
  final Map<String, PhotoPaper> papers;
  final Set<(String, bool)> fonts;

  double get _all => math.max(1, _moments.last.at);

  /// How long it plays at the normal speed: as it was up to half a minute, and shorter than
  /// it was after that.
  Duration get length {
    const plain = 30000.0;
    final long = _all <= plain ? math.max(2500.0, _all) : plain * math.pow(_all / plain, 0.35);
    return Duration(milliseconds: long.round());
  }

  /// The page at [progress], 0 to 1.
  Seen at(double progress) =>
      _seen(progress.clamp(0.0, 1.0) * _all, (one) => one.at, (one) => one.took);

  /// The page as it was at [time], in milliseconds since 1970: beside a sound of then.
  Seen atTime(double time) =>
      _seen(time, (one) => one.when.toDouble(), (one) => one.hand.toDouble());

  Seen _seen(double time, double Function(_Moment one) at, double Function(_Moment one) took) {
    // The first one that's yet to come.
    var (low, high) = (0, _moments.length);
    while (low < high) {
      final middle = (low + high) >> 1;
      at(_moments[middle]) <= time ? low = middle + 1 : high = middle;
    }
    final now = _moments[math.max(0, low - 1)];
    if (low == _moments.length) return (things: now.things, paper: now.paper);
    final next = _moments[low];
    if (next.drawn case final drawn? when took(next) > 0) {
      final part = (time - (at(next) - took(next))) / took(next);
      if (part <= 0) return (things: now.things, paper: now.paper);
      return (things: [...now.things, ?_partOf(drawn, part)], paper: now.paper);
    }
    if (next.moved.isEmpty || at(next) == at(now)) return (things: now.things, paper: now.paper);
    final part = (time - at(now)) / (at(next) - at(now));
    final there = {
      for (final thing in next.things)
        if (next.moved.contains(thing.id)) thing.id: thing,
    };
    return (
      things: [
        for (final thing in now.things)
          switch ((thing, there[thing.id])) {
            (final Boxed a, final Boxed b) => a.posed(_between(a.pose, b.pose, part)),
            (final Tape a, final Tape b) when a.line.length == b.line.length => a.along([
              for (var i = 0; i < a.line.length; i++) Offset.lerp(a.line[i], b.line[i], part)!,
            ]),
            _ => thing,
          },
      ],
      paper: now.paper,
    );
  }

  static Pose _between(Pose a, Pose b, double part) => Pose(
    Offset.lerp(a.at, b.at, part)!,
    turn: a.turn + (b.turn - a.turn) * part,
    scale: a.scale + (b.scale - a.scale) * part,
  );

  static Thing? _partOf(Thing thing, double part) => switch (thing) {
    Tape(:final line, :final length) => thing.along(cutLine(line, length * part)),
    Ink(strokes: [final stroke], :final onPage) when stroke.points.length > 1 => () {
      final some = math.max(1, (stroke.points.length * part).round());
      return Ink.drawn(thing.id, [onPage.single.upTo(some)]);
    }(),
    _ => null,
  };
}
