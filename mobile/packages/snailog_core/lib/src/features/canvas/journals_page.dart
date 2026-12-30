part of 'canvas_page.dart';

/// The pages from outside a journal: they have the shelf, but no page that's open.
mixin _OnShelf<T extends ConsumerStatefulWidget> on ConsumerState<T>, _Makers<T> {
  CanvasEditor? _editor;

  @override
  CanvasEditor get _maker => _editor!;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  /// Why the shelf can't be opened, if it can't.
  Object? _wrong;

  Future<void> _open() async {
    final Shelf shelf;
    try {
      shelf = await Shelf.open();
    } on Object catch (error) {
      debugPrint('journal: can’t be opened: $error');
      if (mounted) setState(() => _wrong = error);
      return;
    }
    if (!mounted) return;
    setState(() => _editor = CanvasEditor(shelf, pro: ref.read(hasEverythingProvider)));
    shelf.arrived.addListener(_arrived);
    _opened();
  }

  /// Something came from another device.
  void _arrived() {
    if (mounted) setState(() {});
  }

  void _opened() {}

  /// A page of a journal; what's on this one is looked at again afterwards.
  Future<void> _toPage(String page) async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => CanvasPage(page: page)));
    if (mounted) setState(() {});
  }

  /// A new book, or another cover for [old].
  Future<Book?> _toCover([Book? old]) => Navigator.push<Book>(
    context,
    MaterialPageRoute(builder: (_) => _BookPage(_editor!, old: old)),
  );

  @override
  void dispose() {
    _editor?.shelf.arrived.removeListener(_arrived);
    _editor?.dispose();
    super.dispose();
  }

  Widget _whenOpen(Widget Function(CanvasEditor editor) build) {
    ref.listen(hasEverythingProvider, (_, pro) => _editor?.pro = pro);
    return switch ((_editor, _wrong)) {
      (final editor?, _) => build(editor),
      (_, final wrong?) => Center(
        child: CouldNotLoad(error: wrong, onRetry: _open),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// All journals on this phone, and what to do with something nice that was just found.
class JournalsPage extends ConsumerStatefulWidget {
  const JournalsPage({this.newPage = false, this.book, super.key});

  /// To a new page right away.
  final bool newPage;

  /// The journal it's for, by its id; else that's asked first, if there are more of them.
  final String? book;

  @override
  ConsumerState<JournalsPage> createState() => _JournalsPageState();
}

class _JournalsPageState extends ConsumerState<JournalsPage> with _Makers, _OnShelf {
  String _wanted = '';

  Future<void> _things(OwnKind kind, {bool make = false}) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => CollectionThingsPage(kind: kind, make: make),
    ),
  );

  @override
  void _opened() {
    if (widget.newPage) unawaited(_begin());
  }

  Future<void> _begin() async {
    final shelf = _editor!.shelf;
    final book =
        shelf.books.where((one) => one.id == widget.book).firstOrNull ??
        await chooseJournal(context, shelf);
    if (book != null && mounted) await _toBook(book, newPage: true);
  }

  Future<void> _toBook(Book book, {bool newPage = false}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => JournalPagesPage(book.id, newPage: newPage)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _newBook() async {
    final book = await _toCover();
    if (!mounted) return;
    // It can have been made and left with the back button.
    book == null ? setState(() {}) : await _toBook(book);
  }

  Future<void> _change(Book book) async {
    await _toCover(book);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Digital journal')),
      actions: [
        IconButton(
          tooltip: tr('Time to write'),
          onPressed: () => WritingReminderChoice.open(context),
          icon: const Icon(Icons.alarm_rounded),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: _whenOpen((editor) {
      final shelf = editor.shelf;
      final many = shelf.books.length >= _manyBooks;
      final books = many ? _named(shelf.books, _wanted) : shelf.books;
      // A new one isn't what's looked for.
      final searched = many && _wanted.isNotEmpty;
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _Found(onMake: _things)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('My journals'), style: _heading(context)),
                  Text(
                    tr('Hold a book to change its cover.'),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 6),
                  const JournalKeptLine(),
                  if (many) ...[
                    const SizedBox(height: 12),
                    SearchBox(
                      hint: tr('Search journals'),
                      onChanged: (wanted) => setState(() => _wanted = wanted),
                    ),
                    if (books.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 28),
                        child: Center(
                          child: Text(
                            tr('Nothing matches'),
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 210,
                mainAxisExtent: 252,
              ),
              itemCount: books.length + (searched ? 0 : 1),
              itemBuilder: (context, index) {
                if (index == books.length) {
                  return _Small(
                    label: tr('New book'),
                    onTap: _newBook,
                    child: const Expanded(child: Center(child: _Make(Icons.add_rounded))),
                  );
                }
                final book = books[index];
                return _Small(
                  key: ValueKey(book.id),
                  // Without a label on it, its name is nowhere else.
                  label: book.showsName
                      ? tr('Pages: {count}', {'count': book.pages.length})
                      : book.name,
                  onTap: () => _toBook(book),
                  onLongPress: () => _change(book),
                  child: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _Cover(editor, book, scale: 0.92),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }),
  );
}

/// Something nice was found: to the camera without opening a journal first.
class _Found extends StatelessWidget {
  const _Found({required this.onMake});

  final Future<void> Function(OwnKind kind, {bool make}) onMake;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Found something nice?'), style: _heading(context)),
            Text(
              tr('Take a photo now, decorate with it later.'),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) => Wrap(
                runSpacing: 4,
                children: [
                  for (final kind in OwnKind.values)
                    SizedBox(
                      width: (box.maxWidth / 3).floorToDouble(),
                      child: _Pick(
                        label: kind.one,
                        spoken: kind == OwnKind.washi
                            ? tr('Make your own washi')
                            : tr('Make from a photo'),
                        onTap: () => onMake(kind, make: true),
                        child: _Make(kind.icon),
                      ),
                    ),
                  SizedBox(
                    width: (box.maxWidth / 3).floorToDouble(),
                    child: _Pick(
                      label: tr('Collection'),
                      onTap: () => onMake(OwnKind.stickers),
                      child: Icon(
                        Icons.grid_view_rounded,
                        size: 32,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<bool> _sureToTear(BuildContext context, int number, {bool shown = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Tear out page {number}?', {'number': number})),
        content: Text(
          [
            tr('What\'s on it is gone for good.'),
            if (shown) tr('It leaves the feed as well.'),
          ].join(' '),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Tear out'))),
        ],
      ),
    ) ??
    false;

/// All pages of a journal: first an empty one to begin on, then those there are, the newest
/// at the end.
class JournalPagesPage extends ConsumerStatefulWidget {
  const JournalPagesPage(this.book, {this.open, this.newPage = false, super.key});

  /// Its id.
  final String book;

  /// The page to go to right away.
  final String? open;

  /// To a new one right away.
  final bool newPage;

  @override
  ConsumerState<JournalPagesPage> createState() => _JournalPagesPageState();
}

class _JournalPagesPageState extends ConsumerState<JournalPagesPage> with _Makers, _OnShelf {
  /// Which pages of a long book are seen, the newest first.
  int _group = 0;

  /// The last page, if nothing is on it: then it's the empty one at the start. One that's on
  /// its way from another phone only looks empty.
  String? _blank;
  bool _read = false;

  Book? get _book => _editor!.shelf.books.where((one) => one.id == widget.book).firstOrNull;

  @override
  void _opened() => unawaited(switch (widget.open) {
    final page? => _go(page),
    null => _begin(),
  });

  Future<void> _begin() async {
    await _look();
    if (widget.newPage && mounted) await _new();
  }

  Future<void> _look() async {
    final last = _book?.pages.last;
    if (last == null) return;
    final leaf = await _editor!.shelf.read(last);
    if (!mounted) return;
    setState(() {
      _blank = leaf.isEmpty && !_shelf.coming.contains(last) ? last : null;
      _read = true;
    });
    unawaited(_renew());
  }

  @override
  void _arrived() {
    if (!mounted) return;
    // Thrown away on another device.
    if (_book == null && (ModalRoute.of(context)?.isCurrent ?? false)) {
      return Navigator.pop(context);
    }
    unawaited(_look());
  }

  Future<void> _go(String page) async {
    await _toPage(page);
    // Its last page can have been torn out there.
    if (!mounted) return;
    if (_book == null) return Navigator.pop(context);
    await _look();
    if (!mounted) return;
    // The one that was open last: it can be another than the one it began with.
    final last = _shelf.page;
    final post = _shelf.posts[_shelf.hostOf(last) ?? last];
    if (post == null || !post.public || post.isShown) return;
    if (last != _blank && _book!.pages.contains(last)) await _say(last);
  }

  bool _busy = false;
  Future<void> _new() async {
    if (_busy || !_read) return;
    final editor = _editor!..pro = ref.read(hasEverythingProvider);
    final everyone = await _askSight(context);
    if (everyone == null || !mounted || _busy) return;
    _group = 0; // where the new one is
    if (_blank case final blank?) {
      await _sight(blank, everyone: everyone);
      if (mounted) await _go(blank);
      return;
    }
    _busy = true;
    final book = _book!;
    final page = await _stored(context, () async {
      // On the paper of the page before it.
      final before = await editor.shelf.read(book.pages.last);
      return editor.shelf.append(book, Leaf(paper: before.paper));
    });
    _busy = false;
    if (page == null || !mounted) return;
    if (everyone) await _sight(page, everyone: true);
    if (mounted) await _go(page);
  }

  Future<void> _change() async {
    await _toCover(_book);
    if (mounted) setState(() {});
  }

  Future<void> _tear(String page, int number) async {
    if (!await _sureToTear(context, number, shown: _shelf.postWith(page)?.isShown ?? false)) return;
    if (!mounted) return;
    await _done(() => _shelf.tear(page));
    if (!mounted) return;
    if (_book == null) return Navigator.pop(context);
    await _look();
  }

  /// What can be done with a page from here.
  Future<void> _options(String page, int number) async {
    final host = _shelf.hostOf(page) ?? page;
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _PageSheet(
        shelf: _shelf,
        page: page,
        number: number,
        size: _book!.size,
        onSee: () => unawaited(context.push(Routes.feedItem(_shelf.posts[host]!.creation!))),
        onSay: () => unawaited(_say(host)),
        onSight: (everyone) => unawaited(everyone ? _makePublic(page) : _makePrivate(page)),
        onTakeOut: () => unawaited(_takeOut(host, page)),
        onWatch: () => unawaited(
          _MakingPage.open(
            context,
            _shelf,
            page,
            _book!.size,
            title: tr('Page {number}', {'number': number}),
          ),
        ),
        onSound: () => unawaited(openSoundOf(context, page)),
        onUsed: () => unawaited(_usedOn(page, number)),
        onShare: () => unawaited(_share(page)),
        onTear: () => unawaited(_tear(page, number)),
      ),
    );
    if (mounted) chosen?.call();
  }

  Future<void> _usedOn(String page, int number) async {
    final use = await _shelf.useOf(page);
    if (!mounted) return;
    await _showUsed(context, _shelf, tr('Page {number}', {'number': number}), use.used);
  }

  /// Pages to keep or to send on, whoever sees them here: as they are, framed, or how one was
  /// made. Free, unlike the PDF of a book.
  Future<void> _share(String page) {
    final book = _book!;
    final shelf = _shelf;
    final words = shelf.postWith(page)?.words ?? '';
    final pages = [
      for (final (index, one) in book.pages.indexed)
        if (one == page || one != _blank) (one, index + 1),
    ];
    final sharp = <String, _SharpPage>{};
    return Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SharePage(
          name: words.isEmpty ? book.name : words,
          first: pages.indexWhere((one) => one.$1 == page),
          onVideo: (context, index) => unawaited(FilmPage.open(context, shelf, pages[index].$1)),
          aboutVideo: tr('The page is made again, from the first thing on it to the last.'),
          items: [
            for (final (one, number) in pages)
              ShareItem(
                label: tr('Page {number}', {'number': number}),
                aspectRatio: book.size.width / book.size.height,
                thumb: (_) => _PageThumb(shelf, one, book.size),
                picture: (_) => sharp[one] ??= _SharpPage(shelf, one, book.size),
                file: JournalPrint.fileName(book.name, 'jpg', page: number),
                whole: () => sharp[one]?.whole ?? true,
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _toPdf() => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => _PdfPage(_editor!, _book!, [..._book!.pages.where((page) => page != _blank)]),
    ),
  );

  /// The same, of all its pages.
  Future<void> _usedInBook() async {
    final book = _book!;
    final used = await _shelf.usedInBook(book);
    if (mounted) await _showUsed(context, _shelf, book.name, used);
  }

  Future<void> _takeOut(String host, String page) async {
    await _done(() => _shelf.post(host, _shelf.posts[host]!.without(page)));
    if (mounted) setState(() {});
    await _renew();
  }

  Future<void> _makePrivate(String page) async {
    final shown = _shelf.posts[page]?.isShown ?? false;
    await _sight(page, everyone: false);
    if (!shown || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('It leaves the feed. Its likes stay for when it’s back.'))),
    );
  }

  Shelf get _shelf => _editor!.shelf;

  Future<void> _sight(String page, {required bool everyone}) async {
    await _done(() => _shelf.letSee(page, everyone: everyone));
    if (mounted) setState(() {});
  }

  /// One that was in the feed before is back there as it was; else it's asked what to say.
  Future<void> _makePublic(String page) async {
    if (_shelf.posts[page]?.creation == null) return _say(page);
    await _sight(page, everyone: true);
    await _renew();
  }

  /// A few words and hashtags, and it's in the feed.
  Future<void> _say(String page) async {
    final book = _book;
    if (book == null) return;
    final before = _shelf.posts[page] ?? const Post();
    final used = {for (final post in _shelf.posts.values) ...post.tags};
    // The page each is shown with, asked once for all of them.
    final hosts = {
      for (final MapEntry(key: host, value: post) in _shelf.posts.entries)
        for (final other in post.more) other.page: host,
    };
    bool free(String other) =>
        other != page &&
        other != _blank &&
        !_shelf.coming.contains(other) &&
        switch (hosts[other]) {
          null => _shelf.posts[other]?.creation == null,
          final host => host == page,
        };
    final said = await showModalBottomSheet<_Said>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PostSheet(
        shelf: _shelf,
        page: page,
        size: book.size,
        known: [...used, ..._shelf.knownTags.where((tag) => !used.contains(tag))],
        others: [
          for (final (index, other) in book.pages.indexed)
            if (free(other)) (index + 1, other),
        ],
        // As it was chosen the last time.
        making: before.creation != null || before.making
            ? before.making
            : _shelf.posts.values.any((post) => post.making),
        unlisted: before.unlisted,
      ),
    );
    if (said == null || !mounted) return;
    final done = await _done(
      () => _shelf.showPage(
        page,
        words: said.words,
        tags: said.tags,
        more: said.more,
        making: said.making,
        unlisted: said.unlisted,
        now: said.now,
      ),
    );
    if (!mounted) return;
    setState(() {});
    if (!done || !said.now) return;
    if (before.creation == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('It’s on its way to the feed.'))));
    }
    await _renew();
  }

  /// What others see of the pages is the way they are now; it's done as well when they go to
  /// the server, but that takes a moment.
  Future<void> _renew() => _shelf.renewAll();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: AppBar(
      backgroundColor: _table(context),
      title: Text(_editor == null ? '' : _book?.name ?? ''),
      actions: [
        if (_editor != null && _book != null) ...[
          if (_read && _book!.pages.any((page) => page != _blank))
            IconButton(
              tooltip: tr('Download as PDF'),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: _toPdf,
            ),
          IconButton(
            tooltip: tr('What was used'),
            icon: const Icon(Icons.checklist_rounded),
            onPressed: _usedInBook,
          ),
          IconButton(
            tooltip: tr('Edit the book'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: _change,
          ),
        ],
        const SizedBox(width: 8),
      ],
    ),
    body: _whenOpen((editor) {
      final book = _book;
      if (book == null || !_read) return const Center(child: CircularProgressIndicator());
      final pages = [...book.pages.where((page) => page != _blank)];
      final size = book.size;
      // Which of them were recorded; also one with nothing on it.
      final recorded = {
        for (final piece in ref.watch(soundsProvider).value ?? const <SoundPiece>[])
          if (piece.about.kind == SoundKind.page) piece.about.id,
      };
      final heard = book.pages.where(recorded.contains).length;
      final group = _PageGroups.within(_group, pages.length);
      // How many are newer than those seen here; at the very front is the empty one.
      final newer = group * _PageGroups.each;
      final here = math.min(_PageGroups.each, pages.length - newer);
      final empty = group == 0 ? 1 : 0;
      final list = LayoutBuilder(
        builder: (context, box) {
          const label = 40.0;
          final across = math.max(2, (box.maxWidth / 210).floor());
          final wide = (box.maxWidth - 24) / across - 20;
          return CustomScrollView(
            // Others begin at their top.
            key: ValueKey(group),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 4),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(
                        pages.isEmpty
                            ? tr('Your first page is waiting.')
                            : tr('Tap the dots to choose who sees a page, or to tear it out.'),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      if (pages.fold(0, (sum, page) => sum + editor.shelf.secondsOn(page))
                          case final seconds when seconds > 0)
                        _TimeTaken(seconds),
                      if (heard > 0)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
                            foregroundColor: Theme.of(context).colorScheme.onSurface,
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.fromLTRB(10, 0, 16, 0),
                          ),
                          onPressed: () => unawaited(_soundsOf(context, book)),
                          icon: const Shell(size: 24),
                          label: Text('${tr('Sound recordings')} · $heard'),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 40),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: across,
                    mainAxisExtent: wide * size.height / size.width + label + 16,
                  ),
                  itemCount: here + empty,
                  // The newest first; its number is still its place in the book.
                  itemBuilder: (context, index) {
                    if (index < empty) {
                      return _PageTile(
                        label: tr('New page'),
                        onTap: _new,
                        child: const Center(child: _Make(Icons.add_rounded)),
                      );
                    }
                    final number = pages.length - newer - (index - empty);
                    final page = pages[number - 1];
                    return _PageTile(
                      key: ValueKey(page),
                      label: '$number',
                      spoken: tr('Page {number}', {'number': number}),
                      onTap: () => _go(page),
                      mark: _SightMark(editor.shelf.postWith(page)),
                      onLongPress: () => _options(page, number),
                      heard: recorded.contains(page),
                      child: _PageThumb(editor.shelf, page, size),
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
      if (pages.length <= _PageGroups.each) return list;
      return Column(
        children: [
          Expanded(child: list),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: _PageGroups(
                count: pages.length,
                group: group,
                newestFirst: true,
                onGroup: (group) => setState(() => _group = group),
              ),
            ),
          ),
        ],
      );
    }),
  );
}

class _PageTile extends StatelessWidget {
  const _PageTile({
    required this.label,
    required this.onTap,
    required this.child,
    this.spoken,
    this.onLongPress,
    this.mark,
    this.heard = false,
    super.key,
  });

  final String label;
  final String? spoken;
  final VoidCallback onTap;

  /// Also behind the dots.
  final VoidCallback? onLongPress;

  /// Who can see it.
  final Widget? mark;

  /// There's a recording with it.
  final bool heard;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: [spoken ?? label, if (heard) tr('With sound')].join(', '),
    onTap: onTap,
    onLongPress: onLongPress,
    // The name below it as well.
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: Column(
          children: [
            Expanded(
              child: Material(
                color: const Paper().color,
                elevation: 3,
                shadowColor: const Color(0x884A3420),
                borderRadius: BorderRadius.circular(6),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    if (heard)
                      const Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: EdgeInsets.all(6),
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: Color(0xF2FFFFFF),
                              shape: CircleBorder(),
                            ),
                            child: Padding(padding: EdgeInsets.all(4), child: Shell(size: 22)),
                          ),
                        ),
                      ),
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(onTap: onTap, onLongPress: onLongPress),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 40,
              child: Row(
                mainAxisAlignment: mark == null
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (mark case final mark?) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(alignment: Alignment.centerLeft, child: mark),
                    ),
                  ],
                  if (onLongPress case final more?)
                    IconButton(
                      tooltip: tr('What to do with this page'),
                      onPressed: more,
                      icon: const Icon(Icons.more_horiz_rounded, size: 22),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(width: 44, height: 40),
                      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A page as sharp as it's printed, drawn when it's needed.
class _SharpPage extends ImageProvider<_SharpPage> {
  _SharpPage(this.shelf, this.page, this.size);

  final Shelf shelf;
  final String page;
  final BookSize size;

  /// Nothing on it was missing: a sticker still on its way from the server.
  bool whole = true;

  @override
  Future<_SharpPage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_SharpPage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(() async {
        final (image, :whole) = await JournalPrint.picture(shelf, page, size);
        this.whole = whole;
        return ImageInfo(image: image);
      }());
}

/// A page in small, from its file.
class _PageThumb extends StatefulWidget {
  const _PageThumb(this.shelf, this.page, this.size);

  final Shelf shelf;
  final String page;
  final BookSize size;

  @override
  State<_PageThumb> createState() => _PageThumbState();
}

class _PageThumbState extends State<_PageThumb> {
  File? _file;

  /// Nothing on it: paper, or the cover that's under it. One made on another phone says that
  /// it's still on its way.
  Widget get _bare => widget.page.startsWith(Book.frontMark)
      ? const SizedBox()
      : ColoredBox(
          color: const Paper().color,
          child: widget.shelf.coming.contains(widget.page)
              ? Center(
                  child: Icon(
                    Icons.cloud_download_outlined,
                    size: 26,
                    color: AppTheme.ink.withValues(alpha: 0.4),
                  ),
                )
              : null,
        );

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void didUpdateWidget(_PageThumb old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page) _file = null;
    // It may have been changed in the meantime.
    unawaited(_read());
  }

  Future<void> _read() async {
    final page = widget.page;
    final file = await widget.shelf.thumbs.of(
      page,
      widget.size,
      wanted: () => mounted && page == widget.page,
    );
    if (mounted && page == widget.page && file?.path != _file?.path) setState(() => _file = file);
  }

  @override
  Widget build(BuildContext context) => switch (_file) {
    final file? => Image.file(
      file,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => _bare,
    ),
    null => _bare,
  };
}

/// All stickers, stamps, washi and paper there are, one's own first; and a new one made from a
/// photo without a journal being open.
class CollectionThingsPage extends ConsumerStatefulWidget {
  const CollectionThingsPage({this.kind, this.make = false, super.key});

  final OwnKind? kind;

  /// To the camera right away.
  final bool make;

  @override
  ConsumerState<CollectionThingsPage> createState() => _CollectionThingsPageState();
}

class _CollectionThingsPageState extends ConsumerState<CollectionThingsPage>
    with _Makers, _OnShelf {
  late OwnKind _kind = widget.kind ?? OwnKind.stickers;

  @override
  void _opened() {
    _editor!.stamp = '';
    if (!widget.make) return;
    unawaited(() async {
      // Nothing made after all: back to where it came from.
      if (!await _make() && mounted) await Navigator.maybePop(context);
    }());
  }

  Future<bool> _make() async {
    final made = switch (_kind) {
      OwnKind.stickers => (await _newSticker())?.id,
      OwnKind.postage => (await _newPostage())?.first.id,
      OwnKind.stamps => await _newStamp(),
      OwnKind.papers => await _newPaper(),
      OwnKind.washi => await _newWashi(),
    };
    if (made == null || !mounted) return false;
    _editor!.use(() {});
    setState(() {});
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('It’s in your collection.'))));
    return true;
  }

  Future<void> _change(Future<String?> Function() change) async {
    await change();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('My collection'))),
    body: _whenOpen(
      (editor) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            child: Row(
              spacing: 8,
              children: [
                for (final kind in OwnKind.values)
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: kind == _kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _make,
                icon: Icon(_kind == OwnKind.washi ? Icons.add_rounded : Icons.add_a_photo_outlined),
                label: Text(
                  _kind == OwnKind.washi ? tr('Make your own washi') : tr('Make from a photo'),
                ),
              ),
            ),
          ),
          Expanded(
            child: KeyedSubtree(
              key: ValueKey(_kind),
              child: switch (_kind) {
                OwnKind.stickers => _allStickers(
                  editor,
                  onSticker: (id) => _stickerSheet(context, editor, id),
                ),
                OwnKind.postage => _allPostage(
                  editor,
                  onStamp: (id) => _stickerSheet(context, editor, id),
                ),
                OwnKind.stamps => _allStamps(
                  editor,
                  onStamp: (id) => _stampSheet(context, editor, id),
                ),
                OwnKind.washi => _allRolls(
                  editor,
                  collection: true,
                  onRoll: (id) {
                    if (ownWashi[id] case final own?) {
                      unawaited(_change(() => _newWashi(own)));
                    } else {
                      unawaited(_rollSheet(context, editor, id));
                    }
                  },
                ),
                OwnKind.papers => _allPapers(
                  editor,
                  onPaper: (paper) => _change(() => _newPaper(paper)),
                ),
              },
            ),
          ),
        ],
      ),
    ),
  );
}

/// Paper made from photos, by hashtag.
Widget _allPapers(CanvasEditor editor, {required ValueChanged<PhotoPaper> onPaper}) =>
    ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        final papers = editor.shelf.papers;
        Widget face(PhotoPaper paper) => LeafThumb(
          leaf: Leaf(
            paper: Paper(ruling: Ruling.none, photo: paper.id),
          ),
          size: BookSize.a5,
          pictures: editor.small,
          news: editor.smalls,
        );
        final all = {for (final (index, paper) in papers.indexed) paper.id: (index, paper)};
        Widget pick(String id) {
          final (index, paper) = all[id]!;
          return _Small(
            label: tr('Photo {number}', {'number': index + 1}),
            onTap: () => onPaper(paper),
            onLongPress: () => _tagSheet(
              context,
              editor,
              _paperTag(paper.id),
              face: SizedBox(width: 52, height: 72, child: FittedBox(child: face(paper))),
            ),
            child: Expanded(child: FittedBox(child: face(paper))),
          );
        }

        return _AllSheet<String>(
          title: tr('Paper'),
          pick: pick,
          tip: papers.isEmpty ? null : tr('Hold one to give it a hashtag.'),
          width: 130,
          height: 186,
          kinds: _byTag(editor, all.keys, _paperTag),
          groups: [
            ('', [...all.keys]),
          ],
        );
      },
    );
