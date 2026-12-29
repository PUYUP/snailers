import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../collection/application/collection_providers.dart' show itemProvider;
import '../../collection/presentation/collection_widgets.dart' show AsyncSection;
import '../../collection/presentation/item_detail_page.dart';
import '../../feed/application/feed_providers.dart' show feedItemProvider;
import '../../feed/presentation/page_detail.dart';
import '../../kept/kept_collection.dart';
import 'creation_detail.dart';
import 'live_session_page.dart';

/// A published creation, mine or someone's: the session it was made in, with the
/// making first, or its photos and materials in steps.
class CreationPage extends ConsumerWidget {
  const CreationPage({required this.creationId, this.usageId, super.key});

  final String creationId;

  /// The use of a material or tool to open it at.
  final String? usageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(feedItemProvider(creationId));
    return switch (item) {
      AsyncValue(value: FeedItem(:final liveSessionId?)) => LiveSessionPage(
        sessionId: liveSessionId,
        momentId: usageId,
      ),
      AsyncValue(:final value?) when value.kind == KindEnum.page => PageDetail(
        key: ValueKey(value.id),
        item: value,
      ),
      AsyncValue(:final value?) => CreationDetail(
        key: ValueKey(value.id),
        item: value,
        usageId: usageId,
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
}

/// Something of mine: a creation opens like anyone else's (or the stage it's being made
/// on); a draft, a material or a tool has its own page to manage it.
class ItemPage extends ConsumerStatefulWidget {
  const ItemPage({required this.itemId, this.usageId, super.key});

  final String itemId;

  /// Of a creation: the use of a material or tool to open it at.
  final String? usageId;

  @override
  ConsumerState<ItemPage> createState() => _ItemPageState();
}

class _ItemPageState extends ConsumerState<ItemPage> {
  /// Without a connection, or while the server doesn't know the latest of it yet, there's only
  /// what the phone keeps: the page to change it on. Once it's open it stays the page it is,
  /// whatever the connection does.
  bool? _onlyHere;

  @override
  Widget build(BuildContext context) {
    final ItemPage(:itemId, :usageId) = widget;
    final item = ref.watch(itemProvider(itemId)).value;
    if (item != null) {
      final now = ref.read(keptProvider);
      _onlyHere ??= now.offline || now.waitsFor(itemId);
    }
    if (_onlyHere ?? false) return ItemDetailPage(itemId: itemId, usageId: usageId);
    // Reactions to it lead here; it's changed in the journal it's from.
    if (item?.kind == KindEnum.page) return CreationPage(creationId: itemId);
    if (item != null && item.kind == KindEnum.creation && !item.archived) {
      if (item.liveSessionId case final session?) {
        return LiveSessionPage(sessionId: session, momentId: usageId);
      }
      if (item.publishedAt != null) return CreationPage(creationId: itemId, usageId: usageId);
    }
    return ItemDetailPage(itemId: itemId, usageId: usageId);
  }
}
