import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../core/network/api_providers.dart';

final collectionApiProvider = Provider<CollectionClient>(
  (ref) => ref.watch(snailstampApiProvider).collection,
);

/// Which items the collection screen shows. A record, so equal filters share a provider.
typedef ItemQuery = ({KindEnum? kind, String? tag, String? search});

const ItemQuery allItems = (kind: null, tag: null, search: null);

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
          kind: switch (query.kind) {
            null => null,
            final kind => CollectionItemsListKind.fromJson(kind.toJson()),
          },
          tag: query.tag,
          q: query.search,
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

/// Creations this item was used in (newest first).
final usedInProvider = FutureProvider.autoDispose.family<List<Usage>, String>((ref, id) async {
  final page = await ref
      .watch(collectionApiProvider)
      .collectionItemsUsedInList(id: id, pageSize: 50);
  return page.results;
});

/// Materials a creation is made of (newest first).
final materialsProvider = FutureProvider.autoDispose.family<List<Usage>, String>((ref, id) async {
  final page = await ref
      .watch(collectionApiProvider)
      .collectionItemsMaterialsList(id: id, pageSize: 100);
  return page.results;
});

final historyProvider = FutureProvider.autoDispose.family<List<ItemEvent>, String>((ref, id) async {
  final page = await ref
      .watch(collectionApiProvider)
      .collectionItemsHistoryList(id: id, pageSize: 100);
  return page.results;
});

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

  Future<void> adjustStock(String itemId, AdjustmentRequest adjustment) async {
    await _api.collectionItemsAdjustmentsCreate(id: itemId, body: adjustment);
    _refreshItem(itemId);
  }

  Future<void> addPhoto(String itemId, XFile file, {String? caption}) async {
    final image = await MultipartFile.fromFile(file.path, filename: file.name);
    await _api.collectionItemsPhotosCreate(id: itemId, image: image, caption: caption);
    _refreshItem(itemId);
  }

  Future<void> removePhoto(String itemId, String photoId) async {
    await _api.collectionPhotosDestroy(id: photoId);
    _refreshItem(itemId);
  }

  Future<void> useMaterial(UsageCreateRequest usage) async {
    await _api.collectionUsagesCreate(body: usage);
    _refreshItem(usage.creation);
    _refreshItem(usage.material);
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
      ..invalidate(itemProvider(id))
      ..invalidate(usedInProvider(id))
      ..invalidate(materialsProvider(id))
      ..invalidate(historyProvider(id))
      ..invalidate(tagsProvider);
  }
}

final collectionActionsProvider = Provider<CollectionActions>(CollectionActions.new);
