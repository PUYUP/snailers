/// What's planned, as it's kept: on the days of a planner, whatever its pages look like. Times
/// are those of a clock on the wall, in minutes since midnight.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart' show listEquals, mapEquals;

import '../../i18n/tr.dart';
import 'hand.dart';
import 'shelf.dart' show Json, PageLabel, Ruling;

DateTime dateOf(DateTime at) => DateTime(at.year, at.month, at.day);

/// [day] and [by] days: not hours, or it's another day when the clocks are changed.
DateTime dayAfter(DateTime day, [int by = 1]) => DateTime(day.year, day.month, day.day + by);

/// `20270106`.
String dayMark(DateTime day) => PageLabel.dayKey(day).replaceAll('-', '');

/// What a page of a planner is for. It's called by its first day: a week begins on Monday.
enum PlanEach {
  day,
  week,
  month,
  year;

  static final _monday = DateTime(2000, 1, 3);
  static int _daysBetween(DateTime from, DateTime to) => DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

  /// The first day of the page that [day] is on.
  DateTime startOf(DateTime day) => switch (this) {
    PlanEach.day => dateOf(day),
    week => dayAfter(day, 1 - day.weekday),
    month => DateTime(day.year, day.month),
    year => DateTime(day.year),
  };

  /// Counted from the first Monday of 2000 on, or from its first month, or from that year.
  int numberOf(DateTime day) => switch (this) {
    PlanEach.day => _daysBetween(_monday, day),
    week => (_daysBetween(_monday, day) / 7).floor(),
    month => (day.year - 2000) * 12 + day.month - 1,
    year => day.year - 2000,
  };

  DateTime numbered(int number) => switch (this) {
    PlanEach.day => dayAfter(_monday, number),
    week => dayAfter(_monday, number * 7),
    month => DateTime(2000, 1 + number),
    year => DateTime(2000 + number),
  };

  /// The page that's [by] further on.
  DateTime after(DateTime day, [int by = 1]) => numbered(numberOf(day) + by);

  List<DateTime> daysOf(DateTime day) {
    final (start, end) = (startOf(day), after(day));
    return [for (var i = 0; i < _daysBetween(start, end); i++) dayAfter(start, i)];
  }

  /// What the page of [day] is divided into: its days, or the months of a year by their first
  /// day.
  List<DateTime> partsOf(DateTime day) => this == year
      ? [for (var month = 1; month <= 12; month++) DateTime(day.year, month)]
      : daysOf(day);

  /// The part that [day] is in.
  DateTime partOf(DateTime day) => this == year ? DateTime(day.year, day.month) : dateOf(day);

  /// Whether a page for [other] can have something of these on it: it's about more days.
  bool isWithin(PlanEach other) => index < other.index;
}

/// The parts of a page that can be left out.
enum PlanSection { plan, task, habit, note, mood }

/// What it's called until someone gives it another name.
String sectionName(PlanSection section) => switch (section) {
  PlanSection.plan => tr('Schedule'),
  PlanSection.task => tr('Tasks'),
  PlanSection.habit => tr('Habits'),
  PlanSection.note => tr('Notes'),
  PlanSection.mood => tr('Mood'),
};

/// What's put in a box when something is done.
enum PlanTick { check, heart, star, cross, full, shell }

enum PlanKind { plan, task, note }

/// Always these five, however they look: so moods can be compared, and counted later.
enum DayMood { awful, low, fine, happy, great }

String moodName(DayMood mood) => switch (mood) {
  DayMood.awful => tr('Very sad'),
  DayMood.low => tr('Sad'),
  DayMood.fine => tr('Neutral'),
  DayMood.happy => tr('Happy'),
  DayMood.great => tr('Very happy'),
};

/// How a mood or a habit is shown, the box before a task, or what's put in that.
class Face {
  const Face(this.picture, {this.ratio = 1, this.color, this.chosen, this.alone = false});

  /// Moods as they are until someone picks others.
  factory Face.usual(DayMood mood) => Face(
    '$_drawn${mood.name}',
    chosen: switch (mood) {
      DayMood.awful => const Color(0xFFD9534A),
      DayMood.low => const Color(0xFFEE9A3F),
      DayMood.fine => const Color(0xFFF2C84B),
      DayMood.happy => const Color(0xFF9CC45A),
      DayMood.great => const Color(0xFF4E9F5B),
    },
  );

  /// What a planner puts in a box itself, in [color] or in its own.
  factory Face.ticked(PlanTick tick, {Color? color}) => Face('$_ticked${tick.name}', chosen: color);

  /// An empty box, as a planner has it.
  factory Face.box({required bool round, Color? color}) =>
      Face(round ? _round : _square, color: color);

  factory Face._read(Face usual, Json json) => Face(
    json['picture'] as String? ?? usual.picture,
    ratio: (json['ratio'] as num? ?? 1).toDouble(),
    color: switch (json['color']) {
      final int value => Color(value),
      _ => null,
    },
    chosen: switch (json['chosen']) {
      final int value => Color(value),
      _ => usual.chosen,
    },
    alone: json['alone'] == true,
  );

  static const _drawn = 'line/', _typed = 'emoji/', _ticked = 'tick/';
  static const _square = 'box/square', _round = 'box/round';

  static String drawnBy(String icon) => '$_drawn$icon';
  static String emoji(String sign) => '$_typed$sign';

  /// Something drawn with lines (`line/happy`), an emoji (`emoji/😢`) or a sticker. For boxes also
  /// what planners have of their own: `box/round`, `tick/heart`.
  final String picture;

  /// Of a sticker: height / width.
  final double ratio;

  /// Of its lines, before it's the one; null for the colour of the planner.
  final Color? color;

  /// What tells that it's this mood, or that the habit was kept up; null for the colour of the
  /// planner.
  final Color? chosen;

  /// Of what's put in a box: it's there in place of that.
  final bool alone;

  /// One of `planIcons`, when it's drawn with lines.
  String? get line => picture.startsWith(_drawn) ? picture.substring(_drawn.length) : null;
  String? get sign => picture.startsWith(_typed) ? picture.substring(_typed.length) : null;

  /// What the planner puts in a box itself; null when it's something else.
  PlanTick? get tick => picture.startsWith(_ticked)
      ? PlanTick.values.asNameMap()[picture.substring(_ticked.length)] ?? PlanTick.check
      : null;
  bool get isRound => picture == _round;

  /// A box or a tick of the planner's own, and no picture that someone chose for it.
  bool get isPlain => isRound || picture == _square || picture.startsWith(_ticked);

  /// Whether this takes the place of [box] once something is done. Two pictures on top of each
  /// other are neither of them.
  bool replaces(Face box) => !isPlain && (alone || !box.isPlain);

  Face but({
    String? picture,
    double? ratio,
    Color? Function()? color,
    Color? Function()? chosen,
    bool? alone,
  }) => Face(
    picture ?? this.picture,
    ratio: ratio ?? this.ratio,
    color: color == null ? this.color : color(),
    chosen: chosen == null ? this.chosen : chosen(),
    alone: alone ?? this.alone,
  );

  bool isLike(Face other) =>
      picture == other.picture &&
      ratio == other.ratio &&
      color == other.color &&
      chosen == other.chosen &&
      alone == other.alone;

  Json toJson() => {
    'picture': picture,
    if (ratio != 1) 'ratio': ratio,
    if (alone) 'alone': true,
    'color': ?color?.toARGB32(),
    'chosen': ?chosen?.toARGB32(),
  };
}

/// A mood or a habit, by its name: `happy`, or the id of the habit, which is never like that; or
/// one of the two that boxes are made of.
typedef Faced = String;

/// The box before a task, and what's there once that's done.
const Faced emptyBox = 'box', tickedBox = 'tick';
const ofBoxes = {emptyBox, tickedBox};

/// The box of one task, and its tick, where those are others than in the rest of its planner.
Map<Faced, Face> _boxesIn(Json json) => switch (json['boxes']) {
  final Json all => {
    for (final part in ofBoxes)
      if (all[part] case final Json its) part: Face._read(const PlanLook().usual(part), its),
  },
  _ => const {},
};
Json _boxesAsKept(Map<Faced, Face> boxes) => {
  for (final part in ofBoxes)
    if (boxes[part] case final face?) part: face.toJson(),
};

/// What kind of thing [faced] is, as it's kept.
String faceKind(Faced faced) => ofBoxes.contains(faced)
    ? 'boxicon'
    : moodCalled(faced) == null
    ? 'habiticon'
    : 'moodicon';

DayMood? moodCalled(Faced name) => DayMood.values.asNameMap()[name];

/// How it's shown in all of [planner]; or only on its page of [day].
class _Shown {
  const _Shown(this.faced, this.face, {this.planner, this.day});

  factory _Shown.fromJson(String kind, Json json) {
    final faced = switch (kind) {
      'moodicon' => Plans._moodIn(json).name,
      'boxicon' => json['part'] == emptyBox ? emptyBox : tickedBox,
      _ => json['habit']! as String,
    };
    return _Shown(
      faced,
      Face._read(switch (moodCalled(faced)) {
        final mood? => Face.usual(mood),
        _ when kind == 'boxicon' => const PlanLook().usual(faced),
        _ => Face(Face.drawnBy('star')),
      }, json),
      planner: json['planner'] as String?,
      day: DateTime.tryParse(json['day'] as String? ?? ''),
    );
  }

  final Faced faced;
  final Face face;
  final String? planner;
  final DateTime? day;

  String get kind => faceKind(faced);

  Json toJson() => {
    switch (kind) {
      'moodicon' => 'mood',
      'boxicon' => 'part',
      _ => 'habit',
    }: faced,
    ...face.toJson(),
    'planner': ?planner,
    if (day case final day?) 'day': PageLabel.dayKey(day),
  };
}

/// A colour for all of a planner: its lines and headings, and a light one that goes with it;
/// and a washi that suits both.
typedef PlanColour = ({String name, Color main, Color soft, String roll});

/// How the pages of a planner look, set once for all of them.
class PlanLook {
  const PlanLook({
    this.each = PlanEach.day,
    this.title = 'Caveat',
    this.text = 'Caveat',
    this.main = const Color(0xFF84492A),
    this.soft = const Color(0xFFF6DDB0),
    this.paper = const Color(0xFFFFFDF7),
    this.ruling = Ruling.dots,
    this.tick = PlanTick.check,
    this.round = false,
    this.sections = const {...PlanSection.values},
    this.hours = usualHours,
    this.gathers = const [],
    this.names = const {},
    this.penned = true,
  });

  factory PlanLook.fromJson(Json json) {
    Color color(String key, Color other) => switch (json[key]) {
      final int value => Color(value),
      _ => other,
    };
    const plain = PlanLook();
    return PlanLook(
      each: PlanEach.values.asNameMap()[json['each']] ?? PlanEach.day,
      title: json['title'] as String? ?? plain.title,
      text: json['text'] as String? ?? plain.text,
      main: color('color', plain.main),
      soft: color('soft', plain.soft),
      paper: color('paper', plain.paper),
      ruling: Ruling.values.asNameMap()[json['ruling']] ?? Ruling.dots,
      tick: PlanTick.values.asNameMap()[json['tick']] ?? PlanTick.check,
      round: json['round'] == true,
      sections: switch (json['sections']) {
        final List<Object?> all => {
          for (final one in PlanSection.values)
            if (all.contains(one.name)) one,
        },
        _ => plain.sections,
      },
      hours: switch (json['hours']) {
        final List<Object?> all when all.isNotEmpty => [...all.cast<int>()],
        _ => usualHours,
      },
      gathers: [...(json['gathers'] as List<Object?>? ?? const []).cast<String>()],
      names: switch (json['names']) {
        final Json all => {
          for (final one in PlanSection.values)
            if (all[one.name] case final String name when name.trim().isNotEmpty)
              one: String.fromCharCodes(name.trim().runes.take(longestName)),
        },
        _ => const {},
      },
      penned: json['penned'] != false,
    );
  }

  static const usualHours = [360, 480, 600, 720, 840, 960, 1140];

  final PlanEach each;

  /// Fonts, by the names they have in `fonts.dart`.
  final String title;
  final String text;
  final Color main;
  final Color soft;
  final Color paper;
  final Ruling ruling;
  final PlanTick tick;
  final bool round;
  final Set<PlanSection> sections;

  /// Those that have a row of their own, also with nothing in it.
  final List<int> hours;

  /// The planners whose moods, habits and plans are on its pages as well, in the order someone
  /// chose them: see [Plans.sourcesOf].
  final List<String> gathers;
  static const mostGathered = 24;

  /// What someone calls the parts of its pages. The others have the name they have anyway.
  final Map<PlanSection, String> names;
  static const longestName = 24;
  String nameOf(PlanSection section) => names[section] ?? sectionName(section);

  /// Days, figures and headings are on its pages the way someone wrote them: see [Penned].
  final bool penned;

  /// What a box is, and what's put in it, as long as nobody picked something else.
  Face usual(Faced part) => part == emptyBox ? Face.box(round: round) : Face.ticked(tick);

  PlanLook but({
    PlanEach? each,
    String? title,
    String? text,
    Color? main,
    Color? soft,
    Color? paper,
    Ruling? ruling,
    PlanTick? tick,
    bool? round,
    Set<PlanSection>? sections,
    List<int>? hours,
    List<String>? gathers,
    Map<PlanSection, String>? names,
    bool? penned,
  }) => PlanLook(
    each: each ?? this.each,
    title: title ?? this.title,
    text: text ?? this.text,
    main: main ?? this.main,
    soft: soft ?? this.soft,
    paper: paper ?? this.paper,
    ruling: ruling ?? this.ruling,
    tick: tick ?? this.tick,
    round: round ?? this.round,
    sections: sections ?? this.sections,
    hours: hours ?? this.hours,
    gathers: gathers ?? this.gathers,
    names: names ?? this.names,
    penned: penned ?? this.penned,
  );

  Json toJson() => {
    'each': each.name,
    'title': title,
    'text': text,
    'color': main.toARGB32(),
    'soft': soft.toARGB32(),
    'paper': paper.toARGB32(),
    'ruling': ruling.name,
    'tick': tick.name,
    'round': round,
    'sections': [
      for (final one in PlanSection.values)
        if (sections.contains(one)) one.name,
    ],
    'hours': hours,
    if (gathers.isNotEmpty) 'gathers': gathers,
    if (names.isNotEmpty) 'names': {for (final one in PlanSection.values) one.name: ?names[one]},
    if (!penned) 'penned': false,
  };
}

/// Something on one day of a planner. What comes back on many days is a [Routine]; one day of
/// it is an entry only when it was ticked off, or is another than the rest.
class PlanEntry {
  const PlanEntry({
    required this.id,
    required this.planner,
    required this.day,
    required this.kind,
    this.text = '',
    this.place,
    this.begins,
    this.ends,
    this.done = false,
    this.remind,
    this.routine,
    this.skipped = false,
    this.boxes = const {},
    this.hand,
  });

  factory PlanEntry.fromJson(String id, Json json) => PlanEntry(
    id: id,
    planner: json['planner']! as String,
    day: DateTime.parse(json['day']! as String),
    kind: PlanKind.values.byName(json['kind']! as String),
    text: json['text'] as String? ?? '',
    place: json['place'] as int?,
    begins: json['begins'] as int?,
    ends: json['ends'] as int?,
    done: json['done'] == true,
    remind: json['remind'] as int?,
    routine: json['routine'] as String?,
    skipped: json['skipped'] == true,
    boxes: _boxesIn(json),
    hand: Hand.read(json['hand']),
  );

  final String id;

  /// The id of its book.
  final String planner;
  final DateTime day;
  final PlanKind kind;
  final String text;

  /// In which row, of what has no hour.
  final int? place;
  final int? begins;
  final int? ends;
  final bool done;

  /// The phone rings so many minutes before it; null for never.
  final int? remind;

  /// The id of what it's one day of.
  final String? routine;
  final bool skipped;

  /// How the box before this task looks, or its tick, where that's another than those of all.
  final Map<Faced, Face> boxes;

  /// How it was written by hand, if it was: [text] is what was read in it then, as far as it was
  /// read yet.
  final Hand? hand;

  bool get isBlank => text.isEmpty && hand == null;

  /// Written by hand, and nobody knows yet what it says.
  bool get isUnread => text.isEmpty && hand != null;

  /// What it says, in letters.
  String get said => isUnread ? tr('Written by hand') : text;

  /// [all] the boxes of its planner, or of its page, and its own instead of those.
  Map<Faced, Face> boxesOver(Map<Faced, Face> all) => boxes.isEmpty ? all : {...all, ...boxes};

  /// When the phone rings for it.
  DateTime? get rings => remind == null || begins == null || skipped
      ? null
      : DateTime(day.year, day.month, day.day, 0, begins! - remind!);

  PlanEntry but({
    String? id,
    String? planner,
    DateTime? day,
    String? text,
    int? place,
    int? Function()? begins,
    int? Function()? ends,
    bool? done,
    int? Function()? remind,
    String? Function()? routine,
    bool? skipped,
    Map<Faced, Face>? boxes,
    Hand? Function()? hand,
  }) => PlanEntry(
    id: id ?? this.id,
    planner: planner ?? this.planner,
    day: day ?? this.day,
    kind: kind,
    text: text ?? this.text,
    place: place ?? this.place,
    begins: begins == null ? this.begins : begins(),
    ends: ends == null ? this.ends : ends(),
    done: done ?? this.done,
    remind: remind == null ? this.remind : remind(),
    routine: routine == null ? this.routine : routine(),
    skipped: skipped ?? this.skipped,
    boxes: boxes ?? this.boxes,
    hand: hand == null ? this.hand : hand(),
  );

  Json toJson() => {
    'planner': planner,
    'day': PageLabel.dayKey(day),
    'kind': kind.name,
    if (text.isNotEmpty) 'text': text,
    'place': ?place,
    'begins': ?begins,
    'ends': ?ends,
    'remind': ?remind,
    if (done) 'done': true,
    'routine': ?routine,
    if (skipped) 'skipped': true,
    if (boxes.isNotEmpty) 'boxes': _boxesAsKept(boxes),
    'hand': ?hand?.mark,
  };
}

/// Something that comes back, every day or on some days of the week.
class Routine {
  const Routine({
    required this.id,
    required this.planner,
    required this.kind,
    required this.since,
    this.text = '',
    this.place,
    this.begins,
    this.ends,
    this.remind,
    this.weekdays = const {},
    this.until,
    this.boxes = const {},
    this.hand,
  });

  factory Routine.fromJson(String id, Json json) => Routine(
    id: id,
    planner: json['planner']! as String,
    kind: PlanKind.values.byName(json['kind']! as String),
    since: DateTime.parse(json['since']! as String),
    text: json['text'] as String? ?? '',
    place: json['place'] as int?,
    begins: json['begins'] as int?,
    ends: json['ends'] as int?,
    remind: json['remind'] as int?,
    weekdays: {...(json['weekdays'] as List<Object?>? ?? const []).cast<int>()},
    until: DateTime.tryParse(json['until'] as String? ?? ''),
    boxes: _boxesIn(json),
    hand: Hand.read(json['hand']),
  );

  final String id;
  final String planner;
  final PlanKind kind;
  final DateTime since;
  final String text;
  final int? place;
  final int? begins;
  final int? ends;
  final int? remind;

  /// 1 for Monday; none for every day.
  final Set<int> weekdays;

  /// The last day it can be on.
  final DateTime? until;

  /// As those of a [PlanEntry].
  final Map<Faced, Face> boxes;
  final Hand? hand;

  bool isOn(DateTime day) =>
      !day.isBefore(since) &&
      !(until?.isBefore(day) ?? false) &&
      (weekdays.isEmpty || weekdays.contains(day.weekday));

  /// What the entry of [day] is called, if there is one.
  String idOn(DateTime day) => '${id}_${dayMark(day)}';

  PlanEntry on(DateTime day) => PlanEntry(
    id: idOn(day),
    planner: planner,
    day: day,
    kind: kind,
    text: text,
    place: place,
    begins: begins,
    ends: ends,
    remind: remind,
    routine: id,
    boxes: boxes,
    hand: hand,
  );

  Routine endingOn(DateTime day) => Routine(
    id: id,
    planner: planner,
    kind: kind,
    since: since,
    text: text,
    place: place,
    begins: begins,
    ends: ends,
    remind: remind,
    weekdays: weekdays,
    until: day,
    boxes: boxes,
    hand: hand,
  );

  Json toJson() => {
    'planner': planner,
    'kind': kind.name,
    'since': PageLabel.dayKey(since),
    if (text.isNotEmpty) 'text': text,
    'place': ?place,
    'begins': ?begins,
    'ends': ?ends,
    'remind': ?remind,
    if (weekdays.isNotEmpty) 'weekdays': [...weekdays]..sort(),
    if (until case final until?) 'until': PageLabel.dayKey(until),
    if (boxes.isNotEmpty) 'boxes': _boxesAsKept(boxes),
    'hand': ?hand?.mark,
  };
}

/// What someone wants to do every day. Each planner has its own.
class Habit {
  const Habit({
    required this.id,
    required this.name,
    this.planner = '',
    this.icon = 'star',
    this.place = 0,
    this.since,
    this.until,
  });

  factory Habit.fromJson(String key, Json json) {
    final planner = json['planner'] as String? ?? '';
    return Habit(
      id: planner.isEmpty ? key : key.substring(planner.length + 1),
      planner: planner,
      name: json['name']! as String,
      icon: json['icon'] as String? ?? 'star',
      place: json['place'] as int? ?? 0,
      since: DateTime.tryParse(json['since'] as String? ?? ''),
      until: DateTime.tryParse(json['until'] as String? ?? ''),
    );
  }

  /// As many as there's room for on a page.
  static const most = 12;

  /// What it's called on the pages of its planner.
  final String id;

  /// The id of its book; empty for an example.
  final String planner;

  /// What it's kept as, between those of all planners.
  String get key => Plans.inPlanner(planner, id);
  final String name;

  /// One of `planIcons`: what it looks like until someone picks another [Face].
  final String icon;
  Face get usual => Face(Face.drawnBy(icon));
  final int place;
  final DateTime? since;

  /// The last day it was wanted.
  final DateTime? until;

  bool isOn(DateTime day) => !(since?.isAfter(day) ?? false) && !(until?.isBefore(day) ?? false);

  Habit _with({
    String? name,
    String? icon,
    int? place,
    DateTime? Function()? since,
    DateTime? Function()? until,
  }) => Habit(
    id: id,
    planner: planner,
    name: name ?? this.name,
    icon: icon ?? this.icon,
    place: place ?? this.place,
    since: since == null ? this.since : since(),
    until: until == null ? this.until : until(),
  );

  Habit but({String? name, String? icon, int? place, DateTime? until}) =>
      _with(name: name, icon: icon, place: place, until: until == null ? null : () => until);

  /// New from [day] on.
  Habit from(DateTime day) => _with(since: () => day, until: () => null);

  /// Wanted again, as the last one.
  Habit again(int place) => _with(place: place, until: () => null);

  Json toJson() => {
    if (planner.isNotEmpty) 'planner': planner,
    'name': name,
    'icon': icon,
    'place': place,
    if (since case final since?) 'since': PageLabel.dayKey(since),
    if (until case final until?) 'until': PageLabel.dayKey(until),
  };
}

/// A word someone wrote by hand once, for wherever it is on the pages of their planners: a day, a
/// month, a heading, or a figure.
class Penned {
  const Penned(this.word, this.hand);

  /// Null when there's nothing of it that can be read.
  static Penned? fromJson(Json json) => switch ((json['word'], Hand.read(json['hand']))) {
    (final String word, final hand?) => Penned(word, hand),
    _ => null,
  };

  final String word;
  final Hand hand;

  /// "Maret" is the same one as "maret".
  static String keyOf(String word) => word.toLowerCase();

  /// What it's kept as: two phones call it the same.
  static String idOf(String word) =>
      'word_${sha1.convert(utf8.encode(keyOf(word))).toString().substring(0, 20)}';

  Json toJson() => {'word': word, 'hand': hand.mark};
}

/// All there is of one day in a planner; or of one month, where a page has a whole year.
class DayPlan {
  const DayPlan(
    this.day, {
    this.plans = const [],
    this.tasks = const {},
    this.note,
    this.habits = const [],
    this.mood,
    this.faces = const {},
  });

  final DateTime day;

  /// By their hour.
  final List<PlanEntry> plans;

  /// By their row.
  final Map<int, PlanEntry> tasks;
  final PlanEntry? note;
  final List<(Habit, bool)> habits;
  final DayMood? mood;

  /// Those that look otherwise than usual.
  final Map<Faced, Face> faces;

  /// The same, with [faces].
  DayPlan showing(Map<Faced, Face> faces) => DayPlan(
    day,
    plans: plans,
    tasks: tasks,
    note: note,
    habits: habits,
    mood: mood,
    faces: faces,
  );

  Face moodFace(DayMood mood) => faces[mood.name] ?? Face.usual(mood);
  Face habitFace(Habit habit) => faces[habit.id] ?? habit.usual;

  /// Nobody wrote or ticked anything: what only comes back by itself doesn't count.
  bool get isEmpty =>
      plans.isEmpty &&
      tasks.isEmpty &&
      note == null &&
      mood == null &&
      habits.every((one) => !one.$2);
}

/// How a month went in a planner: counted, for a page that has no room for its days.
class PlanSum {
  const PlanSum({this.moods = const {}, this.planned = 0, this.habits = const {}});

  /// On how many days each was felt.
  final Map<DayMood, int> moods;
  DayMood? get mood => mostFelt(moods);

  /// How much there was to do, done or not.
  final int planned;

  /// On how many days each was kept up, of those it was wanted on.
  final Map<String, (int, int)> habits;
}

/// The one there was most often; of two the happier one.
DayMood? mostFelt(Map<DayMood, int> moods) {
  DayMood? most;
  for (final mood in DayMood.values) {
    if ((moods[mood] ?? 0) > 0 && (most == null || moods[mood]! >= moods[most]!)) most = mood;
  }
  return most;
}

/// A planner that's gathered in another one, with what it has on a page there. It's only shown:
/// it's changed where it is.
class GatheredPlanner {
  GatheredPlanner(
    this.planner, {
    required this.name,
    required this.color,
    this.days = const [],
    this.months = const [],
    this.habits = const [],
    this.faces = const {},
  });

  /// The id of its book.
  final String planner;
  final String name;

  /// What tells it from the others on that page: see [Plans.coloursOf].
  final Color color;

  /// One for each day of the page; none on that of a year, which has [months].
  final List<DayPlan> days;
  final List<PlanSum> months;

  /// All there were on one of the days.
  final List<Habit> habits;
  final Map<Faced, Face> faces;

  /// What it's called in the names of things: always the same, and never like one of the days
  /// (`c07`).
  late final String key = 'g${planner.substring(math.max(0, planner.length - 8))}'.replaceAll(
    RegExp('[^A-Za-z0-9]'),
    '_',
  );

  Face habitFace(Habit habit) => faces[habit.id] ?? habit.usual;

  /// The mood there was most often, on all of the page.
  late final DayMood? mood = () {
    final all = <DayMood, int>{};
    for (final day in days) {
      if (day.mood case final mood?) all[mood] = (all[mood] ?? 0) + 1;
    }
    for (final month in months) {
      for (final MapEntry(:key, :value) in month.moods.entries) {
        all[key] = (all[key] ?? 0) + value;
      }
    }
    return mostFelt(all);
  }();

  Face moodFace(DayMood mood) => faces[mood.name] ?? Face.usual(mood);

  /// On how many days [habit] was kept up, of those it was wanted on.
  (int, int) countOf(Habit habit) {
    var (kept, all) = (0, 0);
    for (final day in days) {
      for (final (one, done) in day.habits) {
        if (one.id == habit.id) (kept, all) = (kept + (done ? 1 : 0), all + 1);
      }
    }
    for (final month in months) {
      if (month.habits[habit.id] case (final its, final days)?) {
        (kept, all) = (kept + its, all + days);
      }
    }
    return (kept, all);
  }

  /// There's something of it to see.
  late final bool isEmpty =
      days.every((day) => day.isEmpty) &&
      months.every(
        (one) =>
            one.moods.isEmpty && one.planned == 0 && one.habits.values.every((its) => its.$1 == 0),
      );
}

/// Everything someone planned, in all their planners.
class Plans {
  /// Whether the book called that is there, and not in the bin.
  bool Function(String planner) isHere = (_) => true;

  /// By the id of the book.
  final Map<String, PlanLook> looks = {};
  final Map<String, PlanEntry> _entries = {};
  final Map<String, Routine> routines = {};

  /// Those of every planner, by their key.
  final Map<String, Habit> _habits = {};
  Iterable<Habit> get habits => _habits.values;

  /// By their planner, and then their id.
  final Map<String, Map<String, Habit>> _habitsOf = {};
  Map<String, Habit> habitsOf(String planner) => _habitsOf[planner] ?? const {};

  /// The days a habit was kept up, by [keptId].
  final Map<String, ({String planner, String habit, DateTime day})> _kept = {};

  /// By [moodId].
  final Map<String, DayMood> _moods = {};

  /// How moods and habits look, by [faceId].
  final Map<String, _Shown> _faces = {};

  /// Words that were written once, by [Penned.idOf]; and by [Penned.keyOf].
  final Map<String, Penned> penned = {};
  Map<String, Hand> get pens =>
      _pens ??= {for (final one in penned.values) Penned.keyOf(one.word): one.hand};
  Map<String, Hand>? _pens;

  /// Habits, moods and how they look from before each planner had its own, by `kind id`. They're
  /// kept as they are until all planners are here to get them: see [share].
  final Map<String, Json> _common = {};
  static const _ofOne = {'habit', 'habitday', 'mood', 'moodicon', 'habiticon'};

  /// What something that's called [id] in [planner] is called between those of all planners.
  static String inPlanner(String planner, String id) => planner.isEmpty ? id : '${planner}_$id';

  /// The entries of each day, by `planner 20270106`.
  final Map<String, Set<String>> _onDay = {};

  Map<String, PlanEntry> get entries => _entries;

  /// Something changed since it was last written down.
  bool touched = false;

  static String _spot(PlanEntry one) => '${one.planner} ${dayMark(one.day)}';

  void put(PlanEntry one) {
    drop(one.id);
    _entries[one.id] = one;
    (_onDay[_spot(one)] ??= {}).add(one.id);
  }

  PlanEntry? drop(String id) {
    final before = _entries.remove(id);
    if (before != null) _onDay[_spot(before)]?.remove(id);
    return before;
  }

  static String moodId(String planner, DateTime day) => inPlanner(planner, dayMark(day));

  DayMood? moodOf(String planner, DateTime day) => _moods[moodId(planner, day)];

  /// With [day] on the page of that day only.
  static String faceId(String planner, Faced faced, [DateTime? day]) =>
      inPlanner(planner, day == null ? faced : '${dayMark(day)}_$faced');

  /// How [faced] looks in [planner] as long as nobody picked anything.
  Face usualFace(String planner, Faced faced) => switch (moodCalled(faced)) {
    final mood? => Face.usual(mood),
    _ when ofBoxes.contains(faced) => (looks[planner] ?? const PlanLook()).usual(faced),
    _ => habitsOf(planner)[faced]?.usual ?? Face(Face.drawnBy('star')),
  };

  /// How it looks on every page of [planner] that has none of its own.
  Face faceOf(String planner, Faced faced) =>
      _faces[faceId(planner, faced)]?.face ?? usualFace(planner, faced);

  /// How it looks on the page of [day] in [planner] only; null when that's as everywhere.
  Face? ownFace(Faced faced, String planner, DateTime day) =>
      _faces[faceId(planner, faced, day)]?.face;

  /// What someone picked for the boxes on the pages of [planner], or on that of [day] only.
  Map<Faced, Face> boxesOf(String planner, [DateTime? day]) => {
    for (final part in ofBoxes)
      part:
          ?((day == null ? null : ownFace(part, planner, day)) ??
          _faces[faceId(planner, part)]?.face),
  };

  /// What was written by hand, by its [Hand.mark].
  /// Something is written by hand that wasn't read yet.
  bool get hasUnread =>
      entries.values.any((one) => one.isUnread) ||
      routines.values.any((one) => one.text.isEmpty && one.hand != null);

  Iterable<String> get hands => [
    for (final one in _entries.values) ?one.hand?.mark,
    for (final one in routines.values) ?one.hand?.mark,
    for (final one in penned.values) one.hand.mark,
  ];

  /// The pictures that moods, habits and boxes are shown with, on any page.
  Iterable<String> get facePictures => [
    for (final one in _faces.values) one.face.picture,
    for (final one in _entries.values)
      for (final face in one.boxes.values) face.picture,
    for (final one in routines.values)
      for (final face in one.boxes.values) face.picture,
  ];

  /// What the boxes of single tasks in [planner] were made of, the last ones first, each once: to
  /// have them at hand again.
  List<Map<Faced, Face>> boxesBefore(String planner, {int most = 8}) {
    final all = <(DateTime, String, Map<Faced, Face>)>[
      for (final one in _entries.values)
        if (one.boxes.isNotEmpty && one.planner == planner) (one.day, one.id, one.boxes),
      for (final one in routines.values)
        if (one.boxes.isNotEmpty && one.planner == planner) (one.since, one.id, one.boxes),
    ]..sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : b.$2.compareTo(a.$2));
    final seen = <String>{};
    return [
      for (final (_, _, boxes) in all)
        if (seen.length < most && seen.add(jsonEncode(_boxesAsKept(boxes)))) boxes,
    ];
  }

  /// What to put in place, by `kind id`, for [faced] to look like [face]: on every page of
  /// [planner], or on that of [day]. With null it looks as it did to begin with, or as on the
  /// others.
  static (String, Json?) faceChange(String planner, Faced faced, Face? face, [DateTime? day]) => (
    '${faceKind(faced)} ${faceId(planner, faced, day)}',
    face == null ? null : _Shown(faced, face, planner: planner, day: day).toJson(),
  );

  static String keptId(String planner, String habit, DateTime day) =>
      inPlanner(planner, '${habit}_${dayMark(day)}');
  bool isKept(String planner, String habit, DateTime day) =>
      _kept.containsKey(keptId(planner, habit, day));

  /// Every time a habit was kept up, and how every day went; both with the planner that says so.
  Iterable<(Habit, DateTime)> get keptUp => [
    for (final one in _kept.values)
      if (habitsOf(one.planner)[one.habit] case final habit?) (habit, one.day),
  ];
  Iterable<(String, DateTime, DayMood)> get moods => [
    for (final MapEntry(:key, :value) in _moods.entries) (_plannerIn(key), _dayIn(key), value),
  ];

  bool wasKept(Habit habit) =>
      _kept.values.any((one) => one.planner == habit.planner && one.habit == habit.id);

  List<Habit> habitsOn(String planner, DateTime day) => [
    for (final one in habitsOf(planner).values)
      if (one.isOn(day)) one,
  ]..sort((a, b) => a.place != b.place ? a.place.compareTo(b.place) : a.id.compareTo(b.id));

  /// Those of any day on the page of [day].
  List<Habit> habitsWith(String planner, DateTime day) =>
      {for (final one in eachOf(planner).daysOf(day)) ...habitsOn(planner, one)}.toList();

  /// What's on [day], with what comes back on it.
  List<PlanEntry> entriesOn(String planner, DateTime day) {
    final here = _onDay['$planner ${dayMark(day)}'] ?? const <String>{};
    return [
      for (final id in here)
        if (!_entries[id]!.skipped) _entries[id]!,
      for (final one in routines.values)
        if (one.planner == planner && one.isOn(day) && !_entries.containsKey(one.idOn(day)))
          one.on(day),
    ];
  }

  // ---------------------------------------------------------- planners in other planners ----

  /// The planners whose things are on the pages of [planner] as well: those someone chose, and
  /// what those gather themselves. Each is there once, whatever way leads to it, and only when its
  /// pages are about fewer days: so it never goes round.
  List<String> sourcesOf(String planner) => _sourcesIn(looks[planner]);
  List<String> sourcesWith(PlanLook look) => _sourcesIn(look);

  List<String> _sourcesIn(PlanLook? look, [Set<String>? found]) {
    final all = found ?? {};
    if (look == null) return const [];
    for (final one in look.gathers) {
      final its = looks[one];
      if (its == null || !its.each.isWithin(look.each) || !isHere(one)) continue;
      if (all.add(one)) _sourcesIn(its, all);
    }
    return [...all];
  }

  /// All planners that look otherwise when something of [planner] changes, also when that isn't
  /// there any more.
  Set<String> gatherersOf(String planner) {
    final found = <String>{};
    var asked = {planner};
    while (asked.isNotEmpty) {
      asked = {
        for (final MapEntry(:key, :value) in looks.entries)
          if (value.gathers.any(asked.contains) && found.add(key)) key,
      };
    }
    return found..remove(planner);
  }

  static const _marks = [
    Color(0xFF14607C),
    Color(0xFFA63A5B),
    Color(0xFF456318),
    Color(0xFF5A3FA3),
    Color(0xFFB3541E),
    Color(0xFF0F766E),
    Color(0xFF9D2C8F),
    Color(0xFF84492A),
    Color(0xFF2B4FA8),
    Color(0xFF7A6A00),
    Color(0xFFB3261E),
  ];

  /// What tells [sources] from each other on a page that looks like [look]: the colour each has
  /// itself, or another one when that's taken. Those with the smallest pages choose first, so
  /// they're the same in a week as in the month that gathers it.
  List<Color> coloursOf(PlanLook look, List<String> sources) {
    final inOrder = [
      for (final each in PlanEach.values) ...sources.where((one) => eachOf(one) == each),
    ];
    final taken = [look.main];
    // Any colour can be one's own: two that are nearly the same don't tell anything apart.
    bool take(Color color) {
      if (taken.any((one) => _apart(one, color) < 45)) return false;
      taken.add(color);
      return true;
    }

    final colours = {
      for (final one in inOrder)
        if (take(looks[one]!.main)) one: looks[one]!.main,
    };
    for (final (index, one) in inOrder.indexed) {
      colours[one] ??= _marks.where(take).firstOrNull ?? _marks[index % _marks.length];
    }
    return [for (final one in sources) colours[one]!];
  }

  static double _apart(Color one, Color other) {
    final (r, g, b) = (one.r - other.r, one.g - other.g, one.b - other.b);
    return math.sqrt(r * r + g * g + b * b) * 255;
  }

  /// What's on the page of [day] in a planner that looks like [look], of the planners it
  /// gathers. What comes back every day isn't told of a month: all its days would have it.
  List<GatheredPlanner> gathered(
    PlanLook look,
    DateTime day,
    String Function(String planner) nameOf,
  ) {
    final sources = sourcesWith(look);
    if (sources.isEmpty) return const [];
    final colours = coloursOf(look, sources);
    final start = look.each.startOf(day);
    return [
      for (final (index, source) in sources.indexed)
        if (look.each == PlanEach.year)
          _yearOf(source, start, nameOf(source), colours[index])
        else
          _daysOf(source, look.each, start, nameOf(source), colours[index]),
    ];
  }

  static List<Habit> _inOrder(Iterable<Habit> habits) =>
      [...habits]
        ..sort((a, b) => a.place != b.place ? a.place.compareTo(b.place) : a.id.compareTo(b.id));

  /// Habits look as on every page of [source]; a mood as on the page it's from.
  GatheredPlanner _daysOf(String source, PlanEach each, DateTime start, String name, Color color) {
    final its = eachOf(source);
    final habits = <String, Habit>{};
    final days = <DayPlan>[];
    for (final day in each.daysOf(start)) {
      final one = on(source, day, faces: false);
      for (final (habit, _) in one.habits) {
        habits[habit.id] = habit;
      }
      final often = {
        if (each == PlanEach.month)
          for (final entry in [...one.plans, ...one.tasks.values])
            if (routines[entry.routine]?.weekdays.isEmpty ?? false) entry.id,
      };
      final mood = one.mood;
      days.add(
        DayPlan(
          day,
          plans: often.isEmpty
              ? one.plans
              : [...one.plans.where((entry) => !often.contains(entry.id))],
          tasks: often.isEmpty
              ? one.tasks
              : ({...one.tasks}..removeWhere((_, entry) => often.contains(entry.id))),
          habits: one.habits,
          mood: mood,
          faces: {
            if (mood != null)
              mood.name: ownFace(mood.name, source, its.startOf(day)) ?? faceOf(source, mood.name),
          },
        ),
      );
    }
    return GatheredPlanner(
      source,
      name: name,
      color: color,
      days: days,
      habits: _inOrder(habits.values),
      faces: _facesIn(source, habits.keys),
    );
  }

  GatheredPlanner _yearOf(String source, DateTime start, String name, Color color) {
    final habits = <String, Habit>{};
    final months = <PlanSum>[];
    for (final month in PlanEach.year.partsOf(start)) {
      final moods = <DayMood, int>{};
      final counts = <String, (int, int)>{};
      var planned = 0;
      for (final day in PlanEach.month.daysOf(month)) {
        if (moodOf(source, day) case final mood?) moods[mood] = (moods[mood] ?? 0) + 1;
        for (final one in entriesOn(source, day)) {
          if (one.kind == PlanKind.note) continue;
          if (routines[one.routine]?.weekdays.isEmpty ?? false) continue;
          planned++;
        }
        for (final habit in habitsOf(source).values) {
          if (!habit.isOn(day)) continue;
          habits[habit.id] = habit;
          final (kept, all) = counts[habit.id] ?? (0, 0);
          counts[habit.id] = (kept + (isKept(source, habit.id, day) ? 1 : 0), all + 1);
        }
      }
      months.add(PlanSum(moods: moods, planned: planned, habits: counts));
    }
    return GatheredPlanner(
      source,
      name: name,
      color: color,
      months: months,
      habits: _inOrder(habits.values),
      faces: _facesIn(source, habits.keys),
    );
  }

  /// How moods, [habits] and boxes look on all pages of [planner].
  Map<Faced, Face> _facesIn(String planner, Iterable<String> habits) => {
    if (_faces.isNotEmpty)
      for (final faced in [for (final mood in DayMood.values) mood.name, ...habits])
        faced: faceOf(planner, faced),
    // Also the usual ones: those of another planner can be others.
    for (final part in ofBoxes) part: faceOf(planner, part),
  };

  // ------------------------------------------------------------------------- a page ----

  /// How moods and [habits] look on the page of [planner] that begins on [start].
  Map<Faced, Face> _facesOn(String planner, DateTime start, Iterable<Habit> habits) => {
    if (_faces.isNotEmpty)
      for (final faced in [
        for (final mood in DayMood.values) mood.name,
        for (final habit in habits) habit.id,
      ])
        faced: ownFace(faced, planner, start) ?? faceOf(planner, faced),
    ...boxesOf(planner, start),
  };

  PlanEach eachOf(String planner) => looks[planner]?.each ?? PlanEach.day;

  /// All of [month] in a planner with a page for each year. What's to be done is in the order of
  /// its days; on the first one it stays in its row.
  DayPlan _inMonth(String planner, DateTime month) {
    final first = on(planner, month, faces: false);
    final tasks = {...first.tasks};
    final plans = [...first.plans];
    for (final day in PlanEach.month.daysOf(month).skip(1)) {
      final one = on(planner, day, faces: false);
      plans.addAll(one.plans);
      for (final task in one.tasks.values) {
        tasks[tasks.keys.fold(-1, math.max) + 1] = task;
      }
    }
    return DayPlan(month, plans: plans, tasks: tasks, note: first.note, mood: first.mood);
  }

  /// Every day that's on the page of [day], or every month of a year. The first one knows how
  /// all of it looks.
  List<DayPlan> onPage(String planner, DateTime day) {
    final each = eachOf(planner);
    if (each == PlanEach.year) {
      final [first, ...others] = [for (final month in each.partsOf(day)) _inMonth(planner, month)];
      return [
        DayPlan(
          first.day,
          plans: first.plans,
          tasks: first.tasks,
          note: first.note,
          mood: first.mood,
          faces: _facesOn(planner, first.day, const []),
        ),
        ...others,
      ];
    }
    final days = each.daysOf(day);
    if (days.length == 1) return [on(planner, days.single)];
    final all = [for (final one in days) on(planner, one, faces: false)];
    final first = all.first;
    final habits = {
      for (final one in all)
        for (final (habit, _) in one.habits) habit,
    };
    return [
      DayPlan(
        first.day,
        plans: first.plans,
        tasks: first.tasks,
        note: first.note,
        habits: first.habits,
        mood: first.mood,
        faces: _facesOn(planner, first.day, habits),
      ),
      ...all.skip(1),
    ];
  }

  DayPlan on(String planner, DateTime day, {bool faces = true}) {
    final habits = habitsOn(planner, day);
    final all = entriesOn(planner, day);
    List<PlanEntry> of(PlanKind kind, int Function(PlanEntry one) by) => [
      for (final one in all)
        if (one.kind == kind) one,
    ]..sort((a, b) => by(a) != by(b) ? by(a).compareTo(by(b)) : a.id.compareTo(b.id));
    final tasks = <int, PlanEntry>{};
    for (final one in of(PlanKind.task, (one) => one.place ?? 1 << 20)) {
      // Two phones can have written in the same row.
      var row = one.place ?? 0;
      while (tasks.containsKey(row)) {
        row++;
      }
      tasks[row] = one;
    }
    return DayPlan(
      day,
      plans: of(PlanKind.plan, (one) => one.begins ?? 0),
      tasks: tasks,
      note: of(PlanKind.note, (one) => one.place ?? 0).firstOrNull,
      habits: [for (final one in habits) (one, isKept(planner, one.id, day))],
      mood: moodOf(planner, day),
      faces: faces ? _facesOn(planner, day, habits) : const {},
    );
  }

  /// The row after all tasks of [day].
  int rowAfter(String planner, DateTime day) =>
      on(planner, day, faces: false).tasks.keys.fold(-1, math.max) + 1;

  /// The hour something new on [day] is most likely about: after what's there and, today, after
  /// [now]. In minutes.
  int hourAfter(String planner, DateTime day, DateTime now) {
    final last = on(planner, day, faces: false).plans.lastOrNull?.begins;
    return 60 *
        math.min(
          23,
          math.max(day == dateOf(now) ? now.hour + 1 : 9, last == null ? 0 : last ~/ 60 + 1),
        );
  }

  /// What still had to be done on the last day before [day] with anything left, a week back at
  /// the most; or in all of the week or the month before that of [day]. What comes back by itself
  /// doesn't have to be taken along.
  List<PlanEntry> leftBefore(String planner, DateTime day) {
    final each = eachOf(planner);
    if (each != PlanEach.day) {
      return [
        for (final before in each.daysOf(each.after(day, -1)))
          for (final one in entriesOn(planner, before))
            if (one.kind == PlanKind.task && !one.done && one.routine == null) one,
      ];
    }
    for (var back = 1; back <= 7; back++) {
      final left = [
        for (final one in entriesOn(planner, dayAfter(day, -back)))
          if (one.kind == PlanKind.task && !one.done && one.routine == null) one,
      ]..sort((a, b) => (a.place ?? 0).compareTo(b.place ?? 0));
      if (left.isNotEmpty) return left;
    }
    return const [];
  }

  /// Whether there's something about [day] to know from afar, also in what [planner] gathers.
  /// What's there every day isn't: all of them would have it.
  bool isFilled(String planner, DateTime day) =>
      _isFilled(planner, day) || sourcesOf(planner).any((one) => _isFilled(one, day));

  bool _isFilled(String planner, DateTime day) =>
      hasAny(planner, day) ||
      routines.values.any(
        (one) => one.planner == planner && one.weekdays.isNotEmpty && one.isOn(day),
      );

  /// The same for all of the page of [day].
  bool isPageFilled(String planner, DateTime day, {bool own = false}) {
    final all = {planner, if (!own) ...sourcesOf(planner)};
    final each = eachOf(planner);
    if (each != PlanEach.year) {
      final days = each.daysOf(day);
      return all.any((planner) => days.any((one) => _isFilled(planner, one)));
    }
    // Not day after day: there are many of them.
    final (year, next) = (each.startOf(day), each.after(day));
    return _entries.values.any(
          (one) => one.day.year == day.year && !one.skipped && all.contains(one.planner),
        ) ||
        _kept.values.any((one) => one.day.year == day.year && all.contains(one.planner)) ||
        _moods.keys.any(
          (mark) => _dayIn(mark).year == day.year && all.contains(_plannerIn(mark)),
        ) ||
        routines.values.any(
          (one) =>
              one.weekdays.isNotEmpty &&
              all.contains(one.planner) &&
              one.since.isBefore(next) &&
              !(one.until?.isBefore(year) ?? false),
        );
  }

  /// Whether anything is written on [day] in [planner], or ticked or felt then.
  bool hasAny(String planner, DateTime day) {
    if (_onDay['$planner ${dayMark(day)}']?.any((id) => !_entries[id]!.skipped) ?? false) {
      return true;
    }
    return moodOf(planner, day) != null ||
        habitsOf(planner).keys.any((habit) => isKept(planner, habit, day));
  }

  /// The days that something is written, ticked or felt on in [planner].
  Set<DateTime> daysWith(String planner) => {
    for (final one in _entries.values)
      if (one.planner == planner && !one.skipped) one.day,
    for (final one in _kept.values)
      if (one.planner == planner) one.day,
    for (final mark in _moods.keys)
      if (_plannerIn(mark) == planner) _dayIn(mark),
  };

  /// All that belongs to [planner] goes with it.
  void forget(String planner) {
    touched = true;
    looks.remove(planner);
    routines.removeWhere((_, one) => one.planner == planner);
    _faces.removeWhere((_, one) => one.planner == planner);
    _habitsOf.remove(planner);
    _habits.removeWhere((_, one) => one.planner == planner);
    _kept.removeWhere((_, one) => one.planner == planner);
    _moods.removeWhere((key, _) => _plannerIn(key) == planner);
    for (final id in [
      for (final one in _entries.values)
        if (one.planner == planner) one.id,
    ]) {
      drop(id);
    }
  }

  /// Every planner gets a copy of the habits, the ticks, the moods and the looks from when they
  /// were the same in all of them; each goes on by itself from then on. Whether there were any.
  /// Two phones that do this make the same ones.
  bool share() {
    if (_common.isEmpty || looks.isEmpty) return false;
    final all = {..._common};
    _common.clear();
    for (final MapEntry(key: name, value: data) in all.entries) {
      final space = name.indexOf(' ');
      final (kind, id) = (name.substring(0, space), name.substring(space + 1));
      for (final planner in looks.keys) {
        final key = inPlanner(planner, id);
        if (tell(kind, key) == null) take(kind, key, {'planner': planner, ...data});
      }
    }
    return touched = true;
  }

  // -------------------------------------------------------------------- as it's kept ----

  static const kinds = {
    'planner',
    'entry',
    'routine',
    'habit',
    'habitday',
    'mood',
    'moodicon',
    'habiticon',
    'boxicon',
    'penned',
  };

  static final _texts = Expando<String>();
  static String _text(Object one, Json Function() tell) => _texts[one] ??= jsonEncode(tell());

  static Json _keptData(({String planner, String habit, DateTime day}) one) => {
    if (one.planner.isNotEmpty) 'planner': one.planner,
    'habit': one.habit,
    'day': PageLabel.dayKey(one.day),
  };

  static DateTime _dayIn(String mark) => DateTime.parse(mark.substring(mark.length - 8));
  static String _plannerIn(String mark) =>
      mark.length < 9 ? '' : mark.substring(0, mark.length - 9);

  static Json _moodData(String mark, DayMood mood) => {
    if (_plannerIn(mark) case final planner when planner.isNotEmpty) 'planner': planner,
    'day': PageLabel.dayKey(_dayIn(mark)),
    'mood': mood.name,
  };

  /// Everything by `kind id`, as the server has it.
  Map<String, String> get told => {
    for (final MapEntry(:key, :value) in looks.entries) 'planner $key': _text(value, value.toJson),
    for (final MapEntry(:key, :value) in _entries.entries) 'entry $key': _text(value, value.toJson),
    for (final MapEntry(:key, :value) in routines.entries)
      'routine $key': _text(value, value.toJson),
    for (final MapEntry(:key, :value) in _habits.entries) 'habit $key': _text(value, value.toJson),
    for (final MapEntry(:key, :value) in _kept.entries)
      'habitday $key': jsonEncode(_keptData(value)),
    for (final MapEntry(:key, :value) in _moods.entries)
      'mood $key': jsonEncode(_moodData(key, value)),
    for (final MapEntry(:key, :value) in _faces.entries)
      '${value.kind} $key': _text(value, value.toJson),
    for (final MapEntry(:key, :value) in penned.entries) 'penned $key': _text(value, value.toJson),
    for (final MapEntry(:key, :value) in _common.entries) key: jsonEncode(value),
  };

  String? tell(String kind, String id) => switch (kind) {
    'planner' => looks[id] == null ? null : _text(looks[id]!, looks[id]!.toJson),
    'entry' => _entries[id] == null ? null : _text(_entries[id]!, _entries[id]!.toJson),
    'routine' => routines[id] == null ? null : _text(routines[id]!, routines[id]!.toJson),
    _ when _common.containsKey('$kind $id') => jsonEncode(_common['$kind $id']),
    'habit' => _habits[id] == null ? null : _text(_habits[id]!, _habits[id]!.toJson),
    'habitday' => _kept[id] == null ? null : jsonEncode(_keptData(_kept[id]!)),
    'mood' => _moods[id] == null ? null : jsonEncode(_moodData(id, _moods[id]!)),
    'moodicon' ||
    'habiticon' ||
    'boxicon' => _faces[id] == null ? null : _text(_faces[id]!, _faces[id]!.toJson),
    'penned' => penned[id] == null ? null : _text(penned[id]!, penned[id]!.toJson),
    _ => null,
  };

  /// [data] the way this phone would tell it.
  static Json asKept(String kind, String id, Json data) => switch (kind) {
    'planner' => PlanLook.fromJson(data).toJson(),
    'entry' => PlanEntry.fromJson(id, data).toJson(),
    'routine' => Routine.fromJson(id, data).toJson(),
    'habit' => Habit.fromJson(id, data).toJson(),
    'habitday' => {'planner': ?data['planner'], 'habit': data['habit'], 'day': data['day']},
    'mood' => {'planner': ?data['planner'], 'day': data['day'], 'mood': (_moodIn(data)).name},
    'moodicon' || 'habiticon' || 'boxicon' => _Shown.fromJson(kind, data).toJson(),
    'penned' => Penned.fromJson(data)!.toJson(),
    _ => const {},
  };

  /// One of a newer app looks like the one in the middle.
  static DayMood _moodIn(Json data) => DayMood.values.asNameMap()[data['mood']] ?? DayMood.fine;

  /// Puts [data] in its place, or takes away what's there. Gives the days that look otherwise
  /// now, in which planner; null for all of them.
  Iterable<(String?, DateTime?)> take(String kind, String id, Json? data) {
    touched = true;
    if (_ofOne.contains(kind)) {
      final name = '$kind $id';
      if (_common.remove(name) != null && data == null) return const [];
      if (data != null && data['planner'] == null) {
        _common[name] = asKept(kind, id, data);
        return const [];
      }
    }
    switch (kind) {
      case 'planner':
        data == null ? looks.remove(id) : looks[id] = PlanLook.fromJson(data);
        return [(id, null)];
      case 'entry':
        final before = drop(id);
        final now = data == null ? null : PlanEntry.fromJson(id, data);
        if (now != null) put(now);
        return [
          for (final one in [?before, ?now]) (one.planner, one.day),
        ];
      case 'routine':
        final before = routines.remove(id);
        final now = data == null ? null : Routine.fromJson(id, data);
        if (now != null) routines[id] = now;
        return [
          for (final one in [?before, ?now]) (one.planner, null),
        ];
      case 'habit':
        final before = _habits.remove(id);
        if (before != null) _habitsOf[before.planner]?.remove(before.id);
        final now = data == null ? null : Habit.fromJson(id, data);
        if (now != null) (_habitsOf[now.planner] ??= {})[now.id] = _habits[id] = now;
        return [
          for (final one in {?before?.planner, ?now?.planner}) (one, null),
        ];
      case 'habitday':
        final before = _kept.remove(id);
        final now = data == null
            ? null
            : (
                planner: data['planner']! as String,
                habit: data['habit']! as String,
                day: DateTime.parse(data['day']! as String),
              );
        if (now != null) _kept[id] = now;
        return [
          for (final one in [?before, ?now]) (one.planner, one.day),
        ];
      case 'mood':
        data == null ? _moods.remove(id) : _moods[id] = _moodIn(data);
        return [(_plannerIn(id), _dayIn(id))];
      case 'moodicon' || 'habiticon' || 'boxicon':
        final before = _faces.remove(id);
        final now = data == null ? null : _Shown.fromJson(kind, data);
        if (now != null) _faces[id] = now;
        return [
          for (final one in {?before, ?now}) (one.planner, one.day),
        ];
      case 'penned':
        final now = data == null ? null : Penned.fromJson(data);
        now == null ? penned.remove(id) : penned[id] = now;
        _pens = null;
        return const [(null, null)];
    }
    return const [];
  }

  String get text {
    final all = {for (final kind in kinds) kind: <String>[]};
    for (final MapEntry(:key, :value) in told.entries) {
      final space = key.indexOf(' ');
      all[key.substring(0, space)]!.add('${jsonEncode(key.substring(space + 1))}:$value');
    }
    return '{${[for (final MapEntry(:key, :value) in all.entries) '"$key":{${value.join(',')}}'].join(',')}}';
  }

  /// What can't be read is left out: the server has it still.
  void read(Json json) {
    for (final kind in kinds) {
      for (final MapEntry(:key, :value) in (json[kind] as Json? ?? const {}).entries) {
        try {
          take(kind, key, value! as Json);
        } on Object {
          continue;
        }
      }
    }
    share();
  }
}

/// Whether [a] and [b] would set out a page alike.
bool sameLook(PlanLook a, PlanLook b) =>
    a.each == b.each &&
    a.title == b.title &&
    a.text == b.text &&
    a.main == b.main &&
    a.soft == b.soft &&
    a.paper == b.paper &&
    a.ruling == b.ruling &&
    a.tick == b.tick &&
    a.round == b.round &&
    a.penned == b.penned &&
    a.sections.length == b.sections.length &&
    a.sections.containsAll(b.sections) &&
    mapEquals(a.names, b.names) &&
    listEquals(a.hours, b.hours) &&
    listEquals(a.gathers, b.gathers);
