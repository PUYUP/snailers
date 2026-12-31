import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart' hide Used;

import '../../config/app_config.dart';
import '../canvas/shelf.dart';
import '../canvas/used.dart';
import '../collection/application/collection_providers.dart';
import '../kept/kept_collection.dart' show keptProvider;
import '../modules/hobbies.dart';
import 'stats_providers.dart';

/// Today, for what depends on the season.
final todayProvider = Provider.autoDispose<DateTime>((_) => DateTime.now());

StatsRange yearRange(int year) =>
    (preset: StatsPreset.custom, start: DateTime(year), end: DateTime(year, 12, 31));

StatsRange monthRange(int year, int month) =>
    (preset: StatsPreset.custom, start: DateTime(year, month), end: DateTime(year, month + 1, 0));

/// What a month or a year adds up to, on paper and in the digital journals together.
class Recap {
  Recap(this.stats, this.digital, DateTime today)
    : days = {
        for (final day in stats.days) DateTime.parse(day.date),
        // A page of a planner can be of a day that's still to come.
        for (final page in digital?.begun ?? const <({String page, BookSize size, DateTime at})>[])
          if (!page.at.isAfter(today)) DateTime(page.at.year, page.at.month, page.at.day),
      };

  final Stats stats;
  final JournalSum? digital;

  /// Those with something done on them.
  final Set<DateTime> days;

  int get pages => digital?.pages ?? 0;
  bool get isEmpty => stats.creations == 0 && days.isEmpty && pages == 0;
}

/// When each creation in those days was finished, by what this phone keeps itself; null when it
/// keeps nothing.
final madeHereProvider = FutureProvider.autoDispose.family<List<DateTime>?, StatsRange>((
  ref,
  range,
) async {
  final kept = ref.watch(keptProvider.notifier);
  final module = ref.watch(hobbyProvider).module.toJson();
  final (from, until) = _between(range);
  final made = <DateTime>[];
  String? cursor;
  for (var page = 0; page < 40; page++) {
    final said = await kept.look('/api/v1/collection/items/', {
      'module': module,
      'kind': 'creation',
      'draft': false,
      'page_size': 100,
      'cursor': ?cursor,
    });
    if (said is! Map) return page == 0 ? null : made;
    for (final item in (said['results']! as List).cast<Map<String, Object?>>()) {
      final at = DateTime.parse(item['published_at']! as String).toLocal();
      if (!at.isBefore(from) && at.isBefore(until)) made.add(at);
    }
    cursor = switch (said['next']) {
      final String next => Uri.parse(next).queryParameters['cursor'],
      _ => null,
    };
    if (cursor == null) break;
  }
  return made;
});

/// The first moment of [range], and the first one after it.
(DateTime, DateTime) _between(StatsRange range) =>
    (range.start!, DateTime(range.end!.year, range.end!.month, range.end!.day + 1));

/// What can be told from [made] alone, in the words of the server. The rest is nothing.
Stats _statsOf(List<DateTime> made, StatsRange range) {
  String day(DateTime at) => at.toIso8601String().substring(0, 10);
  final days = <String, int>{};
  for (final at in made) {
    days[day(at)] = (days[day(at)] ?? 0) + 1;
  }
  int count(bool Function(DateTime at) which) => made.where(which).length;
  return Stats.fromJson({
    'start': day(range.start!),
    'end': day(range.end!),
    for (final name in const ['minutes', 'timed', 'longest', 'purchases', 'likes', 'waiting_count'])
      name: 0,
    for (final name in const ['minutes_before', 'spent_before', 'cost_per_creation']) name: null,
    'creations_before': null,
    'currency': '',
    'spent': '0',
    for (final name in const ['spent_other', 'shops', 'creation_costs', 'materials', 'tools'])
      name: const <Object?>[],
    'tags': const <Object?>[],
    'waiting': const <Object?>[],
    'creations': made.length,
    'active_days': days.length,
    'best_streak': 0,
    'days': [
      for (final MapEntry(:key, :value) in days.entries) {'date': key, 'count': value},
    ],
    'weekdays': [
      for (var weekday = 1; weekday <= 7; weekday++) count((at) => at.weekday == weekday),
    ],
    'hours': [for (var hour = 0; hour < 24; hour++) count((at) => at.hour == hour)],
    'bucket': 'month',
    'buckets': [
      for (
        var month = DateTime(range.start!.year, range.start!.month);
        !month.isAfter(range.end!);
        month = DateTime(month.year, month.month + 1)
      )
        {
          'start': day(month),
          'minutes': 0,
          'spent': '0',
          'creations': count((at) => at.year == month.year && at.month == month.month),
        },
    ],
  });
}

/// First what's on this phone, at once; then what the server says, if it can be reached. Only
/// when there's nothing here and no connection either there's nothing to show.
final recapProvider = StreamProvider.autoDispose.family<Recap, StatsRange>((ref, range) async* {
  final today = ref.watch(todayProvider);
  final (told, pages, here) = (
    ref.watch(statsProvider(range).future)..ignore(),
    ref.watch(journalSumProvider(range).future)..ignore(),
    ref.watch(madeHereProvider(range).future)..ignore(),
  );
  final digital = await pages;
  final made = await here.onError((_, _) => null);
  final mine = Recap(_statsOf(made ?? const [], range), digital, today);
  if (!mine.isEmpty) yield mine;
  try {
    yield Recap(await told, digital, today);
  } on Object {
    if (mine.isEmpty) rethrow;
  }
});

/// A photo of what was finished, or a page of a digital journal in small.
typedef RecapPrint = ({String? url, File? file, KindEnum kind, DateTime at});

/// The most on one page.
const printsOnAPage = 6;

/// A few of what was made in those days, the newest first.
final recapPrintsProvider = FutureProvider.autoDispose.family<List<RecapPrint>, StatsRange>((
  ref,
  range,
) async {
  final (from, until) = _between(range);
  final query = const ItemQuery(
    kind: KindEnum.creation,
    draft: false,
  ).inModule(ref.watch(hobbyProvider).module);
  final digital = await ref.watch(journalSumProvider(range).future);
  final items = await ref.watch(itemsProvider(query).future);
  final photos = <RecapPrint>[
    for (final item in items.items)
      if (item.publishedAt?.toLocal() case final at?
          when item.coverPhoto != null && !at.isBefore(from) && at.isBefore(until))
        (url: item.coverPhoto, file: null, kind: item.kind, at: at),
  ];
  // Whoever makes a lot finds what's longer ago further down.
  if (photos.length < printsOnAPage && items.goesOn && items.items.length < 400) {
    scheduleMicrotask(() {
      if (ref.mounted) unawaited(ref.read(itemsProvider(query).notifier).loadMore());
    });
  }
  if (AppConfig.journalCanvas && digital != null) {
    final shelf = await Shelf.open();
    // Not of a planner: what someone has to do isn't for a picture to share.
    final pages = digital.begun.where((one) => planIn(one.page) == null);
    for (final page in pages.take(printsOnAPage)) {
      if (await shelf.thumbs.of(page.page, page.size) case final file?) {
        photos.add((url: null, file: file, kind: KindEnum.creation, at: page.at));
      }
    }
  }
  return photos..sort((a, b) => b.at.compareTo(a.at));
});
