import 'pack.dart';

/// The days a pack is made for. It's free for everyone from the first to the last of them.
typedef Moment = ({DateTime day, DateTime from, DateTime until, bool around});

DateTime _date(int year, int month, int day) => DateTime(year, month, day);

/// From [before] days before it until [after] days after.
Moment _near(DateTime day, {int before = 2, int after = 1, bool around = false}) => (
  day: day,
  from: _date(day.year, day.month, day.day - before),
  until: _date(day.year, day.month, day.day + after),
  around: around,
);

// Those that follow the moon, as far ahead as they're known. Ramadan and Eid begin when the
// new moon is seen, a day sooner or later from place to place.
final _lunarNewYear = [
  _date(2027, 2, 6),
  _date(2028, 1, 26),
  _date(2029, 2, 13),
  _date(2030, 2, 3),
];
final _ramadan = [
  _date(2027, 2, 8),
  _date(2028, 1, 28),
  _date(2029, 1, 16),
  _date(2030, 1, 5),
  _date(2030, 12, 26),
];
final _eid = [
  _date(2027, 3, 9),
  _date(2028, 2, 26),
  _date(2029, 2, 14),
  _date(2030, 2, 4),
  _date(2031, 1, 24),
];
final _diwali = [_date(2027, 10, 29), _date(2028, 10, 17), _date(2029, 11, 5), _date(2030, 10, 26)];

/// Western Easter Sunday, by the Gregorian reckoning.
DateTime easterOf(int year) {
  final a = year % 19;
  final (b, c) = (year ~/ 100, year % 100);
  final h = (19 * a + b - b ~/ 4 - (b - (b + 8) ~/ 25 + 1) ~/ 3 + 15) % 30;
  final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - c % 4) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final day = h + l - 7 * m + 114;
  return _date(year, day ~/ 31, day % 31 + 1);
}

DateTime _secondSundayOfMay(int year) {
  final first = _date(year, 5, 1).weekday;
  return _date(year, 5, 1 + (DateTime.sunday - first) % 7 + 7);
}

/// Of one year; all of the ones that follow the moon.
Iterable<Moment> _momentsOf(WashiPack pack, int year) => switch (pack.id) {
  'new-year' => [_near(_date(year, 1, 1))],
  'valentine' => [_near(_date(year, 2, 14))],
  'easter' => [_near(easterOf(year))],
  'kartini' => [_near(_date(year, 4, 21))],
  // In much of the world, and in Indonesia.
  'mothers-day' => [_near(_secondSundayOfMay(year)), _near(_date(year, 12, 22))],
  '17-august' => [_near(_date(year, 8, 17))],
  'batik' => [_near(_date(year, 10, 2))],
  'halloween' => [_near(_date(year, 10, 31))],
  'christmas' => [_near(_date(year, 12, 25))],
  'lunar-new-year' => [for (final day in _lunarNewYear) _near(day)],
  'diwali' => [for (final day in _diwali) _near(day)],
  // The whole month, until Eid.
  'ramadan' => [
    for (final (index, day) in _ramadan.indexed)
      (day: day, from: _date(day.year, day.month, day.day - 1), until: _eid[index], around: true),
  ],
  'eid' => [for (final day in _eid) _near(day, before: 1, after: 6, around: true)],
  _ => const [],
};

/// The moment it's in at [now], or the next one. Null for a pack for any day.
Moment? momentOf(WashiPack pack, DateTime now) {
  final today = _date(now.year, now.month, now.day);
  final coming = [
    for (final year in [today.year, today.year + 1])
      for (final moment in _momentsOf(pack, year))
        if (!moment.until.isBefore(today)) moment,
  ]..sort((a, b) => a.day.compareTo(b.day));
  return coming.firstOrNull;
}

bool isMoment(WashiPack pack, DateTime now) => !(momentOf(pack, now)?.from.isAfter(now) ?? true);

/// Those whose days are on now or come next, the nearest first.
List<(WashiPack, Moment)> comingUp(DateTime now, {int count = 3}) {
  final all = [
    for (final pack in WashiPack.all)
      if (momentOf(pack, now) case final moment?) (pack, moment),
  ]..sort((a, b) => a.$2.day.compareTo(b.$2.day));
  return all.take(count).toList();
}
