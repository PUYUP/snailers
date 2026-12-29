import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/paged.dart';
import '../feed/application/feed_providers.dart' show feedApiProvider;

/// Who I blocked, the last one first. [search]: only whose name or handle has this.
class BlockedController extends PagedController<Author> {
  BlockedController(this.search);

  final String search;

  @override
  int get pageSize => 40;

  @override
  Object? idOf(Author row) => row.handle;

  @override
  Future<(List<Author>, String?)> fetchPage(String? cursor, int size) async {
    final rows = await ref
        .read(feedApiProvider)
        .feedAuthorsBlockedList(
          q: search.isEmpty ? null : search,
          limit: size,
          offset: offsetOf(cursor),
        );
    return partOf(rows, cursor, size);
  }
}

final blockedProvider = AsyncNotifierProvider.autoDispose
    .family<BlockedController, Paged<Author>, String>(BlockedController.new);

class SentReportsController extends PagedController<SentReport> {
  @override
  int get pageSize => 20;

  @override
  Future<(List<SentReport>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref.read(feedApiProvider).feedReportsList(cursor: cursor, pageSize: size);
    return (page.results, page.next);
  }
}

/// What I reported, and what came of it.
final sentReportsProvider =
    AsyncNotifierProvider.autoDispose<SentReportsController, Paged<SentReport>>(
      SentReportsController.new,
    );
