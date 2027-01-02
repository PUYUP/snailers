part of 'plan_page.dart';

/// A page with a whole year: a box for each month to write what's wanted in it, and how the
/// planners that are gathered went in it.
extension Yearly on PlanPage {
  static const _left = PlanPage._left, _right = PlanPage._right;
  static const _across = 3, _gap = 9.0;

  void _setYear() {
    _head('${plan.day.year}', '', 120);
    _legend('');
    var bottom = _high - 10;
    if (sections.contains(PlanSection.note)) {
      // The months need the room.
      const high = 20.0 + 17;
      _smallNotes(_left, _right, bottom - high, bottom);
      bottom -= high + 7;
    }
    final habits = _habitRows;
    if (habits.isNotEmpty) {
      final row = math.min(12.0, (habits.length > Habit.most ? 112 : 88) / habits.length);
      final high = 27 + row * habits.length;
      _shares(habits, bottom - high, row);
      bottom -= high + 7;
    }
    const wide = (_right - _left - _gap * (_across - 1)) / _across;
    const rows = 12 ~/ _across;
    final highs = Wide._sharedOut(List.filled(rows, (bottom - Wide._top + 7) / rows), [
      for (var row = 0; row < rows; row++)
        [
          for (var index = row * _across; index < (row + 1) * _across; index++)
            _needed(index, wide, whole: true, sign: _dayOf, alone: true) +
                (_sumsOf(index).isEmpty ? 25 : 35),
        ].reduce(math.max),
    ]);
    var y = Wide._top;
    for (final (index, month) in days.indexed) {
      final high = highs[index ~/ _across];
      _monthBox(index, month, _left + index % _across * (wide + _gap), y, wide, high - 7);
      if (index % _across == _across - 1) y += high;
    }
  }

  void _monthBox(int index, DayPlan month, double x, double y, double wide, double high) {
    final slot = _slotOf(index);
    final moods = <(GatheredPlanner?, DayMood?, Face?)>[
      if (sections.contains(PlanSection.mood)) ...[
        for (final one in gathered)
          if (one.months[index].mood case final mood?) (one, mood, one.moodFace(mood)),
      ],
    ];
    if (sections.contains(PlanSection.mood) && (month.mood != null || moods.isEmpty)) {
      moods.insert(0, (null, month.mood, null));
    }
    if (moods.length > 5) moods.length = 5;
    final taken = Gathering._moodsWide(moods.length, _yearMood, 44);
    _label(
      '${_mark}when.$slot',
      monthNames[month.day.month - 1],
      x + 4,
      y + 8,
      wide - 9 - taken,
      13,
    );
    _feelings(slot, moods, Offset(x + wide - 7, y + 8), _yearMood, 44);
    var room = high - 18;
    final sums = _sumsOf(index);
    if (sums.isNotEmpty) {
      room -= 10;
      _planned(index, sums, x, y + high - 4.5, wide);
    }
    _rows(slot, month, const [], (x, y + 18, wide, room), whole: true, least: 2, sign: _dayOf);
  }

  /// Which day it's on: there's no room for the hour.
  static (String, String) _dayOf(PlanEntry one) =>
      ('${'${one.day.day}'.padLeft(2, '0')}_${PlanPage.slotOf(one.begins ?? 0)}', '${one.day.day}');

  /// The planners with something planned in the month at [index], the fullest first.
  List<GatheredPlanner> _sumsOf(int index) => [
    if (sections.contains(PlanSection.plan) || sections.contains(PlanSection.task))
      for (final one in gathered)
        if (one.months[index].planned > 0) one,
  ]..sort((a, b) => b.months[index].planned - a.months[index].planned);

  /// How much there was to do in a month in each of [sums], beside each other: as many as there's
  /// room for, the fullest first.
  void _planned(int index, List<GatheredPlanner> sums, double x, double y, double wide) {
    const letters = 9.5, gap = 6.0;
    final month = days[index].day;
    var at = x;
    for (final one in sums) {
      final text = '${one.name} ${one.months[index].planned}';
      final needs = PlanPage._wide(text, look.text) * letters * 1.1 + 2;
      final left = x + wide - at;
      if (at > x && needs > left) break;
      _putFrom(
        _words(
          '$_mark${_got}sum.${_slotOf(index)}-${one.key}',
          text,
          x: at,
          y: y,
          w: math.min(needs, left),
          letters: letters,
          ink: _colorOf(one),
        ),
        one,
        month,
      );
      at += needs + gap;
    }
  }

  /// For each of [habits] a dot a month: the larger, the more often it was kept up. And how often
  /// in all of the year.
  void _shares(List<HabitRow> habits, double y, double row) {
    _habitTitle(_left, y, 150);
    const from = _left + 18, step = (_right - Wide._tallied - from) / 12;
    for (var month = 0; month < 12; month++) {
      _put(
        _words(
          '${_mark}letter.$month',
          shortMonth(month + 1),
          x: from + step * month,
          y: y + 22,
          w: step,
          letters: 8,
          ink: _main,
          align: TextAlign.center,
        ),
      );
    }
    final large = math.min(10.0, row - 1.6);
    for (final (index, one) in habits.indexed) {
      final (:habit, from: its) = one;
      if (its == null) continue;
      final middle = y + 27 + row * (index + 0.5);
      _dotted(one, middle, row, step, [
        for (final month in its.months)
          switch (month.habits[habit.id]) {
            null => null,
            (0, _) => 0,
            (final kept, final wanted) => math.max(2.6, large * kept / wanted),
          },
      ]);
      final (kept, wanted) = its.countOf(habit);
      _tally(one, kept, wanted, middle, row);
    }
  }
}
