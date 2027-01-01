/// What handwriting is made with in a planner: pens, and the line that's under them.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show CustomPainter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/storage/preferences.dart';
import 'hand.dart';
import 'hand_sheet.dart';
import 'paint.dart';
import 'things.dart';

/// To write with: how wide each is on a line that's [Hand.high].
enum HandPen {
  pen(Nib.pen, 0.75),
  pencil(Nib.pencil, 0.34),
  brush(Nib.brush, 0.4),
  marker(Nib.marker, 0.73);

  const HandPen(this.nib, this.size);

  final Nib nib;
  final double size;

  /// To begin with.
  List<Color> get colours => this == marker
      ? const [
          Color(0xFFFFC928),
          Color(0xFFFF9EB5),
          Color(0xFFA9D86E),
          Color(0xFF7FCBF0),
          Color(0xFFFFB168),
        ]
      : const [
          Color(0xFF27408B),
          Color(0xFF2B211B),
          Color(0xFF84492A),
          Color(0xFFB3261E),
          Color(0xFF2E7D4F),
        ];
}

/// The pens of this phone: which one is in hand, and what colour each has. It remembers that.
class PenCase extends ChangeNotifier {
  PenCase([this._kept]) {
    try {
      final json = jsonDecode(_kept?.getString(_key) ?? '{}') as Map<String, Object?>;
      _pen = HandPen.values.asNameMap()[json['pen']] ?? HandPen.pen;
      for (final one in HandPen.values) {
        if (json[one.name] case final int color) _colours[one] = Color(color);
      }
      _byHand = json['hand'] as bool? ?? startsByHand;
      _hasPen = json['stylus'] == true;
      _withFinger = json['finger'] == true;
    } on Object {
      // As it was to begin with.
    }
  }

  static const _key = 'hand.pens';

  /// Whether an empty line is for a pen, until someone says otherwise.
  @visibleForTesting
  static bool startsByHand = true;

  final SharedPreferences? _kept;
  final Map<HandPen, Color> _colours = {};
  HandPen _pen = HandPen.pen;
  bool _erasing = false;
  late bool _byHand = startsByHand;
  bool _hasPen = false;
  bool _withFinger = false;

  HandPen get pen => _pen;
  bool get erasing => _erasing;
  Color colourOf(HandPen pen) => _colours[pen] ?? pen.colours.first;
  Color get colour => colourOf(_pen);

  /// An empty line is written on by hand, or else with the keyboard: as it was the last time.
  bool get byHand => _byHand;

  /// A stylus was on this screen once: from then on a finger only moves the page.
  bool get hasPen => _hasPen;

  /// Unless it's to write as well.
  bool get withFinger => _withFinger;

  void _told() {
    notifyListeners();
    _kept
        ?.setString(
          _key,
          jsonEncode({
            'pen': _pen.name,
            for (final MapEntry(:key, :value) in _colours.entries) key.name: value.toARGB32(),
            'hand': _byHand,
            if (_hasPen) 'stylus': true,
            if (_withFinger) 'finger': true,
          }),
        )
        .ignore();
  }

  void take(HandPen pen) {
    _pen = pen;
    _erasing = false;
    _told();
  }

  void erase() {
    _erasing = !_erasing;
    notifyListeners();
  }

  void dip(Color color) {
    _colours[_pen] = color;
    _erasing = false;
    _told();
  }

  set byHand(bool on) {
    if (_byHand == on) return;
    _byHand = on;
    _told();
  }

  set withFinger(bool on) {
    _withFinger = on;
    _told();
  }

  void sawPen() {
    if (_hasPen) return;
    _hasPen = true;
    _told();
  }

  Stroke stroke(List<Offset> points, List<double>? pressures) =>
      Stroke(nib: _pen.nib, color: colour, size: _pen.size, points: points, pressures: pressures);
}

final penCaseProvider = Provider<PenCase>((ref) {
  final pens = PenCase(ref.read(preferencesProvider));
  ref.onDispose(pens.dispose);
  return pens;
});

/// One row of what can be written on: of an entry, or of a note.
typedef HandSpot = ({String slot, int row});

/// Where a row is on the page: what's in it is in millimetres of a line that's [Hand.high].
class HandLine {
  HandLine(this.words, this.row) {
    final (:at, :scale) = handRow(words.style, words.size, row);
    _at = at;
    _scale = scale;
  }

  /// Empty, as `PlanPage.lineAt` gives it.
  final Words words;
  final int row;
  late final Offset _at;
  late final double _scale;

  /// How large one of its millimetres is on the page.
  double get times => _scale * words.pose.scale;

  /// How far it goes.
  double get room => words.size.width / _scale;

  Offset from(Offset page) => (words.pose.inside(page) - _at) / _scale;
  Offset onPage(Offset line) => words.pose.outside(_at + line * _scale);

  /// The line itself and nothing around it.
  Rect get strict => Rect.fromLTWH(0, 0, room, Hand.high);

  /// Where a pen that comes down means this line: letters go below it and above it.
  Rect get band => const Rect.fromLTRB(-5, -4, 9, 3.5).addedTo(strict);

  /// Draws on it: what [paint] does is in its millimetres.
  void over(Canvas canvas, void Function() paint) {
    canvas
      ..save()
      ..translate(words.pose.at.dx, words.pose.at.dy)
      ..rotate(words.pose.turn)
      ..scale(words.pose.scale)
      ..translate(_at.dx, _at.dy)
      ..scale(_scale);
    paint();
    canvas.restore();
  }
}

extension on Rect {
  Rect addedTo(Rect to) =>
      Rect.fromLTRB(to.left + left, to.top + top, to.right + right, to.bottom + bottom);
}

/// Ink that's on a page beside what's planned.
typedef Loose = Ink;

/// Something that was done, to take it back: to the ink of a line, or beside them.
sealed class HandDeed {
  const HandDeed();
}

class LineDeed extends HandDeed {
  const LineDeed(this.spot, this.before, this.after);

  final HandSpot spot;
  final List<Stroke> before;
  final List<Stroke> after;
}

/// What lay on the page by its id: null for what wasn't there.
class LooseDeed extends HandDeed {
  const LooseDeed(this.before, this.after);

  final Map<String, Ink?> before;
  final Map<String, Ink?> after;
}

/// What's under the pen: the ink of one line, and the stroke that's being made, there or
/// anywhere on the page.
class HandPad extends ChangeNotifier {
  HandPad(this.pens);

  final PenCase pens;

  HandSpot? _spot;
  HandSpot? get spot => _spot;

  List<Stroke> _strokes = const [];

  /// On the line, in its own millimetres.
  List<Stroke> get strokes => _strokes;

  /// What isn't on a line, in those of the page, until it's kept.
  List<Stroke> loose = const [];

  Stroke? _now;
  bool _free = false;

  /// The one that's being made; [isFree] when it's not on the line.
  Stroke? get now => _now;
  bool get isFree => _free;

  /// Where it's rubbed out now.
  Offset? _rubbed;
  bool get rubs => _rubbed != null;
  List<Stroke>? _before;
  final List<Offset> _points = [];
  List<double>? _presses;

  bool get isBusy => _now != null || _rubbed != null;

  final List<HandDeed> _done = [];
  final List<HandDeed> _undone = [];
  HandDeed? get toUndo => _done.lastOrNull;
  HandDeed? get toRedo => _undone.lastOrNull;

  static const _mostDeeds = 200;

  /// Writes on [spot] from here on, where [strokes] are already.
  void open(HandSpot? spot, List<Stroke> strokes) {
    _spot = spot;
    _strokes = strokes;
    _rest();
    notifyListeners();
  }

  /// A pen comes down [at], on the line or with [free] on the page. [pressure] is that of a
  /// stylus.
  void begin(Offset at, {double? pressure, bool free = false}) {
    _points
      ..clear()
      ..add(at);
    _presses = pressure == null ? null : [pressure];
    _free = free;
    _now = pens.stroke([at], pressure == null ? null : [pressure]);
    notifyListeners();
  }

  void go(Offset at, {double? pressure}) {
    if (_now == null) return;
    final last = _points.last;
    if ((at - last).distance < 0.07) return;
    // The screen isn't as steady as the hand, and a finger even less.
    final next = Offset.lerp(last, at, _presses == null ? 0.72 : 0.88)!;
    _points.add(next);
    _presses?.add(pressure ?? _presses!.last);
    _now = pens.stroke([..._points], _presses == null ? null : [..._presses!]);
    notifyListeners();
  }

  /// The pen is lifted. What it made, if that isn't on the line.
  Stroke? end(Offset at) {
    final now = _now;
    if (now == null) return null;
    if ((at - _points.last).distance > 0.05 && _points.length > 1) {
      _points.add(at);
      _presses?.add(_presses!.last);
    }
    final whole = Hand.thinned(pens.stroke([..._points], _presses == null ? null : [..._presses!]));
    _now = null;
    if (_free) {
      loose = [...loose, whole];
      notifyListeners();
      return whole;
    }
    if (_strokes.length < Hand.mostStrokes) put([..._strokes, whole]);
    notifyListeners();
    return null;
  }

  void _rest() {
    _now = null;
    _rubbed = null;
    _before = null;
  }

  /// It wasn't meant.
  void cancel() {
    if (_before case final before?) _strokes = before;
    _rest();
    notifyListeners();
  }

  /// Rubs out what's nearer than [near] to [at]: lines as a whole, as everywhere.
  void rub(Offset at, double near) {
    _before ??= _strokes;
    _rubbed = at;
    final left = [
      for (final one in _strokes)
        if (!one.touches(at, near)) one,
    ];
    if (left.length != _strokes.length) _strokes = left;
    notifyListeners();
  }

  /// Whether that took something away.
  bool rubbed() {
    final before = _before;
    _rest();
    final did = before != null && before.length != _strokes.length;
    if (did) {
      final after = _strokes;
      _strokes = before;
      put(after);
    }
    notifyListeners();
    return did;
  }

  /// [strokes] in place of those that are on the line.
  void put(List<Stroke> strokes) {
    if (_spot case final spot?) did(LineDeed(spot, _strokes, strokes));
    _strokes = strokes;
    notifyListeners();
  }

  void did(HandDeed deed) {
    _undone.clear();
    _done.add(deed);
    if (_done.length > _mostDeeds) _done.removeAt(0);
  }

  /// The last thing that was done, or with [again] the last one that was taken back: to be put
  /// as it was before, or after.
  HandDeed? turnBack({bool again = false}) {
    final (from, to) = again ? (_undone, _done) : (_done, _undone);
    if (from.isEmpty) return null;
    final deed = from.removeLast();
    to.add(deed);
    return deed;
  }

  /// As [turnBack] has it, without being something done.
  void show(List<Stroke> strokes) {
    _strokes = strokes;
    notifyListeners();
  }

  /// Nothing can be taken back any more.
  void forget() {
    _done.clear();
    _undone.clear();
  }
}

/// How far the end of a line is from where it's seen, for [glided].
typedef Seen = ({double from, double to});

/// How far to go along when what was written ends at [end] on a line of which [seen] is on the
/// screen, for there to be room again; 0 when there is.
double glided(double end, Seen seen) {
  final wide = seen.to - seen.from;
  return end < seen.from + wide * 0.78 ? 0 : end - (seen.from + wide * 0.42);
}

/// The ink under the pen, in millimetres of the page.
class HandPadPainter extends CustomPainter {
  HandPadPainter(
    this.pad, {
    required this.dot,
    this.line,
    this.ink = Hand.ink,
    this.solid = false,
    this.seen,
    this.glide,
  }) : super(repaint: Listenable.merge([pad, glide]));

  final HandPad pad;

  /// How large a millimetre of the page is.
  final double dot;
  final HandLine? line;

  /// Of what has no colour of its own.
  final Color ink;
  final bool solid;

  /// Another colour where that one can't be seen.
  final Color Function(Color color)? seen;

  /// How far the line went along.
  final ValueListenable<double>? glide;

  late final _ink = _PadInk(ink, solid: solid, seen: seen);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(dot);
    for (final one in pad.loose) {
      paintHandStroke(canvas, _ink.toned(one), ink);
    }
    if (pad.now case final now? when pad.isFree) paintHandStroke(canvas, _ink.toned(now), ink);
    if (line case final line?) {
      final glide = this.glide?.value ?? 0;
      line.over(canvas, () {
        final whole = Rect.fromLTRB(-20, -Hand.high, line.room + 400, Hand.high * 2);
        if (glide > 0.01) canvas.saveLayer(whole, Paint());
        canvas
          ..save()
          ..translate(-glide, 0)
          ..drawPicture(_ink.settled(pad.strokes));
        if (pad.now case final now? when !pad.isFree) _ink.paint(canvas, now);
        canvas.restore();
        if (glide > 0.01) {
          // What went out on the left fades there.
          canvas
            ..drawRect(
              whole,
              Paint()
                ..blendMode = BlendMode.dstIn
                ..shader = Gradient.linear(const Offset(-1.2, 0), const Offset(3.6, 0), const [
                  Color(0x00000000),
                  Color(0xFF000000),
                ]),
            )
            ..restore();
        }
      });
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(HandPadPainter old) =>
      old.pad != pad || old.dot != dot || old.ink != ink || !identical(old.line, line);
}

/// The ink of a pad as it's seen on its paper.
class _PadInk {
  const _PadInk(this.ink, {required this.solid, required this.seen});

  /// Of what has no colour of its own.
  final Color ink;
  final bool solid;

  /// Another colour where that one can't be seen.
  final Color Function(Color color)? seen;

  static (List<Stroke>, Color, Picture)? _settled;

  Stroke toned(Stroke one) =>
      one.nib == Nib.marker || seen == null ? one : one.coloured(seen!(one.color));

  void paint(Canvas canvas, Stroke one) => paintHandStroke(canvas, toned(one), ink, solid: solid);

  /// Those that are there already, drawn once: there can be many.
  Picture settled(List<Stroke> strokes) {
    final paper = seen?.call(const Color(0xFF000000)) ?? const Color(0xFF000000);
    final key = Color.alphaBlend(ink, paper);
    if (_settled case (final before, final color, final picture)
        when identical(before, strokes) && color == key) {
      return picture;
    }
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    for (final marks in const [true, false]) {
      for (final one in strokes) {
        if ((one.nib == Nib.marker) == marks) paint(canvas, one);
      }
    }
    final picture = recorder.endRecording();
    _settled?.$3.dispose();
    _settled = (strokes, key, picture);
    return picture;
  }
}

/// The sheet that's written on with a phone in hand: a few rows of lined paper.
class HandSheetPainter extends CustomPainter {
  HandSheetPainter(
    this.pad,
    this.sheet, {
    required this.dot,
    required this.inset,
    required this.top,
    required this.paper,
    required this.rule,
    required this.hint,
    required this.more,
    this.lit,
    this.ink = Hand.ink,
    this.solid = false,
    this.seen,
  }) : super(repaint: Listenable.merge([pad, top]));

  final HandPad pad;
  final HandSheet sheet;

  /// How large one of its millimetres is, and how far its rows are from its sides.
  final double dot, inset;

  /// The row that's seen first: it can be half of one while it's moved.
  final ValueListenable<double> top;
  final Color paper;
  final Color rule;

  /// Where nothing is written yet, and where it goes on after a row that's nearly full.
  final Paragraph hint, more;

  /// Behind the row that was written on last; null where that doesn't matter.
  final Color? lit;
  final Color ink;
  final bool solid;
  final Color Function(Color color)? seen;

  late final _ink = _PadInk(ink, solid: solid, seen: seen);

  @override
  void paint(Canvas canvas, Size size) {
    const high = Hand.high;
    final (strokes, from) = (pad.strokes, top.value);
    final shown = size.height / (high * dot);
    final last = sheet.lastOf(strokes);
    final shape = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(18));
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawColor(paper, BlendMode.srcOver)
      ..save()
      ..translate(inset, 0)
      ..scale(dot)
      ..translate(0, -from * high);
    final side = inset / dot;
    if (lit case final lit? when strokes.isNotEmpty) {
      final row = sheet.rowNow(strokes);
      canvas.drawRect(
        Rect.fromLTRB(-side, row * high, size.width / dot, (row + 1) * high),
        Paint()..color = lit,
      );
    }
    final line = Paint()
      ..color = rule
      ..strokeWidth = 1.2 / dot;
    for (var row = from.floor(); row < from + shown; row++) {
      final y = row * high + Hand.foot;
      canvas.drawLine(Offset(0, y), Offset(size.width / dot - 2 * side, y), line);
    }
    // Where the pen is now there are no words.
    final now = pad.now;
    void say(Paragraph words, int row) {
      if (now != null && now.points.first.dy >= row * high - 3) return;
      canvas
        ..save()
        ..translate(0, row * high)
        ..scale(1 / HandBandPainter.fine)
        ..drawParagraph(
          words,
          Offset(HandBandPainter.fine, (high * HandBandPainter.fine - words.height) / 2),
        )
        ..restore();
    }

    if (strokes.isEmpty) {
      say(hint, 0);
    } else if (sheet.filled(strokes, last) > 0.55) {
      say(more, last + 1);
    }
    canvas.drawPicture(_ink.settled(strokes));
    if (now != null) _ink.paint(canvas, now);
    canvas.restore();
    // There's more above, or below: how far along it is, at the side.
    final all = math.max(last + 1.0, from + shown);
    if (from > 0.02 || last + 1 > from + shown + 0.02) {
      final (tall, room) = (math.max(18.0, size.height * shown / all), size.height - 16);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width - 7, 8 + (room - tall) * from / (all - shown), 3, tall),
          const Radius.circular(2),
        ),
        Paint()..color = rule.withValues(alpha: 0.45),
      );
    }
    canvas
      ..restore()
      // Its own edge: the app around it can be as light as paper.
      ..drawRRect(
        shape.deflate(0.6),
        Paint()
          ..color = rule
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
  }

  @override
  bool shouldRepaint(HandSheetPainter old) =>
      !identical(old.sheet, sheet) ||
      old.pad != pad ||
      old.dot != dot ||
      old.paper != paper ||
      old.rule != rule ||
      old.lit != lit ||
      old.ink != ink ||
      old.hint != hint ||
      old.more != more;
}

/// The line that's written on, lighter than the rest: what's on it is seen through.
class HandBandPainter extends CustomPainter {
  HandBandPainter(this.line, this.dot, {required this.pad, required this.color, this.hint})
    : super(repaint: pad);

  /// Letters are set so many times as large: too small they aren't set well.
  static const fine = 10.0;

  final HandPad pad;
  final HandLine line;
  final double dot;

  /// Of the band itself; null on dark paper, where it's only a little lighter than that.
  final Color? color;

  /// Where nothing is written yet.
  final Paragraph? hint;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(dot);
    line.over(canvas, () {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(-1.6, 0.25, line.room + 1.2, Hand.high - 0.15),
          const Radius.circular(1.9),
        ),
        Paint()
          ..color = color ?? const Color(0x24FFFFFF)
          ..blendMode = color == null ? BlendMode.srcOver : BlendMode.multiply,
      );
      if (hint case final hint? when pad.strokes.isEmpty && pad.now == null) {
        canvas
          ..scale(1 / fine)
          ..drawParagraph(hint, Offset(fine, (Hand.high * fine - hint.height) / 2));
      }
    });
    canvas.restore();
  }

  @override
  bool shouldRepaint(HandBandPainter old) =>
      !identical(old.line, line) || old.dot != dot || old.color != color || old.hint != hint;
}

/// How near to the tip ink is rubbed out, where a millimetre of the line is [dot] large.
double rubberOn(double dot) => math.max(0.5, 11 / dot);
