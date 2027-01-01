part of 'plan_page.dart';

/// A habit on a page with more days than one, and the planner it's gathered from, if it is.
typedef HabitRow = ({Habit habit, GatheredPlanner? from});

/// Words that are in another planner.
bool _isSaid(String id) => isGathered(id) && const {'gotsay', 'gottask'}.contains(roleOf(id));

/// What of other planners is on a page. It looks like what's written there, in the colour of the
/// planner it's from, and is never written itself: a tap leads to where it is.
extension Gathering on PlanPage {
  static const _left = PlanPage._left, _right = PlanPage._right;

  /// As many as can be read, with those of the planner itself.
  static const _mostHabits = 16;

  static Origin _from(GatheredPlanner from, DateTime day, {PlanEntry? entry, Habit? habit}) =>
      (planner: from.planner, day: day, entry: entry, habit: habit);

  void _putFrom(Thing thing, GatheredPlanner from, DateTime day, {PlanEntry? entry, Habit? habit}) {
    _put(thing);
    origins[thing.id] = _from(from, day, entry: entry, habit: habit);
  }

  // ----------------------------------------------------------------- which planners ----

  /// The names of those there's something of on this page, each in its colour and with the mood
  /// there was most often. They're beside the date, which says [date].
  void _legend(String date) {
    final all = [
      for (final one in gathered)
        if (!one.isEmpty) one,
    ];
    if (all.isEmpty) return;
    const y = 55.5, side = 12.5, gap = 8.0, letters = 12.0, others = 20.0;
    final from = _left + (date.isEmpty ? 0 : PlanPage._wide(date, look.title) * 20 + 14);
    var room = _right - from;
    final shown = <(GatheredPlanner, double)>[];
    for (final one in all) {
      final wide = math.min(80.0, PlanPage._wide(one.name, look.text) * letters * 1.08 + 2);
      final needs = side + 3 + wide + (shown.isEmpty ? 0 : gap);
      final last = shown.length == all.length - 1;
      if (shown.isNotEmpty && needs > room - (last ? 0 : others)) break;
      room -= needs;
      shown.add((one, wide));
    }
    final hidden = all.length - shown.length;
    var x = _right - (_right - from - room) - (hidden > 0 ? others : 0);
    for (final (one, wide) in shown) {
      final at = Offset(x + side / 2, y);
      if (one.mood case final mood? when sections.contains(PlanSection.mood)) {
        _feeling('sum-${one.key}', one, mood, one.moodFace(mood), at, side, plan.day);
      } else {
        _putFrom(
          Frame(
            id: '$_mark${_got}spot.${one.key}',
            form: FrameForm.circle,
            pose: Pose(at * _unit),
            size: Size.square(6 * _unit),
            filled: one.color,
            printed: true,
          ),
          one,
          plan.day,
        );
      }
      _putFrom(
        _words(
          '$_mark${_got}name.${one.key}',
          one.name,
          x: x + side + 3,
          y: y,
          w: wide,
          letters: letters,
          ink: one.color,
        ),
        one,
        plan.day,
      );
      x += side + 3 + wide + gap;
    }
    if (hidden > 0) {
      _put(
        _words(
          '$_mark${_got}more.names',
          '+$hidden',
          x: _right - others + 2,
          y: y,
          w: others - 2,
          letters: letters,
          ink: look.main,
          align: TextAlign.right,
        ),
      );
    }
  }

  // -------------------------------------------------------------------------- moods ----

  /// How a day went: here, if anybody said so, and in each of the [others] that says something.
  /// Each stays what it is. Nothing to say yet is an empty one.
  List<(GatheredPlanner?, DayMood?, Face?)> _moodsOf(
    DayPlan day,
    List<(GatheredPlanner, DayPlan)> others,
  ) {
    if (!sections.contains(PlanSection.mood)) return const [];
    final all = [
      for (final (from, its) in others)
        if (its.mood case final mood?) (from, mood, its.faces[mood.name] ?? from.moodFace(mood)),
    ];
    return [if (day.mood != null || all.isEmpty) (null, day.mood, null), ...all.take(5)];
  }

  /// How far apart [count] of them are, each [wide], with so much [room] for all.
  static double _apart(int count, double wide, double room) =>
      count < 2 ? 0 : math.min(wide + 1, (room - wide) / (count - 1));

  static double _moodsWide(int count, double wide, double room) =>
      count == 0 ? 0 : wide + _apart(count, wide, room) * (count - 1);

  /// [all] beside each other, the last one at [at].
  void _feelings(
    String slot,
    List<(GatheredPlanner?, DayMood?, Face?)> all,
    Offset at,
    double wide,
    double room,
  ) {
    final apart = _apart(all.length, wide, room);
    for (final (index, (from, mood, face)) in all.indexed) {
      final place = at - Offset(apart * (all.length - 1 - index), 0);
      if (from == null) {
        _oneMood(slot, mood, place, wide);
      } else {
        _feeling('$slot-${from.key}', from, mood!, face!, place, wide, dayOf('.$slot')!.day);
      }
    }
  }

  /// A mood in [from], with a ring that says so.
  void _feeling(
    String slot,
    GatheredPlanner from,
    DayMood mood,
    Face face,
    Offset at,
    double wide,
    DateTime day,
  ) {
    for (final one in PlanPage.facedThings(
      mood.name,
      face,
      felt: true,
      main: from.color,
      pose: Pose(at * _unit),
      unit: _unit,
      wide: wide,
    )) {
      final mine = one is Frame ? one.coloured(line: () => from.color, wide: 0.75) : one;
      _putFrom(
        mine.marked(
          id: '$_mark$_got${roleOf(one.id)}.$slot',
          group: () => '$_mark${_got}feel.$slot',
        ),
        from,
        day,
      );
    }
  }

  // ------------------------------------------------------------------------- habits ----

  /// The habits of this planner and, by turns, of those that are gathered.
  List<HabitRow> get _habitRows {
    if (!sections.contains(PlanSection.habit)) return const [];
    final all = <HabitRow>[for (final one in habits) (habit: one, from: null)];
    for (var turn = 0; all.length < _mostHabits; turn++) {
      final before = all.length;
      for (final one in gathered) {
        if (turn < one.habits.length && all.length < _mostHabits) {
          all.add((habit: one.habits[turn], from: one));
        }
      }
      if (all.length == before) break;
    }
    // Those of one planner are together.
    return [
      ...all.where((one) => one.from == null),
      for (final from in gathered) ...all.where((one) => identical(one.from, from)),
    ];
  }

  /// How many of them there's no room for.
  int get _hiddenHabits =>
      habits.length +
      gathered.fold<int>(0, (sum, one) => sum + one.habits.length) -
      _habitRows.length;

  /// Above them; with how many there are that aren't there.
  void _habitTitle(double x, double y, double most) {
    final hidden = _hiddenHabits;
    _heading('${_mark}title.habit', tr('Habits'), x + 5, y + 8.5, most - (hidden > 0 ? 22 : 0), 14);
    if (hidden == 0) return;
    final title = _made['${_mark}title.habit']! as Boxed;
    _put(
      _words(
        '$_mark${_got}more.habit',
        '+$hidden',
        x: (title.pose.at.dx + title.size.width / 2) / _unit + 4,
        y: y + 8.5,
        w: 18,
        letters: 11,
        ink: look.main,
      ),
    );
  }
}
