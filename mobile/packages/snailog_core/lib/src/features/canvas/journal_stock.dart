import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'colour_sheet.dart' show ownColours;
import 'journal_sync.dart';
import 'own_kind.dart';
import 'recall.dart' show OnPaper;
import 'shelf.dart';

/// What the digital journals on a phone are made up of.
enum JournalPart {
  books,
  pages,
  stickers,
  postage,
  stamps,
  papers,
  washi,
  layouts,
  colours;

  (IconData, String) get look => switch (this) {
    books => (Icons.menu_book_outlined, tr('Books')),
    pages => (Icons.description_outlined, tr('Pages')),
    stickers => _own(OwnKind.stickers),
    postage => _own(OwnKind.postage),
    stamps => _own(OwnKind.stamps),
    papers => _own(OwnKind.papers),
    washi => _own(OwnKind.washi),
    layouts => (Icons.dashboard_outlined, tr('Layouts of your own')),
    colours => (Icons.palette_outlined, tr('Your colours')),
  };

  static (IconData, String) _own(OwnKind kind) => (kind.icon, kind.label);
}

/// How much there is of the digital journals on this phone, and what of it only this phone has
/// so far.
@immutable
class JournalStock {
  const JournalStock({this.here = const {}, this.waiting = const {}, this.isSaved = true});

  /// [unsent]: `JournalKeeper.unsent`.
  factory JournalStock.of(Shelf shelf, Set<String> unsent) {
    final books = [
      for (final book in shelf.books)
        if (!shelf.isUntouched(book)) book,
    ];
    final postage = shelf.stickers.where((one) => one.isPostage).length;
    final waiting = <JournalPart, Set<String>>{};
    for (final name in unsent) {
      if (_partOf(shelf, name) case (final part, final id)?) (waiting[part] ??= {}).add(id);
    }
    return JournalStock(
      here: {
        JournalPart.books: books.length,
        JournalPart.pages: books.fold(0, (sum, book) => sum + book.pages.length),
        JournalPart.stickers: shelf.stickers.length - postage,
        JournalPart.postage: postage,
        JournalPart.stamps: shelf.stamps.length,
        JournalPart.papers: shelf.papers.length,
        JournalPart.washi: shelf.washi.length,
        JournalPart.layouts: shelf.layouts.length,
        JournalPart.colours: ownColours.value.length,
      },
      waiting: {for (final MapEntry(:key, :value) in waiting.entries) key: value.length},
      isSaved: unsent.isEmpty,
    );
  }

  final Map<JournalPart, int> here, waiting;

  /// The server has all of it, as far as this phone knows.
  final bool isSaved;

  int get left {
    final all = waiting.values.fold(0, (sum, count) => sum + count);
    // How much washi is left on a roll, say: nothing to count, but something.
    return all == 0 && !isSaved ? 1 : all;
  }

  bool get isNothing => isSaved && here.values.every((count) => count == 0);

  /// What `kind id` is a part of. Who sees a page and what's said about it goes with the page,
  /// what's stuck on a cover with the book, and the hashtags of something with that.
  static (JournalPart, String)? _partOf(Shelf shelf, String name) {
    final space = name.indexOf(' ');
    final id = name.substring(space + 1);
    return switch (name.substring(0, space)) {
      'book' when id.startsWith(Book.pageMark) => (
        JournalPart.pages,
        id.substring(Book.pageMark.length),
      ),
      'book' => (JournalPart.books, id),
      'page' when id.startsWith(Book.frontMark) => (
        JournalPart.books,
        id.substring(Book.frontMark.length),
      ),
      'page' when id.startsWith(patternMark) => (
        JournalPart.books,
        id.substring(patternMark.length),
      ),
      // What a journal on paper is called, for when it comes back.
      'label' when OnPaper.item(id) != null => null,
      'page' || 'post' || 'label' => (JournalPart.pages, id),
      'planner' => (JournalPart.books, id),
      'entry' => switch (shelf.plans.entries[id]) {
        final one? => (JournalPart.pages, shelf.pageOf(one.planner, one.day)),
        null => null,
      },
      'sticker' => (id.startsWith('post_') ? JournalPart.postage : JournalPart.stickers, id),
      'stamp' => (JournalPart.stamps, id),
      'paper' => (JournalPart.papers, id),
      'washi' => (JournalPart.washi, id),
      'layout' => (JournalPart.layouts, id),
      'palette' => (JournalPart.colours, id),
      'tags' when shelf.stickers.any((one) => one.id == id) => _partOf(shelf, 'sticker $id'),
      'tags' when shelf.stamps.contains(id) => (JournalPart.stamps, id),
      'tags' when shelf.washi.any((one) => one.id == id) => (JournalPart.washi, id),
      _ => null,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is JournalStock &&
      other.isSaved == isSaved &&
      mapEquals(other.here, here) &&
      mapEquals(other.waiting, waiting);

  @override
  int get hashCode =>
      Object.hash(isSaved, Object.hashAll(here.values), Object.hashAllUnordered(waiting.values));
}

/// Null until it was counted ([JournalSync.count]), or without digital journals.
class JournalStocktaking extends Notifier<JournalStock?> {
  @override
  JournalStock? build() => null;

  void tell(JournalStock? stock) => state = stock;
}

final journalStockProvider = NotifierProvider<JournalStocktaking, JournalStock?>(
  JournalStocktaking.new,
);

/// Whether everything is safe with the account.
class JournalKeptLine extends ConsumerWidget {
  const JournalKeptLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var kept = ref.watch(journalSyncProvider);
    // Without a connection, but it was all sent before.
    if (kept == JournalKept.waiting && (ref.watch(journalStockProvider)?.isSaved ?? false)) {
      kept = JournalKept.saved;
    }
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Icon(
            switch (kept) {
              JournalKept.saving => Icons.cloud_upload_outlined,
              JournalKept.saved => Icons.cloud_done_outlined,
              JournalKept.waiting => Icons.cloud_off_outlined,
            },
            size: 20,
            color: kept == JournalKept.waiting ? scheme.onSurfaceVariant : scheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(switch (kept) {
              JournalKept.saving => tr('Saving to your account…'),
              JournalKept.saved => tr('Everything is saved to your account.'),
              JournalKept.waiting => tr(
                'Saved on this phone. It goes to your account as soon as it can.',
              ),
            }),
          ),
        ],
      ),
    );
  }
}
