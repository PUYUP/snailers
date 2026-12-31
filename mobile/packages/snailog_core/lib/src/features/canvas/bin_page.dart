part of 'canvas_page.dart';

enum _Binned { all, pages, journals }

/// What was thrown away, for as long as it's kept: to put back, or to be rid of for good.
class _BinPage extends ConsumerStatefulWidget {
  const _BinPage();

  static Future<void> open(BuildContext context) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const _BinPage()));

  @override
  ConsumerState<_BinPage> createState() => _BinPageState();
}

class _BinPageState extends ConsumerState<_BinPage> with _Makers, _OnShelf {
  _Binned _kind = _Binned.all;
  String _wanted = '';

  /// The ids of those that are chosen, to do something with at once.
  final Set<String> _chosen = {};

  Shelf get _shelf => _editor!.shelf;

  /// What a page or journal goes by here.
  String _nameOf(Book book) {
    if (!book.isOnePage) return book.name;
    final page = book.pages.single;
    final name = _shelf.nameOf(page);
    if (name.isNotEmpty) return name;
    // One that got lost had no place; its day says more then.
    if (book.thrown!.from == null) {
      if (pageDay(context, _shelf, page) case final day?) return day;
    }
    return tr('Page {number}', {'number': book.thrown!.place + 1});
  }

  /// The journal a page was in: as it's called now, else as it was.
  String _fromOf(Book book) {
    final from = book.thrown!.from;
    final name = [
      ..._shelf.books,
      ..._shelf.bin,
    ].where((one) => one.id == from).map((one) => one.name).firstOrNull;
    return name ?? book.name;
  }

  bool _has(Book book, String wanted) =>
      plain(_nameOf(book)).contains(wanted) || plain(_fromOf(book)).contains(wanted);

  String _left(Book book) => switch (_shelf.daysLeft(book)) {
    0 => tr('Last day'),
    final days => tr('Days left: {count}', {'count': days}),
  };

  // ------------------------------------------------------------------------ doing it ----

  /// Pages whose journal is gone go to one that's chosen, all of them to the same.
  Future<void> _putBack(List<Book> all) async {
    final tell = voiceOf(context);
    // Journals first: a page can be of one of those. Then the first page first, so each finds
    // its place again.
    final order = [...all];
    order.sort((a, b) {
      if (a.isOnePage != b.isOnePage) return a.isOnePage ? 1 : -1;
      return a.thrown!.place.compareTo(b.thrown!.place);
    });
    Book? into;
    final back = <String>{};
    for (final one in order) {
      final name = one.isOnePage ? null : one.name;
      final from = one.thrown!.from;
      final lost = one.isOnePage && _shelf.bookById(from) == null;
      if (lost && into == null) {
        into = await _another();
        if (!mounted) return;
        if (into == null) break;
      }
      final done = await _done(() => _shelf.putBack(one, into: lost ? into : null));
      if (!mounted) return;
      if (!done) break;
      back.add(name ?? (lost ? into!.name : _shelf.bookById(from)?.name ?? ''));
    }
    // Those that are gone from here aren't chosen any more.
    setState(() {});
    if (back.isEmpty) return;
    tell(
      back.length == 1
          ? tr('Back in “{name}”.', {'name': back.single})
          : tr('Everything is back in its place.'),
    );
  }

  /// Which journal, when the one it was in isn't there any more.
  Future<Book?> _another() async {
    if (_shelf.journals.length > 1) say(context, tr('Its journal is gone. Choose another one.'));
    return chooseJournal(context, _shelf);
  }

  Future<void> _burn(List<Book> all, {bool everything = false}) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(everything ? tr('Empty the bin?') : tr('Delete it forever?')),
        content: Text(
          [
            if (all.length > 1) tr('Things in it: {count}.', {'count': all.length}),
            if (all.any(_shelf.isPlanner))
              tr('What’s planned, its habits and its moods go with it.'),
            tr('It can’t be brought back.'),
          ].join(' '),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete forever')),
          ),
        ],
      ),
    );
    if (!(sure ?? false) || !mounted) return;
    await _done(() => _shelf.burn(all));
    if (mounted) setState(() {});
  }

  Future<void> _look(Book book) async {
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => _BinnedSheet(
        _editor!,
        book,
        name: _nameOf(book),
        from: book.isOnePage ? _fromOf(book) : null,
        left: _left(book),
        onBack: () => unawaited(_putBack([book])),
        onBurn: () => unawaited(_burn([book])),
      ),
    );
    if (mounted) chosen?.call();
  }

  void _flip(Book book) => setState(() {
    if (!_chosen.remove(book.id)) _chosen.add(book.id);
  });

  @override
  Widget build(BuildContext context) {
    final all = _editor == null ? const <Book>[] : _shelf.inBin;
    _chosen.retainAll({for (final one in all) one.id});
    final choosing = _chosen.isNotEmpty;
    return PopScope(
      canPop: !choosing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(_chosen.clear);
      },
      child: Scaffold(
        backgroundColor: _table(context),
        appBar: choosing
            ? _chosenBar(
                context,
                _chosen.length,
                onNone: () => setState(_chosen.clear),
                onAll: _chosen.length == all.length
                    ? null
                    : () => setState(() => _chosen.addAll([for (final one in all) one.id])),
              )
            : AppBar(
                backgroundColor: _table(context),
                title: Text(tr('The bin')),
                actions: [
                  if (all.isNotEmpty)
                    IconButton(
                      tooltip: tr('Empty the bin'),
                      onPressed: () => _burn(all, everything: true),
                      icon: const Icon(Icons.delete_sweep_outlined),
                    ),
                  const SizedBox(width: 8),
                ],
              ),
        body: _whenOpen((editor) => _body(context, all)),
        bottomNavigationBar: !choosing
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: _Doings(ground: Theme.of(context).colorScheme.surfaceContainerLow, [
                    (Icons.restore_rounded, tr('Put back'), () => _putBack(_picked(all))),
                    (
                      Icons.delete_forever_outlined,
                      tr('Delete forever'),
                      () => _burn(_picked(all)),
                    ),
                  ]),
                ),
              ),
      ),
    );
  }

  List<Book> _picked(List<Book> all) => [
    for (final one in all)
      if (_chosen.contains(one.id)) one,
  ];

  Widget _body(BuildContext context, List<Book> all) {
    final theme = Theme.of(context);
    if (all.isEmpty) {
      return Center(
        child: QuietMessage(
          title: tr('Nothing in the bin'),
          body: tr('A page or journal you throw away stays here for {days} days.', {
            'days': Moving.keeps.inDays,
          }),
        ),
      );
    }
    final journals = all.where((one) => !one.isOnePage).length;
    final both = journals > 0 && journals < all.length;
    final kind = both ? _kind : _Binned.all;
    final many = all.length >= _manyBooks;
    final wanted = many ? plain(_wanted) : '';
    final seen = [
      for (final one in all)
        if ((kind == _Binned.all || one.isOnePage == (kind == _Binned.pages)) &&
            (wanted.isEmpty || _has(one, wanted)))
          one,
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(
                  tr('Everything here is kept for {days} days. Tap one to put it back.', {
                    'days': Moving.keeps.inDays,
                  }),
                  style: theme.textTheme.bodyLarge,
                ),
                if (many)
                  SearchBox(
                    hint: tr('Search the bin'),
                    onChanged: (wanted) => setState(() => _wanted = wanted),
                  ),
                if (both)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (one, label, count) in [
                        (_Binned.all, tr('All'), all.length),
                        (_Binned.pages, tr('Pages'), all.length - journals),
                        (_Binned.journals, tr('Journals'), journals),
                      ])
                        _Pill(
                          label: '$label · $count',
                          on: kind == one,
                          onTap: () => setState(() => _kind = one),
                        ),
                    ],
                  ),
                if (seen.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: Center(
                      child: Text(tr('Nothing matches'), style: theme.textTheme.bodyLarge),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 40),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 210,
              mainAxisExtent: 210 + _PageTile.labelIn(context, detail: true),
            ),
            itemCount: seen.length,
            itemBuilder: (context, index) {
              final one = seen[index];
              void tap() => _chosen.isEmpty ? unawaited(_look(one)) : _flip(one);
              return _PageTile(
                key: ValueKey(one.id),
                label: _nameOf(one),
                detail: [
                  _left(one),
                  if (one.isOnePage && _fromOf(one).isNotEmpty) _fromOf(one),
                ].join(' · '),
                bare: true,
                chosen: _chosen.isEmpty ? null : _chosen.contains(one.id),
                onTap: tap,
                onHold: () => _flip(one),
                child: Center(child: _BinnedThumb(_editor!, one, high: 186)),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A page, or a journal from the front, as large as fits in [high].
class _BinnedThumb extends StatelessWidget {
  const _BinnedThumb(this.editor, this.book, {required this.high});

  final CanvasEditor editor;
  final Book book;
  final double high;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: book.isOnePage
        ? SizedBox(
            height: high,
            width: high * book.size.width / book.size.height,
            child: _Sheet(child: _PageThumb(editor.shelf, book.pages.single, book.size)),
          )
        : _Cover(editor, book, scale: high / book.size.height),
  );
}

/// One of the bin, seen closer. Each choice closes it first.
class _BinnedSheet extends StatelessWidget {
  const _BinnedSheet(
    this.editor,
    this.book, {
    required this.name,
    required this.left,
    required this.onBack,
    required this.onBurn,
    this.from,
  });

  final CanvasEditor editor;
  final Book book;
  final String name;

  /// The journal a page is from.
  final String? from;
  final String left;
  final VoidCallback onBack;
  final VoidCallback onBurn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shelf = editor.shelf;
    final wasShown = book.pages.any((page) => shelf.posts[page]?.creation != null);
    final high = math.min(MediaQuery.sizeOf(context).height * 0.42, 420.0);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppTheme.handwritten(fontSize: 32, color: theme.colorScheme.onSurface),
          ),
          Text(
            [
              if (from case final from? when from.isNotEmpty && from != name) from,
              if (!book.isOnePage) tr('Pages: {count}', {'count': book.pages.length}),
              left,
            ].join(' · '),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 14),
          if (book.isOnePage)
            Center(child: _BinnedThumb(editor, book, high: high))
          else
            // Its cover, and what's in it: as many as someone goes past.
            SizedBox(
              height: 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: book.pages.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, index) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: index == 0
                      ? _Cover(editor, book, scale: 198 / book.size.height)
                      : SizedBox(
                          width: 198 * book.size.width / book.size.height,
                          child: _Sheet(child: _PageThumb(shelf, book.pages[index - 1], book.size)),
                        ),
                ),
              ),
            ),
          if (wasShown) ...[
            const SizedBox(height: 14),
            Text(
              tr('It comes back as private. You can show it in the feed again after that.'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, onBack),
            icon: const Icon(Icons.restore_rounded),
            label: Text(tr('Put back')),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => Navigator.pop(context, onBurn),
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            icon: const Icon(Icons.delete_forever_outlined, size: 20),
            label: Text(tr('Delete forever')),
          ),
        ],
      ),
    );
  }
}

/// While things are chosen: how many, all of them, or none after all. [marked]: all that are
/// chosen have a tab already.
AppBar _chosenBar(
  BuildContext context,
  int count, {
  required VoidCallback onNone,
  required VoidCallback? onAll,
  VoidCallback? onMark,
  bool marked = false,
}) => AppBar(
  backgroundColor: _table(context),
  leading: IconButton(
    tooltip: tr('Cancel'),
    onPressed: onNone,
    icon: const Icon(Icons.close_rounded),
  ),
  title: Text(tr('Chosen: {count}', {'count': count})),
  actions: [
    if (onMark != null)
      IconButton(
        tooltip: marked ? tr('Edit tab') : tr('Mark'),
        onPressed: count == 0 ? null : onMark,
        icon: Icon(marked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
      ),
    IconButton(
      tooltip: tr('Choose all'),
      onPressed: onAll,
      icon: const Icon(Icons.select_all_rounded),
    ),
    const SizedBox(width: 8),
  ],
);
