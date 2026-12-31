/// Sets out a page of a planner: things as on any other page, made of what's planned on that
/// day. Each is named after its place (`plan.hour.0600`), so that wherever someone moves it and
/// however it's made to look, it's still known what it's about.
library;

import 'dart:math' as math;
import 'dart:ui';

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import 'plan_icons.dart';
import 'planner.dart';
import 'shelf.dart';
import 'things.dart';

const _mark = 'plan.';

/// A thing that belongs to the planner, and wasn't put on the page by someone.
bool isPlanned(String id) => id.startsWith(_mark);

/// What it is: `hour`, `say`, `box`, ...
String roleOf(String id) => id.split('.')[1];

/// How all of its kind look, when someone chose that: kept under a name of its own.
String everyOne(String id) => '$_mark${roleOf(id)}.*';

/// Those that say what's written in the planner.
const _written = {'say', 'task', 'note'};
bool isWritten(String id) => isPlanned(id) && _written.contains(roleOf(id));

/// Those that say which day it is.
bool isDated(String id) => isPlanned(id) && const {'day', 'date'}.contains(roleOf(id));

/// Where something is written: at an hour, or in a row.
class PlanSpot {
  const PlanSpot(this.kind, {this.entry, this.begins, this.place});

  final PlanKind kind;

  /// What's there now.
  final PlanEntry? entry;
  final int? begins;
  final int? place;
}

/// The fonts a planner can have: how large each has to be to look as large as the others, and how
/// wide its letters are then.
const planFonts = {
  'Caveat': (1.0, 0.93),
  'Patrick Hand': (0.9, 0.88),
  'Amatic SC': (1.08, 0.87),
  'Dancing Script': (0.88, 0.89),
  'Fredoka': (0.8, 1.02),
  'Special Elite': (0.7, 1.0),
  'PlusJakartaSans': (0.72, 0.98),
};

List<PlanColour> get planColours => [
  (name: tr('Brown'), main: const Color(0xFF84492A), soft: const Color(0xFFF6DDB0), roll: 'cafe/2'),
  (name: tr('Rose'), main: const Color(0xFFA63A5B), soft: const Color(0xFFFBD3DC), roll: '/0'),
  (
    name: tr('Leaf'),
    main: const Color(0xFF456318),
    soft: const Color(0xFFD9E8B4),
    roll: 'botanical/3',
  ),
  (name: tr('Sea'), main: const Color(0xFF14607C), soft: const Color(0xFFC6E6F1), roll: '/3'),
  (name: tr('Lavender'), main: const Color(0xFF5A3FA3), soft: const Color(0xFFDFD5FB), roll: '/2'),
  (
    name: tr('Charcoal'),
    main: const Color(0xFF3B3835),
    soft: const Color(0xFFE3DFDA),
    roll: 'night-sky/2',
  ),
];

/// One page of a planner, as it's set out before anybody changes something on it.
class PlanPage {
  PlanPage({
    required this.size,
    required this.look,
    required this.plan,
    this.pattern = const Leaf(),
    Set<PlanSection> also = const {},
    bool strict = false,
  }) : sections = {...look.sections, if (!strict) ...also, if (!strict) ..._used(plan)} {
    _build();
  }

  /// Of the paper, in millimetres.
  final Size size;
  final PlanLook look;
  final DayPlan plan;

  /// How someone set out the pages from a day on, and how all things of a kind look.
  final Leaf pattern;

  /// A part that was left out later is still on the pages where something was written in it.
  final Set<PlanSection> sections;
  static Set<PlanSection> _used(DayPlan plan) => {
    if (plan.plans.isNotEmpty) PlanSection.plan,
    if (plan.tasks.isNotEmpty) PlanSection.task,
    if (plan.note != null) PlanSection.note,
    if (plan.mood != null) PlanSection.mood,
    if (plan.habits.any((one) => one.$2)) PlanSection.habit,
  };

  /// The part of the page a thing is in, by its name.
  static PlanSection? sectionOf(String id) => switch (roleOf(id)) {
    'hour' || 'say' || 'bell' || 'rule' => PlanSection.plan,
    'box' || 'tick' || 'task' || 'line' => PlanSection.task,
    'habit' || 'icon' => PlanSection.habit,
    'note' || 'under' => PlanSection.note,
    'mood' || 'face' => PlanSection.mood,
    'title' => PlanSection.values.asNameMap()[id.split('.').last],
    _ => null,
  };

  final Map<String, Thing> _made = {};

  /// Where something is written or can be, by the name of the thing; and how it's written
  /// there, also when there's nothing yet.
  final Map<String, PlanSpot> spots = {};
  final Map<String, Words> written = {};

  /// How many there are that there was no room for.
  int more = 0;

  // ------------------------------------------------------------------ how things look ----

  late final Map<String, Thing> _pattern = {
    for (final one in pattern.things)
      if (isPlanned(one.id)) one.id: one,
  };
  late final bool _set = !(pattern.paper.since?.isAfter(plan.day) ?? false);

  /// The page is measured as in the drawing it was made after: 346 wide.
  late final double _unit = size.width / 346;
  late final double _high = size.height / _unit;

  static double _factor(String font) => planFonts[font]?.$1 ?? 0.9;

  /// How wide [text] is about, in letter sizes. Not measured: a font can still be on its way,
  /// and it has to be the same on every phone.
  static double _wide(String text, String font) {
    var sum = 0.0;
    for (final rune in text.runes) {
      sum += switch (rune) {
        >= 0x1100 && < 0x1200 || >= 0x2E80 => 0.95,
        0x4D || 0x57 => 0.72,
        >= 0x41 && <= 0x5A || >= 0x30 && <= 0x39 => 0.52,
        0x6D || 0x77 => 0.64,
        0x20 || 0x69 || 0x6A || 0x6C || 0x74 || 0x66 || 0x2E || 0x2C || 0x27 => 0.27,
        // Marks above and below letters, in Thai.
        0xE31 || >= 0xE34 && <= 0xE3A || >= 0xE47 && <= 0xE4E => 0,
        _ => 0.43,
      };
    }
    return sum * (planFonts[font]?.$2 ?? 1);
  }

  /// [text] in a box of [w] by [h] whose left side and middle are at [x] and [y], as large as
  /// it can be: [letters], or smaller and in more rows when it's long.
  Words _words(
    String id,
    String text, {
    required double x,
    required double y,
    required double w,
    double? h,
    required double letters,
    String? font,
    Color ink = const Color(0xFF2B211B),
    TextAlign align = TextAlign.left,
    bool label = false,
  }) {
    final chosen = switch (_pattern[everyOne(id)]) {
      final Words one => one,
      _ => null,
    };
    var style =
        chosen?.style ??
        WordStyle(
          font: font ?? look.text,
          size: letters * _factor(font ?? look.text) * _unit,
          color: ink,
          align: align,
          back: label ? Backing.label : Backing.none,
          backColor: look.soft,
        );
    final room = w / (chosen?.pose.scale ?? 1);
    final plain = style.size / _factor(style.font) / _unit;
    final long = math.max(0.01, _wide(text, style.font) * plain);
    var (best, rows) = (0.0, 1);
    for (var count = 1; count <= (h == null ? 1 : 5); count++) {
      final high = h == null ? 1.0 : h / (count * (count == 1 ? 1.2 : 1.02) * style.size / _unit);
      final fits = [1.0, high, room * count * (count == 1 ? 0.92 : 0.86) / long].reduce(math.min);
      if (fits > best + 0.02) (best, rows) = (fits, count);
    }
    style = style.copyWith(
      size: _round(style.size * best.clamp(0.4, 1.0)),
      rows: rows > 1 ? 1.02 : style.rows,
    );
    final box = Size(room * _unit, style.size * style.rows * rows);
    return Words(
      id: id,
      text: text,
      style: style,
      fitted: false,
      pose: Pose(
        Offset((x + w / 2) * _unit, y * _unit),
        turn: chosen?.pose.turn ?? 0,
        scale: chosen?.pose.scale ?? 1,
      ),
      size: box,
      printed: true,
    );
  }

  static double _round(double value) => (value * 100).roundToDouble() / 100;

  Frame _frame(
    String id, {
    required Offset at,
    required double w,
    double? h,
    FrameForm form = FrameForm.box,
    Color? line,
    Color? fill,
    double corner = 1.6,
    double wide = 0.85,
    String? group,
  }) {
    final fresh = Frame(
      id: id,
      form: form,
      pose: Pose(at * _unit),
      size: Size(w * _unit, (h ?? w) * _unit),
      line: line,
      filled: fill,
      corner: corner,
      wide: wide,
      group: group,
      printed: true,
    );
    return switch (_pattern[everyOne(id)]) {
      final Frame one => _filled(
        one.marked(id: id, printed: true, group: () => group) as Frame,
        fresh,
      )._at(fresh.pose.at),
      _ => fresh,
    };
  }

  /// One of the small pictures, [side] large, around [at].
  Ink _icon(
    String id,
    String name, {
    required Offset at,
    required double side,
    required Color color,
    double wide = 0.55,
    String? group,
  }) {
    final chosen = switch (_pattern[everyOne(id)]) {
      final Ink one => one,
      _ => null,
    };
    final scale = side / 240 * _unit;
    final ink = Ink.drawn(id, [
      for (final line in planIcons[name] ?? planIcons['star']!)
        Stroke(
          nib: chosen?.strokes.first.nib ?? Nib.rule,
          color: chosen?.strokes.first.color ?? color,
          size: chosen?.strokes.first.size ?? wide / Nib.rule.size,
          points: [
            for (var i = 0; i < line.length; i += 2)
              Offset(line[i] * scale, line[i + 1] * scale) + at * _unit,
          ],
        ),
    ]);
    final posed = chosen == null
        ? ink
        : ink.posed(Pose(ink.pose.at, turn: chosen.pose.turn, scale: chosen.pose.scale));
    return posed.marked(printed: true, group: () => group) as Ink;
  }

  // ------------------------------------------------------------------- setting it out ----

  void _put(Thing thing) => _made[thing.id] = thing;

  void _say(Words words, PlanSpot spot) {
    // One can be set out otherwise: where nothing's written yet, that's known as well.
    final placed = switch (_set ? _pattern[words.id] : null) {
      final Words one => _content(one, words) as Words,
      _ => words,
    };
    spots[words.id] = spot;
    written[words.id] = placed;
    if (words.text.isNotEmpty) _put(words);
  }

  static const _left = 18.0, _right = 328.0;

  void _build() {
    _head();
    final (plans, tasks, habits) = (
      sections.contains(PlanSection.plan),
      sections.contains(PlanSection.task),
      sections.contains(PlanSection.habit) && plan.habits.isNotEmpty,
    );
    final (notes, mood) = (
      sections.contains(PlanSection.note),
      sections.contains(PlanSection.mood),
    );
    const top = 92.0;
    var bottom = _high - 16;
    if (notes || mood) {
      // Notes have more room when there's nothing above them.
      final high = plans || tasks || habits ? 81.0 : bottom - top;
      if (mood) _moods(notes ? _right - 89 : _left, bottom - high);
      if (notes) _notes(_left, mood ? _right - 103 : _right, bottom - high, bottom);
      bottom -= high + 12;
    }
    final aside = tasks || habits;
    final half = (_right - _left - 16) / 2;
    if (plans) _plans(_left, aside ? _left + half : _right, top, bottom);
    if (!aside) return;
    final from = plans ? _left + half + 16 : _left;
    var end = bottom;
    if (habits) {
      final across = math.max(1, (_right - from + 6) ~/ 38);
      final rows = (plan.habits.length / across).ceil();
      final high = 34.0 + rows * 38 - 5;
      _habits(from, tasks ? bottom - high : top, across);
      end = bottom - high - 12;
    }
    if (tasks) _tasks(from, _right, top, end);
  }

  void _head() {
    _put(
      _words(
        '${_mark}day.0',
        weekdayNames[plan.day.weekday - 1],
        x: _left,
        y: 38,
        w: 158,
        h: 50,
        letters: 42,
        font: look.title,
        ink: look.main,
      ),
    );
    _put(
      _words(
        '${_mark}date.0',
        wholeDate(plan.day),
        x: 180,
        y: 40,
        w: 148,
        h: 26,
        letters: 21,
        font: look.title,
        align: TextAlign.right,
      ),
    );
    final roll = planColours.where((one) => one.main == look.main).firstOrNull?.roll ?? '/3';
    final chosen = switch (_pattern['${_mark}washi.*']) {
      final Tape one => one,
      _ => null,
    };
    _put(
      Tape(
        id: '${_mark}washi.0',
        roll: chosen?.roll ?? roll,
        width: chosen?.width ?? _round(13 * _unit),
        seed: 7,
        line: [Offset(-6, 73.5) * _unit, Offset(352, 69.5) * _unit],
        ends: chosen?.ends ?? (TapeEnd.straight, TapeEnd.straight),
        printed: true,
      ),
    );
  }

  void _title(PlanSection section, String text, double x, double y, double most) {
    final wide = math.min(most - 14, _wide(text, look.title) * 18 * 1.16 + 2);
    _put(
      _words(
        '${_mark}title.${section.name}',
        text,
        x: x + 7,
        y: y + 13.5,
        w: wide,
        h: 24,
        letters: 18,
        font: look.title,
        align: TextAlign.center,
        label: true,
      ),
    );
  }

  /// A line to write on. [role] is `rule`, `line` or `under`.
  void _rule(String role, String slot, double from, double to, double y) => _put(
    Ink.drawn('$_mark$role.$slot', [
      Stroke(
        nib: _ruleOf(role)?.nib ?? Nib.rule,
        color: _ruleOf(role)?.color ?? const Color(0xFFC9BDAE),
        size: _ruleOf(role)?.size ?? 0.8,
        points: [Offset(from, y) * _unit, Offset(to, y) * _unit],
      ),
    ]).marked(printed: true),
  );

  Stroke? _ruleOf(String role) => switch (_pattern['$_mark$role.*']) {
    Ink(:final strokes) => strokes.first,
    _ => null,
  };

  static String _slot(int minutes) =>
      '${'${minutes ~/ 60}'.padLeft(2, '0')}${'${minutes % 60}'.padLeft(2, '0')}';

  /// As many rows as can be read.
  static const mostRows = 16;

  void _plans(double left, double right, double top, double bottom) {
    _title(PlanSection.plan, tr('Schedule'), left, top, right - left);
    // The hours someone wants to see, and those that something is at. An hour with something in
    // it, whatever the minute, needn't be there empty too.
    final taken = {for (final one in plan.plans) (one.begins ?? 0) ~/ 60};
    var bare = [
      for (final hour in look.hours)
        if (!taken.contains(hour ~/ 60)) hour,
    ];
    // Empty ones make room first.
    final room = math.max(0, mostRows - plan.plans.length);
    if (bare.length > room) bare = bare.sublist(0, room);
    final shown = plan.plans.take(mostRows);
    more += plan.plans.length - shown.length;
    final rows = <(int, PlanEntry?)>[
      for (final one in shown) (one.begins ?? 0, one),
      for (final hour in bare) (hour, null),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (rows.isEmpty) return;
    final from = top + 27;
    final high = math.min(32.0, (bottom - from) / rows.length);
    final letters = math.min(18.0, high * 0.6);
    final whole = rows.every((row) => row.$1 % 60 == 0);
    final wide = whole ? 23.0 : 40.0;
    final seen = <int, int>{};
    for (final (index, (begins, entry)) in rows.indexed) {
      final (y, count) = (from + high * index, seen[begins] = (seen[begins] ?? 0) + 1);
      final slot = '${_slot(begins)}${count == 1 ? '' : '_$count'}';
      _rule('rule', slot, left, right, y + high);
      _put(
        _words(
          '${_mark}hour.$slot',
          whole ? '${begins ~/ 60}'.padLeft(2, '0') : clockTime(begins),
          x: left,
          y: y + high / 2,
          w: wide,
          letters: letters,
          ink: look.main,
        ),
      );
      final rings = entry?.remind != null;
      _say(
        _words(
          '${_mark}say.$slot',
          entry?.text ?? '',
          x: left + wide + 5,
          y: y + high / 2,
          w: right - left - wide - 5 - (rings ? 18 : 0),
          h: high - 1,
          letters: letters,
        ),
        PlanSpot(PlanKind.plan, entry: entry, begins: begins),
      );
      if (rings) {
        _put(
          _icon(
            '${_mark}bell.$slot',
            'bell',
            at: Offset(right - 7.5, y + high / 2),
            side: math.min(15, high * 0.7),
            color: look.main,
          ),
        );
      }
    }
  }

  void _tasks(double left, double right, double top, double bottom) {
    _title(PlanSection.task, tr('Tasks'), left, top, right - left);
    final from = top + 27;
    final last = plan.tasks.keys.fold(-1, math.max);
    // Always one to write in, as long as there's room.
    final fits = math.max(1, (bottom - from) ~/ 32);
    final wanted = math.max(fits, last + 2);
    final rows = math.min(mostRows, wanted);
    more += plan.tasks.keys.where((row) => row >= rows).length;
    final high = math.min(32.0, (bottom - from) / rows);
    final box = math.min(23.0, high * 0.78);
    for (var row = 0; row < rows; row++) {
      final (y, entry) = (from + high * row, plan.tasks[row]);
      final at = Offset(left + box / 2, y + high / 2);
      final group = '${_mark}task.$row';
      _rule('line', '$row', left, right, y + high);
      _put(
        _frame(
          '${_mark}box.$row',
          at: at,
          w: box,
          line: look.main,
          corner: look.round ? Frame.wholeCorner : 1.4,
          group: group,
        ),
      );
      if (entry?.done ?? false) _tick(row, at, box, group);
      _say(
        _words(
          group,
          entry?.text ?? '',
          x: left + box + 7,
          y: y + high / 2,
          w: right - left - box - 7,
          h: high - 1,
          letters: math.min(18, high * 0.6),
        ),
        PlanSpot(PlanKind.task, entry: entry, place: row),
      );
    }
  }

  /// A box that's ticked off, around zero: to choose from.
  static List<Thing> ticked(PlanLook look) {
    final page = PlanPage(
      size: BookSize.a5.page,
      look: look,
      plan: DayPlan(
        DateTime(2027),
        tasks: {
          0: PlanEntry(id: '', planner: '', day: DateTime(2027), kind: PlanKind.task, done: true),
        },
      ),
    );
    final box = page.made['${_mark}box.0']! as Boxed;
    return [
      for (final one in [box, page.made['${_mark}tick.0']!]) one.moved(box.pose.at, Offset.zero),
    ];
  }

  void _tick(int row, Offset at, double box, String group) {
    final id = '${_mark}tick.$row';
    Frame form(FrameForm form, double side) => _frame(
      id,
      at: at,
      w: box * side,
      form: form,
      fill: look.main,
      wide: 0.6,
      corner: look.round ? Frame.wholeCorner : 0.8,
      group: group,
    );
    final tick = switch (look.tick) {
      PlanTick.check || PlanTick.cross || PlanTick.shell => _icon(
        id,
        look.tick.name,
        at: at,
        side: box * (look.tick == PlanTick.shell ? 0.98 : 0.86),
        color: look.main,
        wide: 1,
        group: group,
      ),
      PlanTick.heart => form(FrameForm.heart, 0.62),
      PlanTick.star => form(FrameForm.star, 0.7),
      PlanTick.full => form(FrameForm.box, 0.58),
    };
    _put(tick);
  }

  void _habits(double left, double top, int across) {
    _title(PlanSection.habit, tr('Habits'), left, top, _right - left);
    for (final (index, (habit, done)) in plan.habits.indexed) {
      final at = Offset(left + 16.5 + index % across * 38, top + 34 + 16.5 + index ~/ across * 38);
      final group = '${_mark}daily.${habit.id}';
      _put(
        _frame(
          '${_mark}habit.${habit.id}',
          at: at,
          w: 33,
          form: FrameForm.circle,
          line: look.main,
          fill: done ? look.main : null,
          group: group,
        ),
      );
      _put(
        _inked(
          _icon(
            '${_mark}icon.${habit.id}',
            habit.icon,
            at: at,
            side: 19,
            color: look.main,
            wide: 0.6,
            group: group,
          ),
          done ? look.paper : null,
        ),
      );
    }
  }

  void _notes(double left, double right, double top, double bottom) {
    _title(PlanSection.note, tr('Notes'), left, top, right - left);
    final from = top + 27;
    final lines = math.max(1, ((bottom - from) / 27).round());
    for (var line = 0; line < lines; line++) {
      _rule('under', '$line', left, right, from + 27.0 * (line + 1));
    }
    _say(
      _onLines(plan.note?.text ?? '', left, right - left, from, lines),
      PlanSpot(PlanKind.note, entry: plan.note, place: 0),
    );
  }

  /// Written on the lines, or closer together when it's more than fits on them.
  Words _onLines(String text, double x, double w, double top, int lines) {
    const id = '${_mark}note.0';
    final words = _words(id, '', x: x, y: top, w: w, letters: 18).changed(text: text);
    final style = words.style;
    // How many rows it takes in letters of [size].
    int rowsIn(double size) {
      final row = w / words.pose.scale * 0.93 / size;
      return text
          .split('\n')
          .fold(0, (sum, line) => sum + math.max(1, (_wide(line, style.font) / row).ceil()));
    }

    var letters = style.size / _factor(style.font) / _unit;
    var rows = rowsIn(letters);
    // On each line while that goes, and in between them after that.
    var apart = 27.0;
    for (var closer = 2; rows * apart > lines * 27 + 1 && closer < 7; closer++) {
      apart = 27 * 2 / (closer + 1);
      letters = math.min(letters, apart * 0.84);
      rows = rowsIn(letters);
    }
    final size = _round(letters * _factor(style.font) * _unit);
    final high = apart * rows;
    return words.changed(
      style: style.copyWith(size: size, rows: _round(apart * _unit / size)),
      size: Size(words.size.width, high * _unit),
      pose: Pose(
        Offset(words.pose.at.dx, (top + high / 2 + (apart - 20) * 0.12) * _unit),
        turn: words.pose.turn,
        scale: words.pose.scale,
      ),
    );
  }

  void _moods(double left, double top) {
    _title(PlanSection.mood, tr('Mood'), left, top, 89);
    for (final (index, mood) in DayMood.values.indexed) {
      final at = Offset(left + 13.5 + index * 31, top + 27 + 9 + 14);
      final group = '${_mark}feel.${mood.name}';
      _put(
        _frame(
          '${_mark}mood.${mood.name}',
          at: at,
          w: 26,
          form: FrameForm.circle,
          line: look.main,
          fill: plan.mood == mood ? look.soft : null,
          wide: 0.8,
          group: group,
        ),
      );
      _put(
        _icon(
          '${_mark}face.${mood.name}',
          mood.name,
          at: at,
          side: 28,
          color: look.main,
          wide: 0.8,
          group: group,
        ),
      );
    }
  }

  // ------------------------------------------------- what someone made of it, over that ----

  /// [own], with what [fresh] says: someone changed how it looks, never what's planned.
  static Thing _content(Thing own, Thing fresh) => switch ((own, fresh)) {
    (final Words own, final Words fresh)
        when _written.contains(roleOf(fresh.id)) || isDated(fresh.id) =>
      _retold(own, fresh.text),
    (final Frame own, final Frame fresh) => _filled(own, fresh),
    (final Ink own, final Ink fresh) when roleOf(fresh.id) == 'icon' => _inked(
      own,
      // Of a habit that isn't kept up yet it's as someone coloured it.
      fresh.strokes.first.color == own.strokes.first.color ? null : _lightOf(fresh),
    ),
    _ => own,
  };

  /// [own] with other words in it, as wide as it was and from the same corner on.
  static Words _retold(Words own, String text) {
    if (text == own.text) return own;
    final Words(:style, :size, :pose) = own;
    final letter = style.size / _factor(style.font) + style.spacing * style.size;
    final wide = own.fitted
        ? math.max(style.size, _wide(text, style.font) * letter * 1.08)
        : size.width;
    final rows = text
        .split('\n')
        .fold(
          0,
          (sum, line) => sum + math.max(1, (_wide(line, style.font) * letter / 0.94 / wide).ceil()),
        );
    final now = Size(wide, style.size * style.rows * rows);
    final corner = Offset(now.width - size.width, now.height - size.height) / 2;
    return own.changed(
      text: text,
      size: now,
      pose: Pose(pose.outside(corner), turn: pose.turn, scale: pose.scale),
    );
  }

  static Color? _lightOf(Ink fresh) =>
      fresh.strokes.first.color.computeLuminance() > 0.6 ? fresh.strokes.first.color : null;

  /// A habit that was kept up is filled, and the mood that was chosen.
  static Frame _filled(Frame own, Frame fresh) => const {'habit', 'mood'}.contains(roleOf(fresh.id))
      ? own.coloured(
          filled: () => fresh.filled == null
              ? null
              : own.filled ??
                    (roleOf(fresh.id) == 'habit' ? own.line ?? fresh.filled : fresh.filled),
        )
      : own;

  static Ink _inked(Ink ink, Color? color) =>
      color == null ? ink : ink.keeping([for (final stroke in ink.strokes) stroke.coloured(color)]);

  /// [thing] where it belongs when the box it's in was moved from [from] to [to].
  static Thing _along(Thing thing, Boxed from, Boxed to) => thing.moved(
    from.pose.at,
    to.pose.at,
    scale: to.pose.scale / from.pose.scale * to.size.width / from.size.width,
    turn: to.pose.turn - from.pose.turn,
  );

  Thing _ticked(Thing tick, Map<String, Thing> own) {
    final id = tick.id.replaceFirst('tick', 'box');
    return switch ((_made[id], own[id])) {
      (final Boxed from, final Boxed to) => _along(tick, from, to),
      _ => tick,
    };
  }

  /// Everything that belongs to the planner, as it's set out for this day.
  late final Map<String, Thing> made = () {
    final placed = _set ? _pattern : const <String, Thing>{};
    return {
      for (final MapEntry(key: id, value: thing) in _made.entries)
        id: switch (placed[id]) {
          final own? => _content(own, thing).marked(printed: true),
          _ when roleOf(id) == 'tick' => _ticked(thing, placed),
          _ => thing,
        },
    };
  }();

  /// How it is on a page where someone changed [own] of them.
  Thing _expected(String id, Map<String, Thing> own) => switch (made[id]!) {
    final tick when roleOf(id) == 'tick' => () {
      final box = id.replaceFirst('tick', 'box');
      return switch ((made[box], own[box])) {
        (final Boxed from, final Boxed to) => _along(tick, from, to),
        _ => tick,
      };
    }(),
    final thing => thing,
  };

  /// The same but for what's lost when it's written down, or when it was taken along with
  /// something else.
  static bool _alike(Thing one, Thing other) {
    if (textOf(one) == textOf(other)) return true;
    if ((one, other) case (final Boxed one, final Boxed other)) {
      final (a, b) = (one.pose, other.pose);
      return (a.at - b.at).distance < 0.05 &&
          (a.turn - b.turn).abs() < 0.003 &&
          (a.scale - b.scale).abs() < 0.005 &&
          textOf(one.posed(b)) == textOf(other);
    }
    return false;
  }

  static Map<String, Thing> _ownOn(Leaf leaf) => {
    for (final one in leaf.things)
      if (isPlanned(one.id) && !one.printed) one.id: one,
  };

  /// Among what's gone: the page has another paper than the others.
  static const _ownPaper = '${_mark}paper';

  Paper get paper => _set && pattern.paper.gone.contains(_ownPaper)
      ? pattern.paper
      : Paper(color: look.paper, ruling: look.ruling);

  Paper _paperOf(Leaf leaf) => leaf.paper.gone.contains(_ownPaper)
      ? leaf.paper
      : Paper(color: paper.color, ruling: paper.ruling, photo: paper.photo, gone: leaf.paper.gone);

  /// The page as it is now: [leaf] with today's plans in it. What someone put on it or changed
  /// stays as it is and where it is.
  Leaf over(Leaf? leaf) {
    final now = leaf ?? const Leaf();
    final own = _ownOn(now);
    final gone = {...now.paper.gone, if (_set) ...pattern.paper.gone}..removeWhere(own.containsKey);
    final fresh = {
      for (final id in made.keys)
        if (!gone.contains(id))
          id: own[id] == null ? _expected(id, own) : _content(own[id]!, made[id]!),
    };
    final things = <Thing>[];
    for (final thing in now.things) {
      if (!isPlanned(thing.id)) things.add(thing);
      if (fresh.remove(thing.id) case final one?) things.add(one);
    }
    // What's new comes right above what it follows, or lies below everything else.
    final order = [...made.keys];
    for (final MapEntry(key: id, value: thing) in fresh.entries) {
      final before = order.take(order.indexOf(id)).toSet();
      final at = things.lastIndexWhere((one) => before.contains(one.id));
      things.insert(at + 1, thing);
    }
    return Leaf(paper: _paperOf(now), things: things);
  }

  /// What was done to the page by hand. [leaf] with those that were changed marked as someone's
  /// own; what's written there otherwise now, by its name, null when it was taken away; and the
  /// rows whose tick was taken away.
  ({Leaf leaf, Map<String, String?> said, List<int> undone}) changedOn(Leaf leaf) {
    final here = {for (final one in leaf.things) one.id: one};
    final said = <String, String?>{};
    final undone = <int>[];
    final gone = {...leaf.paper.gone}..removeWhere(here.containsKey);
    if (leaf.paper.isLike(paper)) {
      gone.remove(_ownPaper);
    } else {
      gone.add(_ownPaper);
    }
    for (final id in made.keys) {
      if (here.containsKey(id)) continue;
      if (_written.contains(roleOf(id))) {
        said[id] = null;
      } else if (roleOf(id) == 'tick') {
        undone.add(int.parse(id.split('.').last));
      } else if (!(_set && pattern.paper.gone.contains(id))) {
        gone.add(id);
      }
    }
    final own = _ownOn(leaf);
    final things = <Thing>[];
    for (final thing in leaf.things) {
      if (!isPlanned(thing.id)) {
        things.add(thing);
        continue;
      }
      if (thing is Words && _written.contains(roleOf(thing.id))) {
        final before = switch (made[thing.id]) {
          final Words one => one.text,
          _ => '',
        };
        if (thing.text.trim() != before) said[thing.id] = thing.text.trim();
      }
      if (!thing.printed || !made.containsKey(thing.id)) {
        things.add(thing);
        continue;
      }
      final same = _alike(_expected(thing.id, own), thing);
      if (!same) own[thing.id] = thing;
      things.add(same ? thing : thing.marked(printed: false));
    }
    return (
      leaf: Leaf(paper: leaf.paper.without(gone), things: things),
      said: said,
      undone: undone,
    );
  }

  /// [leaf] as the pages after it are to be set out: where everything of the planner is on it,
  /// and what isn't there. What someone put on it stays on that page alone.
  Leaf asPattern(Leaf leaf) {
    final (leaf: now, said: _, undone: _) = changedOn(leaf);
    final here = {for (final one in now.things) one.id: one};
    return Leaf(
      paper: now.paper.without({
        if (_set) ...pattern.paper.gone.where((id) => !here.containsKey(id)),
        ...now.paper.gone,
      }, since: plan.day),
      things: [
        for (final one in pattern.things)
          if (one.id == everyOne(one.id) ||
              _set && !here.containsKey(one.id) && !now.paper.gone.contains(one.id))
            one,
        for (final one in now.things)
          if (isPlanned(one.id) && (!one.printed || _set && _pattern.containsKey(one.id)))
            one.marked(printed: true),
      ],
    );
  }

  /// [leaf] with what it has from the pattern as its own: that's about to be another one.
  Leaf asOwn(Leaf leaf) {
    final now = over(leaf);
    return Leaf(
      paper: now.paper.without({
        ...now.paper.gone,
        if (_set) ...pattern.paper.gone.where((id) => !now.things.any((one) => one.id == id)),
      }),
      things: [
        for (final one in now.things)
          _set && isPlanned(one.id) && _pattern.containsKey(one.id)
              ? one.marked(printed: false)
              : one,
      ],
    );
  }

  /// The things of [leaf] called [ids] as the planner has them, by their name.
  Map<String, Thing> plain(Leaf leaf, Iterable<String> ids) {
    final own = _ownOn(leaf);
    return {
      for (final id in ids)
        if (made.containsKey(id)) id: _expected(id, own),
    };
  }

  /// [leaf] as the planner has it, but for what was put on it.
  Leaf bare(Leaf leaf) => over(
    Leaf(
      paper: paper.without(const {}),
      things: [
        for (final one in leaf.things)
          if (isPlanned(one.id) && made[one.id] != null)
            one.marked(printed: true)
          else if (!isPlanned(one.id))
            one,
      ],
    ),
  );

  /// [leaf], where what someone made for [roles] is how all of those look now: only where it is
  /// can still be their own.
  Leaf alike(Leaf leaf, Set<String> roles) {
    final own = _ownOn(leaf);
    return Leaf(
      paper: leaf.paper,
      things: [
        for (final one in leaf.things)
          if (own.containsKey(one.id) && made.containsKey(one.id) && roles.contains(roleOf(one.id)))
            _likeAll(one, _expected(one.id, own))
          else
            one,
      ],
    );
  }

  static Thing _likeAll(Thing own, Thing all) {
    if ((own, all) case (final Boxed own, final Boxed all)
        when own.runtimeType == all.runtimeType) {
      final near = (own.pose.at - all.pose.at).distance < 0.05;
      final said = switch ((own, all)) {
        // What someone wrote in place of an hour, or above a part.
        (final Words own, final Words all) when own.text != all.text => _retold(all, own.text),
        _ => all,
      };
      if (near && identical(said, all)) return all;
      return said
          .posed(Pose(own.pose.at, turn: all.pose.turn, scale: all.pose.scale))
          .marked(printed: false);
    }
    return own;
  }

  /// [leaf] after its own arrangement became that of the pages: nothing of it is only its own
  /// any more.
  Leaf eased(Leaf leaf) {
    final own = _ownOn(leaf);
    return Leaf(
      paper: leaf.paper.without({
        for (final id in leaf.paper.gone)
          if (!pattern.paper.gone.contains(id)) id,
      }),
      things: [
        for (final one in leaf.things)
          if (one.marked(printed: true) case final plain)
            own.containsKey(one.id) && made.containsKey(one.id) && _alike(made[one.id]!, plain)
                ? plain
                : one,
      ],
    );
  }

  /// Whether anything of the planner is another on [leaf] than on other pages.
  static bool isOwn(Iterable<Thing> things, Paper paper) =>
      paper.gone.isNotEmpty || things.any((one) => isPlanned(one.id) && !one.printed);
}

extension on Frame {
  Frame _at(Offset at) => posed(Pose(at, turn: pose.turn, scale: pose.scale)) as Frame;
}
