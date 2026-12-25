import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_providers.dart';
import '../modules/hobbies.dart';

final homeApiProvider = Provider<HomeClient>((ref) => ref.watch(snailogApiProvider).home);

/// A peek into each part of the app, all in one request.
final homeProvider = FutureProvider.autoDispose<Home>(
  (ref) => ref
      .watch(homeApiProvider)
      .homeRetrieve(module: HomeRetrieveModule.fromJson(ref.watch(hobbyProvider).module.toJson())),
);
