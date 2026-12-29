import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../collection/application/collection_providers.dart';
import '../../feed/application/feed_providers.dart';
import '../../kept/kept_collection.dart';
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

class LiveActions {
  LiveActions(this._ref);

  final Ref _ref;

  LiveClient get _api => _ref.read(liveApiProvider);

  Future<LiveSessionDetail> start(StartRequest request) async {
    // It may be about a draft that only this phone has.
    await _ref.read(keptProvider.notifier).told();
    final session = await _api.liveCreate(body: request);
    refresh(session.id, creationId: session.creationId);
    _ref.invalidate(plannedLivesProvider);
    return session;
  }

  /// Tell my followers when I go live.
  Future<void> plan(PlannedLiveRequest request) async {
    await _api.livePlannedCreate(body: request);
    _ref.invalidate(plannedLivesProvider);
  }

  Future<void> callOff(String plannedId) async {
    await _api.livePlannedDestroy(id: plannedId);
    _ref.invalidate(plannedLivesProvider);
  }

  /// Hear when it starts, or not any more.
  Future<void> remind(PlannedLive planned, {required bool on}) async {
    if (on) {
      await _api.livePlannedRemindCreate(id: planned.id);
    } else {
      await _api.livePlannedRemindDestroy(id: planned.id);
    }
    _ref.invalidate(plannedLivesProvider);
  }

  Future<void> setStatus(String id, String status) =>
      change(id, PatchedChangeRequest(status: status));

  /// Its name, who sees it, and how it looks, while it goes on.
  Future<void> change(String id, PatchedChangeRequest changes) async {
    final session = await _api.livePartialUpdate(id: id, body: changes);
    refresh(id, creationId: session.creationId);
  }

  /// Kept on this device until the server has it (`live_outbox.dart`).
  Future<void> addUpdate(String id, {String? note, XFile? photo}) =>
      _ref.read(liveOutboxProvider.notifier).add(id, note: note, photo: photo);

  /// Ending a session would leave behind what hasn't been sent.
  Future<void> _allSent(String id) async {
    int left() =>
        _ref.read(liveOutboxProvider).waiting.where((moment) => moment.sessionId == id).length;
    if (left() > 0) {
      await _ref.read(liveOutboxProvider.notifier).send();
      if (left() case final count when count > 0) throw StillWaiting(count);
    }
    await _ref.read(keptProvider.notifier).told();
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
    await _api.liveReportCreate(
      id: id,
      body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
    );
    _ref
      ..invalidate(liveListProvider)
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
  }

  /// Take a timeline photo or note back (an automatic photo that came out wrong).
  Future<void> removeUpdate(String id, String updateId) async {
    await _api.liveUpdatesDestroy(id: id, updateId: updateId);
    refresh(id);
  }

  /// Take back a material used in the session (its timeline entry id is the usage's);
  /// the stock goes back.
  Future<void> undoUsage(String id, String usageId) async {
    await _ref
        .read(collectionApiProvider)
        .collectionUsagesReverseCreate(id: usageId, body: const UsageReverseRequest());
    refresh(id);
  }

  Future<LiveSessionDetail> finish(String id) async {
    await _allSent(id);
    final session = await _api.liveFinishCreate(id: id);
    refresh(id, creationId: session.creationId);
    _ref
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
    return session;
  }

  Future<void> cancel(String id) async {
    await _allSent(id);
    final session = await _api.liveCancelCreate(id: id);
    refresh(id, creationId: session.creationId);
  }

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
    if (creationId != null) _ref.invalidate(itemProvider(creationId));
    _ref.read(keptProvider.notifier).changed();
  }
}

final liveActionsProvider = Provider<LiveActions>(LiveActions.new);
