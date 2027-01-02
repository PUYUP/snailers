/// Sets out a page of a planner: things as on any other page, made of what's planned on that
/// day, or in that week, month or year. Each is named after its place (`plan.hour.0600`), so that wherever someone moves it and
/// however it's made to look, it's still known what it's about.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/painting.dart' show HSVColor;

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../../theme/palette.dart';
import 'hand.dart';
import 'plan_icons.dart';
import 'planner.dart';
import 'shelf.dart';
import 'things.dart';

part 'plan_gather.dart';
part 'plan_lines.dart';
part 'plan_wide.dart';
part 'plan_year.dart';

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

/// What's on a page from another planner. It's only there to look at: nobody else gets to see it,
/// and it's changed where it is.
bool isGathered(String id) => isPlanned(id) && roleOf(id).startsWith(_got);
const _got = 'got';

/// [leaf] for others.
Leaf forOthers(Leaf leaf) => leaf.things.any((one) => isGathered(one.id))
    ? Leaf(
        paper: leaf.paper,
        things: [
          for (final one in leaf.things)
            if (!isGathered(one.id)) one,
        ],
      )
    : leaf;

/// Those that say which day it is, how much more there is on it, or what's in another planner.
bool isDated(String id) =>
    isPlanned(id) &&
    (const {
          'day',
          'date',
          'when',
          'num',
          'weekday',
          'letter',
          'more',
          'tally',
        }.contains(roleOf(id)) ||
        isGathered(id));

/// A mood or a habit, the circle around it or the days it was kept up: what those look like is
/// said by their [Face].
bool isFaced(String id) =>
    isPlanned(id) && const {'mood', 'face', 'habit', 'icon', 'kept', 'dots'}.contains(roleOf(id));

/// The same for those that are gathered: theirs is that of the planner they're from.
bool isFace(String id) =>
    isFaced(id) ||
    isGathered(id) &&
        const {
          'mood',
          'face',
          'habit',
          'icon',
          'kept',
          'dots',
        }.contains(roleOf(id).substring(_got.length));

/// Which one [thing] shows. The mood of one day among more is known by its group: it's another
/// one when someone changes their mind, and still in the same place.
Faced? facedIn(Thing thing) {
  if (!isFaced(thing.id)) return null;
  final slot = thing.id.split('.').last;
  if (moodCalled(slot) != null) return slot;
  return switch (roleOf(thing.id)) {
    'mood' || 'face' => switch (thing.group?.split('-').last) {
      final name? when moodCalled(name) != null => name,
      // There's none yet: all of them are at hand then.
      _ => DayMood.fine.name,
    },
    'kept' => slot.substring(slot.indexOf('-') + 1),
    _ => slot,
  };
}

/// All whose looks are seen on [thing]: the box before a task and its tick go together.
Iterable<Faced> facesOf(Thing thing) => isOfBox(thing.id) ? ofBoxes : [?facedIn(thing)];

/// The box before a task, or its tick.
bool isOfBox(String id) => isPlanned(id) && const {'box', 'tick'}.contains(roleOf(id));

/// Where something is written: at an hour, or in a row.
class PlanSpot {
  const PlanSpot(this.kind, {this.entry, this.begins, this.place, this.day});

  final PlanKind kind;

  /// What's there now.
  final PlanEntry? entry;
  final int? begins;
  final int? place;

  /// Which of the days on the page it's on; null for the first one.
  final DateTime? day;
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
    name: tr('Terracotta'),
    main: const Color(0xFF96401A),
    soft: const Color(0xFFFAD3BE),
    roll: '/0',
  ),
  (
    name: tr('Charcoal'),
    main: const Color(0xFF3B3835),
    soft: const Color(0xFFE3DFDA),
    roll: 'night-sky/2',
  ),
];

/// What a new planner begins with: the colours chosen for the app.
({Color main, Color soft}) planColourFor(AppPalette palette) {
  final own = switch (palette.id) {
    'honey' => 0,
    'sakura' => 1,
    'matcha' => 2,
    'ocean' => 3,
    'lavender' => 4,
    'terracotta' => 5,
    _ => null,
  };
  if (own == null) return (main: palette.accent, soft: palette.first);
  final (name: _, :main, :soft, roll: _) = planColours[own];
  return (main: main, soft: soft);
}

/// The colours that a page is made for: of its paper, and of its planner.
typedef PlanTones = ({Color paper, Color main, Color soft});

/// Where something that's gathered is from.
typedef Origin = ({String planner, DateTime day, PlanEntry? entry, Habit? habit});

/// One page of a planner, as it's set out before anybody changes something on it.
class PlanPage {
  PlanPage({
    required this.size,
    required this.look,
    required this.days,
    this.gathered = const [],
    this.pattern = const Leaf(),
    this.lines = const {},
    this.ground,
    Map<String, Hand> pens = const {},
    Set<PlanSection> also = const {},
    bool strict = false,
    this.draft,
  }) : pens = look.penned ? pens : const {},
       sections = {...look.sections, if (!strict) ...also, if (!strict) ..._used(days)} {
    _build();
  }

  /// Of the paper, in millimetres.
  final Size size;
  final PlanLook look;

  /// All that are on it, one after the other: the days, or the months of a year. The first one has
  /// the note of all of them, and knows how moods and habits look here.
  final List<DayPlan> days;
  DayPlan get plan => days.first;

  /// What of other planners is on it.
  final List<GatheredPlanner> gathered;

  /// Where each of those things is from, by its name.
  final Map<String, Origin> origins = {};

  /// How someone set out the pages from a day on, and how all things of a kind look.
  final Leaf pattern;

  /// The lines someone put on this page or took off it, as [lineMark]s among what's gone from its
  /// paper. The other lines move up or make room, so it isn't the same as a hole in the page.
  final Set<String> lines;

  /// The colour of the paper of this page, where that's another than those of the others: see
  /// [groundOf].
  final Color? ground;

  /// What was written once, by [Penned.keyOf]: days, months, headings and figures.
  final Map<String, Hand> pens;

  /// What someone is writing on it now.
  final PlanDraft? draft;

  /// A line that's on a page ([there]) or not, whatever the look says. [slot] is the end of the
  /// names of what's in it.
  static String lineMark(PlanKind kind, String slot, {required bool there}) =>
      '$_mark${there ? 'add' : 'off'}.${kind.name}_$slot';

  static final _lineMark = RegExp('^plan\\.(add|off)\\.');
  static bool _isLineMark(String id) => _lineMark.hasMatch(id);
  static String _otherMark(String id) =>
      id.contains('.add.') ? id.replaceFirst('.add.', '.off.') : id.replaceFirst('.off.', '.add.');

  static Set<String> bothMarks(String mark) => {mark, _otherMark(mark)};

  /// [marks] and what of [below] they don't say otherwise.
  static Set<String> _over(Set<String> marks, Iterable<String> below) => {
    ...marks,
    for (final id in below)
      if (!_isLineMark(id) || !marks.contains(_otherMark(id))) id,
  };

  late final Set<String> _lines = _over(
    lines.where(_isLineMark).toSet(),
    _set ? pattern.paper.gone.where(_isLineMark) : const <String>[],
  );

  /// Whether there's a line at [slot]; null when nobody said anything about it.
  bool? _lineAt(PlanKind kind, String slot) => _lines.contains(lineMark(kind, slot, there: true))
      ? true
      : _lines.contains(lineMark(kind, slot, there: false))
      ? false
      : null;

  /// The hours that lines were put at by hand.
  Iterable<int> get _addedHours sync* {
    final start = lineMark(PlanKind.plan, '', there: true);
    for (final id in _lines) {
      if (!id.startsWith(start)) continue;
      final at = int.tryParse(id.substring(start.length));
      if (at != null && at ~/ 100 < 24 && at % 100 < 60) yield at ~/ 100 * 60 + at % 100;
    }
  }

  /// The first row of the tasks that nothing is written on; null when there's none.
  int? get freeTask => [
    for (final spot in spots.values)
      if (spot.kind == PlanKind.task && spot.entry == null) spot.place,
  ].firstOrNull;

  /// A part that was left out later is still on the pages where something was written in it.
  final Set<PlanSection> sections;
  static Set<PlanSection> _used(List<DayPlan> days) => {
    if (days.first.note != null) PlanSection.note,
    for (final plan in days) ...{
      if (plan.plans.isNotEmpty) PlanSection.plan,
      if (plan.tasks.isNotEmpty) PlanSection.task,
      if (plan.mood != null) PlanSection.mood,
      if (plan.habits.any((one) => one.$2)) PlanSection.habit,
    },
  };

  /// What [id] stands for in [plans]: on a page with many days there's often only room for how
  /// it begins.
  static PlanEntry? entryOf(String id, Plans plans, String planner, DateTime day) {
    if (id == noteId) return plans.on(planner, day).note;
    final look = plans.looks[planner];
    if (look == null || look.each == PlanEach.day) return null;
    return PlanPage(
      size: BookSize.a5.page,
      look: look,
      days: plans.onPage(planner, day),
    ).spots[id]?.entry;
  }

  /// The task that a box or its tick is for, by its name; null when nothing is written there.
  static PlanEntry? taskAt(String id, Plans plans, String planner, DateTime day) {
    final look = plans.looks[planner];
    if (look == null || !isOfBox(id)) return null;
    final slot = id.split('.').last;
    if (look.each == PlanEach.day) {
      return plans.on(planner, day, faces: false).tasks[int.tryParse(slot)];
    }
    return PlanPage(
      size: BookSize.a5.page,
      look: look,
      days: plans.onPage(planner, day),
    ).spots['${_mark}task.$slot']?.entry;
  }

  /// The part of the page a thing is in, by its name.
  static PlanSection? sectionOf(String id) => switch (isGathered(id)
      ? roleOf(id).substring(_got.length)
      : roleOf(id)) {
    'hour' || 'say' || 'bell' || 'rule' => PlanSection.plan,
    'box' || 'tick' || 'task' || 'line' => PlanSection.task,
    'habit' || 'icon' || 'kept' || 'dots' || 'letter' || 'scale' || 'tally' => PlanSection.habit,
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

  /// The note is longer than there's room for: only how it begins is on the page.
  bool get isCut {
    final note = plan.note?.text;
    return note != null &&
        switch (made[noteId]) {
          Words(:final text) => text != note,
          _ => false,
        };
  }

  // ------------------------------------------------------------------------- colours ----

  static const _dark = Color(0xFF2B211B), _light = Color(0xFFFFF4E4);

  /// What can be read on [paper]: dark letters, or light ones where it's dark itself.
  static Color inkOn(Color paper) => paper.computeLuminance() < 0.2 ? _light : _dark;

  /// How much [one] stands out from [other], from 1 for not at all to 21.
  static double _contrast(Color one, Color other) {
    final (a, b) = (one.computeLuminance(), other.computeLuminance());
    return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
  }

  /// [color], or only as much darker or lighter as it takes to be seen on [paper].
  static Color seenOn(Color color, Color paper) {
    // Thin lines and small figures need more of it on something dark.
    final enough = inkOn(paper) == _light ? 4.0 : 2.5;
    for (var more = 0.0; more < 1; more += 0.08) {
      final now = Color.lerp(color, inkOn(paper), more)!;
      if (_contrast(now, paper) >= enough) return Color(now.toARGB32());
    }
    return inkOn(paper);
  }

  /// Something pale on [paper]: [usual] on one that's nearly white.
  static Color _paleOn(Color paper, Color usual, double strength) => paper.computeLuminance() > 0.8
      ? usual
      : Color(Color.lerp(paper, inkOn(paper), strength)!.toARGB32());

  /// The light colour that goes along with [main]: what's behind the headings.
  static Color softOf(Color main) => main.computeLuminance() > 0.6
      ? main
      : Color(Color.lerp(main, const Color(0xFFFFFFFF), 0.72)!.toARGB32());

  /// The washi that suits [main]: that of the colour of the planner that's nearest.
  static String rollFor(Color main) {
    final now = HSVColor.fromColor(main);
    if (now.saturation < 0.16 || now.value < 0.2) return planColours.last.roll;
    double away(PlanColour one) {
      final by = (HSVColor.fromColor(one.main).hue - now.hue).abs();
      return math.min(by, 360 - by);
    }

    // The last one is a grey.
    return planColours
        .take(planColours.length - 1)
        .reduce((a, b) => away(b) < away(a) ? b : a)
        .roll;
  }

  late final Color _ground = ground ?? paper.look;

  /// The colour of the planner and what's written, as they can be read on this paper; the lines
  /// to write on, and what nobody chose.
  late final Color _main = seenOn(look.main, _ground);
  late final Color _ink = inkOn(_ground);
  late final Color _line = _paleOn(_ground, const Color(0xFFC9BDAE), 0.3);
  late final Color _pale = _paleOn(_ground, _notFelt, 0.42);

  /// The colour of a planner that's gathered, or of this one.
  Color _colorOf(GatheredPlanner? its) => its == null ? _main : seenOn(its.color, _ground);

  /// What's written in a planner that's gathered is in its colour.
  Color _inkOf(GatheredPlanner? its) => its == null ? _ink : _colorOf(its);

  /// Whether what's written would be in other colours on [paper].
  bool isOtherOn(Paper paper) {
    final now = paper.look;
    return inkOn(now) != _ink ||
        seenOn(look.main, now) != _main ||
        _paleOn(now, _notFelt, 0.42) != _pale ||
        gathered.any((one) => seenOn(one.color, now) != _colorOf(one));
  }

  // ---- of another paper, or another colour

  /// What this page is made for.
  late final PlanTones _tones = (
    paper: Color(_ground.toARGB32()),
    main: Color(look.main.toARGB32()),
    soft: Color(look.soft.toARGB32()),
  );

  /// Everything as the planner has it itself in the colours of [tones], by its name; and one of
  /// each kind.
  Map<String, Thing> _plainIn(PlanTones tones) {
    final all = PlanPage(
      size: size,
      look: look.but(main: tones.main, soft: tones.soft),
      days: days,
      gathered: gathered,
      lines: lines,
      pens: pens,
      ground: tones.paper,
      also: sections,
    )._made;
    return {for (final one in all.values) everyOne(one.id): one, ...all};
  }

  /// [things] of a page that was made for [from]. What was moved or turned there, but never
  /// coloured, has the colours of this page now; what someone coloured stays as it is.
  List<Thing> _toned(Iterable<Thing> things, PlanTones? from) {
    final all = [...things];
    if (from == null || from == _tones || !all.any((one) => isPlanned(one.id))) return all;
    final (before, now) = (_plainIn(from), _plainIn(_tones));
    return [
      for (final one in all)
        switch ((before[one.id], now[one.id])) {
          (final had?, final has?) => _inTone(one, had, has),
          _ => one,
        },
    ];
  }

  static Thing _inTone(Thing own, Thing had, Thing has) {
    Color? tone(Color? own, Color? had, Color? has) =>
        own != null && own.toARGB32() == had?.toARGB32() ? has : own;
    switch ((own, had, has)) {
      case (final Words own, Words(style: final had), Words(style: final has)):
        return own.changed(
          style: own.style.copyWith(
            color: tone(own.style.color, had.color, has.color),
            backColor: tone(own.style.backColor, had.backColor, has.backColor),
          ),
        );
      case (final Frame own, final Frame had, final Frame has):
        return own.coloured(
          line: () => tone(own.line, had.line, has.line),
          filled: () => tone(own.filled, had.filled, has.filled),
        );
      case (final Ink own, Ink(strokes: final had), Ink(strokes: final has)):
        return own.keeping([
          for (final one in own.strokes)
            one.coloured(tone(one.color, had.first.color, has.first.color)!),
        ]);
      case (final Tape own, final Tape had, final Tape has):
        return own.roll == had.roll ? own.from(has.roll) : own;
      default:
        return own;
    }
  }

  /// The pattern in the colours of this page, and what it says so with.
  late final List<Thing> _patterns = _toned(pattern.things, _tonesOf(pattern.paper));
  Leaf get patternNow => Leaf(paper: _marked(pattern.paper, own: true), things: _patterns);

  // ------------------------------------------------------------------ how things look ----

  late final Map<String, Thing> _pattern = {
    for (final one in _patterns)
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
    Color? ink,
    TextAlign align = TextAlign.left,
    bool label = false,
    Hand? hand,
    double? row,
    int lines = 1,
  }) {
    final chosen = switch (_pattern[everyOne(id)]) {
      final Words one => one,
      _ => null,
    };
    final pen = hand ?? _penned(id, text);
    if (pen != null || row != null) {
      return _inkWords(
        id,
        text,
        pen,
        chosen,
        x: x,
        y: y,
        w: w,
        row: row ?? math.min(letters * Hand.tall, (h ?? double.infinity) * 1.3),
        ink: ink ?? (label ? inkOn(look.soft) : _ink),
        align: align,
        label: label,
        lines: lines,
      );
    }
    var style =
        chosen?.style ??
        WordStyle(
          font: font ?? look.text,
          size: letters * _factor(font ?? look.text) * _unit,
          color: ink ?? (label ? inkOn(look.soft) : _ink),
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

  /// What's written by hand on a line that's [row] high, its middle at [y], and on the next of the
  /// [lines] it has; or with no [hand] the line that can be written on. [chosen] is how all of its
  /// kind look.
  Words _inkWords(
    String id,
    String text,
    Hand? hand,
    Words? chosen, {
    required double x,
    required double y,
    required double w,
    required double row,
    required Color ink,
    TextAlign align = TextAlign.left,
    bool label = false,
    int lines = 1,
  }) {
    final style =
        chosen?.style ??
        WordStyle(
          font: label ? look.title : look.text,
          color: ink,
          align: align,
          back: label ? Backing.label : Backing.none,
          backColor: look.soft,
        );
    final fits = row / Hand.tall * _unit;
    // As large as someone wants all of them, if there's room for that.
    final wanted = switch (chosen) {
      final Words one => math.min(_inkSize(one), fits * 1.25),
      _ => fits,
    };
    final times = chosen?.pose.scale ?? 1;
    final room = w / times * _unit;
    final (hand: shown, :scale) = hand == null || label || id == noteId
        ? (hand: hand, scale: 1.0)
        : _onLinesOf(hand, room / (wanted * Hand.tall / Hand.high), lines);
    final now = style.copyWith(
      size: _round(wanted * scale),
      rows: label
          ? 1.2
          : lines > 1
          ? _round(Hand.tall * Lines.inkApart / scale)
          : _round(Hand.tall / scale / (shown?.rows.length ?? 1)),
    );
    final high = now.size * now.rows;
    final below = lines > 1 ? ((shown?.rows.length ?? 1) - 1) * high * times / 2 : 0.0;
    return Words(
      id: id,
      text: text,
      style: now,
      hand: shown == null ? null : _seen(shown),
      fitted: false,
      pose: Pose(
        Offset((x + w / 2) * _unit, y * _unit + below),
        turn: chosen?.pose.turn ?? 0,
        scale: times,
      ),
      size: Size(room, high * (id == noteId ? 1 : shown?.rows.length ?? 1)),
      printed: true,
    );
  }

  /// One line of [hand] on the [lines] it has; on a single one what's far too long for that is over
  /// rows that are closer together.
  static ({Hand hand, double scale}) _onLinesOf(Hand hand, double room, int lines) =>
      lines > 1 ? hand.spread(room, lines) : hand.folded(room);

  /// The letters of [one] if they're written by hand: each font has its own idea of how large that
  /// is.
  static double _inkSize(Words one) =>
      one.hand == null ? one.style.size / _factor(one.style.font) : one.style.size;

  /// What says the day, the hour or the name of a part, in the words someone wrote once: all of
  /// it, or null.
  Hand? _penned(String id, String text) =>
      pens.isEmpty || text.isEmpty || !_isPenned.contains(roleOf(id)) ? null : asPenned(text, pens);
  static const _isPenned = {'day', 'date', 'hour', 'title', 'when', 'num', 'weekday'};

  /// The signs between words that nobody has to write.
  static const _signs = {
    '.': [0.1, 9.9, 0.2, 10.1],
    ',': [0.3, 9.6, 0.3, 10.2, -0.2, 11.3],
    ':': null,
    '·': [0.1, 7.2, 0.2, 7.3],
    '-': [0.0, 7.4, 1.9, 7.2],
    '–': [0.0, 7.4, 2.8, 7.1],
    '/': [0.0, 10.8, 2.2, 3.6],
  };

  /// What [text] is made of: words and single figures. Without what's drawn anyway.
  static List<String> piecesOf(String text) => [
    for (final found in RegExp(r'[0-9]|[^0-9\s.,:·–/-]+').allMatches(text)) found[0]!,
  ];

  /// [text] out of [pens]; null when something of it isn't there.
  static Hand? asPenned(String text, Map<String, Hand> pens) {
    final row = <Stroke>[];
    var at = 0.0;
    var (first, spaced) = (true, false);
    void put(Iterable<Stroke> strokes, double before) {
      if (!first) at += spaced ? 3.4 : before;
      final all = [for (final one in strokes) one.shifted(Offset(at, 0))];
      row.addAll(all);
      at = Hand.widthOf(all);
      (first, spaced) = (false, false);
    }

    for (final found in RegExp(r'\s+|[0-9]|[.,:·–/-]|[^0-9\s.,:·–/-]+').allMatches(text)) {
      final piece = found[0]!;
      if (piece.trim().isEmpty) {
        spaced = true;
      } else if (_signs.containsKey(piece)) {
        final like = row.lastOrNull;
        final points = _signs[piece];
        put([
          for (final line
              in points == null
                  ? [
                      _signs['.']!,
                      const [0.1, 6.0, 0.2, 6.2],
                    ]
                  : [points])
            Stroke(
              nib: like?.nib ?? Nib.pen,
              color: like?.color ?? Hand.ink,
              size: like?.size ?? 1,
              points: [for (var i = 0; i < line.length; i += 2) Offset(line[i], line[i + 1])],
            ),
        ], 0.9);
      } else if (pens[Penned.keyOf(piece)] case final hand?) {
        put(hand.strokes, 1);
      } else {
        return null;
      }
    }
    return row.isEmpty ? null : Hand([row]);
  }

  /// Ink that can't be seen on dark paper is as much lighter as it takes.
  Hand _seen(Hand hand) => isDark ? hand.toned(inkSeen) : hand;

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
    Color? own,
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
    final role = roleOf(id);
    final shown = switch (_pattern[everyOne(id)]) {
      // Made for another sign than there is now.
      final Frame one when role == 'tick' && (one.form != form || one.corner != corner) =>
        fresh
                .coloured(line: () => one.line, filled: () => one.filled, wide: one.wide)
                .posed(Pose(fresh.pose.at, turn: one.pose.turn, scale: one.pose.scale))
            as Frame,
      final Frame one => (one.marked(id: id, printed: true, group: () => group) as Frame)._at(
        fresh.pose.at,
      ),
      _ => fresh,
    };
    // Round or square as the planner has it now, unless someone rounded it otherwise.
    final cornered = role == 'box' && const [_boxCorner, Frame.wholeCorner].contains(shown.corner)
        ? shown.cornered(corner, shown.square)
        : shown;
    if (own == null) return cornered;
    return cornered.coloured(
      line: () => cornered.line == null ? null : own,
      filled: () => cornered.filled == null
          ? null
          : cornered.line == null
          ? own
          : lighter(own),
    );
  }

  static const _boxCorner = 1.4;

  /// One of the small pictures, [side] large, around [at].
  Ink _icon(
    String id,
    String name, {
    required Offset at,
    required double side,
    required Color color,
    double wide = 0.55,
    String? group,
    Color? own,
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
          color: own ?? chosen?.strokes.first.color ?? color,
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

  /// The words on it that someone can write by hand once, and what each of them is there for.
  Iterable<(String role, String word)> get pennable sync* {
    for (final one in _made.values) {
      if (one is! Words || !_isPenned.contains(roleOf(one.id))) continue;
      for (final word in piecesOf(one.text)) {
        yield (roleOf(one.id), word);
      }
    }
  }

  /// [words] as they are on the page, on a line that's [row] high. [on] is how they were set out,
  /// where what's long has more than that.
  void _say(Words words, PlanSpot spot, double row, [_Laid? on]) {
    // One can be set out otherwise: where nothing's written yet, that's known as well.
    final placed = switch (_set ? _pattern[words.id] : null) {
      final Words one => _content(_flowed(one, words), words) as Words,
      _ => words,
    };
    spots[words.id] = spot;
    written[words.id] = placed;
    _highs[words.id] = row * _unit / words.pose.scale;
    if (on != null) _laid[words.id] = on;
    if (words.text.isNotEmpty || words.hand != null) _put(words);
  }

  /// How high the lines are that can be written on; in a month there's no room for that.
  final Map<String, double> _highs = {};

  /// How those were set out that can have more lines than one.
  final Map<String, _Laid> _laid = {};

  /// How many lines [slot] has on this page; those of a note are in [noteRows].
  int linesOf(String slot) => _laid[slot]?.lines ?? 1;

  /// How high what [slot] has on the page is, for a line of [Hand.high].
  double tallOf(String slot) => switch (_laid[slot]) {
    (:final lines, :final apart, :final row, needs: _, room: _) =>
      Hand.high * (1 + (lines - 1) * apart / row),
    null => Hand.high,
  };

  /// The line called [slot] for someone to write on by hand, if there is one: where [now] is, the
  /// words that are there on this page, or else where they would be.
  /// With [rows] for a note, closer together when that's more than it has lines.
  Words? lineAt(String slot, {Words? now, int rows = 1}) {
    final (high, own) = (_highs[slot], now ?? written[slot]);
    if (high == null || own == null || high <= 0) return null;
    // Larger or smaller than the others: so is its line.
    final times = _inkSize(own) / _inkSize(written[slot]!);
    final all = slot == noteId ? math.max(rows, noteRows) : 1;
    final row = high * times * (slot == noteId ? math.min(1, noteRows / all) : 1);
    final line = _asHigh(
      own.changed(hand: () => null),
      own.style.copyWith(size: row / Hand.tall, rows: Hand.tall),
      rows: all,
    );
    final down = slot == noteId ? 0.0 : _firstOf(own, row);
    return down == 0 ? line : line.changed(pose: _lower(own.pose, down));
  }

  /// How far the first line of [own] is from its middle; lines are [row] high.
  static double _firstOf(Words own, double row) =>
      own.size.height <= row * 1.05 ? 0 : (own.style.size * own.style.rows - own.size.height) / 2;

  static Pose _lower(Pose pose, double by) =>
      Pose(pose.outside(Offset(0, by)), turn: pose.turn, scale: pose.scale);

  /// That line with [hand] on it, as it will be on the page.
  Words? inkAt(String slot, Hand hand, {Words? now}) {
    final line = lineAt(slot, now: now, rows: hand.rows.length);
    if (line == null) return null;
    final Words(:style) = line;
    if (slot == noteId) return line.changed(hand: () => _seen(hand));
    final lines = linesOf(slot);
    final (hand: shown, :scale) = _onLinesOf(
      hand,
      line.size.width / (style.size * Hand.tall / Hand.high),
      lines,
    );
    final rows = shown.rows.length;
    final own = style.copyWith(
      size: style.size * scale,
      rows: lines > 1 ? Hand.tall * Lines.inkApart / scale : style.rows / scale / rows,
    );
    final high = own.size * own.rows;
    return line.changed(
      hand: () => _seen(shown),
      style: own,
      size: Size(line.size.width, high * rows),
      pose: lines > 1 ? _lower(line.pose, high * (rows - 1) / 2) : null,
    );
  }

  /// The line for letters, where [now] is: as large as they are on the page.
  Words? typedAt(String slot, Words now) {
    final line = now.hand == null ? null : lineAt(slot, now: now);
    if (line == null) return now;
    final font = line.style.copyWith(size: line.style.size * _factor(now.style.font), rows: 1.2);
    return line.changed(style: font, size: Size(line.size.width, font.size * font.rows));
  }

  /// [color] as it can be seen on this paper, for ink.
  Color inkSeen(Color color) => inkOn(_ground) == _light ? seenOn(color, _ground) : color;
  bool get isDark => inkOn(_ground) == _light;

  /// How many lines a note has on this page.
  int noteRows = 1;

  /// [own] in [style]: what's above its left corner stays there, or beside its middle where
  /// there's one line.
  static Words _asHigh(Words own, WordStyle style, {required int rows}) {
    final size = Size(own.size.width, style.size * style.rows * rows);
    final down = own.id == noteId ? (size.height - own.size.height) / 2 : 0.0;
    return own.changed(
      style: style,
      size: size,
      pose: Pose(own.pose.outside(Offset(0, down)), turn: own.pose.turn, scale: own.pose.scale),
    );
  }

  static const _left = 18.0, _right = 328.0;

  void _build() => switch (look.each) {
    PlanEach.day => _setDay(),
    PlanEach.week => _setWeek(),
    PlanEach.month => _setMonth(),
    PlanEach.year => _setYear(),
  };

  void _setDay() {
    _head(weekdayNames[plan.day.weekday - 1], wholeDate(plan.day), _dated);
    final (plans, tasks, habits) = (
      sections.contains(PlanSection.plan),
      sections.contains(PlanSection.task),
      sections.contains(PlanSection.habit) && plan.habits.isNotEmpty,
    );
    final (notes, mood) = (
      sections.contains(PlanSection.note),
      sections.contains(PlanSection.mood),
    );
    var bottom = _high - 16;
    if (mood) _moods();
    if (plans && look.hours.length > _manyHours) {
      _plans(_left, tasks || habits || notes ? _half : _right, _top, bottom);
      return _beside(_top, bottom, tasks: tasks, habits: habits, notes: notes);
    }
    // Notes and habits lie below the rest, next to each other.
    if (notes && (plans || tasks)) {
      final (across, room) = habits ? _habitRoom(_half + 16) : (1, 0.0);
      final top = bottom - math.max(_noteBand, room);
      _notes(_left, habits ? _half : _right, top, bottom);
      if (habits) _habits(_half + 16, top, across);
      bottom = top - 12;
    } else if (habits) {
      final (across, high) = _habitRoom(_left);
      final above = plans || tasks;
      _habits(_left, above ? bottom - high : _top, across);
      if (above) bottom -= high + 12;
      if (notes) _notes(_left, _right, _top + high + 12, bottom);
    } else if (notes) {
      _notes(_left, _right, _top, bottom);
    }
    if (plans) _plans(_left, tasks ? _half : _right, _top, bottom);
    if (tasks) _tasks(plans ? _half + 16 : _left, _right, _top, bottom);
  }

  static const _top = 92.0, _noteBand = 81.0;

  /// The end of the left half, and how many hours fit there above the notes.
  static const _half = _left + (_right - _left - 16) / 2;
  static const _manyHours = 16;

  /// How many habits go beside each other from [from] on, and how high they all are.
  (int, double) _habitRoom(double from) {
    final across = math.max(1, (_right - from + 6) ~/ 38);
    return (across, 34.0 + (plan.habits.length / across).ceil() * 38 - 5);
  }

  /// With so many hours those have the whole left side, and the rest is on the right.
  void _beside(
    double top,
    double bottom, {
    required bool tasks,
    required bool habits,
    required bool notes,
  }) {
    const from = _half + 16;
    final (across, high) = habits ? _habitRoom(from) : (1, 0.0);
    var room = bottom - top - (habits ? high + 12 : 0);
    // Four tasks at least, and two lines for a note; what's left is for the note.
    final written = !notes
        ? 0.0
        : tasks
        ? 27 + 27.0 * ((room - 27 - 4 * 27 - _longer(from, 27) - 12 - 27) ~/ 27).clamp(2, 8)
        : room;
    if (notes) room -= written + 12;
    var y = top;
    if (tasks) {
      _tasks(from, _right, y, y + room);
      y += room + 12;
    }
    if (habits) {
      _habits(from, y, across);
      y += high + 12;
    }
    if (notes) _notes(from, _right, bottom - written, bottom);
  }

  void _head(String title, String below, double wide) {
    _put(
      _words(
        '${_mark}day.0',
        title,
        x: _left,
        y: 31,
        w: wide,
        h: 46,
        letters: 42,
        font: look.title,
        ink: _main,
      ),
    );
    if (below.isNotEmpty) {
      _put(
        _words(
          '${_mark}date.0',
          below,
          x: _left,
          y: 55,
          w: wide,
          h: 24,
          letters: 20,
          font: look.title,
        ),
      );
    }
    final roll =
        planColours.where((one) => one.main == look.main).firstOrNull?.roll ?? rollFor(look.main);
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

  /// How wide the day and the date can be: what's right of them is for the moods.
  static const _dated = 154.0;

  void _title(PlanSection section, double x, double y, double most) =>
      _heading(section, x + 7, y + 13.5, most - 14, 18);

  /// What a part is called, above it.
  void _heading(PlanSection section, double x, double y, double most, double letters) =>
      _label(titleOf(section), look.nameOf(section), x, y, most, letters);
  static String titleOf(PlanSection section) => '${_mark}title.${section.name}';

  /// The parts that have a heading at all on the pages of [each]: on those with many days, plans
  /// and tasks are below the name of their day.
  static List<PlanSection> headedOn(PlanEach each) => [
    if (each == PlanEach.day) ...[PlanSection.plan, PlanSection.task],
    PlanSection.habit,
    PlanSection.note,
  ];

  /// On a label, its middle at [y].
  void _label(String id, String text, double x, double y, double most, double letters) {
    final pen = _penned(id, text);
    final wide = math.min(
      most,
      pen == null
          ? _wide(text, look.title) * letters * 1.16 + 2
          : pen.width * letters * Hand.tall / Hand.high + 4,
    );
    _put(
      _words(
        id,
        text,
        x: x,
        y: y,
        w: wide,
        h: letters * 4 / 3,
        letters: letters,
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
        color: _ruleOf(role)?.color ?? _line,
        size: _ruleOf(role)?.size ?? 0.8,
        points: [Offset(from, y) * _unit, Offset(to, y) * _unit],
      ),
    ]).marked(printed: true),
  );

  Stroke? _ruleOf(String role) => switch (_pattern['$_mark$role.*']) {
    Ink(:final strokes) => strokes.first,
    // Those of what's gathered are like the others.
    _ when role.startsWith(_got) => _ruleOf(role.substring(_got.length)),
    _ => null,
  };

  /// How large in a row that's so [high]. With many rows the letters fill them more: they're
  /// small enough as it is.
  static double _lettersIn(double high) =>
      math.min(18, math.max(high * 0.6, math.min(13, high * 0.78)));

  static String slotOf(int minutes) =>
      '${'${minutes ~/ 60}'.padLeft(2, '0')}${'${minutes % 60}'.padLeft(2, '0')}';

  /// As many rows as can be read: every hour of the day, and a few in between.
  static const mostRows = 30, _mostTasks = 16;

  void _plans(double left, double right, double top, double bottom) {
    _title(PlanSection.plan, left, top, right - left);
    // The hours someone wants to see, and those that something is at. An hour with something in
    // it, whatever the minute, needn't be there empty too.
    final taken = {for (final one in plan.plans) (one.begins ?? 0) ~/ 60};
    final exactly = {for (final one in plan.plans) one.begins ?? 0};
    final added = {
      for (final at in _addedHours)
        if (!exactly.contains(at)) at,
    };
    var empty = [
      ...added,
      for (final hour in look.hours)
        if (!taken.contains(hour ~/ 60) &&
            !added.contains(hour) &&
            _lineAt(PlanKind.plan, slotOf(hour)) != false)
          hour,
    ];
    // Empty ones make room first.
    final room = math.max(0, mostRows - plan.plans.length);
    if (empty.length > room) empty = empty.sublist(0, room);
    final shown = plan.plans.take(mostRows);
    more += plan.plans.length - shown.length;
    final all = <(int, PlanEntry?)>[
      for (final one in shown) (one.begins ?? 0, one),
      for (final hour in empty) (hour, null),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (all.isEmpty) return;
    final whole = all.every((row) => row.$1 % 60 == 0);
    double wide(double row) => (whole ? 23.0 : 40.0) * math.max(0.7, _lettersIn(row) / 18);
    final seen = <int, int>{};
    final rows = [
      for (final (begins, entry) in all)
        (
          slot: switch (seen[begins] = (seen[begins] ?? 0) + 1) {
            1 => slotOf(begins),
            final count => '${slotOf(begins)}_$count',
          },
          begins: begins,
          entry: entry,
        ),
    ];
    final said = [
      for (final (:slot, begins: _, :entry) in rows)
        _saidOf(
          '${_mark}say.$slot',
          entry,
          (row) => right - left - wide(row) - 5 - (entry?.remind == null ? 0 : 18),
        ),
    ];
    final from = top + 27;
    final (row: high, :bare, :sets) = _shared(said, bottom - from);
    final letters = _lettersIn(high);
    final hour = wide(high);
    var y = from;
    for (final (index, (:slot, :begins, :entry)) in rows.indexed) {
      final (one, set) = (said[index], sets[index]);
      final row = one.isBare ? bare : high;
      _rule('rule', slot, left, right, y + _highOf(set, row));
      _put(
        _words(
          '${_mark}hour.$slot',
          whole ? '${begins ~/ 60}'.padLeft(2, '0') : clockTime(begins),
          x: left,
          y: y + row / 2,
          w: hour,
          letters: math.min(letters, math.max(letters * 0.7, row * 0.92)),
          ink: _main,
        ),
      );
      _sayOn(
        one,
        set,
        PlanSpot(PlanKind.plan, entry: entry, begins: begins),
        x: left + hour + 5,
        y: y,
        row: row,
        high: high,
      );
      if (entry?.remind != null) {
        _put(
          _icon(
            '${_mark}bell.$slot',
            'bell',
            at: Offset(right - 7.5, y + row / 2),
            side: math.min(15, row * 0.7),
            color: _main,
          ),
        );
      }
      y += _highOf(set, row);
    }
  }

  /// What a line says, the top of it at [y]: on that one, or on as many as it got. [row] is how
  /// high it is, and [high] how high those are that something's written on.
  void _sayOn(
    _Said one,
    _Setting set,
    PlanSpot spot, {
    required double x,
    required double y,
    required double row,
    required double high,
  }) {
    final Words words;
    if (set.lines == 1) {
      words = _words(
        one.id,
        one.text,
        x: x,
        y: y + row / 2,
        w: one.room(row),
        h: row - 1,
        letters: _lettersIn(row),
        hand: one.hand,
        row: one.hand == null ? null : row,
      );
    } else {
      words = _onRows(one, set, x: x, y: y, row: row);
    }
    _say(words, spot, row, _laidAs(one, set, high));
  }

  static double _boxOn(double row) => math.min(23, row * 0.78);

  /// The line of a task, which goes from [left] to the side of the page.
  _Said _taskIn(int place, double left) =>
      _saidOf('${_mark}task.$place', plan.tasks[place], (row) => _right - left - _boxOn(row) - 7);

  /// How much more the tasks take on lines of [row] than one for each.
  double _longer(double left, double row) => plan.tasks.keys.fold(
    0,
    (sum, place) => sum + _highOf(_settingOf(_taskIn(place, left), row), row) - row,
  );

  void _tasks(double left, double right, double top, double bottom) {
    _title(PlanSection.task, left, top, right - left);
    final from = top + 27;
    final last = plan.tasks.keys.fold(-1, math.max);
    // Always one to write in, as long as there's room. What's long takes that of empty ones.
    final fits = math.max(1, (bottom - from - _longer(left, 32)) ~/ 32);
    final rows = [
      for (var row = 0; row < math.max(fits, last + 2); row++)
        if (plan.tasks.containsKey(row) || _lineAt(PlanKind.task, '$row') != false) row,
    ];
    if (rows.length > _mostTasks) {
      more += rows.skip(_mostTasks).where(plan.tasks.containsKey).length;
      rows.length = _mostTasks;
    }
    if (rows.isEmpty) return;
    final said = [for (final place in rows) _taskIn(place, left)];
    final (row: high, :bare, :sets) = _shared(said, bottom - from);
    var y = from;
    for (final (index, place) in rows.indexed) {
      final (one, set, entry) = (said[index], sets[index], plan.tasks[place]);
      final row = one.isBare ? bare : high;
      final box = _boxOn(row);
      _rule('line', '$place', left, right, y + _highOf(set, row));
      _box('$place', Offset(left + box / 2, y + row / 2), box, one.id, entry);
      _sayOn(
        one,
        set,
        PlanSpot(PlanKind.task, entry: entry, place: place),
        x: left + box + 7,
        y: y,
        row: row,
        high: high,
      );
      y += _highOf(set, row);
    }
  }

  /// The boxes and ticks that are a picture someone chose: on the page only where they are, how
  /// large and how turned can be changed, as with moods.
  final Set<String> _pictured = {};

  /// The box before [task], [box] large; [its]: it's one of a planner that's gathered, and looks
  /// as it does there.
  void _box(
    String slot,
    Offset at,
    double box,
    String group,
    PlanEntry? task, {
    double wide = 0.85,
    GatheredPlanner? its,
  }) {
    final done = task?.done ?? false;
    Face faceOf(Faced part) =>
        task?.boxes[part] ?? (its?.faces ?? plan.faces)[part] ?? look.usual(part);
    final (empty, tick) = (faceOf(emptyBox), faceOf(tickedBox));
    final (from, main) = (its == null ? '' : _got, _colorOf(its));
    final id = '$_mark${from}box.$slot';
    // What takes the place of the box is called like it, and so it's wherever that was put.
    if (done && tick.replaces(empty)) {
      return _picture(id, tick, at, box * (tick.line == null ? 1.4 : 1.1), group, main);
    }
    if (empty.isPlain) {
      _put(
        _frame(
          id,
          at: at,
          w: box,
          line: main,
          corner: empty.isRound ? Frame.wholeCorner : _boxCorner,
          wide: wide,
          group: group,
          own: empty.color,
        ),
      );
    } else {
      // The same for both is in grey until it's done, as a habit is. What the planner ticks with
      // itself goes over the picture, which makes room for it.
      final pale = done || empty.picture == tick.picture && empty.color == tick.chosen;
      _picture(
        id,
        empty.but(chosen: () => pale ? _pale : empty.color),
        at,
        box * (empty.line == null ? 1.3 : 1.05),
        group,
        main,
        pale: pale,
      );
    }
    if (!done) return;
    final name = '$_mark${from}tick.$slot';
    tick.isPlain
        ? _tick(name, tick, at, box, group, main, round: empty.isRound)
        : _picture(name, tick, at, box * (tick.line == null ? 1.08 : 0.86), group, main);
  }

  /// What someone chose for a box, [side] large or a little less; lines in [main] unless there's
  /// a colour for them.
  void _picture(
    String id,
    Face face,
    Offset at,
    double side,
    String group,
    Color main, {
    bool pale = false,
  }) {
    _pictured.add(id);
    final all = switch (_pattern[everyOne(id)]) {
      final Boxed one => one.pose,
      _ => null,
    };
    final pose = Pose(at * _unit, turn: all?.turn ?? 0, scale: all?.scale ?? 1);
    final wide = side * _unit;
    final name = face.line;
    _put(
      name != null
          ? Ink(
              id: id,
              strokes: _linesOf(name, wide / 240, face.chosen ?? main, math.max(0.4, side / 24)),
              pose: pose,
              size: Size.square(wide),
              group: group,
              printed: true,
            )
          : Sticker(
              id: id,
              picture: face.picture,
              pose: pose,
              size: _sized(face, wide),
              pale: pale,
              group: group,
              printed: true,
            ),
    );
  }

  /// A box that's ticked off or not yet, around zero: to choose from.
  static List<Thing> boxed(PlanLook look, {Map<Faced, Face> faces = const {}, bool done = true}) {
    final page = PlanPage(
      size: BookSize.a5.page,
      look: look.but(each: PlanEach.day, sections: const {PlanSection.task}, gathers: const []),
      days: [
        DayPlan(
          DateTime(2027),
          tasks: {
            0: PlanEntry(id: '', planner: '', day: DateTime(2027), kind: PlanKind.task, done: done),
          },
          faces: faces,
        ),
      ],
    );
    final box = page.made['${_mark}box.0']! as Boxed;
    return [
      for (final one in [box, ?page.made['${_mark}tick.0']]) one.moved(box.pose.at, Offset.zero),
    ];
  }

  /// What the planner puts in a box itself.
  void _tick(
    String id,
    Face face,
    Offset at,
    double box,
    String group,
    Color color, {
    required bool round,
  }) {
    Frame form(FrameForm form, double side) => _frame(
      id,
      at: at,
      w: box * side,
      form: form,
      fill: color,
      wide: 0.6,
      corner: round ? Frame.wholeCorner : 0.8,
      group: group,
      own: face.chosen,
    );
    final sign = face.tick ?? PlanTick.check;
    final tick = switch (sign) {
      PlanTick.check || PlanTick.cross || PlanTick.shell => _icon(
        id,
        sign.name,
        at: at,
        side: box * (sign == PlanTick.shell ? 0.98 : 0.86),
        color: color,
        wide: 1,
        group: group,
        own: face.chosen,
      ),
      PlanTick.heart => form(FrameForm.heart, 0.62),
      PlanTick.star => form(FrameForm.star, 0.7),
      PlanTick.full => form(FrameForm.box, 0.58),
    };
    _put(tick);
  }

  void _habits(double left, double top, int across) {
    _title(PlanSection.habit, left, top, _right - left);
    for (final (index, (habit, done)) in plan.habits.indexed) {
      final at = Offset(left + 16.5 + index % across * 38, top + 34 + 16.5 + index ~/ across * 38);
      _face(habit.id, plan.habitFace(habit), at, felt: done ? true : null);
    }
  }

  void _notes(double left, double right, double top, double bottom) {
    _title(PlanSection.note, left, top, right - left);
    _lined(left, right, top + 27, bottom, 27);
  }

  /// The lines of the note, [gap] apart.
  void _lined(double left, double right, double from, double bottom, double gap) {
    final lines = math.max(1, ((bottom - from) / gap).round());
    for (var line = 0; line < lines; line++) {
      _rule('under', '$line', left, right, from + gap * (line + 1));
    }
    noteRows = lines;
    final hand = plan.note?.hand;
    _say(
      hand == null
          ? _onLines(plan.note?.text ?? '', left, right - left, from, lines, gap)
          : _inkLines(hand, left, right - left, from, lines, gap),
      PlanSpot(PlanKind.note, entry: plan.note, place: 0),
      gap,
    );
  }

  /// A note in someone's own hand. With more rows than there are lines they're closer together.
  Words _inkLines(Hand hand, double x, double w, double top, int lines, double gap) {
    final row = gap * math.min(1, lines / hand.rows.length);
    final words = _words(
      noteId,
      plan.note?.text ?? '',
      x: x,
      y: top + row / 2,
      w: w,
      letters: 1,
      hand: hand,
      row: row,
    );
    // They stay on the lines, however large someone writes.
    final style = words.style.copyWith(rows: _round(row * _unit / words.style.size));
    return _asHigh(words, style, rows: hand.rows.length);
  }

  /// Written on the lines, which are [gap] apart, or closer together when it's more than fits on
  /// them.
  Words _onLines(String text, double x, double w, double top, int lines, [double gap = 27]) {
    final words = _words(noteId, '', x: x, y: top, w: w, letters: gap * 2 / 3).changed(text: text);
    final style = words.style;
    // How many rows it takes in letters of [size].
    int rowsIn(double size) => _rowsOf(text, style.font, w / words.pose.scale * 0.93 / size);

    var letters = style.size / _factor(style.font) / _unit;
    var rows = rowsIn(letters);
    // On each line while that goes, and in between them after that; but not so small that it
    // can't be read.
    var apart = gap;
    for (var closer = 2; rows * apart > lines * gap + 1 && closer < 4; closer++) {
      apart = gap * 2 / (closer + 1);
      letters = math.min(letters, apart * 0.84);
      rows = rowsIn(letters);
    }
    final most = (lines * gap + 1) ~/ apart;
    final shown = _begin(text, style.font, w / words.pose.scale * 0.93 / letters, most);
    rows = math.min(rows, most);
    final size = _round(letters * _factor(style.font) * _unit);
    final high = apart * rows;
    return words.changed(
      text: shown,
      style: style.copyWith(size: size, rows: _round(apart * _unit / size)),
      size: Size(words.size.width, high * _unit),
      pose: Pose(
        Offset(words.pose.at.dx, (top + high / 2 + (apart - gap * 20 / 27) * 0.12) * _unit),
        turn: words.pose.turn,
        scale: words.pose.scale,
      ),
    );
  }

  static const noteId = '${_mark}note.0';

  /// How many rows [text] takes when one has room for so many letters, as wide as they're high.
  static int _rowsOf(String text, String font, double room) =>
      text.split('\n').fold(0, (sum, line) => sum + math.max(1, (_wide(line, font) / room).ceil()));

  /// What of [text] goes in [most] rows: all of it, or how it begins.
  static String _begin(
    String text,
    String font,
    double room,
    int most, [
    int Function(String text, String font, double room) rowsOf = _rowsOf,
  ]) {
    if (rowsOf(text, font, room) <= most) return text;
    var (from, to) = (0, text.length);
    while (from < to) {
      final half = (from + to + 1) ~/ 2;
      rowsOf('${text.substring(0, half)}…', font, room) <= most ? from = half : to = half - 1;
    }
    // Between two words, if there's a space nearby; and never within one sign.
    final space = text.lastIndexOf(RegExp(r'\s'), from);
    var end = space > from * 0.6 ? space : from;
    if (end > 0 && end < text.length && text.codeUnitAt(end) & 0xFC00 == 0xDC00) end--;
    return '${text.substring(0, end).replaceFirst(RegExp(r'[\s.,;:…]+$'), '')}…';
  }

  /// Whether [shown] is all of [text], or how it begins.
  static bool _isOf(String shown, String text) =>
      shown == text ||
      shown.length > 1 &&
          shown.endsWith('…') &&
          text.startsWith(shown.substring(0, shown.length - 1));

  /// [own] is where someone wants the note: as much of it as there's paper below.
  Words _noted(Words own, Words fresh) {
    if (own.hand != null || fresh.hand != null) return _handed(own, fresh);
    final text = plan.note?.text;
    if (text == null) return _retold(own, fresh.text);
    final Words(:style, :size, :pose) = own;
    final letter = style.size / _factor(style.font) + style.spacing * style.size;
    final row = style.size * style.rows * pose.scale;
    final top = pose.at.dy - size.height * pose.scale / 2;
    final most = math.max(1, (this.size.height - 3 - top) ~/ row);
    return _retold(own, _begin(text, style.font, size.width * 0.94 / letter, most));
  }

  static const _moodY = 41.0, _moodsApart = 30.4;

  /// How wide the circle of a mood is; that of the chosen one is a little larger.
  static const _moodWide = 25.0, _feltWide = 29.0, habitWide = 33.0;

  /// The lines of a mood while another one is chosen.
  static const _notFelt = Color(0xFFBDB5AB);

  /// Beside the day, one after the other.
  void _moods() {
    for (final (index, mood) in DayMood.values.indexed) {
      final before = DayMood.values.length - 1 - index;
      _face(
        mood.name,
        plan.moodFace(mood),
        Offset(_right - _moodWide / 2 - before * _moodsApart, _moodY),
        felt: plan.mood == null ? null : plan.mood == mood,
      );
    }
  }

  /// A mood or a habit at [at]. How it looks is said by [face]; only where it is, how large and
  /// how turned can be changed on the page.
  void _face(Faced name, Face face, Offset at, {required bool? felt}) {
    final all = switch (_pattern['$_mark${moodCalled(name) == null ? 'habit' : 'mood'}.*']) {
      final Frame one => one.pose,
      _ => null,
    };
    facedThings(
      name,
      face,
      felt: felt,
      main: _main,
      pale: _pale,
      pose: Pose(at * _unit, turn: all?.turn ?? 0, scale: all?.scale ?? 1),
      unit: _unit,
    ).forEach(_put);
  }

  /// A mood or a habit in its circle. [felt]: it's the mood that was chosen, or a habit that was
  /// kept up; not when it's another mood; null as long as there's nothing to say about it. With
  /// [shown] it's only what stands for the habit, and it's [wide] instead of as wide as usual.
  static List<Boxed> facedThings(
    Faced name,
    Face face, {
    required bool? felt,
    required Color main,
    Color pale = _notFelt,
    Pose pose = const Pose(Offset.zero),
    double unit = 1,
    double? wide,
    bool shown = false,
  }) {
    final isMood = moodCalled(name) != null;
    final chosen = felt ?? false;
    final side = (wide ?? (isMood ? (chosen ? _feltWide : _moodWide) : habitWide)) * unit;
    final thin = wide == null ? 1.0 : math.max(0.4, wide / (isMood ? _feltWide : habitWide));
    final group = '$_mark${isMood ? 'feel' : 'daily'}.$name';
    final id = '$_mark${isMood ? 'face' : 'icon'}.$name';
    final line = felt == false ? pale : face.color ?? main;
    final full = face.chosen ?? main;
    final drawn = face.line;
    return [
      Frame(
        id: '$_mark${isMood ? 'mood' : 'habit'}.$name',
        form: FrameForm.circle,
        pose: pose,
        size: Size.square(side),
        line: chosen
            ? full
            : isMood && drawn == null
            ? null
            : line,
        filled: !chosen
            ? null
            : drawn == null
            ? lighter(full)
            : full,
        wide: wide != null
            ? 0.6
            : isMood
            ? 0.8
            : 0.85,
        group: group,
        printed: true,
      ),
      if (drawn != null)
        _drawn(id, drawn, pose, side, chosen ? _seenOn(full) : line, group, thin)
      else
        Sticker(
          id: id,
          picture: face.picture,
          pose: pose,
          size: _sized(face, side),
          // Each habit speaks for itself: in grey until it's ticked.
          pale: isMood ? felt == false : !chosen && !shown,
          group: group,
          printed: true,
        ),
    ];
  }

  /// Emoji fill the picture they're in; around a sticker there's an edge.
  static Size _sized(Face face, double wide) {
    final side = wide * (face.sign == null ? 0.92 : 0.8);
    return face.ratio > 1 ? Size(side / face.ratio, side) : Size(side, side * face.ratio);
  }

  /// White or dark, whatever is seen best on [color].
  static Color _seenOn(Color color) =>
      color.computeLuminance() < 0.36 ? const Color(0xFFFFFFFF) : const Color(0xFF2B211B);

  /// Something drawn with lines, in a box as large as its circle: so another one is in the same
  /// place, whatever it is.
  static Ink _drawn(
    String id,
    String name,
    Pose pose,
    double wide,
    Color color,
    String group, [
    double thin = 1,
  ]) {
    final isFace = DayMood.values.asNameMap().containsKey(name);
    final scale = wide * (isFace ? 1.08 : 0.6) / 240;
    return Ink(
      id: id,
      // In a small circle the lines are thinner as well.
      strokes: _linesOf(name, scale, color, (isFace ? 0.8 : 0.6) * thin),
      pose: pose,
      size: Size.square(wide * 0.8),
      group: group,
      printed: true,
    );
  }

  static List<Stroke> _linesOf(String name, double scale, Color color, double wide) => [
    for (final line in planIcons[name] ?? planIcons['star']!)
      Stroke(
        nib: Nib.rule,
        color: color,
        size: wide / Nib.rule.size,
        points: [
          for (var i = 0; i < line.length; i += 2) Offset(line[i] * scale, line[i + 1] * scale),
        ],
      ),
  ];

  /// Whether what's on the page is, or was, a picture for a box: that looks as [fresh] says now.
  bool _wasPicture(Boxed own, Boxed fresh) =>
      _boxes.contains(roleOf(fresh.id)) &&
      (_pictured.contains(fresh.id) ||
          own is Sticker ||
          own is Ink && (roleOf(own.id).endsWith('box') || !isSign(own)));
  static const _boxes = {'box', 'tick', '${_got}box', '${_got}tick'};

  /// Whether [ink] is one of the signs the planner puts in a box itself, whatever its colour.
  static bool isSign(Ink ink) => const ['check', 'cross', 'shell'].any((name) {
    final lines = planIcons[name]!;
    return lines.length == ink.strokes.length &&
        lines.indexed.every((one) => one.$2.length == ink.strokes[one.$1].points.length * 2);
  });

  /// [own] as it looks now, for what's in it or goes along with it.
  Boxed _asNow(Boxed own, Boxed fresh) => isFace(fresh.id)
      ? _felt(own, fresh) as Boxed
      : _wasPicture(own, fresh)
      ? _placed(own, fresh) as Boxed
      : own;

  /// A mood or a habit where and how large someone wants it, and for the rest as it is now.
  Thing _felt(Boxed own, Boxed fresh) {
    // Longer or wider than the circle was, whether it was the chosen one then or not.
    double side(double own, double fresh) =>
        fresh > 0 &&
            !const [
              _moodWide,
              _feltWide,
              habitWide,
              _weekMood,
              _monthMood,
              _yearMood,
            ].any((one) => (one * _unit - own).abs() < 0.05)
        ? own
        : fresh;
    final now = switch (fresh) {
      final Frame frame => frame.sized(
        Size(side(own.size.width, frame.size.width), side(own.size.height, frame.size.height)),
        frame.pose,
      ),
      _ => fresh,
    };
    return _placed(own, now);
  }

  /// [now] where [own] is.
  static Thing _placed(Boxed own, Boxed now) => now
      .posed(own.pose)
      .marked(
        locked: own.locked,
        printed: own.printed,
        flow: () => own.flow,
        // One that was taken out of its circle stays apart.
        group: () => own.group?.startsWith(_mark) ?? false ? now.group : own.group,
      );

  // --------------------------------------------------------------- pages from before ----

  /// Where things were before the moods went to the top. What someone only coloured then has
  /// that place as its own, and goes to the new one all the same.
  late final Map<String, Offset> _before = () {
    if (look.each != PlanEach.day) return const <String, Offset>{};
    final below = sections.contains(PlanSection.note) || sections.contains(PlanSection.mood);
    final (plans, tasks) = (
      sections.contains(PlanSection.plan),
      sections.contains(PlanSection.task),
    );
    final alone = !plans && !tasks && !_made.keys.any((id) => roleOf(id) == 'habit');
    final high = alone ? _high - 16 - _top : _noteBand;
    final left = sections.contains(PlanSection.note) ? _right - 89 : _left;
    final from = plans ? _half + 16 : _left;
    final bottom = _high - 16 - (below ? _noteBand + 12 : 0);
    final (across, room) = _habitRoom(from);
    final top = tasks ? bottom - room : _top;
    return {
      '${_mark}day.0': const Offset(97, 38),
      '${_mark}date.0': const Offset(254, 40),
      for (final (index, mood) in const [DayMood.happy, DayMood.fine, DayMood.low].indexed)
        for (final role in ['mood', 'face'])
          '$_mark$role.${mood.name}': Offset(left + 13.5 + index * 31, _high - 16 - high + 50),
      for (final (index, (habit, _)) in plan.habits.indexed)
        for (final role in ['habit', 'icon'])
          '$_mark$role.${habit.id}': Offset(
            from + 16.5 + index % across * 38,
            top + 50.5 + index ~/ across * 38,
          ),
      '${_mark}title.habit': Offset(from, top + 13.5),
    };
  }();

  Thing _broughtAlong(Thing own) {
    final (before, now) = (_before[own.id], _made[own.id]);
    if (before == null || own is! Boxed || now is! Boxed) return own;
    final away = own.pose.at / _unit - before;
    final isTitle = roleOf(own.id) == 'title';
    final beside = isTitle ? away.dx < 0 || away.dx > 80 : away.dx.abs() > 4;
    if (beside || away.dy.abs() > 4) return own;
    final placed = own.posed(Pose(now.pose.at, turn: own.pose.turn, scale: own.pose.scale));
    return switch (placed) {
      final Words words when roleOf(own.id) == 'date' => words.changed(
        style: words.style.copyWith(align: TextAlign.left),
      ),
      _ => placed,
    };
  }

  // ------------------------------------------------- what someone made of it, over that ----

  /// How high a line of [one] is, which is written by hand: also when it's over more of them, or
  /// over rows that are closer together.
  static double _lineOf(Words one) {
    final Words(:style, :hand) = one;
    final isSpread = style.rows < Hand.tall * (Lines.inkApart + 0.04);
    return style.size * (isSpread ? Hand.tall : style.rows * (hand?.rows.length ?? 1));
  }

  /// [own] with what's written now: by hand where it was typed before, or the other way round,
  /// it's about as large as it was, and in the same place.
  static Words _handed(Words own, Words fresh) {
    final hand = fresh.hand;
    if (hand == null) {
      final typed = own.style.copyWith(
        size: _round(own.style.size * _factor(own.style.font)),
        rows: fresh.style.rows,
      );
      return _retold(
        _asHigh(own.changed(text: '', hand: () => null, style: typed), typed, rows: 1),
        fresh.text,
      );
    }
    final now = own.changed(text: fresh.text, hand: () => hand);
    if (own.hand != null && own.hand!.rows.length == hand.rows.length) return now;
    // As much larger or smaller than the others as it was.
    final line = own.hand == null ? _inkSize(own) * Hand.tall : _lineOf(own);
    final style = own.style.copyWith(
      size: _round(line * fresh.style.size / _lineOf(fresh)),
      rows: fresh.style.rows,
    );
    return _asHigh(now, style, rows: hand.rows.length);
  }

  /// Days and headings someone wrote once look everywhere as they wrote them; but not what they
  /// put in the place of those.
  Thing _content(Thing own, Thing fresh) => switch ((_contentOf(own, fresh), fresh)) {
    (final Words now, final Words fresh)
        when (now.hand != null || fresh.hand != null) &&
            now.text == fresh.text &&
            !Hand.same(now.hand, fresh.hand) =>
      _handed(now, fresh),
    (final now, _) => now,
  };

  /// [own], with what [fresh] says: someone changed how it looks, never what's planned.
  Thing _contentOf(Thing own, Thing fresh) => switch ((own, fresh)) {
    (final Boxed own, final Boxed fresh) when isFace(fresh.id) || _wasPicture(own, fresh) => _asNow(
      own,
      fresh,
    ),
    (final Words own, final Words fresh) when fresh.id == noteId =>
      own.flow == Flow.all ? own : _noted(own, fresh),
    (final Words own, final Words fresh)
        when look.each != PlanEach.day && (isWritten(fresh.id) || _isSaid(fresh.id)) =>
      _shortened(own, fresh),
    (final Ink own, final Ink fresh) when roleOf(fresh.id) == 'grid' => Wide._ruled(own, fresh),
    (final Words own, final Words fresh)
        when _written.contains(roleOf(fresh.id)) || isDated(fresh.id) =>
      _retold(own, fresh.text),
    _ => own,
  };

  /// [own] with other words in it, as wide as it was and from the same corner on.
  static Words _retold(Words own, String text) {
    if (text == own.text) return own;
    if (own.hand != null) return own.changed(text: text);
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

  /// [thing] where it belongs when the box it's in was moved from [from] to [to].
  static Thing _along(Thing thing, Boxed from, Boxed to) => thing.moved(
    from.pose.at,
    to.pose.at,
    scale: to.pose.scale / from.pose.scale * to.size.width / from.size.width,
    turn: to.pose.turn - from.pose.turn,
  );

  /// What a thing lies in and goes along with: a tick in its box, a face or a sign in its circle.
  static String? _holderOf(String id) => switch (roleOf(id)) {
    'tick' || 'gottick' => id.replaceFirst('tick', 'box'),
    'face' || 'gotface' => id.replaceFirst('face', 'mood'),
    'icon' || 'goticon' => id.replaceFirst('icon', 'habit'),
    _ => null,
  };

  /// [thing] where it belongs when what it lies in is one of [own].
  Thing _heldIn(String holder, Thing thing, Map<String, Thing> all, Map<String, Thing> own) =>
      switch ((all[holder], own[holder])) {
        (final Boxed from, final Boxed to) => _along(thing, from, _asNow(to, from)),
        _ => thing,
      };

  // ------------------------------------------------------------ what goes along with a row ----

  /// Where a thing begins: words keep their upper left corner, whatever is done to them.
  static Offset _startOf(Boxed one) =>
      one is Words ? one.pose.outside(-one.size.center(Offset.zero)) : one.pose.at;

  static bool _isUpright(Boxed one, Boxed other) =>
      (one.pose.turn - other.pose.turn).abs() < 0.003 &&
      (one.pose.scale - other.pose.scale).abs() < 0.005;

  /// How [own] goes along with where it belongs: only somewhere else than [expected] it's where
  /// someone wants it. In another colour, font or size it's still at its hour.
  static Flow? _flowOf(Thing own, Thing expected) {
    if (own is! Boxed || expected is! Boxed) return null;
    final upright = _isUpright(own, expected);
    final away = upright ? _startOf(own) - _startOf(expected) : own.pose.at - expected.pose.at;
    if (away.distance > 0.12) return null;
    bool near(double one, double other) => (one - other).abs() < 0.1;
    final whole =
        upright &&
        switch ((own, expected)) {
          (final Words own, final Words expected) =>
            near(own.size.width, expected.size.width) &&
                near(own.style.size, expected.style.size) &&
                near(own.style.rows, expected.style.rows),
          (final Frame own, final Frame expected) =>
            near(own.size.width, expected.size.width) &&
                near(own.size.height, expected.size.height),
          (final Ink own, final Ink expected) => own.strokes.length == expected.strokes.length,
          _ => false,
        };
    return whole ? Flow.all : Flow.place;
  }

  /// [own] where [fresh] is now, when it goes along with that.
  static Thing _flowed(Thing own, Thing fresh) {
    if (own.flow == null || own is! Boxed || fresh is! Boxed) return own;
    if (own.flow == Flow.all) {
      switch ((own, fresh)) {
        case (final Frame own, final Frame fresh) when !isFace(own.id):
          return own.sized(fresh.size, fresh.pose);
        case (final Ink own, final Ink fresh) when !isFace(own.id):
          Stroke like(int index) => own.strokes[index < own.strokes.length ? index : 0];
          return own
              .keeping([
                for (final (index, stroke) in fresh.strokes.indexed)
                  Stroke(
                    nib: like(index).nib,
                    color: like(index).color,
                    size: like(index).size,
                    points: stroke.points,
                  ),
              ], size: fresh.size)
              .posed(fresh.pose);
        case (final Words own, final Words fresh):
          return _asLargeAs(own, fresh);
        default:
      }
    }
    final by = _isUpright(own, fresh)
        ? _startOf(fresh) - _startOf(own)
        : fresh.pose.at - own.pose.at;
    return own.posed(Pose(own.pose.at + by, turn: own.pose.turn, scale: own.pose.scale));
  }

  /// [own] as large as [fresh], in its own font and colour. What the planner says is in it; an
  /// hour or a heading that someone wrote over stays that.
  static Words _asLargeAs(Words own, Words fresh) {
    final says = _written.contains(roleOf(fresh.id)) || isDated(fresh.id);
    if (fresh.hand != null && (says || own.text == fresh.text)) {
      return own.changed(
        text: fresh.text,
        hand: () => fresh.hand,
        style: own.style.copyWith(size: fresh.style.size, rows: fresh.style.rows),
        size: fresh.size,
        pose: fresh.pose,
      );
    }
    var size = fresh.style.size;
    if (fresh.hand == null &&
        (own.style.font != fresh.style.font || own.style.bold != fresh.style.bold)) {
      // Another font can be wider: it has to go in as many rows.
      final rows = math.max(1, (fresh.size.height / (fresh.style.size * fresh.style.rows)).round());
      final letter = size / _factor(own.style.font) + own.style.spacing * size;
      final needs = _wide(fresh.text, own.style.font) * letter / 0.94 / fresh.size.width;
      if (needs > rows) size = _round(size * math.max(0.6, rows / needs));
    }
    final now = own.changed(
      text: fresh.text,
      hand: () => null,
      style: own.style.copyWith(size: size, rows: fresh.style.rows),
      size: fresh.size,
      pose: fresh.pose,
    );
    return says ? now : _retold(now, own.text);
  }

  /// What someone changed on a page, by its name, where it is now that the page is set out like
  /// this; [marks] are those of its paper. What a thing lies in comes first.
  Map<String, Thing> _nowOf(Map<String, Thing> own, Set<String> marks) {
    final now = {...own};
    for (final id in made.keys) {
      if (own[id] case final one?) {
        final expected = _expected(id, now);
        final thing = _called(_broughtAlong(one), expected, marks);
        final flow = thing.flow ?? _flowBefore(thing, expected) ?? _flowOf(thing, expected);
        now[id] = _flowed(thing.marked(flow: () => flow), expected);
      }
    }
    return now;
  }

  // ---- headings

  /// Among what's gone, for a heading that someone moved or coloured: it says what the planner
  /// calls that part. Without it they wrote something else there, and that stays.
  static const _told = '${_mark}told.';
  static String _toldMark(String title) => '$_told${title.split('.').last}';
  static bool _isPlannedTitle(String id) => isPlanned(id) && roleOf(id) == 'title';

  /// The marks for the headings among [things].
  Set<String> _toldBy(Iterable<Thing> things) => {
    for (final one in things)
      if (one is Words && _isPlannedTitle(one.id))
        if (_made[one.id] case Words(:final text) when text == one.text) _toldMark(one.id),
  };

  /// [own] with what that part is called now, unless they wrote something else there.
  static Thing _called(Thing own, Thing fresh, Set<String> marks) {
    if (own is! Words || fresh is! Words) return own;
    if (!_isPlannedTitle(own.id) || own.text == fresh.text) return own;
    if (!marks.contains(_toldMark(own.id))) return own;
    final Words(:style, :size, :pose) = own;
    final wide =
        size.width * _wide(fresh.text, style.font) / math.max(0.1, _wide(own.text, style.font));
    return own.changed(
      text: fresh.text,
      size: Size(wide, size.height),
      pose: Pose(
        pose.outside(Offset((wide - size.width) / 2, 0)),
        turn: pose.turn,
        scale: pose.scale,
      ),
    );
  }

  /// Drawings of habits had their own middle once, a little beside that of their circle.
  static Flow? _flowBefore(Thing own, Thing expected) =>
      own is Ink &&
          expected is Boxed &&
          isFaced(own.id) &&
          (own.size.width - own.size.height).abs() > 0.05 &&
          (own.pose.at - expected.pose.at).distance < 1.6
      ? Flow.place
      : null;

  /// How [one], which is as it is on the page, goes along when the page is set out by another
  /// pattern or by none: where the one there is now has put it by hand, it stays.
  Flow? _flowBeside(Thing one) {
    final below = _set ? _pattern[one.id] : null;
    if (below == null) return one.printed ? null : one.flow;
    if (one.printed) return below.flow;
    if (one.flow == null || below.flow == null) return null;
    return one.flow == Flow.all && below.flow == Flow.all ? Flow.all : Flow.place;
  }

  /// Everything that belongs to the planner, as it's set out for this day.
  late final Map<String, Thing> made = () {
    final placed = <String, Thing>{};
    if (_set) {
      for (final MapEntry(key: id, value: thing) in _made.entries) {
        if (_pattern[id] case final own?) {
          final fresh = switch (_holderOf(id)) {
            final holder? => _heldIn(holder, thing, _made, placed),
            _ => thing,
          };
          placed[id] = _flowed(_called(_broughtAlong(own), fresh, pattern.paper.gone), fresh);
        }
      }
    }
    return {
      for (final MapEntry(key: id, value: thing) in _made.entries)
        id: switch ((placed[id], _holderOf(id))) {
          (final own?, _) => _content(own, thing).marked(printed: true),
          (_, final holder?) => _heldIn(holder, thing, _made, placed),
          _ => thing,
        },
    };
  }();

  /// How it is on a page where someone changed [own] of them.
  Thing _expected(String id, Map<String, Thing> own) => switch (_holderOf(id)) {
    final holder? => _heldIn(holder, made[id]!, made, own),
    _ => made[id]!,
  };

  /// The same but for what's lost when it's written down, or when it was taken along with
  /// something else.
  static bool _alike(Thing one, Thing other) {
    if (one.flow != null || other.flow != null) {
      return _alike(one.marked(flow: () => null), other.marked(flow: () => null));
    }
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

  /// Whether [one] is where [other] is and looks like it, whatever they say.
  static bool _isSet(Words one, Words other) {
    Offset corner(Words of) => of.pose.outside(-of.size.center(Offset.zero));
    return (corner(one) - corner(other)).distance < 0.1 &&
        (one.size.width - other.size.width).abs() < 0.05 &&
        (one.pose.turn - other.pose.turn).abs() < 0.003 &&
        (one.pose.scale - other.pose.scale).abs() < 0.005 &&
        one.locked == other.locked &&
        one.group == other.group &&
        '${one.style.toJson()}' == '${other.style.toJson()}';
  }

  static Map<String, Thing> _ownOn(Leaf leaf) => {
    for (final one in leaf.things)
      if (isPlanned(one.id) && !one.printed) one.id: one,
  };

  /// Among what's gone: the page has another paper than the others.
  static const _ownPaper = '${_mark}paper';

  /// Among what's gone as well, where the paper or anything on it is someone's own: which colours
  /// that was made for. So it's known what has to have others when the planner has, or the paper.
  static const _madeFor = '${_mark}for.';
  static PlanTones? _tonesOf(Paper? paper) {
    final mark = paper?.gone.where((id) => id.startsWith(_madeFor)).firstOrNull;
    if (mark == null) return null;
    final all = [
      for (final one in mark.substring(_madeFor.length).split('.'))
        if (int.tryParse(one, radix: 16) case final value?) Color(value),
    ];
    return all.length == 3 ? (paper: all[0], main: all[1], soft: all[2]) : null;
  }

  static Set<String> _withMark(Set<String> gone, PlanTones? tones) => {
    for (final id in gone)
      if (!id.startsWith(_madeFor)) id,
    if (tones case (:final paper, :final main, :final soft))
      _madeFor +
          [
            for (final one in [paper, main, soft]) one.toARGB32().toRadixString(16),
          ].join('.'),
  };

  /// The colour of a [paper] that's another than in the rest of the planner, as long as what's on
  /// it was made for that.
  static Color? groundOf(Paper? paper) =>
      paper != null && paper.gone.contains(_ownPaper) ? _tonesOf(paper)?.paper ?? paper.look : null;

  /// [paper], for everything on it to be made for it.
  static Paper madeFor(Paper paper) => switch (_tonesOf(paper)) {
    final tones? => paper.without(
      _withMark(paper.gone, (paper: paper.look, main: tones.main, soft: tones.soft)),
    ),
    _ => paper,
  };

  /// [paper] with the mark of what it's made for now, if anything there is someone's [own].
  Paper _marked(Paper paper, {required bool own}) =>
      paper.without(_withMark(paper.gone, own || paper.gone.contains(_ownPaper) ? _tones : null));

  /// Whether anything is gone from [paper], or is another there: not only what we note by it.
  static bool isLess(Paper paper) =>
      paper.gone.any((id) => !id.startsWith(_told) && !id.startsWith(_madeFor));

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
    final own = _nowOf({
      for (final one in _toned(_ownOn(now).values, _tonesOf(now.paper))) one.id: one,
    }, now.paper.gone);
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
    final laid = _paperOf(now);
    return Leaf(
      paper: _marked(laid.without({...laid.gone, ..._toldBy(own.values)}), own: own.isNotEmpty),
      things: things,
    );
  }

  /// What was done to the page by hand. [leaf] with those that were changed marked as someone's
  /// own; what's written there otherwise now, by its name, null when it was taken away; and the
  /// rows whose tick was taken away.
  ({Leaf leaf, Map<String, String?> said, List<String> undone}) changedOn(Leaf leaf) {
    final here = {for (final one in leaf.things) one.id: one};
    final said = <String, String?>{};
    final undone = <String>[];
    final gone = {...leaf.paper.gone}
      ..removeWhere((id) => here.containsKey(id) || id.startsWith(_told));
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
        undone.add(id.split('.').last);
      } else if (!(_set && pattern.paper.gone.contains(id))) {
        gone.add(id);
      }
    }
    final own = _ownOn(leaf);
    final things = <Thing>[];
    for (var thing in leaf.things) {
      if (!isPlanned(thing.id)) {
        things.add(thing);
        continue;
      }
      if (thing is Words && _written.contains(roleOf(thing.id))) {
        final before = switch (made[thing.id]) {
          final Words one => one,
          _ => null,
        };
        final text = thing.text.trim();
        // Of a long note only how it begins is there: that isn't what it says now. Nor is it of
        // anything else where many days are on a page.
        final long = thing.id == noteId || look.each != PlanEach.day
            ? spots[thing.id]?.entry?.text
            : null;
        final there = spots[thing.id]?.entry;
        final other = there != null && (thing.hand == null) != (there.hand == null);
        if (long == null || thing.hand != null
            ? text != (before?.text ?? '')
            : !_isOf(text, long)) {
          said[thing.id] = text;
        } else if (other && text.isNotEmpty && look.each != PlanEach.month) {
          said[thing.id] = text;
        }
        // Only other words in it: it's still where all of them are.
        if (before != null && thing.printed && _isSet(thing, before)) {
          thing = before;
        } else if (before != null &&
            long != null &&
            _isOf(text, long) &&
            _flowOf(thing, before) != Flow.all) {
          thing = thing.id == noteId ? _noted(thing, before) : _shortened(thing, before);
        }
      }
      if (!made.containsKey(thing.id)) {
        things.add(thing);
        continue;
      }
      final expected = _expected(thing.id, own);
      final same = thing.printed && _alike(expected, thing);
      if (!same) own[thing.id] = thing;
      final flow = _flowOf(thing, expected);
      things.add(same ? thing : thing.marked(printed: false, flow: () => flow));
    }
    gone.addAll(_toldBy(things.where((one) => !one.printed)));
    // What was made for other colours before says so until it's set out anew.
    final tones = own.isEmpty && !gone.contains(_ownPaper) ? null : _tonesOf(leaf.paper) ?? _tones;
    return (
      leaf: Leaf(paper: leaf.paper.without(_withMark(gone, tones)), things: things),
      said: said,
      undone: undone,
    );
  }

  /// [leaf] as the pages after it are to be set out: where everything of the planner is on it,
  /// and what isn't there. What someone put on it stays on that page alone.
  Leaf asPattern(Leaf leaf) {
    final (leaf: changed, said: _, undone: _) = changedOn(leaf);
    final now = Leaf(paper: changed.paper, things: _toned(changed.things, _tonesOf(changed.paper)));
    final here = {for (final one in now.things) one.id: one};
    final told = {
      for (final id in here.keys)
        if (_isPlannedTitle(id)) _toldMark(id),
    };
    return Leaf(
      paper: _marked(
        now.paper.without({
          ..._over(now.paper.gone, [
            if (_set)
              ...pattern.paper.gone.where((id) => !here.containsKey(id) && !told.contains(id)),
          ]),
          ..._toldBy(now.things),
        }, since: plan.day),
        own: true,
      ),
      things: [
        for (final one in _patterns)
          if (one.id == everyOne(one.id) ||
              _set && !here.containsKey(one.id) && !now.paper.gone.contains(one.id))
            one,
        for (final one in now.things)
          if (isPlanned(one.id) && (!one.printed || _set && _pattern.containsKey(one.id)))
            one.marked(printed: true, flow: () => _flowBeside(one)),
      ],
    );
  }

  /// [leaf] with what it has from the pattern as its own: that's about to be another one.
  Leaf asOwn(Leaf leaf) {
    final now = over(leaf);
    return Leaf(
      paper: _marked(
        now.paper.without({
          ..._over(
            now.paper.gone,
            _set
                ? pattern.paper.gone.where(
                    (id) => !id.startsWith(_told) && !now.things.any((one) => one.id == id),
                  )
                : const [],
          ),
          // Those that are its own from now on.
          ..._toldBy(
            now.things.where((one) => !one.printed || _set && _pattern.containsKey(one.id)),
          ),
        }),
        own: true,
      ),
      things: [
        for (final one in now.things)
          _set && isPlanned(one.id) && _pattern.containsKey(one.id)
              ? one.marked(printed: false, flow: () => _flowBeside(one))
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
      final near = own.flow != null || (own.pose.at - all.pose.at).distance < 0.05;
      final said = switch ((own, all)) {
        // What someone wrote in place of an hour, or above a part.
        (final Words own, final Words all) when own.text != all.text => _retold(all, own.text),
        _ => all,
      };
      if (near && identical(said, all)) return all;
      if (near) return said.marked(printed: false, flow: () => Flow.all);
      return said
          .posed(Pose(own.pose.at, turn: all.pose.turn, scale: all.pose.scale))
          .marked(printed: false, flow: () => null);
    }
    return own;
  }

  /// [leaf] after its own arrangement became that of the pages: nothing of it is only its own
  /// any more.
  Leaf eased(Leaf leaf) {
    final own = _ownOn(leaf);
    final things = [
      for (final one in leaf.things)
        if (one.marked(printed: true) case final plain)
          own.containsKey(one.id) && made.containsKey(one.id) && _alike(made[one.id]!, plain)
              ? plain
              : one,
    ];
    final mine = things.where((one) => isPlanned(one.id) && !one.printed);
    return Leaf(
      paper: _marked(
        leaf.paper.without({
          for (final id in leaf.paper.gone)
            if (!id.startsWith(_told) && !pattern.paper.gone.contains(id)) id,
          ..._toldBy(mine),
        }),
        own: mine.isNotEmpty,
      ),
      things: things,
    );
  }

  /// Whether anything of the planner is another on [leaf] than on other pages.
  static bool isOwn(Iterable<Thing> things, Paper paper) =>
      isLess(paper) || things.any((one) => isPlanned(one.id) && !one.printed);
}

extension on Frame {
  Frame _at(Offset at) => posed(Pose(at, turn: pose.turn, scale: pose.scale)) as Frame;
}
