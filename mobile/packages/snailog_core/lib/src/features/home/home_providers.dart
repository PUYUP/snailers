import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleListener;
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_errors.dart' show mayPass;
import '../../core/network/api_providers.dart';
import '../kept/kept_collection.dart';
import '../modules/hobbies.dart';

final homeApiProvider = Provider<HomeClient>((ref) => ref.watch(snailogApiProvider).home);

/// A peek into each part of the app, all in one request. Read again when the app comes
/// back to the front: someone may be live by then.
///
/// Without a connection it's as it was the last time, with what's in the collection by now.
final homeProvider = FutureProvider.autoDispose<Home>((ref) async {
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref
    ..onDispose(lifecycle.dispose)
    ..listen(keptProvider.select((now) => now.offline), (before, offline) {
      if ((before ?? false) && !offline) ref.invalidateSelf();
    });
  final module = ref.watch(hobbyProvider).module.toJson(), api = ref.watch(homeApiProvider);
  final kept = ref.watch(keptProvider.notifier);
  if (ref.read(keptProvider).offline) {
    if (await _without(kept, module) case final home?) return home;
  }
  final asked = api.homeRetrieve(module: HomeRetrieveModule.fromJson(module))..ignore();
  final before = await kept.remembered(_note);
  try {
    final home = await (before == null ? asked : KeptCollection.patiently(asked));
    unawaited(kept.remember(_note, home.toJson()));
    return home;
  } on Object catch (error) {
    if (!mayPass(error)) rethrow;
    final home = await _without(kept, module);
    kept.lost();
    return home ?? (throw error);
  }
});

const _note = 'home';

/// As it was the last time, to show at once until it's read; null when that isn't known. Who
/// was live by then may be long done.
final homeBeforeProvider = FutureProvider.autoDispose<Home?>((ref) async {
  final before = await ref.watch(keptProvider.notifier).remembered(_note);
  return before == null ? null : Home.fromJson({...before, ..._nobodyLive});
});

const _nobodyLive = <String, Object?>{'live': 0, 'live_now': <Object?>[], 'replay': <Object?>[]};

Future<Home?> _without(KeptCollection kept, String module) async {
  final before = await kept.remembered(_note);
  if (before == null) return null;
  Future<Map<String, Object?>?> part(Map<String, Object?> what) async {
    final query = {'module': module, ...what};
    final (count, some) = (
      await kept.look('/api/v1/collection/items/count/', query),
      await kept.look('/api/v1/collection/items/', {...query, 'page_size': 20}),
    );
    if ((count, some) case ({'count': final int count}, {'results': final List<Object?> items})) {
      final covers = [for (final item in items.cast<Map<String, Object?>>()) ?item['cover_photo']];
      return {'count': count, 'photos': covers.take(3).toList()};
    }
    return null;
  }

  return Home.fromJson({
    ...before,
    'materials': ?await part({'kind': 'consumable', 'status': 'active'}),
    'tools': ?await part({'kind': 'durable', 'status': 'active'}),
    'creations': ?await part({'kind': 'creation', 'draft': false}),
    ..._nobodyLive,
  });
}
