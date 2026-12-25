import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/network/photo_upload.dart';

final collectionApiProvider = Provider<CollectionClient>(
  (ref) => ref.watch(snailogApiProvider).collection,
);

/// Which items a list shows. Equal queries share one provider (and its cache).
@immutable
class ItemQuery {
  const ItemQuery({
    this.module,
    this.kind,
    this.inventory,
    this.status,
    this.retired,
    this.archived,
    this.draft,
    this.tag,
    this.search,
    this.wishlist,
    this.low,
  });

  /// The hobby's items only, or every hobby's (null).
  final ModuleEnum? module;
  final KindEnum? kind;

  /// Materials and tools (true), creations (false), or every kind (null).
  final bool? inventory;
  final StatusEnum? status;

  /// Used up, broken or lost.
  final bool? retired;

  /// null: only items that aren't archived (the server's default).
  final bool? archived;

  /// Creations still in the making (true) or finished (false).
  final bool? draft;
  final String? tag;
  final String? search;

  /// Wanted, or owned and to be bought again.
  final bool? wishlist;

  /// Materials that run out soon.
  final bool? low;

  /// Same filters, with typed text: "#washi" filters by hashtag, anything else searches.
  ItemQuery searching(String? text) {
    final trimmed = text?.trim() ?? '';
    final isTag = trimmed.startsWith('#') && trimmed.length > 1;
    return ItemQuery(
      module: module,
      kind: kind,
      inventory: inventory,
      status: status,
      retired: retired,
      archived: archived,
      draft: draft,
      tag: isTag ? trimmed.substring(1) : null,
      search: trimmed.isEmpty || isTag ? null : trimmed,
      wishlist: wishlist,
      low: low,
    );
  }

  bool get isSearching => tag != null || search != null;

  /// Same filters, within one hobby.
  ItemQuery inModule(ModuleEnum? hobby) => ItemQuery(
    module: hobby,
    kind: kind,
    inventory: inventory,
    status: status,
    retired: retired,
    archived: archived,
    draft: draft,
    tag: tag,
    search: search,
    wishlist: wishlist,
    low: low,
  );

  @override
  bool operator ==(Object other) =>
      other is ItemQuery &&
      other.module == module &&
      other.kind == kind &&
      other.inventory == inventory &&
      other.status == status &&
      other.retired == retired &&
      other.archived == archived &&
      other.draft == draft &&
      other.tag == tag &&
      other.search == search &&
      other.wishlist == wishlist &&
      other.low == low;

  @override
  int get hashCode => Object.hash(
    module,
    kind,
    inventory,
    status,
    retired,
    archived,
    draft,
    tag,
    search,
    wishlist,
    low,
  );
}

class ItemList {
  const ItemList(this.items, {this.nextCursor, this.loadingMore = false});

  final List<Item> items;
  final String? nextCursor;
  final bool loadingMore;

  bool get hasMore => nextCursor != null;
}

/// One page at a time (cursor pagination); [loadMore] appends the next page.
class ItemsController extends AsyncNotifier<ItemList> {
  ItemsController(this.query);

  final ItemQuery query;
  static const _pageSize = 40;

  @override
  Future<ItemList> build() => _fetch(null, const []);

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(ItemList(current.items, nextCursor: current.nextCursor, loadingMore: true));
    state = await AsyncValue.guard(() => _fetch(current.nextCursor, current.items));
  }

  Future<ItemList> _fetch(String? cursor, List<Item> before) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsList(
          cursor: cursor,
          pageSize: _pageSize,
          module: switch (query.module) {
            null => null,
            final module => CollectionItemsListModule.fromJson(module.toJson()),
          },
          kind: switch (query.kind) {
            null => null,
            final kind => CollectionItemsListKind.fromJson(kind.toJson()),
          },
          inventory: query.inventory,
          status: switch (query.status) {
            null => null,
            final status => CollectionItemsListStatus.fromJson(status.toJson()),
          },
          retired: query.retired,
          archived: query.archived,
          draft: query.draft,
          tag: query.tag,
          q: query.search,
          wishlist: query.wishlist,
          low: query.low,
        );
    return ItemList([...before, ...page.results], nextCursor: _cursorOf(page.next));
  }
}

String? _cursorOf(String? nextUrl) =>
    nextUrl == null ? null : Uri.parse(nextUrl).queryParameters['cursor'];

final itemsProvider = AsyncNotifierProvider.autoDispose
    .family<ItemsController, ItemList, ItemQuery>(ItemsController.new);

final itemProvider = FutureProvider.autoDispose.family<ItemDetail, String>(
  (ref, id) => ref.watch(collectionApiProvider).collectionItemsRetrieve(id: id),
);

/// How many items match, over all pages.
final itemCountProvider = FutureProvider.autoDispose.family<int, ItemQuery>((ref, query) async {
  final result = await ref
      .watch(collectionApiProvider)
      .collectionItemsCountRetrieve(
        module: switch (query.module) {
          null => null,
          final module => CollectionItemsCountRetrieveModule.fromJson(module.toJson()),
        },
        kind: switch (query.kind) {
          null => null,
          final kind => CollectionItemsCountRetrieveKind.fromJson(kind.toJson()),
        },
        inventory: query.inventory,
        status: switch (query.status) {
          null => null,
          final status => CollectionItemsCountRetrieveStatus.fromJson(status.toJson()),
        },
        retired: query.retired,
        archived: query.archived,
        draft: query.draft,
        tag: query.tag,
        q: query.search,
        wishlist: query.wishlist,
        low: query.low,
      );
  return result.count;
});

/// A list read page by page (cursor pagination); [loadMore] appends the next page.
class Paged<T> {
  const Paged(this.items, {this.nextCursor, this.loadingMore = false});

  final List<T> items;
  final String? nextCursor;
  final bool loadingMore;

  bool get hasMore => nextCursor != null;
}

abstract class PagedController<T> extends AsyncNotifier<Paged<T>> {
  /// One page starting at [cursor]: its rows and the `next` URL.
  Future<(List<T>, String?)> fetchPage(String? cursor);

  @override
  Future<Paged<T>> build() => _load(null, const []);

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(Paged(current.items, nextCursor: current.nextCursor, loadingMore: true));
    state = await AsyncValue.guard(() => _load(current.nextCursor, current.items));
  }

  Future<Paged<T>> _load(String? cursor, List<T> before) async {
    final (rows, next) = await fetchPage(cursor);
    return Paged([...before, ...rows], nextCursor: _cursorOf(next));
  }
}

/// Creations an item was used in (newest first).
class UsedInController extends PagedController<Usage> {
  UsedInController(this.itemId);

  final String itemId;

  @override
  Future<(List<Usage>, String?)> fetchPage(String? cursor) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsUsedInList(id: itemId, cursor: cursor, pageSize: 20);
    return (page.results, page.next);
  }
}

/// Materials a creation is made of (newest first).
class MaterialsController extends PagedController<Usage> {
  MaterialsController(this.itemId);

  final String itemId;

  @override
  Future<(List<Usage>, String?)> fetchPage(String? cursor) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsMaterialsList(id: itemId, cursor: cursor, pageSize: 100);
    return (page.results, page.next);
  }
}

class HistoryController extends PagedController<ItemEvent> {
  HistoryController(this.itemId);

  final String itemId;

  @override
  Future<(List<ItemEvent>, String?)> fetchPage(String? cursor) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsHistoryList(id: itemId, cursor: cursor, pageSize: 50);
    return (page.results, page.next);
  }
}

final usedInProvider = AsyncNotifierProvider.autoDispose
    .family<UsedInController, Paged<Usage>, String>(UsedInController.new);

final materialsProvider = AsyncNotifierProvider.autoDispose
    .family<MaterialsController, Paged<Usage>, String>(MaterialsController.new);

final historyProvider = AsyncNotifierProvider.autoDispose
    .family<HistoryController, Paged<ItemEvent>, String>(HistoryController.new);

/// How many times an item was used each month; empty if it never was.
final useByMonthProvider = FutureProvider.autoDispose.family<List<MonthOfUse>, String>(
  (ref, itemId) => ref
      .watch(collectionApiProvider)
      .collectionItemsUseList(id: itemId, utcOffset: DateTime.now().timeZoneOffset.inMinutes),
);

final tagsProvider = FutureProvider.autoDispose<List<Tag>>(
  (ref) => ref.watch(collectionApiProvider).collectionTagsList(),
);

/// Every write to the collection. Each one refreshes the screens it affects.
/// Errors propagate (DioException); show them with `describeApiError`.
class CollectionActions {
  CollectionActions(this._ref);

  final Ref _ref;

  CollectionClient get _api => _ref.read(collectionApiProvider);

  Future<ItemDetail> createItem(
    ItemCreateRequest request, {
    LotCreateRequest? firstPurchase,
  }) async {
    final item = await _api.collectionItemsCreate(body: request);
    if (firstPurchase != null) {
      await _api.collectionItemsLotsCreate(id: item.id, body: firstPurchase);
    }
    _refreshItem(item.id);
    for (final used in request.materials ?? const <MaterialInputRequest>[]) {
      _refreshItem(used.material);
    }
    return item;
  }

  Future<void> updateItem(String id, PatchedItemUpdateRequest changes) async {
    await _api.collectionItemsPartialUpdate(id: id, body: changes);
    _refreshItem(id);
  }

  Future<void> addLot(String itemId, LotCreateRequest lot) async {
    await _api.collectionItemsLotsCreate(id: itemId, body: lot);
    _refreshItem(itemId);
  }

  Future<void> updateLot(String itemId, String lotId, PatchedLotUpdateRequest changes) async {
    await _api.collectionLotsPartialUpdate(id: lotId, body: changes);
    _refreshItem(itemId);
  }

  Future<void> addPart(String itemId, PartCreateRequest part) async {
    await _api.collectionItemsPartsCreate(id: itemId, body: part);
    _refreshItem(itemId);
  }

  Future<void> renamePart(String itemId, String partId, String name) async {
    await _api.collectionPartsPartialUpdate(
      id: partId,
      body: PatchedPartUpdateRequest(name: name),
    );
    _refreshItem(itemId);
  }

  Future<void> updatePhoto(String itemId, String photoId, PatchedPhotoUpdateRequest changes) async {
    await _api.collectionPhotosPartialUpdate(id: photoId, body: changes);
    _refreshItem(itemId);
  }

  Future<void> adjustStock(String itemId, AdjustmentRequest adjustment) async {
    await _api.collectionItemsAdjustmentsCreate(id: itemId, body: adjustment);
    _refreshItem(itemId);
  }

  Future<Photo> addPhoto(String itemId, XFile file, {String? caption}) async {
    final uploader = _ref.read(photoUploaderProvider);
    final sent = await uploader.send(await uploader.prepare(await file.readAsBytes()));
    final photo = await _api.collectionItemsPhotosCreate(
      id: itemId,
      body: PhotoCreateRequest(photo: sent, caption: caption),
    );
    _refreshItem(itemId);
    return photo;
  }

  Future<void> removePhoto(String itemId, String photoId) async {
    await _api.collectionPhotosDestroy(id: photoId);
    _refreshItem(itemId);
  }

  /// Returns the usage, so it can be taken back (Undo).
  Future<Usage> useMaterial(UsageCreateRequest usage) async {
    final used = await _api.collectionUsagesCreate(body: usage);
    _refreshItem(usage.creation);
    _refreshItem(usage.material);
    return used;
  }

  Future<void> reverseUsage(Usage usage, {String? note}) async {
    await _api.collectionUsagesReverseCreate(
      id: usage.id,
      body: UsageReverseRequest(note: note),
    );
    _refreshItem(usage.creation.id);
    _refreshItem(usage.material.id);
  }

  void _refreshItem(String id) {
    _ref
      ..invalidate(itemsProvider)
      ..invalidate(itemCountProvider)
      ..invalidate(itemProvider(id))
      ..invalidate(usedInProvider(id))
      ..invalidate(useByMonthProvider(id))
      ..invalidate(materialsProvider(id))
      ..invalidate(historyProvider(id))
      ..invalidate(tagsProvider);
  }
}

final collectionActionsProvider = Provider<CollectionActions>(CollectionActions.new);
