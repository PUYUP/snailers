import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../../core/network/photo_upload.dart';
import '../../collection/application/collection_providers.dart';
import '../../feed/application/feed_providers.dart';
import '../../kept/errand.dart';
import '../../kept/kept_collection.dart';
import '../../sound/sound_piece.dart' show SoundKind;
import '../../video/video_piece.dart';
import '../../video/videos.dart';
import 'live_outbox.dart';

final liveApiProvider = Provider<LiveClient>((ref) => ref.watch(snailogApiProvider).live);

/// Which sessions Live lists: still going (now) or ended in the last day (recent),
/// of one hobby (or every hobby, for null).
typedef LiveQuery = ({LiveListState state, ModuleEnum? module});

class LiveListController extends PagedController<LiveSession> {
  LiveListController(this.query);

  final LiveQuery query;

  @override
  int get pageSize => 20;

  @override
  Object? idOf(LiveSession row) => row.id;

  @override
  Future<(List<LiveSession>, String?)> fetchPage(String? cursor, int size) async {
    final rows = await ref
        .read(liveApiProvider)
        .liveList(
          state: query.state,
          module: switch (query.module) {
            null => null,
            final module => LiveListModule.fromJson(module.toJson()),
          },
          limit: size,
          offset: offsetOf(cursor),
        );
    return partOf(rows, cursor, size);
  }
}

final liveListProvider = AsyncNotifierProvider.autoDispose
    .family<LiveListController, Paged<LiveSession>, LiveQuery>(LiveListController.new);

/// Told of in advance and still to come, the soonest first.
class PlannedLivesController extends PagedController<PlannedLive> {
  PlannedLivesController(this.module);

  final ModuleEnum? module;

  @override
  int get pageSize => 20;

  @override
  Object? idOf(PlannedLive row) => row.id;

  @override
  Future<(List<PlannedLive>, String?)> fetchPage(String? cursor, int size) async {
    final rows = await ref
        .read(liveApiProvider)
        .livePlannedList(
          module: switch (module) {
            null => null,
            final module => LivePlannedListModule.fromJson(module.toJson()),
          },
          limit: size,
          offset: offsetOf(cursor),
        );
    return partOf(rows, cursor, size);
  }
}

final plannedLivesProvider = AsyncNotifierProvider.autoDispose
    .family<PlannedLivesController, Paged<PlannedLive>, ModuleEnum?>(PlannedLivesController.new);

/// My session that is still live, if any.
final myLiveSessionProvider = FutureProvider.autoDispose<LiveSession?>((ref) async {
  final mine = await ref
      .watch(liveApiProvider)
      .liveMineList(state: LiveMineListState.now, limit: 1);
  return mine.where((session) => session.isLive).firstOrNull;
});

final liveSessionProvider = FutureProvider.autoDispose.family<LiveSessionDetail, String>(
  (ref, id) => ref.watch(liveApiProvider).liveRetrieve(id: id),
);

/// What a maker does with their lives, and who looks at them. All but starting one, a sticker
/// and the video works without a connection too: [KeptCollection.errand].
class LiveActions {
  LiveActions(this._ref);

  final Ref _ref;

  LiveClient get _api => _ref.read(liveApiProvider);

  Future<T?> _do<T>(ErrandKind kind, String about, Future<T> Function() tell, {bool on = true}) =>
      _ref.read(keptProvider.notifier).errand(Errand(kind, on: on, about: about), tell);

  /// As far as it was looked at.
  LiveSessionDetail? _known(String id) =>
      _ref.read(liveSessionProvider(id).exists) ? _ref.read(liveSessionProvider(id)).value : null;

  Future<LiveSessionDetail> start(StartRequest request) async {
    // It may be about a draft that only this phone has.
    await _ref.read(keptProvider.notifier).told();
    final session = await _api.liveCreate(body: request);
    refresh(session.id, creationId: session.creationId);
    _ref.invalidate(plannedLivesProvider);
    return session;
  }

  /// Tell my followers when I go live. [request] has an id of its own, for what's done with it
  /// before the server knows it.
  Future<void> plan(PlannedLiveRequest request) async {
    await _do(ErrandKind.planned, request.name, () => _api.livePlannedCreate(body: request));
    _ref.invalidate(plannedLivesProvider);
  }

  Future<void> callOff(PlannedLive planned) async {
    await _do<void>(
      ErrandKind.planned,
      planned.name,
      () => _api.livePlannedDestroy(id: planned.id),
      on: false,
    );
    _ref.invalidate(plannedLivesProvider);
  }

  /// Hear when it starts, or not any more.
  Future<void> remind(PlannedLive planned, {required bool on}) async {
    await _do<void>(
      ErrandKind.remind,
      planned.name,
      () => on
          ? _api.livePlannedRemindCreate(id: planned.id)
          : _api.livePlannedRemindDestroy(id: planned.id),
      on: on,
    );
    _ref.invalidate(plannedLivesProvider);
  }

  Future<void> setStatus(String id, String status) =>
      change(id, PatchedChangeRequest(status: status));

  /// Its name, who sees it, and how it looks, while it goes on.
  Future<void> change(String id, PatchedChangeRequest changes) async {
    final known = _known(id);
    final session = await _do(
      ErrandKind.live,
      changes.name ?? known?.name ?? '',
      () => _api.livePartialUpdate(id: id, body: changes),
    );
    refresh(id, creationId: session?.creationId ?? known?.creationId);
  }

  /// Kept on this device until the server has it (`live_outbox.dart`).
  Future<void> addUpdate(String id, {String? note, XFile? photo}) =>
      _ref.read(liveOutboxProvider.notifier).add(id, note: note, photo: photo);

  /// What's still on this phone goes first: nothing can be added to one that's over. Where that
  /// can't be sent now, ending it waits behind it; and also once they don't want to wait for it
  /// any more ([later]).
  Future<LiveSessionDetail?> _end(
    String id,
    ErrandKind how,
    Future<LiveSessionDetail> Function() tell, {
    Future<void>? later,
  }) async {
    final (kept, known) = (_ref.read(keptProvider.notifier), _known(id));
    final keeps = await kept.keeps();
    int left() =>
        _ref.read(liveOutboxProvider).waiting.where((moment) => moment.sessionId == id).length;
    if (left() > 0 && !(keeps && _ref.read(keptProvider).offline)) {
      final sent = _ref.read(liveOutboxProvider.notifier).send();
      await (keeps && later != null ? Future.any([sent, later]) : sent);
    }
    if (left() case final count when count > 0 && !keeps) throw StillWaiting(count);
    if (left() == 0) await kept.told();
    final session = await kept.errand(
      Errand(how, about: known?.name ?? ''),
      tell,
      waits: left() > 0,
    );
    refresh(id, creationId: session?.creationId ?? known?.creationId);
    return session;
  }

  /// Have the short video of my finished session made; it's there already, or on its way.
  /// Fails with a 402 once this month's are used up.
  Future<LiveVideo> makeVideo(String id) => _api.liveVideoCreate(id: id);

  /// This month's videos, and how many it can be.
  Future<VideoAllowance> videoAllowance() => _api.liveVideosRetrieve();

  Future<LiveVideo> video(String id) => _api.liveVideoRetrieve(id: id);

  /// Over the stage of everyone watching; it comes back through the socket.
  Future<void> stick(String id, StickerEnumValue sticker) => _api.liveStickersCreate(
    id: id,
    body: LiveStickerRequest(sticker: StickerEnumKnown(sticker)),
  );

  Future<void> report(String id, ReportReasonEnum reason, String note) async {
    await _do<void>(
      ErrandKind.report,
      _known(id)?.name ?? '',
      () => _api.liveReportCreate(
        id: id,
        body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
      ),
    );
    _ref
      ..invalidate(liveListProvider)
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
  }

  /// Take a timeline photo or note back (an automatic photo that came out wrong).
  Future<void> removeUpdate(String id, String updateId) async {
    if (await _ref.read(liveOutboxProvider.notifier).takeBack(updateId)) return;
    await _do<void>(
      ErrandKind.moment,
      _known(id)?.name ?? '',
      () => _api.liveUpdatesDestroy(id: id, updateId: updateId),
    );
    refresh(id);
  }

  /// Take a video back: off this phone, and out of the session while that goes on. Published, how
  /// it looked stays there like a photo.
  Future<void> removeVideo(VideoTake video) async {
    await _ref.read(videosProvider.notifier).remove(video);
    final about = video.pieces.first.about;
    if (about.kind != SoundKind.live) return;
    final (outbox, session) = (_ref.read(liveOutboxProvider), _known(about.id));
    final told =
        [...outbox.waiting, ...outbox.refused].any((moment) => moment.id == video.id) ||
        (session?.timeline.any((entry) => entry.id == video.id) ?? false);
    if (told && (session?.isLive ?? false)) await removeUpdate(about.id, video.id);
  }

  /// Another picture out of one of its videos as the cover of what was made. The video is shown by
  /// it from now on too.
  Future<void> cover(String id, {required String moment, required Uint8List picture}) async {
    final (kept, known) = (_ref.read(keptProvider.notifier), _known(id));
    final uploader = _ref.read(photoUploaderProvider);
    final photo = await uploader.prepare(picture);
    final session = await kept.errand(
      Errand(ErrandKind.cover, about: known?.name ?? ''),
      () async => _api.liveCoverCreate(
        id: id,
        body: LiveCoverRequest(moment: moment, photo: await uploader.send(photo)),
      ),
      request: (method: 'POST', path: '/api/v1/live/$id/cover/', body: {'moment': moment}),
      photos: [photo],
    );
    refresh(id, creationId: session?.creationId ?? known?.creationId);
    _ref.invalidate(feedProvider);
  }

  /// Take back a material used in the session (its timeline entry id is the usage's);
  /// the stock goes back.
  Future<void> undoUsage(String id, String usageId) async {
    await _ref
        .read(collectionApiProvider)
        .collectionUsagesReverseCreate(id: usageId, body: const UsageReverseRequest());
    refresh(id);
  }

  /// Null: it's over here, and published once there's a connection. [visibility] when it's for
  /// others than who could watch.
  Future<LiveSessionDetail?> finish(
    String id, {
    VisibilityEnum? visibility,
    Future<void>? later,
  }) async {
    final session = await _end(
      id,
      ErrandKind.finish,
      () => _api.liveFinishCreate(
        id: id,
        body: visibility == null ? null : FinishRequest(visibility: visibility),
      ),
      later: later,
    );
    _ref
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
    return session;
  }

  /// Null: it's over here, and for who's watching once there's a connection.
  Future<LiveSessionDetail?> cancel(String id, {Future<void>? later}) =>
      _end(id, ErrandKind.cancel, () => _api.liveCancelCreate(id: id), later: later);

  /// Only what's on the stage: something was added to it.
  void refreshStage(String id) => _ref.invalidate(liveSessionProvider(id));

  void refresh(String id, {String? creationId}) {
    _ref
      ..invalidate(liveSessionProvider(id))
      ..invalidate(liveListProvider)
      ..invalidate(activityProvider)
      ..invalidate(myLiveSessionProvider)
      ..invalidate(itemsProvider)
      ..invalidate(itemCountProvider);
    if (creationId != null) {
      _ref
        ..invalidate(itemProvider(creationId))
        ..invalidate(feedItemProvider(creationId));
    }
    _ref.read(keptProvider.notifier).changed();
  }
}

final liveActionsProvider = Provider<LiveActions>(LiveActions.new);
