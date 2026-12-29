import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/network/once_more.dart';
import '../../../core/network/photo_upload.dart';
import '../../../core/paged.dart';
import '../../kept/kept_collection.dart';
import '../../kept/kept_transport.dart';

export '../../../core/paged.dart';

/// The server, or the phone itself while that can't be reached.
final collectionApiProvider = Provider<CollectionClient>((ref) {
  if (ref.watch(openKeptProvider) == null) return ref.watch(snailogApiProvider).collection;
  return CollectionClient(
    KeptTransport(ref.watch(apiDioProvider), ref.watch(keptProvider.notifier)),
  );
});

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
    this.usable,
    this.shown,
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

  /// What can go into a creation right now: a material with some left, a tool in use.
  final bool? usable;

  /// In my drawer, for everyone to see.
  final bool? shown;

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
      usable: usable,
      shown: shown,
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
    usable: usable,
    shown: shown,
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
      other.low == low &&
      other.usable == usable &&
      other.shown == shown;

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
    usable,
    shown,
  );
}

/// Items one page at a time (cursor pagination).
class ItemsController extends PagedController<Item> {
  ItemsController(this.query);

  final ItemQuery query;

  /// Those that run out are read to the last one: the soonest comes first.
  @override
  int get pageSize => query.low ?? false ? 100 : 40;

  @override
  Future<(List<Item>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsList(
          cursor: cursor,
          pageSize: size,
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
          usable: query.usable,
          visibility: query.shown ?? false ? CollectionItemsListVisibility.public : null,
        );
    return (page.results, page.next);
  }
}

final itemsProvider = AsyncNotifierProvider.autoDispose
    .family<ItemsController, Paged<Item>, ItemQuery>(ItemsController.new);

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
        usable: query.usable,
        visibility: query.shown ?? false ? CollectionItemsCountRetrieveVisibility.public : null,
      );
  return result.count;
});

/// Creations an item was used in (newest first).
class UsedInController extends PagedController<Usage> {
  UsedInController(this.itemId);

  final String itemId;

  @override
  int get pageSize => 20;

  @override
  Future<(List<Usage>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsUsedInList(id: itemId, cursor: cursor, pageSize: size);
    return (page.results, page.next);
  }
}

/// Materials a creation is made of (newest first).
class MaterialsController extends PagedController<Usage> {
  MaterialsController(this.itemId);

  final String itemId;

  @override
  int get pageSize => 100;

  @override
  Future<(List<Usage>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsMaterialsList(id: itemId, cursor: cursor, pageSize: size);
    return (page.results, page.next);
  }
}

class HistoryController extends PagedController<ItemEvent> {
  HistoryController(this.itemId);

  final String itemId;

  @override
  int get pageSize => 50;

  @override
  Future<(List<ItemEvent>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref
        .read(collectionApiProvider)
        .collectionItemsHistoryList(id: itemId, cursor: cursor, pageSize: size);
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

/// Every write to the collection. Each one refreshes the screens it affects.
/// Errors propagate (DioException); show them with `describeApiError`.
class CollectionActions {
  CollectionActions(this._ref);

  final Ref _ref;

  CollectionClient get _api => _ref.read(collectionApiProvider);

  /// [name]: what this request is called; under the same name it's made only once (`OnceMore`).
  Future<ItemDetail> createItem(ItemCreateRequest request, {String? name}) async {
    final item = await _api.collectionItemsCreate(
      body: request,
      options: name == null ? null : Options(headers: {OnceMore.name: name}),
    );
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
    final ready = await uploader.prepare(await file.readAsBytes());
    final kept = _ref.read(keptProvider.notifier);
    final Photo photo;
    if (kept.isOn) {
      final answer = await kept.addPhoto(itemId, ready, caption: caption);
      photo = Photo.fromJson(answer.data as Map<String, Object?>);
    } else {
      photo = await _api.collectionItemsPhotosCreate(
        id: itemId,
        body: PhotoCreateRequest(photo: await uploader.send(ready), caption: caption),
      );
    }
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
      ..invalidate(historyProvider(id));
  }
}

final collectionActionsProvider = Provider<CollectionActions>(CollectionActions.new);

/// Everything that's shown of the collection is read anew.
void refreshCollection(Ref ref) => ref
  ..invalidate(itemsProvider)
  ..invalidate(itemCountProvider)
  ..invalidate(itemProvider)
  ..invalidate(usedInProvider)
  ..invalidate(useByMonthProvider)
  ..invalidate(materialsProvider)
  ..invalidate(historyProvider);
