import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../collection/application/collection_providers.dart';
import '../feed/application/feed_providers.dart';

/// What a maker shows of their materials and tools; with [tag], only those that carry it.
typedef DrawerQuery = ({String handle, String? tag});

class DrawerController extends PagedController<DrawerItem> {
  DrawerController(this.query);

  final DrawerQuery query;

  @override
  Future<(List<DrawerItem>, String?)> fetchPage(String? cursor) async {
    final page = await ref
        .read(feedApiProvider)
        .feedDrawerList(author: query.handle, tag: query.tag, cursor: cursor, pageSize: 30);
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
  final handle = (await ref.watch(myProfileProvider.future)).handle;
  return handle == null ? null : ref.watch(authorProvider(handle).future);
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
    await _ref
        .read(collectionApiProvider)
        .collectionItemsDrawerCreate(
          body: DrawerRequest(add: add, remove: remove, favorites: favorites),
        );
    _ref
      ..invalidate(itemsProvider)
      ..invalidate(itemProvider)
      ..invalidate(drawerProvider)
      ..invalidate(drawerItemProvider)
      ..invalidate(authorProvider)
      ..invalidate(activityProvider);
  }

  /// On my wishlist (`on`), or off it again.
  Future<void> wish(String id, {required bool on}) async {
    final api = _ref.read(feedApiProvider);
    on ? await api.feedDrawerWishCreate(id: id) : await api.feedDrawerWishDestroy(id: id);
    _ref
      ..invalidate(drawerItemProvider(id))
      ..invalidate(itemsProvider)
      ..invalidate(itemCountProvider);
  }

  Future<void> report(String id, ReportReasonEnum reason, String note) async {
    await _ref
        .read(feedApiProvider)
        .feedDrawerReportCreate(
          id: id,
          body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
        );
    _ref
      ..invalidate(drawerProvider)
      ..invalidate(authorProvider)
      ..invalidate(activityProvider);
  }
}

final drawerActionsProvider = Provider<DrawerActions>(DrawerActions.new);
