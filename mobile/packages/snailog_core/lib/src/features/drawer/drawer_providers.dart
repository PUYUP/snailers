import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../collection/application/collection_providers.dart';
import '../feed/application/feed_providers.dart';
import '../kept/errand.dart';
import '../kept/kept_collection.dart';

/// What a maker shows of their materials and tools; with [tag], only those that carry it.
typedef DrawerQuery = ({String handle, String? tag});

class DrawerController extends PagedController<DrawerItem> {
  DrawerController(this.query);

  final DrawerQuery query;

  @override
  int get pageSize => 30;

  @override
  Future<(List<DrawerItem>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref
        .read(feedApiProvider)
        .feedDrawerList(author: query.handle, tag: query.tag, cursor: cursor, pageSize: size);
    return (page.results, page.next);
  }
}

final drawerProvider = AsyncNotifierProvider.autoDispose
    .family<DrawerController, Paged<DrawerItem>, DrawerQuery>(DrawerController.new);

/// One thing in someone's drawer.
final drawerItemProvider = FutureProvider.autoDispose.family<DrawerItemDetail, String>(
  (ref, id) => ref.watch(feedApiProvider).feedDrawerRetrieve(id: id),
);

/// My own page as others see it; null until I have a @handle.
final myPageProvider = FutureProvider.autoDispose<AuthorProfile?>((ref) async {
  try {
    final handle = (await ref.watch(myProfileProvider.future)).handle;
    return handle == null ? null : await ref.watch(authorProvider(handle).future);
  } on Object {
    // Where it's shown nobody sees that it's missing, so there's nothing to tap: it asks again
    // by itself.
    final again = Timer(const Duration(seconds: 20), () {
      ref
        ..invalidate(myProfileProvider)
        ..invalidate(authorProvider);
    });
    ref.onDispose(again.cancel);
    rethrow;
  }
});

class DrawerActions {
  DrawerActions(this._ref);

  final Ref _ref;

  /// What everyone sees from now on, what nobody does anymore, and the [favorites] in
  /// their order (null: as they are).
  Future<void> arrange({
    required List<String> add,
    required List<String> remove,
    List<String>? favorites,
  }) async {
    // As many at once as the server takes. The favorites last: they have to be in there.
    const most = 500;
    final api = _ref.read(collectionApiProvider);
    for (var at = 0; ; at += most) {
      final last = at + most >= math.max(add.length, remove.length);
      await api.collectionItemsDrawerCreate(
        body: DrawerRequest(
          add: [...add.skip(at).take(most)],
          remove: [...remove.skip(at).take(most)],
          favorites: last ? favorites : null,
        ),
      );
      if (last) break;
    }
    _ref
      ..invalidate(itemsProvider)
      ..invalidate(itemProvider)
      ..invalidate(drawerProvider)
      ..invalidate(drawerItemProvider)
      ..invalidate(authorProvider)
      ..invalidate(activityProvider);
    _ref.read(keptProvider.notifier).changed();
  }

  Future<void> _do(ErrandKind kind, String id, Future<void> Function() tell, {bool on = true}) {
    final seen = drawerItemProvider(id);
    final name = _ref.read(seen.exists) ? _ref.read(seen).value?.name : null;
    return _ref.read(keptProvider.notifier).errand(Errand(kind, on: on, about: name ?? ''), tell);
  }

  /// On my wishlist (`on`), or off it again.
  Future<void> wish(String id, {required bool on}) async {
    final api = _ref.read(feedApiProvider);
    await _do(
      ErrandKind.wish,
      id,
      () => on ? api.feedDrawerWishCreate(id: id) : api.feedDrawerWishDestroy(id: id),
      on: on,
    );
    _ref
      ..invalidate(drawerItemProvider(id))
      ..invalidate(itemsProvider)
      ..invalidate(itemCountProvider);
    _ref.read(keptProvider.notifier).changed();
  }

  Future<void> report(String id, ReportReasonEnum reason, String note) async {
    final api = _ref.read(feedApiProvider);
    await _do(
      ErrandKind.report,
      id,
      () => api.feedDrawerReportCreate(
        id: id,
        body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
      ),
    );
    _ref
      ..invalidate(drawerProvider)
      ..invalidate(authorProvider)
      ..invalidate(activityProvider);
  }
}

final drawerActionsProvider = Provider<DrawerActions>(DrawerActions.new);
