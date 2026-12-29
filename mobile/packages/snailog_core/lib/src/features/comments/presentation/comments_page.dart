import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart' show isGone;
import '../../../core/paged.dart';
import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/bubble.dart';
import '../../../ui/list_end.dart';
import '../../../ui/responsive.dart';
import '../../../ui/skeleton.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../feed/application/feed_providers.dart' show feedItemProvider;
import '../../kept/kept_bar.dart';
import '../application/conversation.dart';
import 'comment_tile.dart';
import 'reply_bar.dart';
import 'root_tile.dart';
import 'write_page.dart';

/// The widest a conversation gets.
const _widest = 620.0;

/// All that's said about a creation, under it. Or one comment with the replies to it, and above
/// it what it's a reply to: that's there for who scrolls up.
class CommentsPage extends ConsumerStatefulWidget {
  const CommentsPage({
    required this.itemId,
    this.commentId,
    this.known,
    this.writes = false,
    super.key,
  });

  final String itemId;
  final String? commentId;

  /// The creation, as the page it's opened from has it.
  final FeedItem? known;

  /// With the keyboard up.
  final bool writes;

  @override
  ConsumerState<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends ConsumerState<CommentsPage> {
  final _scroll = ScrollController();
  final _writing = FocusNode();

  /// What the replies are under: the creation, or the comment.
  final _head = GlobalKey();

  /// Whether there's something to put in order.
  bool _ordered = false;

  String? get _about => widget.commentId;
  Conversation get _talk => ref.read(conversationProvider(widget.itemId).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_about case final id?) unawaited(_talk.open(id));
      unawaited(_talk.begin(_about));
      if (widget.writes) _writing.requestFocus();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _writing.dispose();
    super.dispose();
  }

  Future<void> _again() => runAction(context, () async {
    if (_about case final id?) unawaited(_talk.open(id));
    await Future.wait([
      ref.refresh(feedItemProvider(widget.itemId).future),
      _talk.startOver(_about),
    ]);
  });

  /// To where the replies begin, if they aren't to be seen: mine is the first of them.
  void _showMine() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final head = _head.currentContext?.size?.height;
    if (!mounted || head == null || !_scroll.hasClients) return;
    final at = _scroll.position;
    if (at.pixels <= head && at.pixels + at.viewportDimension * 0.7 >= head) return;
    final to = math.max(0.0, head - 24).clamp(at.minScrollExtent, at.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(to);
    // From far away only the last bit is a slide.
    if (at.pixels > to + 1200) _scroll.jumpTo(to + 1200);
    unawaited(
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      ),
    );
  });

  void _reply(FeedItem item, Comment to) {
    if (to.id == _about) return _writing.requestFocus();
    // One that's answered further in isn't shown here.
    unawaited(WritePage.reply(context, item: item, to: to, shown: to.parentId == _about));
  }

  @override
  Widget build(BuildContext context) {
    final asked = ref.watch(feedItemProvider(widget.itemId));
    final gone = asked.hasError && isGone(asked.error!);
    final item = gone ? null : asked.value ?? widget.known;
    final talk = ref.watch(conversationProvider(widget.itemId));
    final comment = _about == null ? null : talk.comments[_about];
    return Scaffold(
      // The bar at the bottom makes room for the keyboard: what's said for a moment goes above
      // it.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: Text(tr('Comments'))),
      bottomNavigationBar: item == null || (_about != null && (comment == null || comment.deleted))
          ? null
          : ReplyBar(item: item, to: comment, focus: _writing, onPosted: _showMine),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const KeptBar(),
          Expanded(
            child: item == null
                ? _waiting(asked)
                : _about != null && comment == null
                ? _missing(talk)
                : _page(context, item, talk, comment),
          ),
        ],
      ),
    );
  }

  /// The creation isn't here yet, or not any more.
  Widget _waiting(AsyncValue<FeedItem> asked) => asked.hasError
      ? Center(
          child: SingleChildScrollView(
            child: CouldNotLoad(
              error: asked.error!,
              onRetry: () => ref.invalidate(feedItemProvider(widget.itemId)),
            ),
          ),
        )
      : const SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          child: _Coming(rows: 4),
        );

  /// The comment isn't.
  Widget _missing(Talk talk) {
    final error = talk.threads[_about]?.error;
    if (error == null) {
      return const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: _Coming(rows: 4),
      );
    }
    return Center(
      child: SingleChildScrollView(
        child: !isGone(error)
            ? CouldNotLoad(error: error, onRetry: () => unawaited(_talk.open(_about!)))
            : QuietMessage(
                title: tr('This comment isn’t there any more'),
                action: OutlinedButton(
                  onPressed: () => context.pushReplacement(Routes.comments(widget.itemId)),
                  child: Text(tr('See all comments')),
                ),
              ),
      ),
    );
  }

  static const _middle = ValueKey('about');

  Widget _page(BuildContext context, FeedItem item, Talk talk, Comment? comment) {
    final rows = _rowsUnder(talk, _about);
    final branch = talk.under(_about);
    final sides = readable(context, EdgeInsets.zero, max: _widest);
    return RefreshIndicator(
      onRefresh: _again,
      child: CustomScrollView(
        controller: _scroll,
        // What it's a reply to grows upwards from there, wherever they are.
        center: comment == null ? null : _middle,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (comment != null) SliverPadding(padding: sides, sliver: _above(item, talk, comment)),
          SliverPadding(
            key: _middle,
            padding: sides,
            sliver: SliverToBoxAdapter(
              child: Column(
                key: _head,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (comment == null)
                    RootTile(item: item, onComment: _write(item))
                  else
                    _tile(item, talk, comment, whole: true, lines: const TalkLines(above: true)),
                  const Divider(),
                  if (comment == null) _order(context, item, talk),
                ],
              ),
            ),
          ),
          SliverPadding(padding: sides, sliver: _list(item, talk, rows, branch)),
          SliverToBoxAdapter(child: _end(context, item, branch, empty: rows.isEmpty)),
        ],
      ),
    );
  }

  VoidCallback? _write(FeedItem item) => item.canComment ? _writing.requestFocus : () {};

  /// From the nearest one up: a list that grows upwards begins at its bottom.
  Widget _above(FeedItem item, Talk talk, Comment comment) {
    final above = talk.above(comment.id).reversed.toList();
    return SliverList.builder(
      itemCount: above.length + 1,
      itemBuilder: (_, index) => index == above.length
          ? RootTile(item: item, whole: false, lines: const TalkLines(below: true))
          : _tile(
              item,
              talk,
              above[index],
              // The first of them answers the creation, right above it.
              lines: const TalkLines(above: true, below: true),
            ),
    );
  }

  Widget _tile(
    FeedItem item,
    Talk talk,
    Comment comment, {
    int depth = 0,
    bool whole = false,
    TalkLines lines = const TalkLines(),
  }) => CommentTile(
    item: item,
    comment: comment,
    sending: talk.sending[comment.id],
    sent: talk.sent[comment.id] ?? const [],
    depth: depth,
    whole: whole,
    lines: lines,
    onReply: (to) => _reply(item, to),
  );

  Widget _list(FeedItem item, Talk talk, List<_Row> rows, Branch branch) {
    final page = Paged<_Row>(
      rows,
      nextCursor: branch.next,
      loadingMore: branch.loading,
      failed: branch.error != null,
    );
    final places = {for (final (index, row) in rows.indexed) row.key: index};
    return SliverList.builder(
      itemCount: rows.length,
      findChildIndexCallback: (key) => places[(key as ValueKey<String>).value],
      itemBuilder: (context, index) {
        nearEnd(page, index, () => unawaited(_talk.more(_about)));
        final row = rows[index];
        return KeyedSubtree(
          key: ValueKey(row.key),
          child: switch (row) {
            _SaidRow(:final comment, :final depth, :final lines) => _tile(
              item,
              talk,
              comment,
              depth: depth,
              lines: lines,
            ),
            _MoreRow() => _MoreReplies(
              row,
              onTap: row.inPlace
                  ? () => unawaited(_talk.more(row.parent.id))
                  : () => unawaited(
                      context.push(Routes.comment(item.id, row.parent.id), extra: item),
                    ),
            ),
            _LineRow() => const Divider(),
          },
        );
      },
    );
  }

  /// In which order they are; and for the maker, those they hid.
  Widget _order(BuildContext context, FeedItem item, Talk talk) {
    final hidden = item.mine ? talk.hiddenCount : 0;
    // Once it's there it stays: also while they come in the other order.
    _ordered = _ordered || math.max(item.commentCount, talk.under(null).shown) > 1;
    if (!_ordered && hidden == 0) return const SizedBox(height: 4);
    final theme = Theme.of(context);
    String label(TalkOrder order) => switch (order) {
      TalkOrder.top => tr('Top|order'),
      TalkOrder.recent => tr('Recent|order'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          PopupMenuButton<TalkOrder>(
            key: const Key('order'),
            tooltip: tr('Order'),
            initialValue: talk.order,
            onSelected: (order) => unawaited(_talk.sort(order)),
            itemBuilder: (_) => [
              for (final order in TalkOrder.values)
                PopupMenuItem(value: order, child: Text(label(order))),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label(talk.order),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Icon(Icons.expand_more_rounded, size: 20),
                ],
              ),
            ),
          ),
          const Spacer(),
          if (hidden > 0)
            TextButton(
              onPressed: () => unawaited(context.push(Routes.hiddenComments(item.id), extra: item)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('{n} hidden', {'n': hidden})),
                  const Icon(Icons.chevron_right_rounded, size: 20),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _end(BuildContext context, FeedItem item, Branch branch, {required bool empty}) {
    if (empty && !branch.begun) {
      if (branch.error case final error?) {
        return CouldNotLoad(error: error, onRetry: () => unawaited(_talk.begin(_about)));
      }
      return const _Coming();
    }
    if (empty) {
      return _about != null
          ? const SizedBox(height: 32)
          : _Nothing(canComment: item.canComment, onWrite: _writing.requestFocus);
    }
    return ListEnd(
      page: Paged<void>(
        const [],
        nextCursor: branch.next,
        loadingMore: branch.loading,
        failed: branch.error != null,
      ),
      onMore: () => unawaited(_talk.more(_about)),
    );
  }
}

// ----------------------------------------------------------------------------- rows ----

/// One row of a conversation: hundreds of them are only drawn when they're to be seen.
sealed class _Row {
  const _Row();

  String get key;
}

class _SaidRow extends _Row {
  const _SaidRow(this.comment, {this.depth = 0, this.lines = const TalkLines()});

  final Comment comment;
  final int depth;
  final TalkLines lines;

  @override
  String get key => comment.id;
}

/// The way to the other replies to [parent].
class _MoreRow extends _Row {
  const _MoreRow(
    this.parent, {
    required this.count,
    required this.depth,
    required this.lines,
    required this.inPlace,
    this.more = false,
    this.loading = false,
    this.failed = false,
  });

  final Comment parent;
  final int count;
  final int depth;
  final TalkLines lines;

  /// They come here; otherwise they're on a page of their own.
  final bool inPlace;

  /// Some of them are here already.
  final bool more;
  final bool loading;
  final bool failed;

  @override
  String get key => 'more ${parent.id}';
}

class _LineRow extends _Row {
  const _LineRow(this.after);

  final String after;

  @override
  String get key => 'line $after';
}

/// What's under [parent], each with the first replies to it one step in. What I just said is on
/// top of those the page is about, and the last of the replies to another.
List<_Row> _rowsUnder(Talk talk, String? parent) {
  final rows = <_Row>[];
  final branch = talk.under(parent);
  for (final comment in talk.all([...branch.mine, ...branch.ids])) {
    final under = talk.under(comment.id);
    final replies = talk.all([...under.ids, ...under.mine]);
    final besides = under.besides(comment.replyCount);
    rows.add(_SaidRow(comment, lines: TalkLines(below: replies.isNotEmpty || besides > 0)));
    for (final (index, reply) in replies.indexed) {
      final past = index < replies.length - 1 || besides > 0;
      rows.add(
        _SaidRow(
          reply,
          depth: 1,
          lines: TalkLines(branch: true, past: past, below: reply.replyCount > 0),
        ),
      );
      if (reply.replyCount > 0) {
        rows.add(
          _MoreRow(
            reply,
            count: reply.replyCount,
            depth: 2,
            lines: TalkLines(past: past, under: true),
            inPlace: false,
          ),
        );
      }
    }
    if (besides > 0) {
      rows.add(
        _MoreRow(
          comment,
          count: besides,
          depth: 1,
          lines: const TalkLines(branch: true),
          inPlace: true,
          more: replies.isNotEmpty,
          loading: under.loading,
          failed: under.error != null,
        ),
      );
    }
    rows.add(_LineRow(comment.id));
  }
  return rows;
}

/// "View 12 more replies", where the line to them ends.
class _MoreReplies extends StatelessWidget {
  const _MoreReplies(this.row, {required this.onTap});

  final _MoreRow row;
  final VoidCallback onTap;

  static const _height = 44.0;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final count = row.count;
    final label = row.failed
        ? '${tr('Couldn\'t load this')} · ${tr('Try again')}'
        : row.more
        ? (count == 1 ? tr('View 1 more reply') : tr('View {n} more replies', {'n': count}))
        : (count == 1 ? tr('View 1 reply') : tr('View {n} replies', {'n': count}));
    return CustomPaint(
      painter: TalkLinesPainter(
        lines: row.lines,
        depth: 1,
        color: talkLine(context),
        at: _height / 2,
        avatar: false,
      ),
      child: InkWell(
        onTap: row.loading ? null : onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: _height),
          padding: EdgeInsets.only(
            left: row.depth == 1 ? TalkShape.start(1) + 4 : TalkShape.words(1),
            right: TalkShape.side,
          ),
          alignment: AlignmentDirectional.centerStart,
          child: row.loading
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 1.6),
                )
              : Text(label, style: style?.copyWith(fontWeight: FontWeight.w600)),
        ),
      ),
    );
  }
}

/// Nothing is said yet.
class _Nothing extends StatelessWidget {
  const _Nothing({required this.canComment, required this.onWrite});

  final bool canComment;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: canComment ? onWrite : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 40, 32, 48),
        child: Column(
          children: [
            IconTheme(
              data: IconThemeData(color: theme.colorScheme.onSurfaceVariant),
              child: const Bubble(size: 34),
            ),
            const SizedBox(height: 12),
            Text(
              tr('No comments yet'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (canComment) ...[
              const SizedBox(height: 4),
              Text(
                tr('Be the first to say something.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// In the shape of what's on its way.
class _Coming extends StatelessWidget {
  const _Coming({this.rows = 3});

  final int rows;

  @override
  Widget build(BuildContext context) => Skeleton(
    label: tr('Loading…'),
    child: Padding(
      padding: readable(context, const EdgeInsets.all(TalkShape.side), max: _widest - 32),
      child: Column(
        children: [
          for (final index in Iterable<int>.generate(rows))
            Padding(
              padding: const EdgeInsets.only(bottom: 26),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SkeletonBox(width: 36, height: 36, radius: 18),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SkeletonBox(width: 110, height: 13),
                        const SizedBox(height: 10),
                        const SkeletonBox(height: 13),
                        const SizedBox(height: 7),
                        FractionallySizedBox(
                          widthFactor: index.isEven ? 0.7 : 0.45,
                          child: const SkeletonBox(height: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
