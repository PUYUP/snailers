import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/network/photo_upload.dart';
import '../../collection/application/collection_providers.dart';
import '../../safety/safety_providers.dart' show blockedProvider;

final feedApiProvider = Provider<FeedClient>((ref) => ref.watch(snailogApiProvider).feed);

final activityApiProvider = Provider<ActivityClient>(
  (ref) => ref.watch(snailogApiProvider).activity,
);

enum FeedSegment { latest, collected }

/// Which cards a feed list shows. A record, so equal queries share a provider.
/// [module]: one hobby's feed (latest only; what I collected spans every hobby).
typedef FeedQuery = ({
  FeedSegment segment,
  String? author,
  String? tag,
  ModuleEnum? module,
  FeedShow show,
});

/// Of everything in the feed, only... [made]: creations, live or not. [following]: what's from
/// people and hashtags I follow.
enum FeedShow {
  all,
  live,
  creation,
  page,
  made,
  following;

  static const toChoose = [all, live, creation, page];

  String? get _asked => this == all || this == following ? null : name;
}

class FeedController extends PagedController<FeedItem> {
  FeedController(this.query);

  final FeedQuery query;

  @override
  int get pageSize => 12;

  @override
  Future<(List<FeedItem>, String?)> fetchPage(String? cursor, int size) async {
    final asked = _Asked();
    final api = ref.read(feedApiProvider);
    final page = query.segment == FeedSegment.collected
        ? await api.feedCollectedList(
            cursor: cursor,
            pageSize: size,
            show2: switch (query.show._asked) {
              null => null,
              final show => FeedCollectedListShow.fromJson(show),
            },
          )
        : await api.feedList(
            cursor: cursor,
            pageSize: size,
            author: query.author,
            tag: query.tag,
            following: query.show == FeedShow.following ? true : null,
            module: switch (query.module) {
              null => null,
              final module => FeedListModule.fromJson(module.toJson()),
            },
            show2: switch (query.show._asked) {
              null => null,
              final show => FeedListShow.fromJson(show),
            },
          );
    page.results.forEach(asked.of);
    return (page.results, page.next);
  }
}

final feedProvider = AsyncNotifierProvider.autoDispose
    .family<FeedController, Paged<FeedItem>, FeedQuery>(FeedController.new);

/// Which part of the shared activity stream: one hobby's (its feed), one person's.
typedef ActivityQuery = ({ModuleEnum? module, String? author, FeedShow show});

class ActivityController extends PagedController<Activity> {
  ActivityController(this.query);

  final ActivityQuery query;

  @override
  int get pageSize => 12;

  @override
  Future<(List<Activity>, String?)> fetchPage(String? cursor, int size) async {
    final asked = _Asked();
    final page = await ref
        .read(activityApiProvider)
        .activityList(
          cursor: cursor,
          pageSize: size,
          author: query.author,
          module: switch (query.module) {
            null => null,
            final module => ActivityListModule.fromJson(module.toJson()),
          },
          show2: switch (query.show._asked) {
            null => null,
            final show => ActivityListShow.fromJson(show),
          },
        );
    for (final one in page.results) {
      asked.of(one.creation);
    }
    return (page.results, page.next);
  }
}

final activityProvider = AsyncNotifierProvider.autoDispose
    .family<ActivityController, Paged<Activity>, ActivityQuery>(ActivityController.new);

/// The photos of [item], to go through. In a list it comes with the first few of them: the
/// others are asked for once they're [wanted].
({List<FeedPhoto> here, int count}) photosOf(WidgetRef ref, FeedItem item, {bool wanted = true}) {
  final few = item.photos;
  if (few.length >= item.photoCount) return (here: few, count: few.length);
  final all = wanted ? ref.watch(feedItemProvider(item.id)).value?.photos : null;
  return all == null
      ? (here: few, count: item.photoCount)
      : (here: all, count: math.max(all.length, 1));
}

final feedItemProvider = FutureProvider.autoDispose.family<FeedItem, String>((ref, id) async {
  final asked = _Asked();
  final item = await ref.watch(feedApiProvider).feedRetrieve(id: id);
  asked.of(item);
  return item;
});

/// What can be done with the pages of a digital journal in the feed: one for each photo.
final shownPagesProvider = FutureProvider.autoDispose.family<List<ShownPage>, String>(
  (ref, id) async =>
      (await ref.watch(snailogApiProvider).journal.journalShownRetrieve(id: id)).pages,
);

/// When items were asked for, to know whether a reaction came after that.
class _Asked {
  final _at = DateTime.now();
  static final _when = Expando<DateTime>();

  void of(FeedItem item) => _when[item] = _at;
}

/// The reactions to an item as they are after one of mine, wherever it's shown: in the feed, on
/// its own page and in what I collected. Shown before the server has answered, and one after
/// the other, so that no tap is lost.
class ReactionsNow extends Notifier<Map<String, (Reactions, DateTime)>> {
  final Map<String, Future<void>> _last = {};
  final Map<String, int> _waiting = {};

  @override
  Map<String, (Reactions, DateTime)> build() => const {};

  /// Those of [item]: mine, unless it was asked for after that.
  static Reactions of(FeedItem item, Map<String, (Reactions, DateTime)> now) {
    final asked = _Asked._when[item];
    return switch (now[item.id]) {
      (final reactions, final at) when asked == null || at.isAfter(asked) => reactions,
      _ => FeedActions._reactionsOf(item),
    };
  }

  void _put(String id, Reactions reactions) => state = {...state, id: (reactions, DateTime.now())};

  /// [to] right away, then what the server says to [act]. Throws when it can't be reached; all
  /// is as before then.
  Future<void> react(FeedItem item, Reactions to, Future<Reactions> Function() act) {
    final id = item.id;
    final before = of(item, state);
    _put(id, to);
    _waiting[id] = (_waiting[id] ?? 0) + 1;
    final done = (_last[id] ?? Future<void>.value()).catchError((_) {}).then((_) async {
      Reactions? after;
      try {
        after = await act();
      } finally {
        _waiting[id] = _waiting[id]! - 1;
        // Not while another is on its way: it's shown already.
        if (_waiting[id] == 0) _put(id, after ?? before);
      }
    });
    return _last[id] = done;
  }
}

final reactionsNowProvider = NotifierProvider<ReactionsNow, Map<String, (Reactions, DateTime)>>(
  ReactionsNow.new,
);

/// What was said and taken back here, by what it's about: the bubble under a creation counts it
/// wherever that's shown.
class CommentsNow extends Notifier<Map<String, List<(int, DateTime)>>> {
  @override
  Map<String, List<(int, DateTime)>> build() => const {};

  /// How many [item] has: with what happened since it was asked for.
  static int of(FeedItem item, Map<String, List<(int, DateTime)>> now) {
    final asked = _Asked._when[item];
    var count = item.commentCount;
    for (final (by, at) in now[item.id] ?? const <(int, DateTime)>[]) {
      if (asked == null || at.isAfter(asked)) count += by;
    }
    return math.max(0, count);
  }

  void add(String id, int by) => state = {
    ...state,
    id: [...?state[id], (by, DateTime.now())],
  };
}

final commentsNowProvider = NotifierProvider<CommentsNow, Map<String, List<(int, DateTime)>>>(
  CommentsNow.new,
);

final authorProvider = FutureProvider.autoDispose.family<AuthorProfile, String>(
  (ref, handle) => ref.watch(feedApiProvider).feedAuthorsRetrieve(handle: handle),
);

/// A hashtag, and whether I follow it.
final tagProvider = FutureProvider.autoDispose.family<FeedTag, String>(
  (ref, name) => ref.watch(feedApiProvider).feedTagsRetrieve(name: name),
);

/// The hashtags I follow, the newest first; only those with something in them.
class FollowedTagsController extends PagedController<FeedTag> {
  FollowedTagsController(this.search);

  final String search;

  @override
  int get pageSize => 40;

  @override
  Object? idOf(FeedTag row) => row.name;

  @override
  Future<(List<FeedTag>, String?)> fetchPage(String? cursor, int size) async {
    final rows = await ref
        .read(feedApiProvider)
        .feedTagsList(
          mine: true,
          q: search.isEmpty ? null : search,
          limit: size,
          offset: offsetOf(cursor),
        );
    return partOf(rows, cursor, size);
  }
}

final followedTagsProvider = AsyncNotifierProvider.autoDispose
    .family<FollowedTagsController, Paged<FeedTag>, String>(FollowedTagsController.new);

/// This week's challenge, or nothing: then it just isn't there.
final challengeProvider = FutureProvider.autoDispose<Challenge?>((ref) async {
  try {
    return await ref.watch(feedApiProvider).feedChallengeRetrieve();
  } on Object {
    return null;
  }
});

/// The hashtags that begin with something; the busy ones of these days for nothing.
final tagsFoundProvider = FutureProvider.autoDispose.family<List<FeedTag>, String>(
  (ref, begins) => ref.watch(feedApiProvider).feedTagsList(q: begins.isEmpty ? null : begins),
);

/// Makers of a hobby to follow, for who follows fewer than three; none after that.
final suggestedMakersProvider = FutureProvider.autoDispose
    .family<List<SuggestedAuthor>, ModuleEnum?>(
      (ref, module) => ref
          .watch(feedApiProvider)
          .feedAuthorsSuggestedList(
            module: switch (module) {
              null => null,
              final module => FeedAuthorsSuggestedListModule.fromJson(module.toJson()),
            },
          ),
    );

/// The signed-in user's public face (handle, name, bio, avatar).
final myProfileProvider = FutureProvider.autoDispose<Profile>(
  (ref) => ref.watch(snailogApiProvider).users.usersMeProfileRetrieve(),
);

/// Reactions and moderation. Like/collect return the new counts for the card to show;
/// hiding, reporting and blocking drop cards, so the feeds reload.
class FeedActions {
  FeedActions(this._ref);

  final Ref _ref;

  FeedClient get _api => _ref.read(feedApiProvider);

  Future<Reactions> like(FeedItem item, {required bool on}) async {
    if (on) return _api.feedLikeCreate(id: item.id);
    await _api.feedLikeDestroy(id: item.id);
    return _api.feedRetrieve(id: item.id).then(_reactionsOf);
  }

  Future<Reactions> collect(FeedItem item, {required bool on}) async {
    final reactions = on
        ? await _api.feedCollectCreate(id: item.id)
        : await _api
              .feedCollectDestroy(id: item.id)
              .then((_) => _api.feedRetrieve(id: item.id).then(_reactionsOf));
    for (final show in FeedShow.toChoose) {
      _ref.invalidate(
        feedProvider((
          segment: FeedSegment.collected,
          author: null,
          tag: null,
          module: null,
          show: show,
        )),
      );
    }
    return reactions;
  }

  /// Stick one on (`on`) or peel it off.
  Future<Reactions> stick(FeedItem item, StickerEnumValue sticker, {required bool on}) async {
    if (on) {
      return _api.feedStickersCreate(
        id: item.id,
        sticker: FeedStickersCreateSticker.fromJson(sticker.value),
      );
    }
    await _api.feedStickersDestroy(
      id: item.id,
      sticker: FeedStickersDestroySticker.fromJson(sticker.value),
    );
    return _api.feedRetrieve(id: item.id).then(_reactionsOf);
  }

  Future<void> hide(FeedItem item) async {
    await _api.feedHideCreate(id: item.id);
    _ref
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
  }

  Future<void> report(FeedItem item, ReportReasonEnum reason, String note) async {
    await _api.feedReportCreate(
      id: item.id,
      body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
    );
    _ref
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
  }

  /// Follow (`on`) or unfollow: hear when they publish or go live.
  Future<void> follow(String handle, {required bool on}) async {
    if (on) {
      await _api.feedAuthorsFollowCreate(handle: handle);
    } else {
      await _api.feedAuthorsFollowDestroy(handle: handle);
    }
    _ref.invalidate(authorProvider(handle));
  }

  /// Hear when they go live, without following them.
  Future<void> remindOfLives(String handle, {required bool on}) async {
    if (on) {
      await _api.feedAuthorsBellCreate(handle: handle);
    } else {
      await _api.feedAuthorsBellDestroy(handle: handle);
    }
    _ref.invalidate(authorProvider(handle));
  }

  /// See more of a hashtag (`on`), or not anymore.
  Future<void> followTag(String name, {required bool on}) async {
    if (on) {
      await _api.feedTagsFollowCreate(name: name);
    } else {
      await _api.feedTagsFollowDestroy(name: name);
    }
    _ref
      ..invalidate(tagProvider(name))
      ..invalidate(followedTagsProvider)
      ..invalidate(feedProvider);
  }

  Future<void> reportAuthor(String handle, ReportReasonEnum reason, String note) =>
      _api.feedAuthorsReportCreate(
        handle: handle,
        body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
      );

  Future<void> block(String handle) async {
    await _api.feedAuthorsBlockCreate(handle: handle);
    _seen(handle);
  }

  Future<void> unblock(String handle) async {
    await _api.feedAuthorsBlockDestroy(handle: handle);
    _ref.invalidate(blockedProvider);
    _seen(handle);
  }

  /// Someone's things came or went.
  void _seen(String handle) {
    _ref
      ..invalidate(feedProvider)
      ..invalidate(activityProvider)
      ..invalidate(authorProvider(handle));
  }

  Future<void> updateProfile(PatchedProfileRequest changes) async {
    await _ref.read(snailogApiProvider).users.usersMeProfilePartialUpdate(body: changes);
    _ref
      ..invalidate(myProfileProvider)
      ..invalidate(authorProvider)
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
  }

  Future<void> setAvatar(XFile file) async {
    final uploader = _ref.read(photoUploaderProvider);
    final photo = await uploader.send(
      await uploader.prepare(await file.readAsBytes(), square: true),
    );
    await _ref
        .read(snailogApiProvider)
        .users
        .usersMeProfileAvatarCreate(body: AvatarRequest(photo: photo));
    _ref
      ..invalidate(myProfileProvider)
      ..invalidate(authorProvider)
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
  }

  static Reactions _reactionsOf(FeedItem item) => Reactions(
    likeCount: item.likeCount,
    collectCount: item.collectCount,
    liked: item.liked,
    collected: item.collected,
    stickers: item.stickers,
  );
}

final feedActionsProvider = Provider<FeedActions>(FeedActions.new);
