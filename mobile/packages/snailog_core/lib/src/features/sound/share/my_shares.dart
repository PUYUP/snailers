import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart' show Share, Shares;

import '../../../core/network/api_providers.dart';
import '../../auth/application/auth_controller.dart';
import '../sound_piece.dart';
import '../sounds.dart';

/// What others hear of mine, and of how many more creations they can this month.
class MyShares {
  MyShares({required this.limit, required this.used, required this.counted, required this.all});

  factory MyShares.fromJson(Map<String, Object?> json) => MyShares(
    limit: json['limit'] as int?,
    used: json['used']! as int,
    counted: {...(json['counted']! as List).cast<String>()},
    all: [for (final one in json['shares']! as List) Share.fromJson((one as Map).cast())],
  );

  /// Creations a month; null: as many as they like.
  final int? limit;
  final int used;

  /// Can be shared also when that's used up.
  final Set<String> counted;

  /// The last ones first.
  final List<Share> all;

  late final Map<SoundAbout, Share> by = {for (final share in all) aboutOf(share): share};

  /// Null: no end to it.
  int? get left => limit == null ? null : (limit! - used).clamp(0, limit!);
  bool allows(SoundAbout about) => left != 0 || counted.contains(about.id);

  static SoundAbout aboutOf(Share share) =>
      share.kind.toJson() == 'live' ? aboutLive(share.about) : aboutPage(share.about);

  Map<String, Object?> toJson() => {
    'limit': limit,
    'used': used,
    'counted': [...counted],
    'shares': [for (final share in all) share.toJson()],
  };
}

/// As the server knows it, or as it was the last time there was a connection. Null when that's
/// not known.
final mySharesProvider = FutureProvider<MyShares?>((ref) async {
  if (await ref.watch(authControllerProvider.future) != AuthStatus.signedIn) return null;
  final store = await ref.watch(soundStoreProvider.future);
  final api = ref.watch(snailogApiProvider).sound;
  try {
    final all = <Share>[];
    Shares? some;
    do {
      some = await api.soundSharesMine(after: some?.next);
      all.addAll(some.shares);
    } while (some.next != null);
    final now = MyShares(limit: some.limit, used: some.used, counted: {...some.counted}, all: all);
    await store.keepNote(jsonEncode(now.toJson()));
    return now;
  } on Object catch (error) {
    debugPrint('Shared sounds: $error');
    final before = await store.note();
    return before == null ? null : MyShares.fromJson((jsonDecode(before) as Map).cast());
  }
});
