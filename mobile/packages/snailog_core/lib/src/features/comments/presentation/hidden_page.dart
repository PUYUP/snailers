import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/paged.dart';
import '../../../i18n/tr.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../feed/application/feed_providers.dart' show feedItemProvider;
import '../../feed/presentation/activity_list.dart' show PagedCards;
import '../application/conversation.dart';
import 'comment_tile.dart';

/// For the maker: what they hid under a creation of theirs, to look at again.
class HiddenCommentsPage extends ConsumerStatefulWidget {
  const HiddenCommentsPage({required this.itemId, this.known, super.key});

  final String itemId;
  final FeedItem? known;

  @override
  ConsumerState<HiddenCommentsPage> createState() => _HiddenCommentsPageState();
}

class _HiddenCommentsPageState extends ConsumerState<HiddenCommentsPage> {
  Conversation get _talk => ref.read(conversationProvider(widget.itemId).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_talk.begin(hiddenOnes));
    });
  }

  AsyncValue<Paged<Comment>> _asked(AsyncValue<FeedItem> item, Talk talk) {
    final branch = talk.under(hiddenOnes);
    if (item.error case final error? when !item.hasValue && widget.known == null) {
      return AsyncError(error, StackTrace.empty);
    }
    if (!branch.begun) {
      return switch (branch.error) {
        null => const AsyncLoading(),
        final error => AsyncError(error, StackTrace.empty),
      };
    }
    return AsyncData(
      Paged(
        talk.all(branch.ids),
        nextCursor: branch.next,
        loadingMore: branch.loading,
        failed: branch.error != null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asked = ref.watch(feedItemProvider(widget.itemId));
    final item = asked.value ?? widget.known;
    final talk = ref.watch(conversationProvider(widget.itemId));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Hidden comments'))),
      body: PagedCards<Comment>(
        page: item == null && !asked.hasError ? const AsyncLoading() : _asked(asked, talk),
        gap: 0,
        header: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(
              tr('Only you and whoever wrote them see these. Nobody was told.'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
        emptyTitle: tr('Nothing hidden'),
        onRefresh: () => _talk.startOver(hiddenOnes),
        onRetry: () {
          if (asked.hasError) ref.invalidate(feedItemProvider(widget.itemId));
          unawaited(_talk.begin(hiddenOnes));
        },
        onLoadMore: () => unawaited(_talk.more(hiddenOnes)),
        card: (context, comment) => CommentTile(
          key: ValueKey(comment.id),
          item: item!,
          comment: comment,
          onReply: (_) {},
          instead: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.only(right: 16),
              ),
              onPressed: () =>
                  unawaited(runAction(context, () => _talk.hide(comment.id, on: false))),
              child: Text(tr('Show again')),
            ),
          ),
        ),
      ),
    );
  }
}
