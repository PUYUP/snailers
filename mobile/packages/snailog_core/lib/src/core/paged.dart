import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A list read page by page.
class Paged<T> {
  const Paged(this.items, {this.nextCursor, this.loadingMore = false, this.failed = false});

  final List<T> items;
  final String? nextCursor;
  final bool loadingMore;

  /// The next page didn't come. What was there stays; the end of the list offers to try again.
  final bool failed;

  bool get hasMore => nextCursor != null;

  /// More to come, without anybody having to ask for it.
  bool get goesOn => hasMore && !failed && !loadingMore;
}

abstract class PagedController<T> extends AsyncNotifier<Paged<T>> {
  /// How many at a time.
  int get pageSize;

  /// The most the server gives at once.
  static const _most = 100;

  /// How far a long list is read again after a change.
  static const _farAgain = 400;

  /// [size] rows starting at [cursor], and where the next ones start: the `next` URL of a
  /// page, or what [partOf] makes of a plain list.
  Future<(List<T>, String?)> fetchPage(String? cursor, int size);

  /// What tells a row from the others. For lists read with an offset: when something new came
  /// on top, the next page begins with rows that are there already.
  Object? idOf(T row) => null;

  /// The first page. Read anew after a change, as far as the list had come: somebody who was
  /// at the two hundredth isn't thrown back to the top.
  @override
  Future<Paged<T>> build() async {
    final had = math.min(state.value?.items.length ?? 0, _farAgain);
    final rows = <T>[];
    String? cursor;
    do {
      final size = (had - rows.length).clamp(pageSize, _most);
      final (more, next) = await fetchPage(cursor, size);
      rows.addAll(more);
      cursor = _cursorOf(next);
    } while (cursor != null && rows.length < had);
    return Paged(rows, nextCursor: cursor);
  }

  /// The first page again, for who pulls the list down. When it doesn't come, that's said
  /// (this throws) and what was there stays.
  Future<void> startOver() async {
    final (rows, next) = await fetchPage(null, pageSize);
    if (ref.mounted) state = AsyncData(Paged(rows, nextCursor: _cursorOf(next)));
  }

  /// Appends the next page. Never fails: see [Paged.failed].
  Future<void> loadMore() async {
    if (!ref.mounted) return;
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore || state.isLoading) return;
    final asking = Paged(current.items, nextCursor: current.nextCursor, loadingMore: true);
    state = AsyncData(asking);
    Paged<T> after;
    try {
      final (rows, next) = await fetchPage(current.nextCursor, pageSize);
      after = Paged(_joined(current.items, rows), nextCursor: _cursorOf(next));
    } on Object {
      after = Paged(current.items, nextCursor: current.nextCursor, failed: true);
    }
    // The list may have been read anew meanwhile: these rows belong to the one before.
    if (ref.mounted && identical(state.value, asking)) state = AsyncData(after);
  }

  List<T> _joined(List<T> before, List<T> more) {
    final known = {for (final row in before) ?idOf(row)};
    return [
      ...before,
      if (known.isEmpty) ...more else ...more.where((row) => !known.contains(idOf(row))),
    ];
  }

  /// Every page there is. False when one of them didn't come.
  Future<bool> loadAll() async {
    while (ref.mounted) {
      final current = state.value;
      if (current == null || current.loadingMore || state.isLoading) {
        if (current == null && state.hasError) return false;
        // Somebody else is asking.
        await Future<void>.delayed(const Duration(milliseconds: 60));
        continue;
      }
      if (!current.hasMore) return true;
      await loadMore();
      if (ref.mounted && (state.value?.failed ?? true)) return false;
    }
    return false;
  }
}

String? _cursorOf(String? next) =>
    next == null ? null : Uri.tryParse(next)?.queryParameters['cursor'] ?? next;

/// A part of a list that comes as plain rows, with a limit and an offset: where the next one
/// starts, if this one was full.
(List<T>, String?) partOf<T>(List<T> rows, String? cursor, int size) =>
    (rows, rows.length < size ? null : '${offsetOf(cursor) + rows.length}');

int offsetOf(String? cursor) => cursor == null ? 0 : int.parse(cursor);
