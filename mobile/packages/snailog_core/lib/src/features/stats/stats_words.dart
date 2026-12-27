import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../collection/presentation/labels.dart';
import '../live/presentation/live_tab.dart' show duration;
import 'stats_providers.dart';
import '../../i18n/tr.dart';

/// Words for the numbers, on the page and on the picture to share.

String spentTime(int minutes) => minutes == 0
    ? duration(Duration.zero).replaceFirst('<1', '0')
    : duration(Duration(minutes: minutes));

String money(Stats stats, String? amount) => formatPrice(amount, stats.currency);

String weeks(int count) => counted(count, 'week', 'weeks');

/// "Jul 4 – Dec 25, 2026".
String daysOf(BuildContext context, Stats stats) {
  final words = MaterialLocalizations.of(context);
  final (start, end) = (DateTime.parse(stats.start), DateTime.parse(stats.end));
  if (start == end) return words.formatShortDate(end);
  final from = start.year == end.year
      ? words.formatShortMonthDay(start)
      : words.formatShortDate(start);
  return '$from – ${words.formatShortDate(end)}';
}

/// "all time", "the last year", or the days themselves.
String periodOf(BuildContext context, StatsRange range, Stats stats) => switch (range.preset) {
  StatsPreset.all => tr('so far'),
  StatsPreset.year => tr('in the last year'),
  StatsPreset.quarter => tr('in the last 3 months'),
  StatsPreset.month => tr('in the last 30 days'),
  StatsPreset.custom => daysOf(context, stats),
};

List<String> get weekdayNames => [
  tr('Monday'),
  tr('Tuesday'),
  tr('Wednesday'),
  tr('Thursday'),
  tr('Friday'),
  tr('Saturday'),
  tr('Sunday'),
];

/// What the hours say about them; null when there's nothing to go by.
({String name, IconData icon, String when})? rhythmOf(Stats stats) {
  if (stats.hours.every((count) => count == 0)) return null;
  int sum(Iterable<int> hours) => hours.fold(0, (total, hour) => total + stats.hours[hour % 24]);
  final kinds = [
    (sum([for (var h = 21; h < 29; h++) h]), tr('Night owl'), Icons.nightlight_outlined),
    (sum([for (var h = 17; h < 21; h++) h]), tr('Evening maker'), Icons.wb_twilight_outlined),
    (sum([for (var h = 11; h < 17; h++) h]), tr('Daylight maker'), Icons.wb_sunny_outlined),
    (sum([for (var h = 5; h < 11; h++) h]), tr('Early bird'), Icons.egg_alt_outlined),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  final (_, name, icon) = kinds.first;
  final busiest = stats.weekdays.indexed.reduce((a, b) => b.$2 > a.$2 ? b : a).$1;
  return (name: name, icon: icon, when: tr('mostly on {day}s', {'day': weekdayNames[busiest]}));
}
