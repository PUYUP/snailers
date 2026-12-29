import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_errors.dart';
import '../../../core/network/api_providers.dart';
import '../../../core/network/photo_upload.dart';
import '../../../core/uuid.dart';
import '../../../ui/unfinished.dart';
import '../../feed/application/feed_providers.dart' show commentsNowProvider, feedItemProvider;
import '../../kept/errand.dart';
import '../../kept/errand_rules.dart';
import '../../kept/kept_collection.dart';
import '../../kept/kept_rules.dart' show KeptRules;
import '../../kept/kept_store.dart' show KeptAct;

final commentsApiProvider = Provider<CommentsClient>(
  (ref) => ref.watch(snailogApiProvider).comments,
);

/// Under what somebody is writing.
typedef DraftPlace = ({String item, String? parent});

String draftForm(DraftPlace place) => 'comment:${place.item}:${place.parent ?? ''}';

/// What didn't reach the server: kept in words should the app be closed.
String unsentForm(DraftPlace place) => 'unsent-${draftForm(place)}';

/// In which order those about the creation itself come. Replies are read from the beginning.
enum TalkOrder { top, recent }

/// A branch of its own: those the maker hid.
const hiddenOnes = 'hidden';

/// What's right under one place: under the creation itself, or under one comment.
@immutable
class Branch {
  const Branch({
    this.ids = const [],
    this.mine = const [],
    this.next,
    this.begun = false,
    this.loading = false,
    this.error,
  });

  /// As the server gives them.
  final List<String> ids;

  /// Said here by me just now, until a page brings them too.
  final List<String> mine;

  /// Where the next page starts.
  final String? next;

  /// Read from its beginning. Before that these are only the few that came with what's above.
  final bool begun;
  final bool loading;

  /// Why the next page didn't come.
  final Object? error;

  int get shown => ids.length + mine.length;

  /// How many there are besides these, of [count] in all.
  int besides(int count) => switch (begun) {
    true => next == null ? 0 : math.max(1, count - shown),
    false => math.max(0, count - shown),
  };

  Branch but({
    List<String>? ids,
    List<String>? mine,
    String? Function()? next,
    bool? loading,
    Object? Function()? error,
  }) => Branch(
    ids: ids ?? this.ids,
    mine: mine ?? this.mine,
    next: next == null ? this.next : next(),
    begun: begun,
    loading: loading ?? this.loading,
    error: error == null ? this.error : error(),
  );
}

/// One of mine that isn't with the server yet.
@immutable
class Sending {
  const Sending({this.photos = const [], this.error, this.kept = false});

  /// Those of [act], which this phone keeps until the server has heard of it.
  Sending._of(KeptAct act, this.photos) : error = act.refused, kept = true;

  final List<PreparedPhoto> photos;

  /// Why it didn't get there. Null while it's on its way.
  final Object? error;

  /// It waits on this phone, and goes by itself once there's a connection.
  final bool kept;

  /// [error] in words.
  String get why => switch (error) {
    final String words => words,
    final error? => describeApiError(error),
    null => '',
  };
}

/// How a comment with what it's a reply to is doing, for the page of its own.
@immutable
class Thread {
  const Thread({this.above, this.error});

  /// From the top. Null until the server has told.
  final List<String>? above;
  final Object? error;
}

/// All that's known of a conversation: each comment once, and what's under what.
@immutable
class Talk {
  const Talk({
    this.comments = const {},
    this.branches = const {},
    this.sending = const {},
    this.threads = const {},
    this.sent = const {},
    this.hiddenCount = 0,
    this.order = TalkOrder.top,
  });

  final Map<String, Comment> comments;

  /// By what they're under; null: the creation itself.
  final Map<String?, Branch> branches;
  final Map<String, Sending> sending;
  final Map<String, Thread> threads;

  /// The photos I just sent, to look at until the storage gives them back.
  final Map<String, List<PreparedPhoto>> sent;

  /// For the maker.
  final int hiddenCount;
  final TalkOrder order;

  Branch under(String? parent) => branches[parent] ?? const Branch();

  /// Those of [ids] that are here.
  List<Comment> all(Iterable<String> ids) => [for (final id in ids) ?comments[id]];

  /// What [id] is a reply to, from the top, as far as that's known here.
  List<Comment> above(String id) {
    if (threads[id]?.above case final told?) return all(told);
    final known = <Comment>[];
    for (
      var one = comments[comments[id]?.parentId];
      one != null && known.length < 100;
      one = comments[one.parentId]
    ) {
      known.add(one);
    }
    return known.reversed.toList();
  }

  Talk but({
    Map<String, Comment>? comments,
    Map<String?, Branch>? branches,
    Map<String, Sending>? sending,
    Map<String, Thread>? threads,
    Map<String, List<PreparedPhoto>>? sent,
    int? hiddenCount,
    TalkOrder? order,
  }) => Talk(
    comments: comments ?? this.comments,
    branches: branches ?? this.branches,
    sending: sending ?? this.sending,
    threads: threads ?? this.threads,
    sent: sent ?? this.sent,
    hiddenCount: math.max(0, hiddenCount ?? this.hiddenCount),
    order: order ?? this.order,
  );

  Talk put(Comment comment) => but(comments: {...comments, comment.id: comment});

  Talk putUnder(String? parent, Branch branch) => but(branches: {...branches, parent: branch});
}

/// [comment], but.
extension CommentBut on Comment {
  Comment but({
    int? likeCount,
    bool? liked,
    int? replyCount,
    bool? pinned,
    bool? hidden,
    bool? deleted,
    String? text,
    DateTime? editedAt,
  }) => Comment(
    id: id,
    itemId: itemId,
    parentId: parentId,
    author: author,
    byMaker: byMaker,
    mine: mine,
    text: text ?? this.text,
    mentions: mentions,
    photos: deleted ?? false ? const [] : photos,
    createdAt: createdAt,
    editedAt: editedAt ?? this.editedAt,
    editableUntil: editableUntil,
    deleted: deleted ?? this.deleted,
    hidden: hidden ?? this.hidden,
    pinned: pinned ?? this.pinned,
    likeCount: math.max(0, likeCount ?? this.likeCount),
    liked: liked ?? this.liked,
    replyCount: math.max(0, replyCount ?? this.replyCount),
  );
}

/// What's said about one creation or page, and saying something about it. Shared by all the
/// pages about it, so what's liked or said on one of them is so on the others.
///
/// All of it can be done without a connection: it waits then ([KeptCollection.errand]), and is
/// shown as done meanwhile.
class Conversation extends Notifier<Talk> {
  Conversation(this.itemId);

  final String itemId;

  /// How many at a time. Of replies as many are asked for once somebody wants to see them.
  static const pageSize = 20;

  /// Counts up when a branch is read from its beginning: an answer from before that is late.
  final _turns = <String?, int>{};
  final _lastLike = <String, Future<void>>{};
  final _likes = <String, int>{};
  final _unsent = <String, _Unsent>{};

  CommentsClient get _api => ref.read(commentsApiProvider);

  @override
  Talk build() {
    // Another account has nothing to do with this conversation.
    ref.watch(commentsApiProvider);
    _turns.clear();
    _lastLike.clear();
    _likes.clear();
    _unsent.clear();
    final heard = ref.read(keptProvider.notifier).heard.listen(_heard);
    ref.onDispose(heard.cancel);
    ref.listen(keptProvider.select((now) => now.acts), (_, acts) => _follow(acts));
    return _withKept(const Talk(), ref.read(keptProvider).acts);
  }

  Future<T?> _do<T>(
    ErrandKind kind,
    Comment comment,
    Future<T> Function() tell, {
    bool on = true,
    String? about,
  }) => ref
      .read(keptProvider.notifier)
      .errand(
        Errand(
          kind,
          on: on,
          about: about ?? _short(comment),
          more: {'item': itemId, 'top': comment.parentId == null},
        ),
        tell,
      );

  /// What [comment] is called where it's one of many things.
  static String _short(Comment comment) => switch (comment) {
    Comment(:final text) when text.isNotEmpty => text,
    Comment(author: Author(:final handle?)) => '@$handle',
    _ => comment.author.name,
  };

  // --------------------------------------------------------- what waits on this phone ----

  String get _path => '${ErrandRules.root}feed/$itemId/comments/';

  /// What I said here and the server has yet to hear, but for what I took back since.
  Map<String, KeptAct> _said(List<KeptAct> acts) {
    final said = {
      for (final act in acts)
        if (act.errand?.kind == ErrandKind.comment && act.path == _path) '${act.body['id']}': act,
    };
    if (said.isEmpty) return said;
    for (final act in acts) {
      if (act.waiting && act.method == 'DELETE') said.remove(ErrandRules.way(act.path).last);
    }
    return said;
  }

  /// [talk] with those of [acts] that are about it.
  Talk _withKept(Talk talk, List<KeptAct> acts) {
    for (final MapEntry(key: id, value: act) in _said(acts).entries) {
      if (!talk.comments.containsKey(id)) {
        final comment = _commentOf(act), parent = comment.parentId;
        final branch = talk.under(parent);
        talk = talk.put(comment);
        if (!branch.ids.contains(id) && !branch.mine.contains(id)) {
          talk = talk.putUnder(
            parent,
            branch.but(mine: parent == null ? [id, ...branch.mine] : [...branch.mine, id]),
          );
        }
      }
      final before = talk.sending[id];
      if (before != null && before.kept && before.error == act.refused) continue;
      talk = talk.but(sending: {...talk.sending, id: Sending._of(act, before?.photos ?? const [])});
    }
    return talk;
  }

  Comment _commentOf(KeptAct act) {
    final more = act.errand!.more;
    return Comment(
      id: '${act.body['id']}',
      itemId: itemId,
      parentId: act.body['parent_id'] as String?,
      author: switch (more['author']) {
        final Map<dynamic, dynamic> me => Author.fromJson(me.cast<String, Object?>()),
        _ => const Author(handle: null, name: '', avatar: null),
      },
      byMaker: more['maker'] == true,
      mine: true,
      text: '${act.body['text'] ?? ''}',
      mentions: const [],
      photos: [
        for (final (at, ratio) in act.photos.indexed)
          CommentPhoto(
            image: KeptRules.addressOf(KeptCollection.photoNameOf(act, at)),
            thumbnail: KeptRules.addressOf(KeptCollection.photoNameOf(act, at), small: true),
            aspectRatio: ratio,
          ),
      ],
      createdAt: act.at.toUtc(),
      editedAt: null,
      editableUntil: null,
      deleted: false,
      hidden: false,
      pinned: false,
      likeCount: 0,
      liked: false,
      replyCount: 0,
    );
  }

  void _follow(List<KeptAct> acts) {
    if (!ref.mounted) return;
    final said = _said(acts);
    if (said.isEmpty && !state.sending.values.any((one) => one.kept)) return;
    final next = _withKept(state, acts);
    if (!identical(next, state)) state = next;
    // Taken back, here or where all that waits is listed.
    for (final MapEntry(key: id, value: how) in state.sending.entries.toList()) {
      if (!how.kept || said.containsKey(id)) continue;
      state = state.but(sending: {...state.sending}..remove(id));
      final comment = state.comments[id];
      if (comment == null) continue;
      _drop(comment);
      if (comment.parentId == null) _count(-1);
    }
  }

  /// The server has one that waited here. It was counted when it was said.
  void _heard(Heard heard) {
    final act = heard.act;
    if (heard.how != HeardHow.told || act.path != _path || act.method != 'POST') return;
    final id = '${act.body['id']}', how = state.sending[id];
    if (how == null) return;
    state = state.but(sending: {...state.sending}..remove(id));
    if (heard.answer case final Map<dynamic, dynamic> json) {
      state = state
          .put(Comment.fromJson(json.cast<String, Object?>()))
          .but(sent: {...state.sent, id: how.photos});
    }
  }

  // --------------------------------------------------------------------- reading ----

  /// The first of those under [parent], unless they're here already.
  Future<void> begin([String? parent]) async {
    final branch = state.under(parent);
    if (branch.begun || branch.loading) return;
    await _read(parent, null);
  }

  /// The next of them. Never fails: see [Branch.error].
  Future<void> more([String? parent]) async {
    final branch = state.under(parent);
    if (!branch.begun) return begin(parent);
    if (branch.next == null || branch.loading) return;
    await _read(parent, branch.next);
  }

  /// From the beginning, for who pulls the page down. When it doesn't come, that's said (this
  /// throws) and what was there stays.
  Future<void> startOver([String? parent]) => _read(parent, null, again: true);

  Future<void> sort(TalkOrder order) async {
    if (order == state.order) return;
    // What was there is in another order.
    state = state
        .but(order: order)
        .putUnder(null, Branch(mine: _waiting(state.under(null)), loading: true));
    await _read(null, null);
  }

  /// Those of mine that aren't with the server yet.
  List<String> _waiting(Branch branch) => [
    for (final id in branch.mine)
      if (state.sending.containsKey(id)) id,
  ];

  Future<void> _read(String? parent, String? cursor, {bool again = false}) async {
    final turn = cursor == null ? _turns[parent] = (_turns[parent] ?? 0) + 1 : _turns[parent] ?? 0;
    state = state.putUnder(parent, state.under(parent).but(loading: true, error: () => null));
    final PaginatedCommentList page;
    try {
      page = await _api.feedCommentsList(
        item: itemId,
        parent: parent == hiddenOnes ? null : parent,
        hidden: parent == hiddenOnes ? true : null,
        sort: parent == null && state.order == TalkOrder.recent
            ? FeedCommentsListSort.recent
            : null,
        cursor: cursor,
        pageSize: pageSize,
      );
    } on Object catch (error) {
      if (!ref.mounted || _turns[parent] != turn) return;
      state = state.putUnder(
        parent,
        state.under(parent).but(loading: false, error: () => again ? null : error),
      );
      if (again) rethrow;
      return;
    }
    if (!ref.mounted || _turns[parent] != turn) return;
    _take(parent, page, fromTheTop: cursor == null, again: again);
  }

  void _take(
    String? parent,
    PaginatedCommentList page, {
    required bool fromTheTop,
    required bool again,
  }) {
    final comments = {...state.comments};
    for (final one in [...page.results, ...page.replies]) {
      comments[one.id] = _asLiked(one);
    }
    final branches = {...state.branches};
    final before = branches[parent] ?? const Branch();
    final ids = <String>{
      if (!fromTheTop) ...before.ids,
      for (final one in page.results) one.id,
    }.toList();
    branches[parent] = Branch(
      ids: ids,
      mine: [
        // Those said a moment ago stay where they were seen, unless it's read anew.
        for (final id in again ? _waiting(before) : before.mine)
          if (!ids.contains(id)) id,
      ],
      next: _cursorOf(page.next),
      begun: true,
    );
    final under = <String, List<String>>{};
    for (final reply in page.replies) {
      if (reply.parentId case final id?) (under[id] ??= []).add(reply.id);
    }
    for (final one in page.results) {
      final had = branches[one.id];
      // What was opened to read on stays open.
      if (had != null && had.begun && !again) continue;
      final few = under[one.id] ?? const <String>[];
      branches[one.id] = Branch(
        ids: few,
        mine: [
          for (final id in again ? _waiting(had ?? const Branch()) : had?.mine ?? const <String>[])
            if (!few.contains(id)) id,
        ],
      );
    }
    state = state.but(
      comments: comments,
      branches: branches,
      hiddenCount: parent == null && fromTheTop ? page.hiddenCount : null,
    );
  }

  /// One comment with what it's a reply to, for the page of its own.
  Future<void> open(String id) async {
    final before = state.threads[id];
    if (before?.error != null) {
      state = state.but(
        threads: {
          ...state.threads,
          id: Thread(above: before!.above),
        },
      );
    }
    try {
      final thread = await _api.feedCommentsRetrieve(id: id);
      if (!ref.mounted) return;
      state = state.but(
        comments: {
          ...state.comments,
          for (final one in [...thread.above, thread.comment]) one.id: _asLiked(one),
        },
        threads: {
          ...state.threads,
          id: Thread(above: [for (final one in thread.above) one.id]),
        },
      );
    } on Object catch (error) {
      if (!ref.mounted) return;
      state = state.but(
        threads: {
          ...state.threads,
          id: Thread(above: before?.above, error: error),
        },
      );
    }
  }

  // --------------------------------------------------------------------- saying ----

  /// It's there at once, and on its way to the server; also when the page is left. When it
  /// can't be sent it says so in its place, to try again or not. Whether it got there; null: it
  /// will, once there's a connection.
  Future<bool?> say({
    required String text,
    required Author me,
    List<PreparedPhoto> photos = const [],
    String? parent,
    bool byMaker = false,
  }) {
    final comment = Comment(
      id: newUuid(),
      itemId: itemId,
      parentId: parent,
      author: me,
      byMaker: byMaker,
      mine: true,
      text: text.trim(),
      mentions: const [],
      photos: const [],
      createdAt: DateTime.now().toUtc(),
      editedAt: null,
      editableUntil: null,
      deleted: false,
      hidden: false,
      pinned: false,
      likeCount: 0,
      liked: false,
      replyCount: 0,
    );
    _unsent[comment.id] = _Unsent(photos, ref.keepAlive().close);
    final branch = state.under(parent);
    state = state
        .put(comment)
        .putUnder(
          parent,
          branch.but(
            mine: parent == null ? [comment.id, ...branch.mine] : [...branch.mine, comment.id],
          ),
        );
    _replies(parent, 1);
    return _send(comment);
  }

  Future<void> tryAgain(String id) async {
    final how = state.sending[id];
    if (how?.error == null) return;
    if (how!.kept) {
      if (_actOf(id) case final act?) await ref.read(keptProvider.notifier).tryAgain(act);
    } else if (state.comments[id] case final comment?) {
      await _send(comment);
    }
  }

  KeptAct? _actOf(String id) => _said(ref.read(keptProvider).acts)[id];

  Future<bool?> _send(Comment comment) async {
    final id = comment.id;
    final unsent = _unsent[id]!;
    state = state.but(
      sending: {
        ...state.sending,
        id: Sending(photos: unsent.photos),
      },
    );
    final Comment? said;
    try {
      final (uploader, api) = (ref.read(photoUploaderProvider), _api);
      said = await ref
          .read(keptProvider.notifier)
          .errand(
            Errand(
              ErrandKind.comment,
              about: comment.text,
              more: {
                'item': itemId,
                'author': comment.author.toJson(),
                if (comment.byMaker) 'maker': true,
              },
            ),
            () async {
              for (final photo in unsent.photos.skip(unsent.uploaded.length)) {
                unsent.uploaded.add(await uploader.send(photo));
              }
              return api.feedCommentsCreate(
                item: itemId,
                body: NewCommentRequest(
                  id: id,
                  parentId: comment.parentId,
                  text: comment.text,
                  photos: unsent.uploaded.isEmpty ? null : unsent.uploaded,
                ),
              );
            },
            request: (
              method: 'POST',
              path: _path,
              body: {'id': id, 'parent_id': ?comment.parentId, 'text': comment.text},
            ),
            photos: unsent.photos,
          );
    } on Object catch (error) {
      // An upload lasts a while, and is good for one time: the next try brings them again.
      if (error is DioException && error.response != null) unsent.uploaded.clear();
      if (ref.mounted && state.comments.containsKey(id)) {
        state = state.but(
          sending: {
            ...state.sending,
            id: Sending(photos: unsent.photos, error: error),
          },
        );
        _keepWords(comment);
      }
      return false;
    }
    if (!ref.mounted) return said == null ? null : true;
    if (said == null) {
      // It's as good as said, and this phone has it for sure.
      if (comment.parentId == null) _count(1);
      ref.read(unfinishedProvider).forget(unsentForm((item: itemId, parent: comment.parentId)));
      _unsent.remove(id)?.done();
      return null;
    }
    _arrived(comment);
    state = state.put(said).but(sent: {...state.sent, id: unsent.photos});
    if (comment.parentId == null) _count(1);
    return true;
  }

  /// Should the phone close the app before it could be sent: then it's in the place to write
  /// again.
  void _keepWords(Comment comment) {
    if (comment.text.isEmpty) return;
    ref.read(unfinishedProvider).keep(unsentForm((item: itemId, parent: comment.parentId)), {
      'text': comment.text,
    });
  }

  /// It's not on its way any more.
  void _arrived(Comment comment) {
    state = state.but(sending: {...state.sending}..remove(comment.id));
    ref.read(unfinishedProvider).forget(unsentForm((item: itemId, parent: comment.parentId)));
    _unsent.remove(comment.id)?.done();
  }

  /// One that didn't get there, after all.
  void letGo(String id) {
    final (comment, how) = (state.comments[id], state.sending[id]);
    if (comment == null || how?.error == null) return;
    if (how!.kept) {
      if (_actOf(id) case final act?) unawaited(ref.read(keptProvider.notifier).letGo(act));
      return;
    }
    _arrived(comment);
    _drop(comment);
  }

  // ------------------------------------------------------------- with one of them ----

  /// Seen at once; one after the other, so that no tap is lost. Throws when it can't be done:
  /// it's as before then.
  Future<void> like(String id, {required bool on}) {
    final before = state.comments[id];
    if (before == null || before.liked == on) return Future.value();
    _put(before.but(liked: on, likeCount: before.likeCount + (on ? 1 : -1)));
    _likes[id] = (_likes[id] ?? 0) + 1;
    final done = (_lastLike[id] ?? Future<void>.value()).catchError((_) {}).then((_) async {
      CommentLikes? after;
      var failed = true;
      try {
        after = await _do(
          ErrandKind.like,
          before,
          () => on ? _api.feedCommentsLikeCreate(id: id) : _api.feedCommentsLikeDestroy(id: id),
          on: on,
        );
        failed = false;
      } finally {
        final waiting = _likes[id] = (_likes[id] ?? 1) - 1;
        // Not while another is on its way: that's shown already.
        final now = ref.mounted && waiting == 0 ? state.comments[id] : null;
        if (now != null && (failed || after != null)) {
          _put(
            now.but(
              liked: after?.liked ?? before.liked,
              likeCount: after?.likeCount ?? before.likeCount,
            ),
          );
        }
      }
    });
    return _lastLike[id] = done;
  }

  /// What the server says of [comment], but for a like of mine it doesn't know of yet.
  Comment _asLiked(Comment comment) {
    final now = state.comments[comment.id];
    if (now == null || (_likes[comment.id] ?? 0) == 0) return comment;
    return comment.but(liked: now.liked, likeCount: now.likeCount);
  }

  Future<void> change(String id, String text) async {
    final now = text.trim();
    final after = await _do(
      ErrandKind.changed,
      state.comments[id]!,
      about: now,
      () => _api.feedCommentsPartialUpdate(
        id: id,
        body: PatchedChangeCommentRequest(text: now),
      ),
    );
    if (!ref.mounted) return;
    if (after ?? state.comments[id]?.but(text: now, editedAt: DateTime.now().toUtc())
        case final changed?) {
      _put(changed);
    }
  }

  Future<void> takeBack(String id) async {
    final here = ref.keepAlive();
    try {
      final before = state.comments[id];
      if (before == null) return;
      await _do<void>(ErrandKind.gone, before, () => _api.feedCommentsDestroy(id: id));
      if (!ref.mounted) return;
      final comment = state.comments[id];
      if (comment == null) return; // it waited here, and does no longer
      if (comment.parentId == null) _count(-1);
      // Its place stays for what was said under it.
      if (comment.replyCount > 0) {
        _put(comment.but(deleted: true, text: '', likeCount: 0, liked: false, pinned: false));
      } else {
        _drop(comment);
      }
    } finally {
      here.close();
    }
  }

  /// For the maker: out of everyone's sight, with all that's under it, or back in it.
  Future<void> hide(String id, {required bool on}) async {
    final here = ref.keepAlive();
    try {
      final before = state.comments[id];
      if (before == null) return;
      final told = await _do(
        ErrandKind.hidden,
        before,
        () => on ? _api.feedCommentsHideCreate(id: id) : _api.feedCommentsHideDestroy(id: id),
        on: on,
      );
      if (!ref.mounted) return;
      final after = told ?? (state.comments[id] ?? before).but(hidden: on);
      final (branch, hidden) = (state.under(after.parentId), state.under(hiddenOnes));
      state = state
          .put(_asLiked(after))
          .putUnder(
            after.parentId,
            on
                ? branch.but(ids: [...branch.ids]..remove(id), mine: [...branch.mine]..remove(id))
                : branch.ids.contains(id)
                ? branch
                : branch.but(ids: _inPlace(after, branch.ids)),
          )
          .putUnder(
            hiddenOnes,
            on
                ? hidden.begun
                      ? hidden.but(ids: [id, ...hidden.ids])
                      : hidden
                : hidden.but(ids: [...hidden.ids]..remove(id)),
          )
          .but(hiddenCount: state.hiddenCount + (on ? 1 : -1));
      _replies(after.parentId, on ? -1 : 1);
      if (after.parentId == null) _count(on ? -1 : 1);
    } finally {
      here.close();
    }
  }

  /// Where [comment] goes among [ids] when it's back.
  List<String> _inPlace(Comment comment, List<String> ids) {
    if (comment.parentId == null) return [comment.id, ...ids];
    final after = ids.indexWhere(
      (id) => state.comments[id]?.createdAt.isAfter(comment.createdAt) ?? false,
    );
    return [...ids]..insert(after < 0 ? ids.length : after, comment.id);
  }

  /// For the maker: above all others. One at a time.
  Future<void> pin(String id, {required bool on}) async {
    final here = ref.keepAlive();
    try {
      final before = state.comments[id];
      if (before == null) return;
      final told = await _do(
        ErrandKind.pin,
        before,
        () => on ? _api.feedCommentsPinCreate(id: id) : _api.feedCommentsPinDestroy(id: id),
        on: on,
      );
      if (!ref.mounted) return;
      final after = told ?? (state.comments[id] ?? before).but(pinned: on);
      final branch = state.under(null);
      state = state
          .but(
            comments: {
              for (final one in state.comments.values)
                one.id: one.id == id
                    ? _asLiked(after)
                    : one.pinned && on
                    ? one.but(pinned: false)
                    : one,
            },
          )
          .putUnder(
            null,
            on && state.order == TalkOrder.top
                ? branch.but(
                    ids: [id, ...branch.ids.where((one) => one != id)],
                    mine: [...branch.mine]..remove(id),
                  )
                : branch,
          );
    } finally {
      here.close();
    }
  }

  /// To the moderators; and it's out of my sight.
  Future<void> report(String id, ReportReasonEnum reason, String note) async {
    final before = state.comments[id];
    if (before == null) return;
    await _do<void>(
      ErrandKind.report,
      before,
      () => _api.feedCommentsReportCreate(
        id: id,
        body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
      ),
    );
    if (!ref.mounted) return;
    if (state.comments[id] case final comment?) {
      _drop(comment);
      if (comment.parentId == null) _count(-1);
    }
  }

  /// Who may comment from now on.
  Future<void> letComment(WhoCommentsEnum who) async {
    final item = feedItemProvider(itemId);
    await ref
        .read(keptProvider.notifier)
        .errand(
          Errand(
            ErrandKind.whoComments,
            about: (ref.read(item.exists) ? ref.read(item).value?.name : null) ?? '',
          ),
          () => _api.feedCommentsWhoUpdate(
            item: itemId,
            body: WhoCommentsRequest(whoComments: who),
          ),
        );
    if (ref.mounted) ref.invalidate(item);
  }

  /// They're blocked: we don't see each other's any more.
  void without(String handle) {
    final theirs = [
      for (final one in state.comments.values)
        if (!one.deleted && one.author.handle == handle) one,
    ];
    for (final one in theirs) {
      _drop(one);
      if (one.parentId == null) _count(-1);
    }
  }

  // ----------------------------------------------------------------- keeping count ----

  void _put(Comment comment) => state = state.put(comment);

  /// Gone from its place, with what's under it.
  void _drop(Comment comment) {
    final gone = <String>[];
    void drop(String id) {
      if (gone.contains(id)) return;
      gone.add(id);
      final branch = state.under(id);
      [...branch.ids, ...branch.mine].forEach(drop);
    }

    drop(comment.id);
    final parent = comment.parentId;
    state = state.but(
      comments: {...state.comments}..removeWhere((id, _) => gone.contains(id)),
      branches: {
        for (final MapEntry(key: under, value: branch) in state.branches.entries)
          if (!gone.contains(under))
            under: under == parent || under == hiddenOnes
                ? branch.but(
                    ids: [...branch.ids]..remove(comment.id),
                    mine: [...branch.mine]..remove(comment.id),
                  )
                : branch,
      },
    );
    _replies(parent, -1);
    // An empty place with nothing under it any more.
    final above = state.comments[parent];
    if (above != null && above.deleted && above.replyCount == 0) _drop(above);
  }

  void _replies(String? parent, int by) {
    final comment = state.comments[parent];
    if (comment != null) _put(comment.but(replyCount: comment.replyCount + by));
  }

  /// The bubble under the creation counts those about it, wherever it's shown.
  void _count(int by) => ref.read(commentsNowProvider.notifier).add(itemId, by);
}

/// A comment of mine that's on its way.
class _Unsent {
  _Unsent(this.photos, this.done);

  final List<PreparedPhoto> photos;

  /// What the server calls those that are there already.
  final List<String> uploaded = [];

  /// Until then it goes on, also when the page is left.
  final void Function() done;
}

String? _cursorOf(String? next) =>
    next == null ? null : Uri.tryParse(next)?.queryParameters['cursor'] ?? next;

final conversationProvider = NotifierProvider.autoDispose.family<Conversation, Talk, String>(
  Conversation.new,
);

/// Whom one can mention there: those in the conversation first.
final peopleProvider = FutureProvider.autoDispose
    .family<List<Author>, ({String item, String begins})>(
      (ref, asked) => ref
          .watch(commentsApiProvider)
          .feedCommentsPeopleList(item: asked.item, q: asked.begins.isEmpty ? null : asked.begins),
    );
