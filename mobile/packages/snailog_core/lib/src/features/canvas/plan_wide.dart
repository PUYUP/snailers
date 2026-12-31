part of 'plan_page.dart';

/// How wide the circle of a mood is where there are more days than one.
const _weekMood = 15.5, _monthMood = 11.5;

/// Pages with a week or a month on them. What's in a day is named after its place on the page
/// (`plan.say.d3-0900` on a Thursday, `plan.say.c10-0` in the fourth box of the second row): so
/// it's there again on the next one.
extension Wide on PlanPage {
  static const _left = PlanPage._left, _right = PlanPage._right;
  static const _top = 86.0, _gap = 14.0, _cell = 310 / 7;

  /// How the names of what's on the day at [index] begin.
  String _slotOf(int index) => look.each == PlanEach.week ? 'd$index' : _cellOf(index + _ahead);
  static String _cellOf(int cell) => 'c${'$cell'.padLeft(2, '0')}';

  /// How many boxes there are before the first of the month.
  int get _ahead => plan.day.weekday - 1;
  int get _weeks => ((_ahead + days.length) / 7).ceil();

  /// The day that what's called [id] is on; null for what's of all of them.
  DayPlan? dayOf(String id) {
    final slot = id.split('.').last.split('-').first;
    for (var index = 0; index < days.length; index++) {
      if (_slotOf(index) == slot) return days[index];
    }
    return null;
  }

  /// The day whose box is at [at] on a page with a month, wherever someone has put its [grid].
  DayPlan? dayAt(Boxed grid, Offset at) {
    final inside = grid.pose.inside(at);
    final column = ((inside.dx / grid.size.width + 0.5) * 7).floor();
    final row = ((inside.dy / grid.size.height + 0.5) * _weeks).floor();
    final index = row * 7 + column - _ahead;
    return column < 0 || column > 6 || index < 0 || index >= days.length ? null : days[index];
  }

  /// Every habit there was on one of the days.
  List<Habit> get habits {
    final all = {
      for (final day in days)
        for (final (habit, _) in day.habits) habit.id: habit,
    };
    return [...all.values]
      ..sort((a, b) => a.place != b.place ? a.place.compareTo(b.place) : a.id.compareTo(b.id));
  }

  static bool? _keptOn(DayPlan day, Habit habit) => [
    for (final (one, kept) in day.habits)
      if (one.id == habit.id) kept,
  ].firstOrNull;

  // ------------------------------------------------------------------------- a week ----

  void _setWeek() {
    _head(weekRange(plan.day), weekOfYear(plan.day), _right - _left);
    final habits = sections.contains(PlanSection.habit) ? this.habits : const <Habit>[];
    final notes = sections.contains(PlanSection.note);
    const wide = (_right - _left - _gap) / 2, right = _left + wide + _gap;
    var bottom = _high - 10;
    // Four days on the left and three on the right; the last place there is for a few habits, or
    // else for the notes. What isn't there lies below, all across the page.
    final few = habits.length <= 5;
    if (!few) {
      final rows = (habits.length / 2).ceil();
      final high = 26.0 + rows * 13;
      _tracker(habits.sublist(0, rows), _left, bottom - high, wide, high, 0);
      _tracker(habits.sublist(rows), right, bottom - high, wide, high, 1);
      bottom -= high + 8;
    } else if (notes && habits.isNotEmpty) {
      const high = 20.0 + 2 * 17;
      _smallNotes(_left, _right, bottom - high, bottom);
      bottom -= high + 8;
    }
    final last = notes || few && habits.isNotEmpty;
    final high = (bottom - _top + 7) / 4;
    for (final (index, day) in days.indexed) {
      final (x, y) = (index < 4 ? _left : right, _top + index % 4 * high);
      _dayBox(index, day, x, y, wide, (index == 6 && !last ? 2 : 1) * high - 7);
    }
    final y = _top + 3 * high;
    if (few && habits.isNotEmpty) {
      _tracker(habits, right, y, wide, high - 7, 0);
    } else if (notes) {
      _smallNotes(right, _right, y, bottom);
    }
  }

  void _smallNotes(double left, double right, double top, double bottom) {
    _heading('${_mark}title.note', tr('Notes'), left + 5, top + 8.5, right - left - 10, 14);
    _lined(left, right, top + 20, bottom, 17);
  }

  /// One day of a week: what has an hour, what's to be done, and lines to write on.
  void _dayBox(int index, DayPlan day, double x, double y, double wide, double high) {
    final slot = _slotOf(index);
    final name = '${weekdayNames[day.day.weekday - 1]} ${day.day.day}';
    _heading('${_mark}when.$slot', name, x + 5, y + 8.5, wide - 34, 14);
    if (sections.contains(PlanSection.mood)) {
      _oneMood(slot, day.mood, Offset(x + wide - 8, y + 8.5), _weekMood);
    }
    final from = y + 19, room = high - 19;
    final all = [...day.plans, ...day.tasks.values];
    final most = math.max(3, room ~/ 11);
    final shown = all.length > most ? most - 1 : all.length;
    final hidden = all.length - shown;
    // Always one to write in, as long as there's room.
    final count = math.min(most, math.max(math.max(3, room ~/ 19), all.length + 1));
    final row = math.min(21.0, room / count);
    final letters = PlanPage._lettersIn(row);
    final whole = days.every((day) => day.plans.every((one) => (one.begins ?? 0) % 60 == 0));
    final hour = (whole ? 23.0 : 40.0) * math.max(0.6, letters / 18);
    final seen = <int, int>{};
    var line = 0;
    double next() => from + row * line++;
    for (final one in day.plans.take(shown)) {
      final (y, begins) = (next(), one.begins ?? 0);
      final times = seen[begins] = (seen[begins] ?? 0) + 1;
      final own = '$slot-${PlanPage.slotOf(begins)}${times == 1 ? '' : '_$times'}';
      _rule('rule', own, x, x + wide, y + row);
      _put(
        _words(
          '${_mark}hour.$own',
          whole ? '${begins ~/ 60}'.padLeft(2, '0') : clockTime(begins),
          x: x,
          y: y + row / 2,
          w: hour,
          letters: letters,
          ink: look.main,
        ),
      );
      final rings = one.remind != null;
      _say(
        _short(
          '${_mark}say.$own',
          one.text,
          x: x + hour + 3,
          y: y + 0.5,
          w: wide - hour - 3 - (rings ? 13 : 0),
          h: row - 1,
          letters: letters,
        ),
        PlanSpot(PlanKind.plan, entry: one, begins: begins, day: day.day),
      );
      if (rings) {
        _put(
          _icon(
            '${_mark}bell.$own',
            'bell',
            at: Offset(x + wide - 5.5, y + row / 2),
            side: math.min(11, row * 0.7),
            color: look.main,
          ),
        );
      }
    }
    final tasks = [...day.tasks.entries].take(math.max(0, shown - day.plans.length));
    final after = day.tasks.keys.fold(-1, math.max) + 1;
    final writes = sections.contains(PlanSection.task);
    for (final (place, entry) in [
      for (final MapEntry(:key, :value) in tasks) (key, value),
      if (writes && hidden == 0)
        for (var free = after, left = count - shown; left > 0; free++, left--)
          if (_lineAt(PlanKind.task, '$slot-$free') != false) (free, null),
    ]) {
      final (y, own) = (next(), '$slot-$place');
      final box = math.min(15.0, row * 0.72);
      final at = Offset(x + box / 2 + 0.5, y + row / 2);
      _rule('line', own, x, x + wide, y + row);
      _box(own, at, box, '${_mark}task.$own', done: entry?.done ?? false, wide: 0.6);
      _say(
        _short(
          '${_mark}task.$own',
          entry?.text ?? '',
          x: x + box + 5,
          y: y + 0.5,
          w: wide - box - 5,
          h: row - 1,
          letters: letters,
        ),
        PlanSpot(PlanKind.task, entry: entry, place: place, day: day.day),
      );
    }
    if (hidden > 0) {
      _more(slot, hidden, x, next() + row / 2, wide, letters);
    } else if (!writes) {
      for (var free = 0; line < count; free++) {
        _rule('rule', '$slot-free$free', x, x + wide, next() + row);
      }
    }
  }

  void _more(String slot, int hidden, double x, double y, double wide, double letters) => _put(
    _words(
      '${_mark}more.$slot',
      '+$hidden',
      x: x,
      y: y,
      w: wide,
      letters: letters,
      ink: look.main,
      align: TextAlign.right,
    ),
  );

  /// How [mood] shows on one day among more; an empty circle as long as there's none.
  void _oneMood(String slot, DayMood? mood, Offset at, double wide) {
    final all = switch (_pattern['${_mark}mood.*']) {
      final Frame one => one.pose,
      _ => null,
    };
    final pose = Pose(at * _unit, turn: all?.turn ?? 0, scale: all?.scale ?? 1);
    if (mood == null) {
      return _put(
        Frame(
          id: '${_mark}mood.$slot',
          form: FrameForm.circle,
          pose: pose,
          size: Size.square(wide * _unit),
          line: PlanPage._notFelt,
          wide: 0.6,
          group: '${_mark}feel.$slot-',
          printed: true,
        ),
      );
    }
    for (final one in PlanPage.facedThings(
      mood.name,
      plan.moodFace(mood),
      felt: true,
      main: look.main,
      pose: pose,
      unit: _unit,
      wide: wide,
    )) {
      _put(
        one.marked(
          id: '$_mark${roleOf(one.id)}.$slot',
          group: () => '${_mark}feel.$slot-${mood.name}',
        ),
      );
    }
  }

  /// The sign of a habit in front of its days.
  void _headOf(Habit habit, Offset at, double wide) => PlanPage.facedThings(
    habit.id,
    plan.habitFace(habit),
    felt: null,
    main: look.main,
    pose: Pose(at * _unit),
    unit: _unit,
    wide: wide,
    shown: true,
  ).forEach(_put);

  /// Seven circles for each of [habits]: the days it was kept up are filled.
  void _tracker(List<Habit> habits, double x, double y, double wide, double high, int part) {
    if (part == 0) {
      _heading('${_mark}title.habit', tr('Habits'), x + 5, y + 8.5, wide - 10, 14);
    }
    final row = math.min(14.0, (high - 26) / habits.length);
    final sign = math.min(13.0, row - 0.6);
    final from = x + 21, step = (wide - 21) / 7;
    for (var weekday = 0; weekday < 7; weekday++) {
      _put(
        _words(
          '${_mark}letter.${part * 7 + weekday}',
          shortWeekday(weekday),
          x: from + step * weekday,
          y: y + 22,
          w: step,
          letters: 8,
          ink: look.main,
          align: TextAlign.center,
        ),
      );
    }
    final all = switch (_pattern['${_mark}kept.*']) {
      final Frame one => one.pose,
      _ => null,
    };
    for (final (index, habit) in habits.indexed) {
      final middle = y + 27 + row * (index + 0.5);
      _headOf(habit, Offset(x + sign / 2 + 0.5, middle), sign);
      final face = plan.habitFace(habit);
      for (final (number, day) in days.indexed) {
        final kept = _keptOn(day, habit);
        if (kept == null) continue;
        final full = face.chosen ?? look.main;
        _put(
          Frame(
            id: '${_mark}kept.${_slotOf(number)}-${habit.id}',
            form: FrameForm.circle,
            pose: Pose(
              Offset(from + step * (number + 0.5), middle) * _unit,
              turn: all?.turn ?? 0,
              scale: all?.scale ?? 1,
            ),
            size: Size.square(math.min(row - 2, step - 4) * _unit),
            line: kept ? full : PlanPage._notFelt,
            filled: kept ? full : null,
            wide: 0.6,
            printed: true,
          ),
        );
      }
    }
  }

  // ------------------------------------------------------------------------ a month ----

  void _setMonth() {
    _head(monthNames[plan.day.month - 1], '${plan.day.year}', 250);
    const from = 97.0;
    var bottom = _high - 10;
    if (sections.contains(PlanSection.note)) {
      const high = 20.0 + 2 * 17;
      _smallNotes(_left, _right, bottom - high, bottom);
      bottom -= high + 8;
    }
    final habits = sections.contains(PlanSection.habit) ? this.habits : const <Habit>[];
    if (habits.isNotEmpty) {
      final row = math.min(13.0, 100 / habits.length);
      final high = 20 + row * habits.length;
      _dots(habits, bottom - high, row);
      bottom -= high + 8;
    }
    for (var weekday = 0; weekday < 7; weekday++) {
      _put(
        _words(
          '${_mark}weekday.$weekday',
          shortWeekday(weekday),
          x: _left + _cell * weekday,
          y: from - 7,
          w: _cell,
          letters: 12,
          ink: look.main,
          align: TextAlign.center,
        ),
      );
    }
    final high = (bottom - from) / _weeks;
    final ruled = _ruleOf('grid');
    Stroke line(Offset from, Offset to) => Stroke(
      nib: ruled?.nib ?? Nib.rule,
      color: ruled?.color ?? const Color(0xFFC9BDAE),
      size: ruled?.size ?? 0.8,
      points: [from * _unit, to * _unit],
    );
    _put(
      Ink.drawn('${_mark}grid.0', [
        for (var row = 0; row <= _weeks; row++)
          line(Offset(_left, from + high * row), Offset(_right, from + high * row)),
        for (var column = 0; column <= 7; column++)
          line(Offset(_left + _cell * column, from), Offset(_left + _cell * column, bottom)),
      ]).marked(printed: true),
    );
    for (final (index, day) in days.indexed) {
      final cell = index + _ahead;
      _dayCell(index, day, _left + _cell * (cell % 7), from + high * (cell ~/ 7), high);
    }
  }

  /// One day of a month: as much of it as goes in its box.
  void _dayCell(int index, DayPlan day, double x, double y, double high) {
    final slot = _slotOf(index);
    _put(
      _words(
        '${_mark}num.$slot',
        '${day.day.day}',
        x: x + 3,
        y: y + 7.5,
        w: 20,
        letters: 12.5,
        font: look.title,
        ink: look.main,
      ),
    );
    if (day.mood != null && sections.contains(PlanSection.mood)) {
      _oneMood(slot, day.mood, Offset(x + _cell - 8, y + 7.5), _monthMood);
    }
    const letters = 10.0, row = letters * 1.02;
    final from = y + 14.5;
    final lines = math.max(1, (y + high - 1 - from) ~/ row);
    final all = [...day.plans, ...day.tasks.values];
    final shown = all.length > lines ? lines - 1 : all.length;
    // One line for each, and those that are longer get what's left.
    final rows = List.filled(shown, 1);
    var left = lines - shown - (all.length > shown ? 1 : 0);
    const wide = _cell - 5;
    for (var at = 0; at < shown; at++) {
      final needs = _wrapped(all[at].text, look.text, wide / letters);
      final more = math.min(left, needs - 1);
      rows[at] += more;
      left -= more;
    }
    var line = 0;
    for (final (at, one) in all.take(shown).indexed) {
      final plan = one.kind == PlanKind.plan;
      final words = _short(
        '$_mark${plan ? 'say' : 'task'}.$slot-$at',
        one.text,
        x: x + 2.5,
        y: from + row * line,
        w: wide,
        h: row * rows[at],
        letters: letters,
        least: 0.84,
        ink: plan ? look.main : const Color(0xFF2B211B),
      );
      _say(
        words.changed(style: words.style.copyWith(strike: one.done)),
        PlanSpot(one.kind, entry: one, begins: one.begins, place: one.place, day: day.day),
      );
      line += rows[at];
    }
    if (all.length > shown) {
      _more(slot, all.length - shown, x + 2.5, from + row * (line + 0.5), wide, letters);
    }
  }

  /// A dot for each day of the month behind every one of [habits]: a large one when it was kept
  /// up.
  void _dots(List<Habit> habits, double y, double row) {
    _heading('${_mark}title.habit', tr('Habits'), _left + 5, y + 8.5, 150, 14);
    const from = _left + 18, step = (_right - from) / 31;
    final title = _made['${_mark}title.habit']! as Boxed;
    final free = (title.pose.at.dx + title.size.width / 2) / _unit + 12;
    for (var number = 5; number <= 30; number += 5) {
      final middle = from + step * (number - 0.5);
      if (middle < free || number > days.length) continue;
      _put(
        _words(
          '${_mark}scale.$number',
          '$number',
          x: middle - 10,
          y: y + 13.5,
          w: 20,
          letters: 9,
          ink: look.main,
          align: TextAlign.center,
        ),
      );
    }
    final all = switch (_pattern['${_mark}dots.*']) {
      final Ink one => one.pose,
      _ => null,
    };
    for (final (index, habit) in habits.indexed) {
      final middle = y + 20 + row * (index + 0.5);
      final sign = math.min(12.0, row - 0.6);
      _headOf(habit, Offset(_left + sign / 2 + 0.5, middle), sign);
      final face = plan.habitFace(habit);
      final large = math.min(6.4, row * 0.66);
      _put(
        Ink(
          id: '${_mark}dots.${habit.id}',
          strokes: [
            for (final (number, day) in days.indexed)
              if (_keptOn(day, habit) case final kept?)
                Stroke(
                  nib: Nib.rule,
                  color: kept ? face.chosen ?? look.main : PlanPage._notFelt,
                  size: (kept ? large : 2) * _unit / Nib.rule.size,
                  points: [Offset(step * (number - 15), 0) * _unit],
                ),
          ],
          pose: Pose(
            Offset(from + step * 15.5, middle) * _unit,
            turn: all?.turn ?? 0,
            scale: all?.scale ?? 1,
          ),
          size: Size(step * 31, row * 0.9) * _unit,
          printed: true,
        ),
      );
    }
  }

  // -------------------------------------------------------------------- short texts ----

  /// How many rows [text] takes when one has room for so many letters, as wide as they're high,
  /// and words aren't broken.
  static int _wrapped(String text, String font, double room) {
    var rows = 0;
    final space = PlanPage._wide(' ', font);
    for (final line in text.split('\n')) {
      rows++;
      var at = 0.0;
      for (final word in line.split(' ')) {
        final wide = PlanPage._wide(word, font);
        if (at > 0 && at + space + wide > room) {
          rows++;
          at = 0;
        } else if (at > 0) {
          at += space;
        }
        at += wide;
        while (at > room) {
          rows++;
          at -= room;
        }
      }
    }
    return rows;
  }

  /// [text] in a box from [x] and [y] on: in [letters] or somewhat smaller, and only how it begins
  /// when that isn't enough.
  Words _short(
    String id,
    String text, {
    required double x,
    required double y,
    required double w,
    required double h,
    required double letters,
    double least = 0.68,
    Color ink = const Color(0xFF2B211B),
  }) {
    final words = _words(id, '', x: x, y: y + h / 2, w: w, letters: letters, ink: ink);
    final font = words.style.font;
    final own = words.style.size / PlanPage._factor(font) / _unit;
    final room = w / words.pose.scale, high = h / words.pose.scale;
    var (scale, most) = (1.0, 1);
    while (true) {
      // A single row has more room than it needs.
      most = math.max(1, (high + 0.1) ~/ (own * scale * 1.02));
      if (_wrapped(text, font, room / (own * scale)) <= most || scale - 0.08 < least) break;
      scale -= 0.08;
    }
    final shown = PlanPage._begin(text, font, room / (own * scale), most, _wrapped);
    final rows = _wrapped(shown, font, room / (own * scale));
    final style = words.style.copyWith(
      size: PlanPage._round(words.style.size * scale),
      rows: rows > 1 || most > 1 ? 1.02 : 1.2,
    );
    final size = Size(words.size.width, style.size * style.rows * rows);
    // Where there's room for more rows than it takes, it begins at the top.
    final down = most > 1 ? size.height * words.pose.scale / 2 : h / 2 * _unit;
    return words.changed(
      text: shown,
      style: style,
      size: size,
      pose: Pose(
        Offset(words.pose.at.dx, y * _unit + down),
        turn: words.pose.turn,
        scale: words.pose.scale,
      ),
    );
  }

  /// [own] is how someone wants what's written there: as much of it as goes in the box they gave
  /// it.
  Words _shortened(Words own, Words fresh) {
    final text = spots[fresh.id]?.entry?.text ?? fresh.text;
    final Words(:style, :size) = own;
    final letter = style.size / PlanPage._factor(style.font) + style.spacing * style.size;
    final rows = math.max(1, (size.height / (style.size * style.rows)).round());
    final shown = own.flow == Flow.all
        ? fresh.text
        : PlanPage._begin(
            text,
            style.font,
            size.width / letter,
            math.max(rows, _wrapped(fresh.text, style.font, size.width / letter)),
            _wrapped,
          );
    final now = PlanPage._retold(own, shown);
    return style.strike == fresh.style.strike
        ? now
        : now.changed(style: now.style.copyWith(strike: fresh.style.strike));
  }

  /// The lines of a month as many as there are now, drawn as in [own].
  static Ink _ruled(Ink own, Ink fresh) {
    final like = own.strokes.first;
    return own.keeping([
      for (final one in fresh.strokes)
        Stroke(nib: like.nib, color: like.color, size: like.size, points: one.points),
    ], size: fresh.size);
  }
}
