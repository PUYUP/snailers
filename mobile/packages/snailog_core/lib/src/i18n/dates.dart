import 'package:material_ui/material_ui.dart';

import 'tr.dart';

/// Names of months and days, whole and short, in the app's language. Not cut from what
/// `MaterialLocalizations` writes: the month isn't first in every language, nor three letters.

List<String> get monthNames => [
  tr('January'), tr('February'), tr('March'), tr('April'), tr('May'), tr('June'), //
  tr('July'), tr('August'), tr('September'), tr('October'), tr('November'), tr('December'),
];

List<String> get weekdayNames => [
  tr('Monday'),
  tr('Tuesday'),
  tr('Wednesday'),
  tr('Thursday'),
  tr('Friday'),
  tr('Saturday'),
  tr('Sunday'),
];

const _thaiMonths = [
  'ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.', //
  'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.',
];
const _thaiDays = ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];

bool get _eastAsian =>
    const {AppLanguage.japanese, AppLanguage.korean, AppLanguage.chinese}.contains(appLanguage);

String _start(String name, int letters) =>
    name.length <= letters ? name : name.substring(0, letters);

/// "Jan", "1月".
String shortMonth(int month) {
  final name = monthNames[month - 1];
  if (_eastAsian) return name.replaceAll(' ', '');
  if (appLanguage == AppLanguage.thai) return _thaiMonths[month - 1];
  // "juin" and "juillet".
  return _start(name, appLanguage == AppLanguage.french && (month == 6 || month == 7) ? 4 : 3);
}

/// "J", or "1" where months have numbers for names.
String monthLetter(int month) =>
    _eastAsian || appLanguage == AppLanguage.thai ? '$month' : _start(monthNames[month - 1], 1);

/// "Mon", "月"; [weekday] is 0 for Monday.
String shortWeekday(int weekday) {
  final name = weekdayNames[weekday];
  return switch (appLanguage) {
    AppLanguage.japanese || AppLanguage.korean => _start(name, 1),
    AppLanguage.chinese => '週${name.substring(name.length - 1)}',
    AppLanguage.thai => _thaiDays[weekday],
    _ => _start(name, 3),
  };
}

/// "M", "月": at the head of a column.
String weekdayLetter(int weekday) => switch (appLanguage) {
  AppLanguage.chinese => shortWeekday(weekday).substring(1),
  AppLanguage.thai => shortWeekday(weekday).replaceAll('.', ''),
  _ => _start(shortWeekday(weekday), 1),
};

/// A month or day as it's written inside a sentence.
String nameInside(String name) => switch (appLanguage) {
  AppLanguage.french ||
  AppLanguage.spanish ||
  AppLanguage.portuguese ||
  AppLanguage.italian ||
  AppLanguage.polish => name.toLowerCase(),
  _ => name,
};

/// "December 2026", "2026年12月".
String monthOfYear(int year, int month) {
  final name = monthNames[month - 1];
  return switch (appLanguage) {
    AppLanguage.japanese || AppLanguage.chinese => '$year年${name.replaceAll(' ', '')}',
    AppLanguage.korean => '$year년 $name',
    AppLanguage.spanish || AppLanguage.portuguese => '${nameInside(name)} de $year',
    _ => '${nameInside(name)} $year',
  };
}

/// "Dec 2026", "2026年12月".
String shortMonthOfYear(DateTime day) => _eastAsian
    ? monthOfYear(day.year, day.month)
    : '${nameInside(shortMonth(day.month))} ${day.year}';

/// "Jan 2, 2028", "2 Jan 2028", "2028.1.2": as short as a whole date can be.
String shortDay(DateTime day) => _eastAsian
    ? '${day.year}.${day.month}.${day.day}'
    : appLanguage == AppLanguage.english
    ? '${shortMonth(day.month)} ${day.day}, ${day.year}'
    : '${day.day} ${nameInside(shortMonth(day.month))} ${day.year}';

/// "Saturday", as it's written inside a sentence.
String weekdayOf(DateTime day) => nameInside(weekdayNames[day.weekday - 1]);

/// "January 6, 2027", as it's written on a page.
String wholeDate(DateTime day) {
  final month = monthNames[day.month - 1];
  return switch (appLanguage) {
    AppLanguage.english => '$month ${day.day}, ${day.year}',
    AppLanguage.japanese ||
    AppLanguage.chinese => '${day.year}年${month.replaceAll(' ', '')}${day.day}日',
    AppLanguage.korean => '${day.year}년 $month ${day.day}일',
    AppLanguage.german => '${day.day}. $month ${day.year}',
    AppLanguage.spanish ||
    AppLanguage.portuguese => '${day.day} de ${nameInside(month)} de ${day.year}',
    _ => '${day.day} ${nameInside(month)} ${day.year}',
  };
}

/// "January 4–10", "Dec 28 – Jan 3": the week that begins on [monday]; with the year if [whole].
String weekRange(DateTime monday, {bool whole = false}) {
  final sunday = DateTime(monday.year, monday.month, monday.day + 6);
  final (from, to) = (monday.day, sunday.day);
  final name = nameInside(monthNames[monday.month - 1]);
  final String range;
  if (monday.month == sunday.month) {
    range = switch (appLanguage) {
      AppLanguage.english => '$name $from–$to',
      AppLanguage.japanese || AppLanguage.chinese => '${name.replaceAll(' ', '')}$from日–$to日',
      AppLanguage.korean => '$name $from일–$to일',
      AppLanguage.german => '$from.–$to. $name',
      AppLanguage.spanish || AppLanguage.portuguese => '$from–$to de $name',
      _ => '$from–$to $name',
    };
  } else {
    String one(DateTime day) {
      final month = nameInside(shortMonth(day.month));
      return switch (appLanguage) {
        AppLanguage.english => '$month ${day.day}',
        AppLanguage.japanese || AppLanguage.chinese => '$month${day.day}日',
        AppLanguage.korean => '$month ${day.day}일',
        AppLanguage.german => '${day.day}. $month',
        _ => '${day.day} $month',
      };
    }

    range = '${one(monday)} – ${one(sunday)}';
  }
  if (!whole) return range;
  // As the week does, that belongs to the year most of it is in.
  final year = DateTime(monday.year, monday.month, monday.day + 3).year;
  return switch (appLanguage) {
    AppLanguage.english => '$range, $year',
    AppLanguage.japanese || AppLanguage.chinese => '$year年$range',
    AppLanguage.korean => '$year년 $range',
    AppLanguage.spanish || AppLanguage.portuguese => '$range de $year',
    _ => '$range $year',
  };
}

/// "2027 · Week 1", of the week that begins on [monday]: the first one is that with January 4.
String weekOfYear(DateTime monday) {
  final thursday = DateTime.utc(monday.year, monday.month, monday.day + 3);
  final week = thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7 + 1;
  return '${thursday.year} · ${tr('Week {number}', {'number': week})}';
}

/// "09:30", "09.30": [minutes] since midnight.
String clockTime(int minutes) {
  String two(int number) => '$number'.padLeft(2, '0');
  final point = appLanguage == AppLanguage.indonesian ? '.' : ':';
  return '${two(minutes ~/ 60 % 24)}$point${two(minutes % 60)}';
}

/// "January 2", and the year when it isn't this one: "January 2, 2027".
String dayAndYear(BuildContext context, DateTime day) {
  if (day.year == DateTime.now().year) return dayOfMonth(context, day);
  return appLanguage == AppLanguage.english
      ? '${dayOfMonth(context, day)}, ${day.year}'
      : MaterialLocalizations.of(context).formatShortDate(day);
}

/// "December 20", in other languages as short as they write it.
String dayOfMonth(BuildContext context, DateTime day) => appLanguage == AppLanguage.english
    ? '${monthNames[day.month - 1]} ${day.day}'
    : MaterialLocalizations.of(context).formatShortMonthDay(day);
