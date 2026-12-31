/// What's planned, as it's kept: on the days of a planner, whatever its pages look like. Times
/// are those of a clock on the wall, in minutes since midnight.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show listEquals;

import '../../i18n/tr.dart';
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
  month;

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
  };

  /// Counted from the first Monday of 2000 on, or from its first month.
  int numberOf(DateTime day) => switch (this) {
    PlanEach.day => _daysBetween(_monday, day),
    week => (_daysBetween(_monday, day) / 7).floor(),
    month => (day.year - 2000) * 12 + day.month - 1,
  };

  DateTime numbered(int number) => switch (this) {
    PlanEach.day => dayAfter(_monday, number),
    week => dayAfter(_monday, number * 7),
    month => DateTime(2000, 1 + number),
  };

  /// The page that's [by] further on.
  DateTime after(DateTime day, [int by = 1]) => numbered(numberOf(day) + by);

  List<DateTime> daysOf(DateTime day) {
    final (start, end) = (startOf(day), after(day));
    return [for (var i = 0; i < _daysBetween(start, end); i++) dayAfter(start, i)];
  }
}

/// The parts of a page that can be left out.
enum PlanSection { plan, task, habit, note, mood }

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

/// How a mood or a habit is shown.
class Face {
  const Face(this.picture, {this.ratio = 1, this.color, this.chosen});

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
  );

  static const _drawn = 'line/', _typed = 'emoji/';

  static String drawnBy(String icon) => '$_drawn$icon';
  static String emoji(String sign) => '$_typed$sign';

  /// Something drawn with lines (`line/happy`), an emoji (`emoji/😢`) or a sticker.
  final String picture;

  /// Of a sticker: height / width.
  final double ratio;

  /// Of its lines, before it's the one; null for the colour of the planner.
  final Color? color;

  /// What tells that it's this mood, or that the habit was kept up; null for the colour of the
  /// planner.
  final Color? chosen;

  /// One of `planIcons`, when it's drawn with lines.
  String? get line => picture.startsWith(_drawn) ? picture.substring(_drawn.length) : null;
  String? get sign => picture.startsWith(_typed) ? picture.substring(_typed.length) : null;

  Face but({String? picture, double? ratio, Color? Function()? color, Color? Function()? chosen}) =>
      Face(
        picture ?? this.picture,
        ratio: ratio ?? this.ratio,
        color: color == null ? this.color : color(),
        chosen: chosen == null ? this.chosen : chosen(),
      );

  bool isLike(Face other) =>
      picture == other.picture &&
      ratio == other.ratio &&
      color == other.color &&
      chosen == other.chosen;
}

/// A mood or a habit, by its name: `happy`, or the id of the habit, which is never like that.
typedef Faced = String;

DayMood? moodCalled(Faced name) => DayMood.values.asNameMap()[name];

/// How it's shown in all of [planner]; or only on its page of [day].
class _Shown {
  const _Shown(this.faced, this.face, {this.planner, this.day});

  factory _Shown.fromJson(String kind, Json json) {
    final faced = kind == 'moodicon' ? Plans._moodIn(json).name : json['habit']! as String;
    return _Shown(
      faced,
      Face._read(switch (moodCalled(faced)) {
        final mood? => Face.usual(mood),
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

  String get kind => kindOf(faced);
  static String kindOf(Faced faced) => moodCalled(faced) == null ? 'habiticon' : 'moodicon';

  Json toJson() => {
    moodCalled(faced) == null ? 'habit' : 'mood': faced,
    'picture': face.picture,
    if (face.ratio != 1) 'ratio': face.ratio,
    'color': ?face.color?.toARGB32(),
    'chosen': ?face.chosen?.toARGB32(),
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

/// All there is of one day in a planner.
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

/// Everything someone planned, in all their planners.
class Plans {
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
    _ => habitsOf(planner)[faced]?.usual ?? Face(Face.drawnBy('star')),
  };

  /// How it looks on every page of [planner] that has none of its own.
  Face faceOf(String planner, Faced faced) =>
      _faces[faceId(planner, faced)]?.face ?? usualFace(planner, faced);

  /// How it looks on the page of [day] in [planner] only; null when that's as everywhere.
  Face? ownFace(Faced faced, String planner, DateTime day) =>
      _faces[faceId(planner, faced, day)]?.face;

  /// The pictures that moods and habits are shown with, on any page.
  Iterable<String> get facePictures => _faces.values.map((one) => one.face.picture);

  /// What to put in place, by `kind id`, for [faced] to look like [face]: on every page of
  /// [planner], or on that of [day]. With null it looks as it did to begin with, or as on the
  /// others.
  static (String, Json?) faceChange(String planner, Faced faced, Face? face, [DateTime? day]) => (
    '${_Shown.kindOf(faced)} ${faceId(planner, faced, day)}',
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

  /// How moods and [habits] look on the page of [planner] that begins on [start].
  Map<Faced, Face> _facesOn(String planner, DateTime start, Iterable<Habit> habits) => {
    if (_faces.isNotEmpty)
      for (final faced in [
        for (final mood in DayMood.values) mood.name,
        for (final habit in habits) habit.id,
      ])
        faced: ownFace(faced, planner, start) ?? faceOf(planner, faced),
  };

  PlanEach eachOf(String planner) => looks[planner]?.each ?? PlanEach.day;

  /// Every day that's on the page of [day]. The first one knows how all of it looks.
  List<DayPlan> onPage(String planner, DateTime day) {
    final days = eachOf(planner).daysOf(day);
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

  /// Whether there's something about [day] to know from afar. What's there every day isn't: all
  /// of them would have it.
  bool isFilled(String planner, DateTime day) =>
      hasAny(planner, day) ||
      routines.values.any(
        (one) => one.planner == planner && one.weekdays.isNotEmpty && one.isOn(day),
      );

  /// The same for all of the page of [day].
  bool isPageFilled(String planner, DateTime day) =>
      eachOf(planner).daysOf(day).any((one) => isFilled(planner, one));

  /// Whether anything is written on [day] in [planner], or ticked or felt then.
  bool hasAny(String planner, DateTime day) {
    if (_onDay['$planner ${dayMark(day)}']?.any((id) => !_entries[id]!.skipped) ?? false) {
      return true;
    }
    return moodOf(planner, day) != null ||
        habitsOf(planner).keys.any((habit) => isKept(planner, habit, day));
  }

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
    'moodicon' || 'habiticon' => _faces[id] == null ? null : _text(_faces[id]!, _faces[id]!.toJson),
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
    'moodicon' || 'habiticon' => _Shown.fromJson(kind, data).toJson(),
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
      case 'moodicon' || 'habiticon':
        final before = _faces.remove(id);
        final now = data == null ? null : _Shown.fromJson(kind, data);
        if (now != null) _faces[id] = now;
        return [
          for (final one in {?before, ?now}) (one.planner, one.day),
        ];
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
    a.sections.length == b.sections.length &&
    a.sections.containsAll(b.sections) &&
    listEquals(a.hours, b.hours);
