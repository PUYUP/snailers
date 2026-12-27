import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_providers.dart';
import '../modules/hobbies.dart';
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

final statsProvider = FutureProvider.autoDispose.family<Stats, StatsRange>(
  (ref, range) => ref
      .watch(statsApiProvider)
      .statsRetrieve(
        module: StatsRetrieveModule.fromJson(ref.watch(hobbyProvider).module.toJson()),
        start: range.start == null ? null : _day(range.start!),
        end: range.end == null ? null : _day(range.end!),
        utcOffset: DateTime.now().timeZoneOffset.inMinutes,
      ),
);
