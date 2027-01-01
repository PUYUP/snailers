/// What the day of a page is called; for one of a planner that can be a week, a month or a year.
library;

import 'package:material_ui/material_ui.dart' show BuildContext;

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import 'planner.dart';
import 'shelf.dart';

/// "Wednesday, January 6"; with the year when it's another one.
String dayInWords(BuildContext context, DateTime day) =>
    '${weekdayNames[day.weekday - 1]}, ${dayAndYear(context, day)}';

/// What a planner is called by what each of its pages is for.
String eachInWords(PlanEach each) => switch (each) {
  PlanEach.day => tr('Day planner'),
  PlanEach.week => tr('Week planner'),
  PlanEach.month => tr('Month planner'),
  PlanEach.year => tr('Year planner'),
};

/// "January 4–10", "January 2027" and "2027"; a day as [dayInWords] has it.
String spanInWords(BuildContext context, PlanEach each, DateTime day) => switch (each) {
  PlanEach.day => dayInWords(context, day),
  PlanEach.week => weekRange(
    each.startOf(day),
    whole: dayAfter(each.startOf(day), 3).year != DateTime.now().year,
  ),
  PlanEach.month => monthOfYear(day.year, day.month),
  PlanEach.year => '${day.year}',
};

/// The day [page] is about, as short as in a list; null when nobody knows.
String? pageDay(BuildContext context, Shelf shelf, String page) {
  final day = shelf.dayOf(page);
  if (day == null) return null;
  if (planIn(page) case (final planner, final begins)? when begins == day) {
    final each = shelf.plans.eachOf(planner);
    if (each != PlanEach.day) return spanInWords(context, each, day);
  }
  return dayAndYear(context, day);
}
