import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../collection/application/collection_providers.dart' show Paged, PagedController;
import '../feed/application/feed_providers.dart' show feedApiProvider;

/// Who I blocked, the last one first.
final blockedProvider = FutureProvider.autoDispose<List<Author>>(
  (ref) => ref.watch(feedApiProvider).feedAuthorsBlockedList(),
);

class SentReportsController extends PagedController<SentReport> {
  @override
  Future<(List<SentReport>, String?)> fetchPage(String? cursor) async {
    final page = await ref.read(feedApiProvider).feedReportsList(cursor: cursor, pageSize: 20);
    return (page.results, page.next);
  }
}

/// What I reported, and what came of it.
final sentReportsProvider =
    AsyncNotifierProvider.autoDispose<SentReportsController, Paged<SentReport>>(
      SentReportsController.new,
    );
