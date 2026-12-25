import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../collection/application/collection_providers.dart';
import '../feed/application/feed_providers.dart';
import '../live/application/live_providers.dart';
import '../modules/hobbies.dart';

/// What home shows of each part before it's opened. A part that couldn't be read is null
/// (or without photos): home works without it.
class HomePeek {
  const HomePeek({
    this.materials,
    this.tools,
    this.creations,
    this.live,
    this.materialPhotos = const [],
    this.toolPhotos = const [],
    this.creationPhotos = const [],
    this.feedPhotos = const [],
  });

  final int? materials;
  final int? tools;
  final int? creations;

  /// People live right now.
  final int? live;

  /// Newest first, a few of each.
  final List<String> materialPhotos;
  final List<String> toolPhotos;
  final List<String> creationPhotos;
  final List<String> feedPhotos;
}

/// Its own requests, not the parts' lists: those must load afresh when they're opened, not
/// come from what home happened to keep.
final homePeekProvider = FutureProvider.autoDispose<HomePeek>((ref) async {
  final module = ref.watch(hobbyProvider).module;
  final collection = ref.watch(collectionApiProvider);
  final feed = ref.watch(feedApiProvider);
  final live = ref.watch(liveApiProvider);

  Future<T?> maybe<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on Exception {
      return null;
    }
  }

  // Creations: finished ones. Materials and tools: owned ones.
  Future<int?> count(KindEnum kind) => maybe(() async {
    final made = kind == KindEnum.creation;
    final result = await collection.collectionItemsCountRetrieve(
      module: CollectionItemsCountRetrieveModule.fromJson(module.toJson()),
      kind: CollectionItemsCountRetrieveKind.fromJson(kind.toJson()),
      status: made ? null : CollectionItemsCountRetrieveStatus.active,
      draft: made ? false : null,
    );
    return result.count;
  });
  Future<List<String>?> photos(KindEnum kind) => maybe(() async {
    final made = kind == KindEnum.creation;
    final page = await collection.collectionItemsList(
      pageSize: 6,
      module: CollectionItemsListModule.fromJson(module.toJson()),
      kind: CollectionItemsListKind.fromJson(kind.toJson()),
      status: made ? null : CollectionItemsListStatus.active,
      draft: made ? false : null,
    );
    return [for (final item in page.results) ?item.coverPhoto].take(3).toList();
  });

  final (materials, tools, creations, ofMaterials, ofTools, ofCreations, ofFeed, nowLive) = await (
    count(KindEnum.consumable),
    count(KindEnum.durable),
    count(KindEnum.creation),
    photos(KindEnum.consumable),
    photos(KindEnum.durable),
    photos(KindEnum.creation),
    maybe(() async {
      final page = await feed.feedList(
        pageSize: 6,
        module: FeedListModule.fromJson(module.toJson()),
      );
      return [
        for (final item in page.results)
          // Sensitive ones stay blurred until someone chooses to look.
          if (!item.sensitive) ?item.photos.firstOrNull?.thumbnail,
      ].take(3).toList();
    }),
    maybe(() async {
      final sessions = await live.liveList(
        state: LiveListState.now,
        module: LiveListModule.fromJson(module.toJson()),
      );
      return sessions.length;
    }),
  ).wait;
  return HomePeek(
    materials: materials,
    tools: tools,
    creations: creations,
    live: nowLive,
    materialPhotos: ofMaterials ?? const [],
    toolPhotos: ofTools ?? const [],
    creationPhotos: ofCreations ?? const [],
    feedPhotos: ofFeed ?? const [],
  );
});
