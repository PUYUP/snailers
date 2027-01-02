part of 'plan_page.dart';

/// How wide the circle of a mood is where there are more days than one.
const _weekMood = 15.5, _monthMood = 11.5, _yearMood = 13.0;

/// Pages with a week or a month on them. What's in a day is named after its place on the page
/// (`plan.say.d3-0900` on a Thursday, `plan.say.c10-0` in the fourth box of the second row, and
/// `plan.task.m02-0` in March of a year): so it's there again on the next one.
extension Wide on PlanPage {
  static const _left = PlanPage._left, _right = PlanPage._right;
  static const _top = 86.0, _gap = 14.0, _cell = 310 / 7;

  /// How the names of what's on the day at [index] begin.
  String _slotOf(int index) => switch (look.each) {
    PlanEach.week => 'd$index',
    PlanEach.year => 'm${'$index'.padLeft(2, '0')}',
    _ => 'c${'${index + _ahead}'.padLeft(2, '0')}',
  };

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
    _legend(weekOfYear(plan.day));
    final habits = _habitRows;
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
    double needed(int index) => _needed(index, wide, whole: _isWhole, sign: _hourOf) + 26;
    final highs = [
      ..._sharedOut(List.filled(4, high), [for (var index = 0; index < 4; index++) needed(index)]),
      ..._sharedOut(
        [high, high, last ? high : high * 2],
        [for (var index = 4; index < 7; index++) needed(index)],
      ),
    ];
    final down = [0.0, 0.0];
    for (final (index, day) in days.indexed) {
      final side = index ~/ 4;
      _dayBox(index, day, side == 0 ? _left : right, _top + down[side], wide, highs[index] - 7);
      down[side] += highs[index];
    }
    final y = _top + 3 * high;
    if (few && habits.isNotEmpty) {
      _tracker(habits, right, y, wide, high - 7, 0);
    } else if (notes) {
      _smallNotes(right, _right, y, bottom);
    }
  }

  /// How high the rows are of what's planned on the day at [index], and one to write on.
  double _needed(
    int index,
    double wide, {
    required bool whole,
    required (String, String) Function(PlanEntry one) sign,
    bool alone = false,
  }) {
    const row = 17.0;
    if (index >= days.length) return 0;
    final others = alone ? const <(GatheredPlanner, DayPlan)>[] : _others(index);
    return _rowsIn(
      _slotOf(index),
      days[index],
      others,
      wide,
      whole: whole,
      sign: sign,
    ).fold(row, (sum, one) => sum + _highOf(_settingOf(one.said, row), row));
  }

  /// [highs] of boxes below each other. Where more is planned than goes in one of them, by what
  /// each [needs], it gets what the others can do without.
  static List<double> _sharedOut(List<double> highs, List<double> needs) {
    final wants = [for (final (at, high) in highs.indexed) math.max(0.0, needs[at] - high)];
    final spares = [
      for (final (at, high) in highs.indexed)
        math.max(0.0, high - math.max(needs[at], high * 0.72)),
    ];
    final (want, spare) = (wants.fold(0.0, (a, b) => a + b), spares.fold(0.0, (a, b) => a + b));
    final moved = math.min(want, spare);
    if (moved < 1) return highs;
    return [
      for (final (at, high) in highs.indexed)
        high + wants[at] / want * moved - spares[at] / spare * moved,
    ];
  }

  List<(GatheredPlanner, DayPlan)> _others(int index) => [
    for (final one in gathered)
      if (index < one.days.length) (one, one.days[index]),
  ];

  /// Whether everything in this week begins on the hour.
  bool get _isWhole => [
    ...days,
    for (final one in gathered) ...one.days,
  ].every((day) => day.plans.every((one) => (one.begins ?? 0) % 60 == 0));

  (String, String) _hourOf(PlanEntry one) => (
    PlanPage.slotOf(one.begins ?? 0),
    _isWhole ? '${(one.begins ?? 0) ~/ 60}'.padLeft(2, '0') : clockTime(one.begins ?? 0),
  );

  void _smallNotes(double left, double right, double top, double bottom) {
    _heading(PlanSection.note, left + 5, top + 8.5, right - left - 10, 14);
    _lined(left, right, top + 20, bottom, 17);
  }

  /// One day of a week: what has an hour, what's to be done, and lines to write on.
  void _dayBox(int index, DayPlan day, double x, double y, double wide, double high) {
    final slot = _slotOf(index);
    final others = _others(index);
    final name = '${weekdayNames[day.day.weekday - 1]} ${day.day.day}';
    final moods = _moodsOf(day, others);
    final taken = Gathering._moodsWide(moods.length, _weekMood, 66);
    _label('${_mark}when.$slot', name, x + 5, y + 8.5, wide - 18.5 - taken, 14);
    _feelings(slot, moods, Offset(x + wide - 8, y + 8.5), _weekMood, 66);
    _rows(slot, day, others, (x, y + 19, wide, high - 19), whole: _isWhole, sign: _hourOf);
  }

  /// What's planned on [day], and on it in [others], each to have a row that's [wide]: those with
  /// an hour first, and what's written here before what's gathered, for where there's no room for
  /// all. [sign] is what's in front of something with an hour, and how its row is called.
  List<_Row> _rowsIn(
    String slot,
    DayPlan day,
    List<(GatheredPlanner, DayPlan)> others,
    double wide, {
    required bool whole,
    required (String, String) Function(PlanEntry one) sign,
  }) {
    final seen = <String, int>{};
    _Row row(PlanEntry one, GatheredPlanner? its, [int? at]) {
      final isPlan = one.kind == PlanKind.plan;
      final (place, text) = isPlan ? sign(one) : ('$at', '');
      var own = its == null ? '$slot-$place' : '$slot-${its.key}-$place';
      if (isPlan) {
        final times = seen[own] = (seen[own] ?? 0) + 1;
        if (times > 1) own = '${own}_$times';
      }
      final rings = its == null && one.remind != null;
      return (
        own: own,
        hour: text,
        place: at,
        entry: one,
        its: its,
        said: _saidOf(
          '$_mark${its == null ? '' : _got}${isPlan ? 'say' : 'task'}.$own',
          one,
          isPlan
              ? (row) => wide - _hourWide(row, whole: whole) - 3 - (rings ? 13 : 0)
              : (row) => wide - _boxWide(row) - 5,
        ),
      );
    }

    return [
      for (final one in day.plans) row(one, null),
      for (final MapEntry(:key, :value) in day.tasks.entries) row(value, null, key),
      for (final (one, from) in <(PlanEntry, GatheredPlanner?)>[
        if (sections.contains(PlanSection.plan))
          for (final (from, its) in others)
            for (final one in its.plans) (one, from),
      ]..sort(_byHour))
        row(one, from),
      if (sections.contains(PlanSection.task))
        for (final (from, its) in others)
          for (final MapEntry(:key, :value) in its.tasks.entries) row(value, from, key),
    ];
  }

  static double _hourWide(double row, {required bool whole}) =>
      (whole ? 23.0 : 40.0) * math.max(0.6, PlanPage._lettersIn(row) / 18);
  static double _boxWide(double row) => math.min(15, row * 0.72);

  /// What's planned on [day], and on it in [others], in a box of its own: as many lines for each as
  /// it takes, and then those to write on.
  void _rows(
    String slot,
    DayPlan day,
    List<(GatheredPlanner, DayPlan)> others,
    (double x, double y, double wide, double high) box, {
    required bool whole,
    required (String, String) Function(PlanEntry one) sign,
    int least = 3,
  }) {
    final (x, from, wide, room) = box;
    final writes = sections.contains(PlanSection.task);
    final all = _rowsIn(slot, day, others, wide, whole: whole, sign: sign);
    final most = math.max(least, room ~/ 11);
    final hidden = all.length > most ? all.length - most + 1 : 0;
    final shown = all.take(all.length - hidden);
    final rows = [
      ...shown.where((one) => one.entry.kind == PlanKind.plan),
      ...shown.where((one) => one.entry.kind != PlanKind.plan),
    ];
    if (others.isNotEmpty) {
      final plans = rows.where((one) => one.entry.kind == PlanKind.plan).toList()
        ..sort((a, b) => _byHour((a.entry, a.its), (b.entry, b.its)));
      rows.setRange(0, plans.length, plans);
    }
    // Always one to write in, as long as there's room.
    final count = math.min(most, math.max(math.max(least, room ~/ 19), all.length + 1));
    final free = _saidOf('', null, (_) => wide);
    final (row: high, bare: _, :sets) = _shared(
      [for (final one in rows) one.said, if (count > rows.length) free],
      room,
      most: math.min(21, room / count),
      well: 13,
      least: 13,
      bends: 1,
    );
    final letters = PlanPage._lettersIn(high);
    var y = from;
    for (final (index, (:own, :hour, :place, :entry, :its, :said)) in rows.indexed) {
      final set = sets[index];
      final got = its == null ? '' : _got;
      final isPlan = entry.kind == PlanKind.plan;
      final bottom = y + _highOf(set, high);
      _rule('$got${isPlan ? 'rule' : 'line'}', own, x, x + wide, bottom);
      final double left;
      if (isPlan) {
        final hourly = _hourWide(high, whole: whole);
        left = hourly + 3;
        _put(
          _words(
            '$_mark${got}hour.$own',
            hour,
            x: x,
            y: y + high / 2,
            w: hourly,
            letters: letters,
            ink: _colorOf(its),
          ),
        );
      } else {
        final side = _boxWide(high);
        left = side + 5;
        final at = Offset(x + side / 2 + 0.5, y + high / 2);
        _box(own, at, side, said.id, entry, wide: 0.6, its: its);
      }
      final words = set.lines > 1
          ? _onRows(
              said,
              set,
              x: x + left,
              y: y,
              row: high,
              least: 0.85,
              cut: true,
              ink: _inkOf(its),
              solid: its != null,
            )
          : _short(
              said.id,
              said.text,
              x: x + left,
              y: y + 0.5,
              w: said.room(high),
              h: high - 1,
              letters: letters,
              ink: _inkOf(its),
              hand: said.hand,
              solid: its != null,
            );
      if (its == null) {
        _say(
          words,
          PlanSpot(
            entry.kind,
            entry: entry,
            begins: isPlan ? entry.begins ?? 0 : null,
            place: place,
            day: entry.day,
          ),
          high,
          _laidAs(said, set, high),
        );
      } else {
        _put(words);
        for (final role in isPlan ? const ['rule', 'hour', 'say'] : _taskRoles) {
          origins['$_mark$got$role.$own'] = Gathering._from(its, entry.day, entry: entry);
        }
      }
      if (isPlan && its == null && entry.remind != null) {
        _put(
          _icon(
            '${_mark}bell.$own',
            'bell',
            at: Offset(x + wide - 5.5, y + high / 2),
            side: math.min(11, high * 0.7),
            color: _main,
          ),
        );
      }
      y = bottom;
    }
    if (hidden > 0) return _more(slot, hidden, x, y + high / 2, wide, letters);
    // What's left is to write on.
    final left = math.min(count - rows.length, ((from + room - y) / high + 0.01).floor());
    if (writes) {
      final after = day.tasks.keys.fold(-1, math.max) + 1;
      final side = _boxWide(high);
      for (final place in [
        for (var place = after; place < after + left; place++)
          if (_lineAt(PlanKind.task, '$slot-$place') != false) place,
      ]) {
        final own = '$slot-$place';
        final said = _saidOf('${_mark}task.$own', null, (row) => wide - _boxWide(row) - 5);
        _rule('line', own, x, x + wide, y + high);
        _box(own, Offset(x + side / 2 + 0.5, y + high / 2), side, said.id, null, wide: 0.6);
        _say(
          _short(
            said.id,
            '',
            x: x + side + 5,
            y: y + 0.5,
            w: said.room(high),
            h: high - 1,
            letters: letters,
            ink: _ink,
          ),
          PlanSpot(PlanKind.task, place: place, day: day.day),
          high,
          _laidAs(said, (size: 0, apart: 0, lines: 1), high),
        );
        y += high;
      }
      return;
    }
    for (var free = 0; free < left; free++) {
      _rule('rule', '$slot-free$free', x, x + wide, y += high);
    }
  }

  static const _taskRoles = ['line', 'box', 'tick', 'task'];

  /// By the clock; what was there first stays in front of what's at the same time.
  static int _byHour((PlanEntry, GatheredPlanner?) a, (PlanEntry, GatheredPlanner?) b) {
    final (one, other) = (a.$1, b.$1);
    if (one.day != other.day) return one.day.compareTo(other.day);
    final apart = (one.begins ?? 0) - (other.begins ?? 0);
    if (apart != 0) return apart;
    if ((a.$2 == null) != (b.$2 == null)) return a.$2 == null ? -1 : 1;
    return one.id.compareTo(other.id);
  }

  void _more(String slot, int hidden, double x, double y, double wide, double letters) => _put(
    _words(
      '${_mark}more.$slot',
      '+$hidden',
      x: x,
      y: y,
      w: wide,
      letters: letters,
      ink: _main,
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
          line: _pale,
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
      main: _main,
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
  void _headOf(HabitRow row, Offset at, double wide) {
    final (:habit, :from) = row;
    for (final one in PlanPage.facedThings(
      habit.id,
      from?.habitFace(habit) ?? plan.habitFace(habit),
      felt: null,
      main: _colorOf(from),
      pose: Pose(at * _unit),
      unit: _unit,
      wide: wide,
      shown: true,
    )) {
      from == null
          ? _put(one)
          : _putFrom(
              one.marked(
                id: '$_mark$_got${roleOf(one.id)}.${from.key}-${habit.id}',
                group: () => '$_mark${_got}daily.${from.key}-${habit.id}',
              ),
              from,
              plan.day,
              habit: habit,
            );
    }
  }

  /// Seven circles for each of [habits]: the days it was kept up are filled.
  void _tracker(List<HabitRow> habits, double x, double y, double wide, double high, int part) {
    if (part == 0) _habitTitle(x, y, wide - 10);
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
          ink: _main,
          align: TextAlign.center,
        ),
      );
    }
    final all = switch (_pattern['${_mark}kept.*']) {
      final Frame one => one.pose,
      _ => null,
    };
    for (final (index, one) in habits.indexed) {
      final (:habit, from: its) = one;
      final middle = y + 27 + row * (index + 0.5);
      _headOf(one, Offset(x + sign / 2 + 0.5, middle), sign);
      final face = its?.habitFace(habit) ?? plan.habitFace(habit);
      for (final (number, day) in (its?.days ?? days).indexed) {
        final kept = _keptOn(day, habit);
        if (kept == null) continue;
        final full = face.chosen ?? _colorOf(its);
        final slot = _slotOf(number);
        final circle = Frame(
          id: its == null
              ? '${_mark}kept.$slot-${habit.id}'
              : '$_mark${_got}kept.$slot-${its.key}-${habit.id}',
          form: FrameForm.circle,
          pose: Pose(
            Offset(from + step * (number + 0.5), middle) * _unit,
            turn: all?.turn ?? 0,
            scale: all?.scale ?? 1,
          ),
          size: Size.square(math.min(row - 2, step - 4) * _unit),
          line: kept ? full : _pale,
          filled: kept ? full : null,
          wide: 0.6,
          printed: true,
        );
        its == null ? _put(circle) : _putFrom(circle, its, day.day, habit: habit);
      }
    }
  }

  // ------------------------------------------------------------------------ a month ----

  void _setMonth() {
    _head(monthNames[plan.day.month - 1], '${plan.day.year}', 250);
    _legend('${plan.day.year}');
    const from = 97.0;
    var bottom = _high - 10;
    if (sections.contains(PlanSection.note)) {
      const high = 20.0 + 2 * 17;
      _smallNotes(_left, _right, bottom - high, bottom);
      bottom -= high + 8;
    }
    final habits = _habitRows;
    if (habits.isNotEmpty) {
      final row = math.min(13.0, (habits.length > Habit.most ? 120 : 100) / habits.length);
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
          ink: _main,
          align: TextAlign.center,
        ),
      );
    }
    final high = (bottom - from) / _weeks;
    final ruled = _ruleOf('grid');
    Stroke line(Offset from, Offset to) => Stroke(
      nib: ruled?.nib ?? Nib.rule,
      color: ruled?.color ?? _line,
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
    final others = [for (final one in gathered) (one, one.days[index])];
    _put(
      _words(
        '${_mark}num.$slot',
        '${day.day.day}',
        x: x + 3,
        y: y + 7.5,
        w: 20,
        letters: 12.5,
        font: look.title,
        ink: _main,
      ),
    );
    final moods = _moodsOf(day, others);
    if (moods.any((one) => one.$2 != null)) {
      _feelings(slot, moods, Offset(x + _cell - 8, y + 7.5), _monthMood, 26);
    }
    const letters = 10.0, row = letters * 1.02;
    final from = y + 14.5;
    final lines = math.max(1, (y + high - 1 - from) ~/ row);
    final all = <(PlanEntry, GatheredPlanner?)>[
      for (final one in [...day.plans, ...day.tasks.values]) (one, null),
      // What's written here comes first.
      if (sections.contains(PlanSection.plan))
        ...[
          for (final (from, its) in others)
            for (final one in its.plans) (one, from),
        ]..sort(_byHour),
      if (sections.contains(PlanSection.task))
        for (final (from, its) in others)
          for (final one in its.tasks.values) (one, from),
    ];
    final shown = all.length > lines ? lines - 1 : all.length;
    // One line for each, and those that are longer get what's left.
    final rows = List.filled(shown, 1);
    var left = lines - shown - (all.length > shown ? 1 : 0);
    const wide = _cell - 5;
    for (var at = 0; at < shown; at++) {
      final needs = _wrapped(all[at].$1.text, look.text, wide / letters);
      final more = math.min(left, needs - 1);
      rows[at] += more;
      left -= more;
    }
    var line = 0;
    for (final (at, (one, its)) in all.take(shown).indexed) {
      final plan = one.kind == PlanKind.plan;
      final words = _short(
        '$_mark${its == null ? '' : _got}${plan ? 'say' : 'task'}.$slot-$at',
        one.text,
        x: x + 2.5,
        y: from + row * line,
        w: wide,
        h: row * rows[at],
        letters: letters,
        least: 0.84,
        ink: plan ? _colorOf(its) : _inkOf(its),
        // There's only room for what was read in it.
        hand: one.isUnread ? one.hand : null,
        solid: its != null,
      );
      final said = words.changed(style: words.style.copyWith(strike: one.done));
      its == null
          ? _say(
              said,
              PlanSpot(one.kind, entry: one, begins: one.begins, place: one.place, day: day.day),
              0,
            )
          : _putFrom(said, its, day.day, entry: one);
      line += rows[at];
    }
    if (all.length > shown) {
      _more(slot, all.length - shown, x + 2.5, from + row * (line + 0.5), wide, letters);
    }
  }

  /// What's beside the dots or circles of a habit: on how many days it was kept up.
  static const _tallied = 27.0;

  /// A dot for each day of the month behind every one of [habits]: a large one when it was kept
  /// up. And how many of them there are.
  void _dots(List<HabitRow> habits, double y, double row) {
    _habitTitle(_left, y, 150);
    const from = _left + 18, step = (_right - _tallied - from) / 31;
    final title = _made['${_mark}title.habit']! as Boxed;
    final more = _made['$_mark${_got}more.habit'] as Boxed?;
    final free = ((more ?? title).pose.at.dx + (more ?? title).size.width / 2) / _unit + 12;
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
          ink: _main,
          align: TextAlign.center,
        ),
      );
    }
    for (final (index, one) in habits.indexed) {
      final (:habit, from: its) = one;
      final middle = y + 20 + row * (index + 0.5);
      final large = math.min(6.4, row * 0.66);
      _dotted(one, middle, row, step, [
        for (final day in its?.days ?? days)
          switch (_keptOn(day, habit)) {
            null => null,
            final kept => kept ? large : 0,
          },
      ]);
      final (kept, wanted) = its?.countOf(habit) ?? _countOf(habit);
      _tally(one, kept, wanted, middle, row);
    }
  }

  /// A row for a habit: a dot of each of [sizes], [step] apart; a small pale one for 0, and none
  /// for null.
  void _dotted(HabitRow one, double middle, double row, double step, List<double?> sizes) {
    final (:habit, from: its) = one;
    final sign = math.min(12.0, row - 0.6);
    _headOf(one, Offset(_left + sign / 2 + 0.5, middle), sign);
    final full = (its?.habitFace(habit) ?? plan.habitFace(habit)).chosen ?? _colorOf(its);
    final all = switch (_pattern['${_mark}dots.*']) {
      final Ink one => one.pose,
      _ => null,
    };
    // As wide as the longest month, whatever this one is.
    final places = math.max(look.each == PlanEach.month ? 31 : 0, sizes.length);
    final ink = Ink(
      id: its == null ? '${_mark}dots.${habit.id}' : '$_mark${_got}dots.${its.key}-${habit.id}',
      strokes: [
        for (final (number, size) in sizes.indexed)
          if (size != null)
            Stroke(
              nib: Nib.rule,
              color: size > 0 ? full : _pale,
              size: (size > 0 ? size : 2) * _unit / Nib.rule.size,
              points: [Offset(step * (number - (places - 1) / 2), 0) * _unit],
            ),
      ],
      pose: Pose(
        Offset(_left + 18 + step * places / 2, middle) * _unit,
        turn: all?.turn ?? 0,
        scale: all?.scale ?? 1,
      ),
      size: Size(step * places, row * 0.9) * _unit,
      printed: true,
    );
    its == null ? _put(ink) : _putFrom(ink, its, plan.day, habit: habit);
  }

  /// "18/31" at the end of the row of a habit.
  void _tally(HabitRow one, int kept, int wanted, double middle, double row) {
    final (:habit, from: its) = one;
    final words = _words(
      its == null ? '${_mark}tally.${habit.id}' : '$_mark${_got}tally.${its.key}-${habit.id}',
      '$kept/$wanted',
      x: _right - _tallied + 2,
      y: middle,
      w: _tallied - 2,
      letters: math.min(10.5, row * 0.95),
      ink: _colorOf(its),
      align: TextAlign.right,
    );
    its == null ? _put(words) : _putFrom(words, its, plan.day, habit: habit);
  }

  (int, int) _countOf(Habit habit) {
    final all = [for (final day in days) ?_keptOn(day, habit)];
    return (all.where((kept) => kept).length, all.length);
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
    Color? ink,
    Hand? hand,
    bool solid = false,
  }) {
    if (hand != null) {
      final words = _words(
        id,
        text,
        x: x,
        y: y + h / 2,
        w: w,
        letters: letters,
        ink: ink,
        hand: hand,
        row: h + 1,
      );
      // What's from another planner is in its colour, whatever pen it was.
      return solid ? words.changed(style: words.style.copyWith(solid: true)) : words;
    }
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
    if (own.hand != null || fresh.hand != null) {
      final now = PlanPage._handed(own, fresh);
      return now.changed(style: now.style.copyWith(strike: fresh.style.strike));
    }
    final text = (spots[fresh.id]?.entry ?? origins[fresh.id]?.entry)?.text ?? fresh.text;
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

/// Something that has a row of its own in the box of a day or a month: [own] is the end of its
/// names, and [its] the planner it's gathered from.
typedef _Row = ({
  String own,
  String hour,
  int? place,
  PlanEntry entry,
  GatheredPlanner? its,
  _Said said,
});
