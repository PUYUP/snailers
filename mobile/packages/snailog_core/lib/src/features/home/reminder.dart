import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/preferences.dart';
import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../canvas/journal_paper.dart' show journalPeekProvider;
import '../stats/recaps.dart';
import '../stats/stats_providers.dart' show StatsRange, journalSumProvider, statsHereProvider;
import 'home_order.dart' show hasDigitalProvider;
import 'home_providers.dart';

/// What the snail on top of home has with it: a month or a year that's almost over, or that
/// has just become something to look back on.
class Reminder {
  const Reminder._({
    required this.year,
    required this.month,
    required this.left,
    required this.leaf,
    required this.before,
  });

  final int year;

  /// Null for the whole year.
  final int? month;

  /// The days there still are after today; null once it's over.
  final int? left;

  /// What's on the calendar, and on the leaf that comes off it.
  final (String, String) leaf;
  final (String, String)? before;

  bool get wholeYear => month == null;

  /// Each message is told once: that it's almost over, and that it's done.
  String get id => '${left == null ? 'done' : 'ending'}-$year${wholeYear ? '' : '-$month'}';

  String get route => switch (month) {
    final month? => Routes.month(year, month),
    null => Routes.year(year),
  };

  StatsRange get range => switch (month) {
    final month? => monthRange(year, month),
    null => yearRange(year),
  };

  String get text {
    final said = switch (month) {
      final month? => switch ((nameInside(monthNames[month - 1]), left)) {
        (final name, null) => tr('Your {month} is ready!', {'month': name}),
        (final name, 0) => tr('Last day of {month}!', {'month': name}),
        (final name, 1) => tr('One day left in {month}', {'month': name}),
        (final name, _) => tr('Two days left in {month}', {'month': name}),
      },
      null => switch (left) {
        null => tr('Your {year} is ready!', {'year': year}),
        0 => tr('Last day of {year}!', {'year': year}),
        1 => tr('One day left in {year}', {'year': year}),
        _ => tr('Two days left in {year}', {'year': year}),
      },
    };
    return '${said[0].toUpperCase()}${said.substring(1)}';
  }
}

/// The last three days of a month and the first five after it; of a year the first ten, and
/// around New Year only the year. Null on every other day: then the snail is on its own.
Reminder? reminderOn(DateTime today) {
  String name(int month) => shortMonth(month).toUpperCase();
  final left = DateTime(today.year, today.month + 1, 0).day - today.day;
  if (left < 3) {
    return Reminder._(
      year: today.year,
      month: today.month == DateTime.december ? null : today.month,
      left: left,
      leaf: (name(today.month), '${today.day}'),
      before: null,
    );
  }
  if (today.month == DateTime.january && today.day <= 10) {
    return Reminder._(
      year: today.year - 1,
      month: null,
      left: null,
      leaf: (name(1), '${today.year}'),
      before: (name(12), '${today.year - 1}'),
    );
  }
  if (today.day <= 5) {
    final last = DateTime(today.year, today.month, 0);
    return Reminder._(
      year: last.year,
      month: last.month,
      left: null,
      leaf: (name(today.month), '${today.day}'),
      before: (name(last.month), '${last.day}'),
    );
  }
  return null;
}

/// Whether there's something of those days. This phone knows, mostly; the server is only asked
/// when it knows of nothing, and not each time the app is opened.
final _anythingInProvider = FutureProvider.autoDispose.family<bool, StatsRange>((ref, range) async {
  final digital = await ref.watch(journalSumProvider(range).future);
  if ((digital?.pages ?? 0) > 0) return true;
  final here = await ref.watch(statsHereProvider(range).future);
  if (here != null && !Recap(here, digital, ref.watch(todayProvider)).isEmpty) return true;
  return !(await ref.watch(recapProvider(range).future)).isEmpty;
});

/// The one for today; null too when there's nothing to look back on.
final reminderProvider = FutureProvider.autoDispose<Reminder?>((ref) async {
  final reminder = reminderOn(ref.watch(todayProvider));
  if (reminder == null) return null;
  if (reminder.left == null) {
    try {
      return await ref.watch(_anythingInProvider(reminder.range).future) ? reminder : null;
    } on Object {
      return null; // nothing on this phone, and no internet
    }
  }
  // It's not for someone who has only just come.
  if (ref.watch(hasDigitalProvider)) {
    if ((await ref.watch(journalPeekProvider.future)).isNotEmpty) return reminder;
  }
  final made = await ref.watch(
    homeProvider.selectAsync(
      (home) => home.creations.count + home.materials.count + home.tools.count > 0,
    ),
  );
  return made ? reminder : null;
});

/// The message that was tapped last; kept on this device.
class SeenReminder extends Notifier<String?> {
  static const _key = 'recap_seen';

  @override
  String? build() => ref.watch(preferencesProvider)?.getString(_key);

  void saw(Reminder reminder) {
    state = reminder.id;
    ref.read(preferencesProvider)?.setString(_key, reminder.id);
  }
}

final seenReminderProvider = NotifierProvider<SeenReminder, String?>(SeenReminder.new);
