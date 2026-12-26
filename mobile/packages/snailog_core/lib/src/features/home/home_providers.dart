import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show AppLifecycleListener;
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_providers.dart';
import '../modules/hobbies.dart';

final homeApiProvider = Provider<HomeClient>((ref) => ref.watch(snailogApiProvider).home);

/// A peek into each part of the app, all in one request. Read again when the app comes
/// back to the front: someone may be live by then.
final homeProvider = FutureProvider.autoDispose<Home>((ref) {
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(lifecycle.dispose);
  return ref
      .watch(homeApiProvider)
      .homeRetrieve(module: HomeRetrieveModule.fromJson(ref.watch(hobbyProvider).module.toJson()));
});
