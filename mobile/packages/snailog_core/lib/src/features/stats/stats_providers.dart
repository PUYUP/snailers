import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../config/app_config.dart';
import '../../core/network/api_providers.dart';
import '../canvas/recording.dart' show pageOfPiece, pieceBegan;
import '../canvas/shelf.dart';
import '../canvas/used.dart';
import '../kept/kept_collection.dart' show KeptCollection, keptProvider;
import '../kept/kept_stats.dart' show PageTime;
import '../modules/hobbies.dart';
import '../pro/pro_status.dart' show hasEverythingProvider;
import '../../i18n/tr.dart';

final statsApiProvider = Provider<StatsClient>((ref) => ref.watch(snailogApiProvider).stats);

enum StatsPreset {
  all('All time'),
  year('1 year'),
  quarter('3 months'),
  month('30 days'),
  custom('Pick');

  const StatsPreset(this._label);

  final String _label;
  String get label => tr(_label);
}

/// The days the numbers are about, both included; without them, all time.
typedef StatsRange = ({StatsPreset preset, DateTime? start, DateTime? end});

const StatsRange allTime = (preset: StatsPreset.all, start: null, end: null);

StatsRange rangeOf(StatsPreset preset, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return switch (preset) {
    StatsPreset.year => (
      preset: preset,
      start: DateTime(now.year - 1, now.month, now.day + 1),
      end: today,
    ),
    StatsPreset.quarter => (
      preset: preset,
      start: DateTime(now.year, now.month - 3, now.day + 1),
      end: today,
    ),
    StatsPreset.month => (
      preset: preset,
      start: DateTime(now.year, now.month, now.day - 29),
      end: today,
    ),
    _ => allTime,
  };
}

String _day(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// What's asked about [range], of the server and of the phone.
Map<String, Object?> _query(Ref ref, StatsRange range) => {
  'module': ref.watch(hobbyProvider).module.toJson(),
  if (range.start case final start?) 'start': _day(start),
  if (range.end case final end?) 'end': _day(end),
  'utc_offset': DateTime.now().timeZoneOffset.inMinutes,
};

/// As the server adds it up.
final statsProvider = FutureProvider.autoDispose.family<Stats, StatsRange>((ref, range) {
  final query = _query(ref, range);
  // When there's a connection again it's asked again.
  ref.listen(keptProvider.select((now) => now.offline), (before, offline) {
    if ((before ?? false) && !offline) ref.invalidateSelf();
  });
  return ref
      .watch(statsApiProvider)
      .statsRetrieve(
        module: StatsRetrieveModule.fromJson(query['module']! as String),
        start: query['start'] as String?,
        end: query['end'] as String?,
        utcOffset: query['utc_offset']! as int,
      );
});

/// As this phone adds it up, by its copy of the collection and the journals on it; null when it
/// has no copy.
final statsHereProvider = FutureProvider.autoDispose.family<Stats?, StatsRange>((ref, range) async {
  final kept = ref.watch(keptProvider.notifier);
  final query = _query(ref, range), everything = ref.watch(hasEverythingProvider);
  final pages = <PageTime>[];
  if (AppConfig.journalCanvas && ref.watch(hobbyProvider).module == ModuleEnum.journaling) {
    final shelf = await Shelf.open();
    for (final MapEntry(:key, value: seconds) in shelf.times.entries) {
      if (pieceBegan(key) case final began?) {
        pages.add((page: pageOfPiece(key), began: began, seconds: seconds));
      }
    }
  }
  final said = await kept.addUp(query, everything: everything, pages: pages);
  return said == null ? null : Stats.fromJson(said);
});

/// First what this phone knows, at once; then what the server says, if it can be reached. An
/// error comes after what there is here, or in its place.
Stream<Stats> statsFrom(Ref ref, StatsRange range) => _oneThenTheOther(
  ref.watch(statsHereProvider(range).future)..ignore(),
  ref.watch(statsProvider(range).future)..ignore(),
  ref.watch(keptProvider.notifier),
);

Stream<Stats> _oneThenTheOther(
  Future<Stats?> here,
  Future<Stats> told,
  KeptCollection kept,
) async* {
  final mine = await here.then<Stats?>((stats) => stats, onError: (_) => null);
  if (mine != null) yield mine;
  final said = await told;
  // Without a connection that's what it said before: only the likes are news here.
  yield mine != null && kept.knowsBetter
      ? Stats.fromJson({...mine.toJson(), 'likes': said.likes})
      : said;
}

/// [all], for a page that may be gone before the end of it: what fails after that is nobody's
/// any more. (An `async*` hands it to whoever cancels, and a provider doesn't look at that.)
Stream<T> whileWatched<T>(Stream<T> all) {
  late final StreamSubscription<T> heard;
  final told = StreamController<T>();
  told
    ..onListen = () {
      heard = all.listen(told.add, onError: told.addError, onDone: told.close);
    }
    ..onPause = (() => heard.pause())
    ..onResume = (() => heard.resume())
    ..onCancel = () => heard.cancel().ignore();
  return told.stream;
}

/// What a hobby adds up to; an error only when there's nothing at all to show.
final myStatsProvider = StreamProvider.autoDispose.family<Stats, StatsRange>(
  (ref, range) => whileWatched(_orNothing(statsFrom(ref, range))),
);

Stream<Stats> _orNothing(Stream<Stats> all) async* {
  var some = false;
  try {
    await for (final stats in all) {
      some = true;
      yield stats;
    }
  } on Object {
    if (!some) rethrow;
  }
}

/// What the digital journals on this phone add up to; null when there's nothing in them.
final journalSumProvider = FutureProvider.autoDispose.family<JournalSum?, StatsRange>((
  ref,
  range,
) async {
  if (!AppConfig.journalCanvas || ref.watch(hobbyProvider).module != ModuleEnum.journaling) {
    return null;
  }
  final shelf = await Shelf.open();
  final sum = await shelf.sum(from: range.start, to: range.end);
  return sum.used.isEmpty ? null : sum;
});
