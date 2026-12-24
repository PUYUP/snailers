import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';

final modulesApiProvider = Provider<ModulesClient>((ref) => ref.watch(snailogApiProvider).modules);

/// Every hobby in home-screen order, with the ones I hid.
final modulesProvider = FutureProvider.autoDispose<List<Module>>(
  (ref) => ref.watch(modulesApiProvider).modulesList(),
);

class ModulesActions {
  ModulesActions(this._ref);

  final Ref _ref;

  /// Take a hobby off home (its data stays), or put it back.
  Future<void> setHidden(ModuleEnum module, {required bool hidden}) async {
    await _ref
        .read(modulesApiProvider)
        .modulesPartialUpdate(
          slug: module.toJson(),
          body: PatchedModuleUpdateRequest(hidden: hidden),
        );
    _ref.invalidate(modulesProvider);
  }
}

final modulesActionsProvider = Provider<ModulesActions>(ModulesActions.new);
