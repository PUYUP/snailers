part of 'canvas_page.dart';

/// Sets out a new page like one that was seen in the feed: [layout] is where there was
/// something on it, not what.
Future<void> useLayout(BuildContext context, Map<String, Object?> layout) async {
  final shelf = await openShelf(context);
  if (shelf == null || !context.mounted) return;
  final book = await chooseJournal(context, shelf);
  if (book == null || !context.mounted) return;
  final sight = await _askSight(context);
  if (sight == null || !context.mounted) return;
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
  final page = await _stored(context, () async {
    final last = book.pages.last;
    final free = !shelf.coming.contains(last) && (await shelf.read(last)).isEmpty;
    if (free) {
      shelf.beginsNow(last);
      await shelf.write(last, leaf);
    }
    final page = free ? last : await shelf.append(book, leaf);
    await shelf.letSee(page, sight.who, people: sight.people);
    await shelf.save();
    return page;
  });
  if (page == null || !context.mounted) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => JournalPagesPage(book.id, open: page)),
  );
}
