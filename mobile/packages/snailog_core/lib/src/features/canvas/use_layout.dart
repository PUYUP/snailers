part of 'canvas_page.dart';

/// Sets out a new page like one that was seen in the feed: [layout] is where there was
/// something on it, not what.
Future<void> useLayout(BuildContext context, WidgetRef ref, Map<String, Object?> layout) async {
  final pro = ref.read(hasEverythingProvider);
  final shelf = await Shelf.open();
  if (!context.mounted) return;
  if (!pro && shelf.pageCount + 1 > CanvasLimits.freePages) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => _ProSheet(
        title: tr('All 20 free pages are used'),
        text: tr('With PRO your journals have no end. The pages you have stay yours.'),
        onPro: () {
          Navigator.pop(sheet);
          unawaited(context.push(Routes.pro));
        },
      ),
    );
  }
  final book = shelf.books.length == 1
      ? shelf.books.single
      : await showModalBottomSheet<Book>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (context) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('In which journal?'), style: _heading(context)),
                const SizedBox(height: 14),
                for (final book in shelf.books)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _SightCard(
                      icon: Icons.menu_book_rounded,
                      title: book.name,
                      text: tr('Pages: {count}', {'count': book.pages.length}),
                      onTap: () => Navigator.pop(context, book),
                    ),
                  ),
              ],
            ),
          ),
        );
  if (book == null || !context.mounted) return;
  final everyone = await _askSight(context);
  if (everyone == null || !context.mounted) return;
  final frames = Layout(
    id: freshId(),
    name: '',
    size: Size((layout['width']! as num).toDouble(), (layout['height']! as num).toDouble()),
    things: Leaf.fromJson({'things': layout['things']}).things,
  ).on(book.size.page);
  // On the empty page at the end, if there is one.
  final leaf = Leaf(
    things: [
      for (final one in frames)
        one is Frame ? one.coloured(line: () => const Color(0xFF6B5443)) : one,
    ],
  );
  final last = book.pages.last;
  final String page;
  if ((await shelf.read(last)).isEmpty) {
    page = last;
    await shelf.write(page, leaf);
    await shelf.save();
  } else {
    page = await shelf.append(book, leaf);
  }
  await shelf.letSee(page, everyone: everyone);
  if (!context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => JournalPagesPage(book.id, open: page)),
  );
}
