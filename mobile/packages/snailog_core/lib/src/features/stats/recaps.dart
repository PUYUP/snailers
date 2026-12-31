import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart' hide Used;

import '../../config/app_config.dart';
import '../canvas/shelf.dart';
import '../canvas/used.dart';
import '../collection/application/collection_providers.dart';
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

final recapProvider = FutureProvider.autoDispose.family<Recap, StatsRange>((ref, range) async {
  final today = ref.watch(todayProvider);
  final (stats, digital) = await (
    ref.watch(statsProvider(range).future),
    ref.watch(journalSumProvider(range).future),
  ).wait;
  return Recap(stats, digital, today);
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
  final (from, until) = (
    range.start!,
    DateTime(range.end!.year, range.end!.month, range.end!.day + 1),
  );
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
