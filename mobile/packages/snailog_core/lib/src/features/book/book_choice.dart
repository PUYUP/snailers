import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/storage/preferences.dart';
import '../../i18n/dates.dart';
import '../modules/hobbies.dart';
import '../stats/stats_providers.dart';
import '../../i18n/tr.dart';

/// Which days a book is about: a month, or without one the whole year.
typedef BookSpan = ({int year, int? month});

extension BookSpanDays on BookSpan {
  /// From how it's written, like 2026-11; null when that says no month.
  static BookSpan? ofMonth(String? written) =>
      switch (written?.split('-').map(int.tryParse).toList()) {
        [final year?, final month?] when month >= 1 && month <= 12 => (year: year, month: month),
        _ => null,
      };

  DateTime get start => DateTime(year, month ?? 1);
  DateTime get end => month == null ? DateTime(year, 12, 31) : DateTime(year, month! + 1, 0);

  /// "December", or "My 2026".
  String get title => month == null ? tr('My {year}', {'year': year}) : monthNames[month! - 1];

  /// "December 2026", or "2026": in a sentence and as a file.
  String get days => month == null ? '$year' : monthOfYear(year, month!);
}

/// Colours for the cover, beside those someone mixes.
const bookCoverColours = [
  Color(0xFFDDE5BF),
  Color(0xFFFFE5A6),
  Color(0xFFE0D8FF),
  Color(0xFFFFD3CF),
  Color(0xFFD9B892),
  Color(0xFFCFE6EA),
  Color(0xFFF2937E),
  Color(0xFF8DB36B),
  Color(0xFF6FAFB8),
  Color(0xFF84492A),
  Color(0xFF2C3566),
  Color(0xFF2B211B),
];

/// What goes in it.
@immutable
class BookChoices {
  const BookChoices({
    this.cover = const Color(0xFFDDE5BF),
    this.stories = true,
    this.madeWith = true,
    this.live = true,
    this.numbers = true,
    this.private = true,
  });

  /// Its colour, any there is.
  final Color cover;
  final bool stories;
  final bool madeWith;
  final bool live;
  final bool numbers;

  /// Private creations too: it's their own book.
  final bool private;

  BookChoices copyWith({
    Color? cover,
    bool? stories,
    bool? madeWith,
    bool? live,
    bool? numbers,
    bool? private,
  }) => BookChoices(
    cover: cover ?? this.cover,
    stories: stories ?? this.stories,
    madeWith: madeWith ?? this.madeWith,
    live: live ?? this.live,
    numbers: numbers ?? this.numbers,
    private: private ?? this.private,
  );
}

class BookChoicesController extends Notifier<BookChoices> {
  @override
  BookChoices build() {
    final cover = ref.watch(preferencesProvider)?.getInt(_cover);
    return BookChoices(cover: cover == null ? bookCoverColours.first : Color(cover));
  }

  static const _cover = 'book_cover';

  void change(BookChoices choices) {
    if (choices.cover != state.cover) {
      ref.read(preferencesProvider)?.setInt(_cover, choices.cover.toARGB32());
    }
    state = choices;
  }
}

final bookChoicesProvider = NotifierProvider<BookChoicesController, BookChoices>(
  BookChoicesController.new,
);

String _day(DateTime day) => day.toIso8601String().substring(0, 10);

/// How many creations come at a time.
const _part = 40;

/// Everything finished in those days, oldest first. A year can have hundreds of them, each
/// with its photos and moments: they're read in parts.
final bookProvider = FutureProvider.autoDispose.family<List<BookCreation>, BookSpan>((
  ref,
  span,
) async {
  final api = ref.watch(statsApiProvider);
  final module = StatsBookListModule.fromJson(ref.watch(hobbyProvider).module.toJson());
  final all = <BookCreation>[];
  while (true) {
    final some = await api.statsBookList(
      module: module,
      start: _day(span.start),
      end: _day(span.end),
      utcOffset: DateTime.now().timeZoneOffset.inMinutes,
      limit: _part,
      offset: all.length,
    );
    all.addAll(some);
    if (some.length != _part || !ref.mounted) return all;
  }
});

/// How many were finished in each month of a year, from January.
final madeInMonthsProvider = FutureProvider.autoDispose.family<List<int>, int>((ref, year) async {
  final BookSpan span = (year: year, month: null);
  final stats = await ref.watch(
    statsProvider((preset: StatsPreset.custom, start: span.start, end: span.end)).future,
  );
  final months = List.filled(12, 0);
  for (final bucket in stats.buckets) {
    final start = DateTime.parse(bucket.start);
    if (start.year == year) months[start.month - 1] += bucket.creations;
  }
  return months;
});

/// Today, for which month comes first.
final bookClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// The last month with something in it, of the past twelve; this one without any.
final latestMonthProvider = FutureProvider.autoDispose<BookSpan>((ref) async {
  final today = ref.watch(bookClockProvider)();
  final stats = await ref.watch(
    statsProvider((
      preset: StatsPreset.custom,
      start: DateTime(today.year, today.month - 11),
      end: DateTime(today.year, today.month + 1, 0),
    )).future,
  );
  for (final bucket in stats.buckets.reversed) {
    final start = DateTime.parse(bucket.start);
    if (bucket.creations > 0) return (year: start.year, month: start.month);
  }
  return (year: today.year, month: today.month);
});
