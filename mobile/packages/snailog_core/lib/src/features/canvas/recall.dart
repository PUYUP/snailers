/// "Take me back here": a page that comes back on a day someone chose, with a few words to
/// oneself. The phone rings for it (`plan_rings.dart`).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable, listEquals;

import '../../i18n/tr.dart';
import 'shelf.dart' show PageLabel;

/// The same day [by] months on, or the last one of a shorter month.
DateTime monthsAfter(DateTime day, int by) => _inMonth(day.year, day.month + by, day.day);

/// February 29 is the 28th in most years.
DateTime _inMonth(int year, int month, int day) =>
    DateTime(year, month, math.min(day, DateTime(year, month + 1, 0).day));

/// What a journal on paper is called among the pages: it can come back like they do, and its
/// name and day are kept as those of a page are (`PageLabel`).
abstract final class OnPaper {
  static const _mark = 'made-';

  static String page(String item) => '$_mark$item';

  /// Which journal on paper [page] is; null for a page made here.
  static String? item(String page) => page.startsWith(_mark) ? page.substring(_mark.length) : null;
}

@immutable
class Recall {
  const Recall({
    required this.id,
    required this.page,
    required this.day,
    this.at = evening,
    this.things = const [],
    this.yearly = false,
    this.words = '',
    this.since,
    this.seen,
  });

  factory Recall.fromJson(String id, Map<String, Object?> json) => Recall(
    id: id,
    page: json['page']! as String,
    day: DateTime.parse(json['day']! as String),
    at: json['at']! as int,
    things: [...(json['things'] as List<Object?>? ?? const []).cast<String>()],
    yearly: json['yearly'] == true,
    words: json['words'] as String? ?? '',
    since: DateTime.tryParse(json['since'] as String? ?? ''),
    seen: DateTime.tryParse(json['seen'] as String? ?? ''),
  );

  /// Seven o'clock: when there's time to look back.
  static const evening = 19 * 60;

  /// As many letters as the words to oneself can have.
  static const longest = 500;

  final String id;
  final String page;

  /// What on the page it's about, if it isn't the whole of it: as long as one of them is there.
  final List<String> things;

  /// The first time it comes.
  final DateTime day;

  /// When on that day, in minutes since midnight.
  final int at;
  final bool yearly;
  final String words;

  /// The day it was set.
  final DateTime? since;

  /// The last of its days that someone did something about: it isn't waiting any more.
  final DateTime? seen;

  DateTime momentOn(DateTime day) => DateTime(day.year, day.month, day.day, at ~/ 60, at % 60);

  /// The next day it comes after [now]; null when it doesn't any more.
  DateTime? nextAfter(DateTime now) {
    if (momentOn(day).isAfter(now)) return day;
    if (!yearly) return null;
    final here = _inMonth(now.year, day.month, day.day);
    return momentOn(here).isAfter(now) ? here : _inMonth(now.year + 1, day.month, day.day);
  }

  /// The last day it came, until [now]; null before the first.
  DateTime? lastBefore(DateTime now) {
    if (momentOn(day).isAfter(now)) return null;
    if (!yearly) return day;
    final here = _inMonth(now.year, day.month, day.day);
    return momentOn(here).isAfter(now) ? _inMonth(now.year - 1, day.month, day.day) : here;
  }

  /// The day it came back, when nobody did anything about that yet.
  DateTime? waiting(DateTime now) {
    final last = lastBefore(now);
    final done = seen;
    return last == null || (done != null && !done.isBefore(last)) ? null : last;
  }

  Recall but({
    DateTime? day,
    int? at,
    List<String>? things,
    bool? yearly,
    String? words,
    DateTime? since,
    DateTime? Function()? seen,
  }) => Recall(
    id: id,
    page: page,
    day: day ?? this.day,
    at: at ?? this.at,
    things: things ?? this.things,
    yearly: yearly ?? this.yearly,
    words: words ?? this.words,
    since: since ?? this.since,
    seen: seen == null ? this.seen : seen(),
  );

  Map<String, Object?> toJson() => {
    'page': page,
    'day': PageLabel.dayKey(day),
    'at': at,
    if (things.isNotEmpty) 'things': things,
    if (yearly) 'yearly': true,
    if (words.isNotEmpty) 'words': words,
    if (since case final since?) 'since': PageLabel.dayKey(since),
    if (seen case final seen?) 'seen': PageLabel.dayKey(seen),
  };

  @override
  bool operator ==(Object other) =>
      other is Recall &&
      other.id == id &&
      other.page == page &&
      other.day == day &&
      other.at == at &&
      listEquals(other.things, things) &&
      other.yearly == yearly &&
      other.words == words &&
      other.since == since &&
      other.seen == seen;

  @override
  int get hashCode => Object.hash(id, page, day, at, yearly, words, since, seen);
}

/// How long before [day] something of [then] was, roundly: "A year ago". Null when it wasn't
/// before it.
String? agoOn(DateTime day, DateTime? then) {
  if (then == null) return null;
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(then.year, then.month, then.day)).inDays;
  if (days <= 0) return null;
  if (days == 1) return tr('Yesterday');
  var months = (day.year - then.year) * 12 + day.month - then.month;
  // Not until that day of the month; the last one of a shorter month is it as well.
  if (monthsAfter(then, months).isAfter(DateTime(day.year, day.month, day.day))) months--;
  if (months == 0) return tr('{count} days ago', {'count': days});
  if (months == 1) return tr('A month ago');
  if (months < 12) return tr('{count} months ago', {'count': months});
  final years = months ~/ 12;
  return years == 1 ? tr('A year ago') : tr('{count} years ago', {'count': years});
}

/// How far ahead [at] is, roundly: "In 4 minutes", "Tomorrow", "In a year".
String farOff(DateTime now, DateTime at) {
  final (today, day) = (
    DateTime(now.year, now.month, now.day),
    DateTime(at.year, at.month, at.day),
  );
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  if (days <= 0) {
    final minutes = (at.difference(now).inSeconds / 60).ceil();
    if (minutes <= 1) return tr('In a minute');
    if (minutes < 60) return tr('In {count} minutes', {'count': minutes});
    final hours = (minutes / 60).round();
    return hours == 1 ? tr('In an hour') : tr('In {count} hours', {'count': hours});
  }
  if (days == 1) return tr('Tomorrow');
  var months = (day.year - today.year) * 12 + day.month - today.month;
  if (monthsAfter(today, months).isAfter(day)) months--;
  if (months == 0) return tr('In {count} days', {'count': days});
  if (months == 1) return tr('In a month');
  if (months < 12) return tr('In {count} months', {'count': months});
  final years = months ~/ 12;
  return years == 1 ? tr('In a year') : tr('In {count} years', {'count': years});
}

/// What's ready to put on a page as a reminder; those with a date on them show the day.
enum RecallLook {
  calendar(dated: true),
  envelope(),
  bell(),
  ribbon(dated: true),
  ticket(dated: true),
  hourglass();

  const RecallLook({this.dated = false});

  final bool dated;

  static const _mark = 'recall/';

  String get label => switch (this) {
    calendar => tr('Calendar'),
    envelope => tr('Envelope'),
    bell => tr('Bell'),
    ribbon => tr('Ribbon'),
    ticket => tr('Ticket'),
    hourglass => tr('Hourglass'),
  };

  /// The name of its picture, on [day]. Drawn by the phone (`recall_art.dart`), so that the day
  /// is in the words of who looks at it.
  String on(DateTime day) => '$_mark$name${dated ? ':${PageLabel.dayKey(day)}' : ''}';

  /// What's called [picture], and the day on it.
  static (RecallLook, DateTime?)? of(String picture) {
    if (!picture.startsWith(_mark)) return null;
    final [name, ...day] = picture.substring(_mark.length).split(':');
    final look = values.asNameMap()[name];
    return look == null ? null : (look, DateTime.tryParse(day.firstOrNull ?? ''));
  }
}
