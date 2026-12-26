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
typedef FeedQuery = ({FeedSegment segment, String? author, String? tag, ModuleEnum? module});

const FeedQuery latestFeed = (segment: FeedSegment.latest, author: null, tag: null, module: null);

class FeedController extends PagedController<FeedItem> {
  FeedController(this.query);

  final FeedQuery query;

  @override
  Future<(List<FeedItem>, String?)> fetchPage(String? cursor) async {
    final api = ref.read(feedApiProvider);
    final page = query.segment == FeedSegment.collected
        ? await api.feedCollectedList(cursor: cursor, pageSize: 12)
        : await api.feedList(
            cursor: cursor,
            pageSize: 12,
            author: query.author,
            tag: query.tag,
            module: switch (query.module) {
              null => null,
              final module => FeedListModule.fromJson(module.toJson()),
            },
          );
    return (page.results, page.next);
  }
}

final feedProvider = AsyncNotifierProvider.autoDispose
    .family<FeedController, Paged<FeedItem>, FeedQuery>(FeedController.new);

/// Which part of the shared activity stream: one hobby's (its feed), one person's.
typedef ActivityQuery = ({ModuleEnum? module, String? author});

class ActivityController extends PagedController<Activity> {
  ActivityController(this.query);

  final ActivityQuery query;

  @override
  Future<(List<Activity>, String?)> fetchPage(String? cursor) async {
    final page = await ref
        .read(activityApiProvider)
        .activityList(
          cursor: cursor,
          pageSize: 12,
          author: query.author,
          module: switch (query.module) {
            null => null,
            final module => ActivityListModule.fromJson(module.toJson()),
          },
        );
    return (page.results, page.next);
  }
}

final activityProvider = AsyncNotifierProvider.autoDispose
    .family<ActivityController, Paged<Activity>, ActivityQuery>(ActivityController.new);

final feedItemProvider = FutureProvider.autoDispose.family<FeedItem, String>(
  (ref, id) => ref.watch(feedApiProvider).feedRetrieve(id: id),
);

final authorProvider = FutureProvider.autoDispose.family<AuthorProfile, String>(
  (ref, handle) => ref.watch(feedApiProvider).feedAuthorsRetrieve(handle: handle),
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
    _ref.invalidate(
      feedProvider((segment: FeedSegment.collected, author: null, tag: null, module: null)),
    );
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
    _ref.invalidate(myProfileProvider);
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
