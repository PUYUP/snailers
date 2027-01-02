part of 'plan_page.dart';

/// What's being written on the line called [slot], and isn't kept yet: there's room for it on the
/// page all the same. With [lines] it has as many as that, whatever is in it.
typedef PlanDraft = ({String slot, String text, Hand? hand, int? lines});

/// Something that has a line of its own on the page. [room] is how far it can go when that's so
/// high: an hour before it takes more of a higher one.
class _Said {
  _Said(this.id, this.text, this.hand, this.room, {this.lines, this.isBare = false});

  final String id;
  final String text;
  final Hand? hand;
  final double Function(double row) room;

  /// So many, whatever it says.
  final int? lines;

  /// Nothing is written there.
  final bool isBare;
}

/// How something is set on lines that are so high: how large its letters are, how far apart what's
/// too long for one line goes on below it, and on how many it is then.
typedef _Setting = ({double size, double apart, int lines});

/// Short ones have one line, and long ones as many as they take: as on paper, where what's written
/// goes on below and what comes next begins after that.
extension Lines on PlanPage {
  static const _single = (size: 0.0, apart: 0.0, lines: 1);

  /// How far lines of handwriting are apart within one entry, for a line of 1.
  static const inkApart = 0.7;

  _Said _saidOf(String id, PlanEntry? entry, double Function(double row) room) {
    final (:text, :hand, :lines) = switch (draft) {
      (:final slot, :final text, :final hand, :final lines) when slot == id => (
        text: text,
        hand: hand,
        lines: lines,
      ),
      _ => (text: entry?.text ?? '', hand: entry?.hand, lines: null),
    };
    return _Said(
      id,
      text,
      hand,
      room,
      lines: lines,
      isBare: text.isEmpty && hand == null && lines == null,
    );
  }

  _Setting _settingOf(_Said one, double row) {
    final chosen = switch (_pattern[everyOne(one.id)]) {
      final Words one => one,
      _ => null,
    };
    final times = chosen?.pose.scale ?? 1;
    final room = one.room(row) / times;
    if (one.hand case final hand?) {
      final fits = row / Hand.tall;
      final size = chosen == null ? fits : math.min(PlanPage._inkSize(chosen) / _unit, fits * 1.25);
      return (
        size: size,
        apart: size * Hand.tall * inkApart * times,
        lines: one.lines ?? hand.linesOn(room / (size * Hand.tall / Hand.high)),
      );
    }
    final style = chosen?.style;
    final font = style?.font ?? look.text;
    final factor = PlanPage._factor(font);
    final letters = PlanPage._lettersIn(row);
    final size = math.min(
      style == null ? letters : style.size / factor / _unit,
      (row - 1) / (1.2 * factor),
    );
    final high = size * factor * times;
    final wide = size * (1 + (style?.spacing ?? 0) * factor);
    // One that's only a little too long is a little smaller.
    final isOne = PlanPage._wide(one.text, font) * wide * 0.88 <= room * 0.92;
    return (
      size: size,
      apart: (row * 0.64).clamp(high * 1.08, high * 1.25),
      lines:
          one.lines ??
          (isOne && !one.text.contains('\n') ? 1 : Wide._wrapped(one.text, font, room / wide)),
    );
  }

  /// How high a line is for all of [all] to go in [room], [most] at the most. First all of them
  /// are lower. Under [well] those that nothing is written on make room ([bare] is how high they
  /// are, [bends] of that at least), down to [least]; and where that isn't enough either, the
  /// longest have to do with less than they take.
  ({double row, double bare, List<_Setting> sets}) _shared(
    List<_Said> all,
    double room, {
    double most = 32,
    double well = 19,
    double least = 11.5,
    double bends = 0.66,
  }) {
    final begin = math.min(most, room / all.length);
    final bares = all.where((one) => one.isBare).length;
    List<_Setting> at(double row) => [
      for (final one in all) one.isBare ? _single : _settingOf(one, row),
    ];
    double over(double row, double bare, List<_Setting> sets) =>
        sets.fold(
          row * (all.length - bares) + bare * bares,
          (sum, one) => sum + (one.lines - 1) * one.apart,
        ) -
        room;
    final easy = math.min(begin, well);
    var row = begin;
    for (final (to, bends) in [(easy, 1.0), (math.min(easy, least), bends)]) {
      for (; ; row = math.max(to, row - 0.5)) {
        var sets = at(row);
        if (over(row, row * bends, sets) <= 0.01) {
          // As high as they can be between this and the one before.
          var (fits, not) = (row, math.min(begin, row + 0.5));
          for (var times = 0; times < 5 && not > fits; times++) {
            final between = (fits + not) / 2;
            over(between, between * bends, at(between)) <= 0.01 ? fits = between : not = between;
          }
          if (fits != row) sets = at(row = fits);
          final left = -over(row, row * bends, sets);
          final bare = bares == 0 ? row : math.min(row, row * bends + left / bares);
          return (row: row, bare: bare, sets: sets);
        }
        if (row <= to) break;
      }
    }
    final bare = bares == 0 ? row : row * bends;
    final sets = at(row);
    while (over(row, bare, sets) > 0.01) {
      var longest = 0;
      for (var at = 1; at < sets.length; at++) {
        if (sets[at].lines > sets[longest].lines) longest = at;
      }
      final (:size, :apart, :lines) = sets[longest];
      if (lines < 2) break;
      sets[longest] = (size: size, apart: apart, lines: lines - 1);
    }
    return (row: row, bare: bare, sets: sets);
  }

  /// How high [one] is on lines of [row].
  double _highOf(_Setting one, double row) => row + (one.lines - 1) * one.apart;

  /// [one] on more lines than one, the first of them from [y] on. What's longer than its lines is
  /// smaller, down to [least]; and with [cut] only how it begins is there after that.
  Words _onRows(
    _Said one,
    _Setting set, {
    required double x,
    required double y,
    required double row,
    double least = 0.4,
    bool cut = false,
    Color? ink,
    bool solid = false,
  }) {
    final w = one.room(row);
    if (one.hand case final hand?) {
      final words = _words(
        one.id,
        one.text,
        x: x,
        y: y + row / 2,
        w: w,
        letters: 1,
        ink: ink,
        hand: hand,
        row: row,
        lines: set.lines,
      );
      return solid ? words.changed(style: words.style.copyWith(solid: true)) : words;
    }
    final words = _words(one.id, '', x: x, y: 0, w: w, letters: set.size, ink: ink);
    final times = words.pose.scale;
    final font = words.style.font;
    final factor = PlanPage._factor(font);
    final room = w / times;
    final high = _highOf(set, row);
    var (size, apart, lines) = (set.size, set.apart, set.lines);
    int takes() =>
        Wide._wrapped(one.text, font, room / (size * (1 + words.style.spacing * factor)));
    while (takes() > lines && size * 0.95 >= set.size * least) {
      size *= 0.95;
      lines = math.max(set.lines, (high - 1) ~/ (size * factor * times * 1.04));
      apart = math.min(set.apart, (high - 1) / lines);
    }
    final shown = cut
        ? PlanPage._begin(one.text, font, room / size, lines, Wide._wrapped)
        : one.text;
    final rows = math.min(lines, math.max(1, takes()));
    final style = words.style.copyWith(size: PlanPage._round(size * factor * _unit));
    final apartOn = PlanPage._round(apart / times * _unit / style.size);
    // Where they're to go on, it's from the first line down.
    final first = y + (rows < set.lines ? row / 2 : (high - (rows - 1) * apart) / 2);
    return words.changed(
      text: shown,
      style: style.copyWith(rows: apartOn),
      size: Size(words.size.width, style.size * apartOn * rows),
      pose: Pose(
        Offset(words.pose.at.dx, (first + (rows - 1) * apart / 2) * _unit),
        turn: words.pose.turn,
        scale: times,
      ),
    );
  }

  _Laid _laidAs(_Said one, _Setting got, double row) => (
    room: one.room,
    row: row,
    apart: got.apart,
    needs: one.isBare ? 1 : _settingOf(one, row).lines,
    lines: got.lines,
  );

  // ------------------------------------------------------------------ while it's written ----

  /// The page while [draft] is written there: it has as many lines as that takes, and what's below
  /// it makes room. The same page when that's so already.
  PlanPage drafting(PlanDraft? draft) {
    if (draft == null) {
      return this.draft == null ? this : _with(null);
    }
    final there = _laid[draft.slot];
    if (there == null) return this;
    if (draft.lines ?? _needs(draft, there) case final needs when needs == there.needs) {
      return this;
    }
    return _with(draft);
  }

  int _needs(PlanDraft draft, _Laid there) => draft.text.isEmpty && draft.hand == null
      ? 1
      : _settingOf(_Said(draft.slot, draft.text, draft.hand, there.room), there.row).lines;

  PlanPage _with(PlanDraft? draft) => PlanPage(
    size: size,
    look: look,
    days: days,
    gathered: gathered,
    pattern: pattern,
    lines: lines,
    ground: ground,
    pens: pens,
    also: sections,
    draft: draft,
  );
}

/// How a line was set out: [needs] are the lines that what's there takes, and [lines] those that
/// it got.
typedef _Laid = ({
  double Function(double row) room,
  double row,
  double apart,
  int needs,
  int lines,
});
