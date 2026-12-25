import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../collection/application/collection_providers.dart' show itemProvider;
import '../../collection/presentation/collection_widgets.dart' show AsyncSection;
import '../../collection/presentation/item_detail_page.dart';
import '../../feed/application/feed_providers.dart' show feedItemProvider;
import 'creation_viewer.dart';
import 'live_session_page.dart';

/// A published creation, mine or someone's: the session it was made in, or its photos
/// and materials in the same viewer.
class CreationPage extends ConsumerWidget {
  const CreationPage({required this.creationId, super.key});

  final String creationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(feedItemProvider(creationId));
    return switch (item) {
      AsyncData(value: FeedItem(:final liveSessionId?)) => LiveSessionPage(
        sessionId: liveSessionId,
      ),
      AsyncData(:final value) => Scaffold(
        body: CreationViewer(session: _asSession(value), card: value, timed: false),
      ),
      _ => Scaffold(
        appBar: AppBar(),
        body: AsyncSection(
          value: item,
          onRetry: () => ref.invalidate(feedItemProvider(creationId)),
          builder: (_) => const SizedBox.shrink(),
        ),
      ),
    };
  }

  /// One that wasn't made live, in the shape the viewer shows: its photos, then what it
  /// was made with.
  static LiveSessionDetail _asSession(FeedItem item) {
    final at = item.publishedAt ?? DateTime.now();
    TimelineEntry moment(String id, {FeedPhoto? photo, FeedMaterial? material}) => TimelineEntry(
      id: id,
      kind: photo == null ? TimelineKindEnum.material : TimelineKindEnum.update,
      at: at,
      note: '',
      image: photo?.image,
      thumbnail: photo?.thumbnail ?? material?.thumbnail,
      aspectRatio: photo?.aspectRatio,
      materialName: material?.name,
      materialKind: material?.kind.toJson(),
      partName: material?.partName,
      quantity: material?.quantity,
    );
    return LiveSessionDetail(
      id: item.id,
      author: item.author,
      creationId: item.id,
      module: item.module,
      name: item.name,
      sensitive: item.sensitive,
      status: '',
      startedAt: at,
      endedAt: at,
      finished: true,
      isLive: false,
      watching: 0,
      mine: item.mine,
      cover: null,
      materialsUsed: item.materials.length,
      timeline: [
        for (final (index, photo) in item.photos.indexed) moment('photo-$index', photo: photo),
        for (final (index, material) in item.materials.indexed)
          moment('material-$index', material: material),
      ],
    );
  }
}

/// Something of mine: a creation opens like anyone else's (or the stage it's being made
/// on); a draft, a material or a tool has its own page to manage it.
class ItemPage extends ConsumerWidget {
  const ItemPage({required this.itemId, super.key});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(itemProvider(itemId)).value;
    if (item != null && item.kind == KindEnum.creation && !item.archived) {
      if (item.liveSessionId case final session?) return LiveSessionPage(sessionId: session);
      if (item.publishedAt != null) return CreationPage(creationId: itemId);
    }
    return ItemDetailPage(itemId: itemId);
  }
}
