import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/api_providers.dart';
import '../../collection/application/collection_providers.dart';
import '../../feed/application/feed_providers.dart';

final liveApiProvider = Provider<LiveClient>((ref) => ref.watch(snailogApiProvider).live);

/// Which sessions Live lists: still going (now) or ended in the last day (recent),
/// of one hobby (or every hobby, for null).
typedef LiveQuery = ({LiveListState state, ModuleEnum? module});

final liveListProvider = FutureProvider.autoDispose.family<List<LiveSession>, LiveQuery>(
  (ref, query) => ref
      .watch(liveApiProvider)
      .liveList(
        state: query.state,
        module: switch (query.module) {
          null => null,
          final module => LiveListModule.fromJson(module.toJson()),
        },
      ),
);

/// My session that is still live, if any.
final myLiveSessionProvider = FutureProvider.autoDispose<LiveSession?>((ref) async {
  final mine = await ref.watch(liveApiProvider).liveMineList();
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
    final session = await _api.liveCreate(body: request);
    _refresh(session.id, creationId: session.creationId);
    return session;
  }

  Future<void> setStatus(String id, String status) async {
    await _api.livePartialUpdate(
      id: id,
      body: PatchedStatusRequest(status: status),
    );
    _refresh(id);
  }

  Future<void> addUpdate(String id, {String? note, XFile? photo}) async {
    await _api.liveUpdatesCreate(
      id: id,
      note: note,
      image: photo == null
          ? null
          : MultipartFile.fromBytes(await photo.readAsBytes(), filename: photo.name),
    );
    _refresh(id);
  }

  /// Take a timeline photo or note back (an automatic photo that came out wrong).
  Future<void> removeUpdate(String id, String updateId) async {
    await _api.liveUpdatesDestroy(id: id, updateId: updateId);
    _refresh(id);
  }

  /// Take back a material used in the session (its timeline entry id is the usage's);
  /// the stock goes back.
  Future<void> undoUsage(String id, String usageId) async {
    await _ref
        .read(collectionApiProvider)
        .collectionUsagesReverseCreate(id: usageId, body: const UsageReverseRequest());
    _refresh(id);
  }

  Future<LiveSessionDetail> finish(String id) async {
    final session = await _api.liveFinishCreate(id: id);
    _refresh(id, creationId: session.creationId);
    _ref
      ..invalidate(feedProvider)
      ..invalidate(activityProvider);
    return session;
  }

  Future<void> cancel(String id) async {
    final session = await _api.liveCancelCreate(id: id);
    _refresh(id, creationId: session.creationId);
  }

  void _refresh(String id, {String? creationId}) {
    _ref
      ..invalidate(liveSessionProvider(id))
      ..invalidate(liveListProvider)
      ..invalidate(activityProvider)
      ..invalidate(myLiveSessionProvider)
      ..invalidate(itemsProvider)
      ..invalidate(itemCountProvider);
    if (creationId != null) _ref.invalidate(itemProvider(creationId));
  }
}

final liveActionsProvider = Provider<LiveActions>(LiveActions.new);
