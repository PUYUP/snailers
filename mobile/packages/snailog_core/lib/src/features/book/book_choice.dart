import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../modules/hobbies.dart';
import '../stats/stats_providers.dart';
import '../../i18n/tr.dart';

/// Which days a book is about: a month, or without one the whole year.
typedef BookSpan = ({int year, int? month});

List<String> get monthNames => [
  tr('January'), tr('February'), tr('March'), tr('April'), tr('May'), tr('June'), //
  tr('July'), tr('August'), tr('September'), tr('October'), tr('November'), tr('December'),
];

extension BookSpanDays on BookSpan {
  DateTime get start => DateTime(year, month ?? 1);
  DateTime get end => month == null ? DateTime(year, 12, 31) : DateTime(year, month! + 1, 0);

  /// "December", or "My 2026".
  String get title => month == null ? tr('My {year}', {'year': year}) : monthNames[month! - 1];

  /// "December 2026", or "2026": in a sentence and as a file.
  String get days => month == null ? '$year' : '${monthNames[month! - 1]} $year';
}

/// The colour of the cover.
enum BookCover {
  sage('Sage', Color(0xFFDDE5BF)),
  butter('Butter', Color(0xFFFFE5A6)),
  lilac('Lilac', Color(0xFFE0D8FF)),
  rose('Rose', Color(0xFFFFD3CF)),
  kraft('Kraft', Color(0xFFD9B892));

  const BookCover(this._label, this.color);

  final String _label;
  String get label => tr(_label);
  final Color color;
}

/// What goes in it.
@immutable
class BookChoices {
  const BookChoices({
    this.cover = BookCover.sage,
    this.stories = true,
    this.madeWith = true,
    this.live = true,
    this.numbers = true,
    this.private = true,
  });

  final BookCover cover;
  final bool stories;
  final bool madeWith;
  final bool live;
  final bool numbers;

  /// Private creations too: it's their own book.
  final bool private;

  BookChoices copyWith({
    BookCover? cover,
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
  BookChoices build() => const BookChoices();

  void change(BookChoices choices) => state = choices;
}

final bookChoicesProvider = NotifierProvider<BookChoicesController, BookChoices>(
  BookChoicesController.new,
);

String _day(DateTime day) => day.toIso8601String().substring(0, 10);

/// Everything finished in those days, oldest first.
final bookProvider = FutureProvider.autoDispose.family<List<BookCreation>, BookSpan>(
  (ref, span) => ref
      .watch(statsApiProvider)
      .statsBookList(
        module: StatsBookListModule.fromJson(ref.watch(hobbyProvider).module.toJson()),
        start: _day(span.start),
        end: _day(span.end),
        utcOffset: DateTime.now().timeZoneOffset.inMinutes,
      ),
);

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
