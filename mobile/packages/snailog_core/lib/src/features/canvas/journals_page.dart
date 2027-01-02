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

  /// A page of a journal, or one on paper; what's on this one is looked at again afterwards.
  Future<void> _toPage(String page) async {
    await switch (OnPaper.item(page)) {
      final item? => context.push<void>(Routes.item(item)),
      null => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => CanvasPage(page: page)),
      ),
    };
    if (mounted) setState(() {});
  }

  /// Where [page] is used: a day of a planner is filled in, any other page decorated.
  Future<void> _toPlace(String page) async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => _placeOf(page)));
    if (mounted) setState(() {});
  }

  /// A new book, or another cover for [old].
  Future<Book?> _toCover([Book? old]) => Navigator.push<Book>(
    context,
    MaterialPageRoute(builder: (_) => _BookPage(_editor!, old: old)),
  );

  /// The days [page] comes back on; of several, which one it's about first.
  Future<void> _recallsOf(String page) async {
    final all = _toCome(_editor!.shelf, page);
    if (all.isEmpty) return _askRecall(page);
    await _sheet(
      (context) => _RecallsHere(
        all,
        onOne: (one) {
          Navigator.pop(context);
          unawaited(_askRecall(page, now: one));
        },
        onNew: () {
          Navigator.pop(context);
          unawaited(_askRecall(page));
        },
      ),
    );
  }

  /// When [page] comes back; or [now] otherwise, or once more when it's [again].
  Future<void> _askRecall(String page, {Recall? now, bool again = false}) async {
    final asked = await _askWhen(context, _editor!.shelf, page, now: now, again: again);
    if (asked == null || !mounted) return;
    final one = asked.one;
    await _keepRecall(now ?? one!, one);
    if (one != null && mounted) await askToRing(ref);
  }

  /// [one] is as [other] from here on, or there's none any more; said with the way back.
  Future<void> _keepRecall(Recall one, Recall? other, {String? said}) async {
    final shelf = _editor!.shelf;
    final tell = _undoneFrom(context, shelf);
    final undo = await _stored(context, () => shelf.changeRecall(one, other));
    if (undo == null) return;
    if (mounted) setState(() {});
    tell(said ?? _nowSaid(other), undo);
  }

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

/// A page with books beside each other: the journals, or the planners.
mixin _Bookcase<T extends ConsumerStatefulWidget> on _Moves<T>, _OnShelf<T> {
  String _wanted = '';

  bool get _forPlanners;
  Widget _pageOf(Book book);
  Future<Book?> _toNewBook();

  Future<void> _toBook(Book book) => _toOwn(_pageOf(book));

  /// What's here is looked at again afterwards.
  Future<void> _toOwn(Widget page) async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  Future<void> _newBook() async {
    final book = await _toNewBook();
    if (!mounted) return;
    // It can have been made and left with the back button.
    book == null ? setState(() {}) : await _toBook(book);
  }

  Future<void> _change(Book book) async {
    await _toCover(book);
    if (mounted) setState(() {});
  }

  Future<void> _options(Book book) => _bookSheet(
    book,
    onEdit: () => _change(book),
    onThrow: () async {
      if (await _throwBook(book) && mounted) setState(() {});
    },
  );

  Future<void> _toBin() async {
    await _BinPage.open(context);
    if (mounted) setState(() {});
  }

  List<Widget> _above(CanvasEditor editor) => [
    IconButton(
      tooltip: tr('Find a page'),
      onPressed: () => unawaited(_FindPage.open(context)),
      icon: const Icon(Icons.search_rounded),
    ),
    if (editor.shelf.inBin.length case final count when count > 0)
      IconButton(
        tooltip: '${tr('The bin')}, $count',
        onPressed: _toBin,
        icon: Badge(
          label: Text('$count'),
          backgroundColor: Theme.of(context).colorScheme.primary,
          textColor: Theme.of(context).colorScheme.onPrimary,
          child: const Icon(Icons.delete_outline_rounded),
        ),
      ),
  ];

  /// The covers with a new one after them, under what they're called and [about] them.
  List<Widget> _shelves(CanvasEditor editor, {required String title, required String about}) {
    final shelf = editor.shelf;
    final all = _forPlanners ? shelf.planners : shelf.journals;
    final many = all.length >= _manyBooks;
    final books = many ? _named(all, _wanted) : all;
    // A new one isn't what's looked for.
    final searched = many && _wanted.isNotEmpty;
    final text = Theme.of(context).textTheme.bodyLarge;
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _heading(context)),
              Text(about, style: text),
              const SizedBox(height: 6),
              const JournalKeptLine(),
              if (many) ...[
                const SizedBox(height: 12),
                SearchBox(
                  hint: _forPlanners ? tr('Search planners') : tr('Search journals'),
                  onChanged: (wanted) => setState(() => _wanted = wanted),
                ),
                if (books.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 28),
                    child: Center(child: Text(tr('Nothing matches'), style: text)),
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
                label: _forPlanners ? tr('New planner') : tr('New book'),
                onTap: _newBook,
                child: const Expanded(child: Center(child: _Make(Icons.add_rounded))),
              );
            }
            final book = books[index];
            return _Small(
              key: ValueKey(book.id),
              // Without a label on it, its name is nowhere else.
              label: !book.showsName
                  ? book.name
                  : _forPlanners
                  ? eachInWords(shelf.plans.eachOf(book.id))
                  : tr('Pages: {count}', {'count': book.pages.length}),
              onTap: () => _toBook(book),
              onLongPress: () => _options(book),
              child: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FittedBox(fit: BoxFit.scaleDown, child: _Cover(editor, book, scale: 0.92)),
                ),
              ),
            );
          },
        ),
      ),
    ];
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

class _JournalsPageState extends ConsumerState<JournalsPage>
    with _Makers, _OnShelf, _Moves, _Bookcase {
  @override
  bool get _forPlanners => false;

  @override
  Widget _pageOf(Book book) => JournalPagesPage(book.id);

  @override
  Future<Book?> _toNewBook() => _toCover();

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
        shelf.journals.where((one) => one.id == widget.book).firstOrNull ??
        await chooseJournal(context, shelf);
    if (book != null && mounted) await _toOwn(JournalPagesPage(book.id, newPage: true));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Digital journal')),
      actions: [
        if (_editor case final editor?) ..._above(editor),
        IconButton(
          tooltip: tr('Time to write'),
          onPressed: () => WritingReminderChoice.open(context),
          icon: const Icon(Icons.alarm_rounded),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: _whenOpen(
      (editor) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _Found(onMake: _things)),
          SliverToBoxAdapter(
            child: _ComingCard(
              editor.shelf,
              onWaiting: (one) => unawaited(_toOwn(BackPage(one.id))),
              onAll: () => unawaited(_toOwn(const ComingBackPage())),
            ),
          ),
          ..._shelves(
            editor,
            title: tr('My journals'),
            about: tr('Hold a book to change it or throw it away.'),
          ),
        ],
      ),
    ),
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

/// What can be done with a whole journal. Each choice closes it first.
extension _OfABook<T extends ConsumerStatefulWidget> on _Moves<T> {
  Future<void> _bookSheet(
    Book book, {
    required VoidCallback onEdit,
    required VoidCallback onThrow,
    VoidCallback? onChoose,
    VoidCallback? onBin,
    List<(IconData, String, VoidCallback)> first = const [],
  }) async {
    final blank = await _moving.blankOf(book);
    if (!mounted) return;
    final pages = [...book.pages.where((page) => page != blank)];
    final planner = _moving.isPlanner(book);
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) {
        Widget row(
          IconData icon,
          String label,
          VoidCallback then, {
          int? count,
          bool away = false,
        }) => _BookChoice(
          icon: icon,
          label: label,
          count: count,
          away: away,
          onTap: () => Navigator.pop(context, then),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _JournalRow(_maker, book, onTap: null),
              const SizedBox(height: 8),
              for (final (icon, label, then) in first) row(icon, label, then),
              if (onChoose != null && pages.isNotEmpty)
                row(Icons.checklist_rtl_rounded, tr('Choose pages'), onChoose),
              row(Icons.edit_outlined, tr('Edit the book'), onEdit),
              if (pages.isNotEmpty)
                row(
                  Icons.picture_as_pdf_outlined,
                  tr('Download as PDF'),
                  () => unawaited(() async {
                    // Also those with nothing on them but what's gathered.
                    if (planner) await _moving.bringGathered(book);
                    if (!mounted) return;
                    await Navigator.push<void>(
                      this.context,
                      MaterialPageRoute(
                        builder: (_) => _PdfPage(_maker, book, planner ? [...book.pages] : pages),
                      ),
                    );
                  }()),
                ),
              row(Icons.palette_outlined, tr('What was used'), () => unawaited(_usedIn(book))),
              if (onBin != null)
                row(
                  Icons.delete_outline_rounded,
                  tr('The bin'),
                  onBin,
                  count: _moving.inBin.length,
                ),
              row(
                Icons.delete_outline_rounded,
                planner ? tr('Throw away the planner') : tr('Throw away the journal'),
                onThrow,
                away: true,
              ),
            ],
          ),
        );
      },
    );
    if (mounted) chosen?.call();
  }

  Future<void> _usedIn(Book book) async {
    final used = await _moving.usedInBook(book);
    if (mounted) await _showUsed(context, _moving, book.name, used);
  }
}

class _BookChoice extends StatelessWidget {
  const _BookChoice({
    required this.icon,
    required this.label,
    required this.onTap,
    this.count,
    this.away = false,
  });

  final IconData icon;
  final String label;
  final int? count;

  /// It takes something away.
  final bool away;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = away ? theme.colorScheme.error : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            spacing: 16,
            children: [
              Icon(icon, size: 24, color: ink),
              Expanded(
                child: Text(label, style: theme.textTheme.titleMedium?.copyWith(color: ink)),
              ),
              if (count case final count? when count > 0)
                Text('$count', style: theme.textTheme.titleMedium),
            ],
          ),
        ),
      ),
    );
  }
}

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

class _JournalPagesPageState extends ConsumerState<JournalPagesPage>
    with _Makers, _OnShelf, _Moves {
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

  /// A planner has a page for every day it's filled in: none is begun, moved or thrown away
  /// here, and one that's tapped is the day to go to.
  bool get _planned => _shelf.isPlanner(_book!);

  Future<void> _go(String page) async {
    if (planIn(page) case (_, final day)?) return Navigator.pop(context, day);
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

  /// Into the bin with [pages]; the journal has always one left.
  Future<void> _tear(List<String> pages) async {
    if (!await _throw(_book!, pages) || !mounted) return;
    setState(() => _chosen = null);
    await _look();
  }

  Future<void> _bringTo(List<String> pages, {required bool copy}) async {
    if (!await _bring(_book!, pages, copy: copy) || !mounted) return;
    setState(() => _chosen = null);
    await _look();
  }

  Future<void> _label(String page, int number) async {
    final said = await showModalBottomSheet<({String name, DateTime? day})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _LabelSheet(_shelf, page, number: number, size: _book!.size),
    );
    if (said == null || !mounted) return;
    await _done(() => _shelf.label(page, name: said.name, day: said.day));
    if (mounted) setState(() {});
  }

  /// The one kind of tab that's seen at the top; null for all of them.
  PageTab? _only;

  /// Whether the pages with a tab are folded away, in every journal alike.
  static const _foldedKey = 'journal_marked_folded';
  late bool _folded = ref.read(preferencesProvider)?.getBool(_foldedKey) ?? false;

  void _unfold(bool open) {
    setState(() => _folded = !open);
    unawaited(ref.read(preferencesProvider)?.setBool(_foldedKey, _folded));
  }

  Future<void> _mark(List<String> pages) async {
    final book = _book!;
    final none = _shelf.markedIn(book).isEmpty;
    final tell = _undoneFrom(context, _shelf);
    final did = await _markPages(book, pages);
    if (did == null || !mounted) return;
    final (tab, undo) = did;
    if (tab == null) tell(tr('The tab is off.'), undo);
    setState(() {
      _chosen = null;
      // It's to be seen where it went.
      if (tab != null && _only != tab) _only = null;
      if (tab != null && none) _folded = false;
    });
    // The first one: there's a row at the top now.
    if (tab == null || !none) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        ),
      );
    });
  }

  /// What can be done with all of the journal.
  Future<void> _bookOptions() => _bookSheet(
    _book!,
    onChoose: () => setState(() => _chosen = {}),
    onEdit: _change,
    onThrow: () async {
      if (await _throwBook(_book!) && mounted) Navigator.pop(context);
    },
    onBin: () async {
      await _BinPage.open(context);
      if (!mounted) return;
      _book == null ? Navigator.pop(context) : await _look();
    },
  );

  // ------------------------------------------------------------------------ choosing ----

  /// Pages that are chosen, to do something with at once; null while nobody's choosing.
  Set<String>? _chosen;

  /// Those that are being dragged.
  List<String> _carried = const [];
  final _scroll = ScrollController();
  final _seen = GlobalKey();
  Timer? _rolling;
  double _speed = 0;

  @override
  void dispose() {
    _rolling?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  List<String> _inOrder(Set<String> pages) => [...?_book?.pages.where(pages.contains)];

  void _flip(String page) => setState(() {
    final chosen = _chosen ??= {};
    if (!chosen.remove(page)) chosen.add(page);
  });

  /// Held: it's chosen, and goes along with the finger with all others that are.
  void _lift(String page) => setState(() {
    if (_planned) return;
    _chosen = {...?_chosen, page};
    _carried = _inOrder(_chosen!);
  });

  void _put() {
    _rolling?.cancel();
    _rolling = null;
    if (mounted) setState(() => _carried = const []);
  }

  /// Near the edges the list goes on by itself.
  void _carry(Offset finger) {
    final box = _seen.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    const edge = 90.0;
    final at = box.globalToLocal(finger).dy;
    final under = at - (box.size.height - edge);
    _speed = at < edge
        ? (at - edge).clamp(-edge, 0) / edge * 14
        : under > 0
        ? under.clamp(0, edge) / edge * 14
        : 0;
    if (_speed == 0) {
      _rolling?.cancel();
      _rolling = null;
      return;
    }
    _rolling ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_scroll.hasClients) return;
      final position = _scroll.position;
      final to = (position.pixels + _speed).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (to != position.pixels) _scroll.jumpTo(to);
    });
  }

  /// Let go beside the page called [by]: the [newer] side of it is the one further on.
  Future<void> _drop(String by, {required bool newer}) async {
    final (book, carried) = (_book, _carried);
    if (book == null || carried.isEmpty || carried.contains(by)) return;
    final rest = [...book.pages.where((page) => !carried.contains(page))];
    final at = rest.indexOf(by) + (newer ? 1 : 0);
    // Where they were already.
    if (listEquals([...rest]..insertAll(at, carried), book.pages)) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.movePages(carried, book, at));
    if (undo == null || !mounted) return;
    tell(tr('Moved.'), undo);
    setState(() => _chosen = null);
    await _look();
  }

  Widget _chosenDoings(Set<String> chosen) {
    final pages = _inOrder(chosen);
    VoidCallback? when(VoidCallback then) => pages.isEmpty ? null : then;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: _Doings(ground: Theme.of(context).colorScheme.surfaceContainerLow, [
        (
          Icons.ios_share_rounded,
          tr('Share'),
          when(() {
            if (pages.length > SharePage.most) {
              return say(context, tr('Up to {count} at once.', {'count': SharePage.most}));
            }
            unawaited(_share(pages));
          }),
        ),
        if (!_planned)
          (
            Icons.drive_file_move_outline,
            tr('Move'),
            when(() => unawaited(_bringTo(pages, copy: false))),
          ),
        (Icons.copy_rounded, tr('Copy'), when(() => unawaited(_bringTo(pages, copy: true)))),
        if (!_planned)
          (Icons.delete_outline_rounded, tr('Bin'), when(() => unawaited(_tear(pages)))),
      ]),
    );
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
        onShare: () => unawaited(_share([page])),
        onLabel: () => unawaited(_label(page, number)),
        onMark: () => unawaited(_mark([page])),
        onRecall: () => unawaited(_recallsOf(page)),
        onChain: () => unawaited(
          Navigator.push<void>(context, MaterialPageRoute(builder: (_) => _ChainPage(page))),
        ),
        onMove: () => unawaited(_bringTo([page], copy: false)),
        onCopy: () => unawaited(_bringTo([page], copy: true)),
        onTear: () => unawaited(_tear([page])),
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
  Future<void> _share(List<String> chosen) {
    final book = _book!;
    final shelf = _shelf;
    final page = chosen.first;
    final words = shelf.postWith(page)?.words ?? '';
    final pages = [
      for (final (index, one) in book.pages.indexed)
        if (chosen.contains(one) || one != _blank) (one, index + 1),
    ];
    final sharp = <String, _SharpPage>{};
    return Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SharePage(
          name: words.isEmpty ? book.name : words,
          first: pages.indexWhere((one) => one.$1 == page),
          chosen: [
            for (final (index, (one, _)) in pages.indexed)
              if (chosen.contains(one)) index,
          ],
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

  Future<void> _takeOut(String host, String page) async {
    if (_shelf.posts[host]!.isShown) {
      final sure = await surely(
        context,
        title: tr('Take this page out of the post?'),
        action: tr('Take it out'),
        points: [
          (
            Icons.public_off_rounded,
            tr('Others no longer see this page. The rest of the post stays.'),
          ),
          (
            Icons.edit_note_rounded,
            tr('You can add it again with “{button}”.', {'button': tr('Edit the post')}),
          ),
        ],
      );
      if (!sure || !mounted) return;
    }
    await _done(() => _shelf.post(host, _shelf.posts[host]!.without(page)));
    if (mounted) setState(() {});
    await _renew();
  }

  Future<void> _makePrivate(String page) async {
    final post = _shelf.posts[page];
    final shown = post?.isShown ?? false;
    if (shown) {
      final along = post!.more.length;
      final sure = await surely(
        context,
        title: tr('Take it out of the feed?'),
        action: tr('Make it private'),
        points: [
          (
            Icons.public_off_rounded,
            [
              tr('Others no longer see it.'),
              if (along > 0) tr('Pages in the same post: {count}.', {'count': along + 1}),
            ].join(' '),
          ),
          (Icons.favorite_outline_rounded, tr('Its likes and comments stay for when it’s back.')),
        ],
      );
      if (!sure || !mounted) return;
    }
    await _sight(page, everyone: false);
  }

  Shelf get _shelf => _editor!.shelf;

  Future<void> _sight(String page, {required bool everyone}) async {
    await _done(() => _shelf.letSee(page, everyone: everyone));
    if (mounted) setState(() {});
  }

  /// One that was in the feed before is back there as it was, once that's sure; else it's asked
  /// what to say.
  Future<void> _makePublic(String page) async {
    if (_shelf.posts[page]?.creation == null) return _say(page);
    final sure = await surely(
      context,
      title: tr('Back in the feed?'),
      action: tr('Make it public'),
      points: [
        (Icons.public_rounded, tr('Everyone sees it right away, as the page is now.')),
        (
          Icons.favorite_outline_rounded,
          tr('With the likes and comments it had, and the same words.'),
        ),
      ],
    );
    if (!sure || !mounted) return;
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
          // Those that went along, and to another journal since.
          for (final (page: other, photo: _) in before.more)
            if (!book.pages.contains(other))
              if (_shelf.bookOf(other) case final its?) (its.pages.indexOf(other) + 1, other),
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
  Widget build(BuildContext context) => PopScope(
    canPop: _chosen == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) setState(() => _chosen = null);
    },
    child: _page(context),
  );

  Widget _page(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: switch (_chosen) {
      final chosen? => _chosenBar(
        context,
        chosen.length,
        onNone: () => setState(() => _chosen = null),
        onAll: () {
          final all = {...?_book?.pages.where((page) => page != _blank)};
          setState(() => _chosen = chosen.length == all.length ? {} : all);
        },
        onMark: () => unawaited(_mark(_inOrder(chosen))),
        marked: chosen.isNotEmpty && chosen.every((page) => _shelf.tabOf(page) != null),
      ),
      null => AppBar(
        backgroundColor: _table(context),
        title: Text(_editor == null ? '' : _book?.name ?? ''),
        actions: [
          if (_editor != null && _book != null) ...[
            IconButton(
              tooltip: tr('Find a page'),
              icon: const Icon(Icons.search_rounded),
              onPressed: () async {
                await _FindPage.open(context, book: widget.book);
                if (mounted) await _look();
              },
            ),
            IconButton(
              tooltip: tr('What to do with this journal'),
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: _bookOptions,
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
    },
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
      final empty = group == 0 && !_planned ? 1 : 0;
      // Some can have gone on another phone.
      final chosen = _chosen?.intersection({...pages});
      final marked = [
        for (final page in editor.shelf.markedIn(book))
          if (page != _blank) page,
      ];
      final list = LayoutBuilder(
        key: _seen,
        builder: (context, box) {
          final label = _PageTile.labelIn(context, detail: true);
          final across = math.max(2, (box.maxWidth / 210).floor());
          final wide = (box.maxWidth - 24) / across - 20;
          // Above every page alike, so that they lie in rows.
          final tabs = marked.isEmpty ? 0.0 : _Tongue.high(context);
          return CustomScrollView(
            // Others begin at their top.
            key: ValueKey(group),
            controller: _scroll,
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
                            : chosen != null
                            ? (_planned
                                  ? tr('Choose what to do below.')
                                  : tr('Drag them to another place, or choose what to do below.'))
                            : _planned
                            ? tr('Tap a page to go to its day, or its dots for all you can do.')
                            : tr('Tap the dots for all you can do. Hold a page to move it.'),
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
              if (marked.isNotEmpty)
                SliverToBoxAdapter(
                  child: _MarkedPages(
                    shelf: editor.shelf,
                    book: book,
                    marked: marked,
                    chosen: chosen,
                    only: _only,
                    open: !_folded,
                    onOnly: (tab) => setState(() => _only = tab),
                    onOpen: _unfold,
                    onTap: (page) => chosen == null ? unawaited(_go(page)) : _flip(page),
                    onHold: (page, number) =>
                        chosen == null ? unawaited(_options(page, number)) : _flip(page),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 40),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: across,
                    mainAxisExtent: wide * size.height / size.width + label + 16 + tabs,
                  ),
                  itemCount: here + empty,
                  // The newest first; its number is still its place in the book.
                  itemBuilder: (context, index) {
                    if (index < empty) {
                      return _PageTile(
                        label: tr('New page'),
                        // As large as the others.
                        detail: '',
                        tabbed: marked.isNotEmpty,
                        // Nothing new is begun in the middle of something else.
                        onTap: chosen == null ? _new : () {},
                        child: const Center(child: _Make(Icons.add_rounded)),
                      );
                    }
                    final number = pages.length - newer - (index - empty);
                    final page = pages[number - 1];
                    final name = editor.shelf.nameOf(page);
                    final day = pageDay(context, editor.shelf, page);
                    return _Movable(
                      key: ValueKey(page),
                      page: page,
                      fixed: _planned,
                      lifted: _carried.contains(page),
                      onLift: () => _lift(page),
                      onCarry: _carry,
                      onPut: _put,
                      onDrop: ({required newer}) => unawaited(_drop(page, newer: newer)),
                      load: Builder(
                        builder: (_) => SizedBox(
                          width: wide * 0.62,
                          height: wide * 0.62 * size.height / size.width,
                          child: _Carried(editor.shelf, _carried.isEmpty ? [page] : _carried, size),
                        ),
                      ),
                      child: _PageTile(
                        label: '$number',
                        spoken: [
                          tr('Page {number}', {'number': number}),
                          if (name.isNotEmpty) name,
                        ].join(', '),
                        tabbed: marked.isNotEmpty,
                        tab: editor.shelf.tabOf(page),
                        detail: name.isEmpty ? day ?? '' : name,
                        chosen: chosen?.contains(page),
                        onTap: () => chosen == null ? _go(page) : _flip(page),
                        mark: _SightMark(editor.shelf.postWith(page)),
                        onMore: () => _options(page, number),
                        onHold: () => _flip(page),
                        heard: recorded.contains(page),
                        back: _backOn(editor.shelf, page),
                        child: _PageThumb(editor.shelf, page, size),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
      if (pages.length <= _PageGroups.each && chosen == null) return list;
      return Column(
        children: [
          Expanded(child: list),
          SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pages.length > _PageGroups.each)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: _PageGroups(
                      count: pages.length,
                      group: group,
                      newestFirst: true,
                      about: _monthsOf(context, editor.shelf, pages),
                      onGroup: (group) => setState(() => _group = group),
                    ),
                  ),
                if (chosen != null) _chosenDoings(chosen),
              ],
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
    this.detail,
    this.onMore,
    this.onHold,
    this.chosen,
    this.mark,
    this.bare = false,
    this.heard = false,
    this.back,
    this.tabbed = false,
    this.tab,
    super.key,
  });

  final String label;
  final String? spoken;

  /// There's room for a tab above it: others beside it have one.
  final bool tabbed;
  final PageTab? tab;

  /// A line below it.
  final String? detail;
  final VoidCallback onTap;

  /// Behind the dots.
  final VoidCallback? onMore;

  /// For whoever can't see it, when it isn't something to drag; else held long.
  final VoidCallback? onHold;

  /// Whether it's one of those that are chosen; null while nobody's choosing.
  final bool? chosen;

  /// Who can see it.
  final Widget? mark;

  /// [child] has paper of its own.
  final bool bare;

  /// There's a recording with it.
  final bool heard;

  /// The day it comes back on, or came on and waits since.
  final ({DateTime day, bool waits})? back;
  final Widget child;

  static const _row = 40.0;
  static double _line(BuildContext context) => MediaQuery.textScalerOf(context).scale(13) * 1.5;

  /// The room for what's below the page.
  static double labelIn(BuildContext context, {required bool detail}) =>
      _row + (detail ? _line(context) : 0);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final picked = chosen ?? false;
    final body = Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (heard)
          const Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: EdgeInsets.all(6),
              child: DecoratedBox(
                decoration: ShapeDecoration(color: Color(0xF2FFFFFF), shape: CircleBorder()),
                child: Padding(padding: EdgeInsets.all(4), child: Shell(size: 22)),
              ),
            ),
          ),
        if (back case (:final day, :final waits)?)
          Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10, right: 8),
              child: RecallSign(day: day, waits: waits),
            ),
          ),
        Material(
          type: MaterialType.transparency,
          child: InkWell(onTap: onTap, onLongPress: bare ? onHold : null),
        ),
        if (chosen != null)
          IgnorePointer(
            child: Container(
              alignment: Alignment.topLeft,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: picked ? Border.all(color: colors.primary, width: 3.5) : null,
              ),
              child: Container(
                width: 28,
                height: 28,
                decoration: ShapeDecoration(
                  color: picked ? colors.primary : colors.surfaceContainerLow,
                  shape: CircleBorder(side: BorderSide(color: colors.primary, width: 2)),
                ),
                child: picked ? Icon(Icons.check_rounded, size: 19, color: colors.onPrimary) : null,
              ),
            ),
          ),
      ],
    );
    return Semantics(
      button: true,
      selected: chosen,
      label: [
        spoken ?? label,
        if (tab case final tab?) '${tr('Marked')}: ${_spokenTab(tab)}',
        if (heard) tr('With sound'),
        if (back case (:final day, :final waits)?) RecallSign.spoken(day, waits: waits),
        // A name was said already.
        if (detail case final detail? when !(spoken ?? '').endsWith(detail)) detail,
      ].join(', '),
      onTap: onTap,
      onLongPress: onHold,
      // The name below it as well.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        onLongPress: bare ? onHold : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          child: Column(
            children: [
              if (tabbed) _TabRoom(tab),
              Expanded(
                child: bare
                    ? body
                    : Material(
                        color: const Paper().color,
                        elevation: 3,
                        shadowColor: const Color(0x884A3420),
                        borderRadius: BorderRadius.circular(6),
                        clipBehavior: Clip.antiAlias,
                        child: body,
                      ),
              ),
              SizedBox(
                height: _row,
                child: Row(
                  mainAxisAlignment: mark == null
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Flexible(
                      flex: mark == null ? 1 : 0,
                      child: ExcludeSemantics(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    if (mark case final mark?) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(alignment: Alignment.centerLeft, child: mark),
                      ),
                    ],
                    if (onMore case final more? when chosen == null)
                      IconButton(
                        tooltip: tr('What to do with this page'),
                        onPressed: more,
                        icon: const Icon(Icons.more_horiz_rounded, size: 22),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 44, height: 40),
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                  ],
                ),
              ),
              if (detail case final detail?)
                SizedBox(
                  height: _line(context),
                  width: double.infinity,
                  child: ExcludeSemantics(
                    child: Transform.translate(
                      // Close to what it's below.
                      offset: const Offset(0, -6),
                      child: Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: mark == null ? TextAlign.center : null,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A page of the list that can be held and brought to another place, and where others are let
/// go beside.
class _Movable extends StatefulWidget {
  const _Movable({
    required this.page,
    required this.lifted,
    required this.onLift,
    required this.onCarry,
    required this.onPut,
    required this.onDrop,
    required this.load,
    required this.child,
    this.fixed = false,
    super.key,
  });

  final String page;

  /// It stays where it is.
  final bool fixed;

  /// It's on its way right now.
  final bool lifted;
  final VoidCallback onLift;
  final ValueChanged<Offset> onCarry;
  final VoidCallback onPut;

  /// The newest page is seen first: the left side of a page is the newer one.
  final void Function({required bool newer}) onDrop;

  /// What's seen under the finger.
  final Widget load;
  final Widget child;

  @override
  State<_Movable> createState() => _MovableState();
}

class _MovableState extends State<_Movable> with AutomaticKeepAliveClientMixin {
  bool _held = false;

  /// The side something would go to; null when nothing is over it.
  bool? _newer;

  // Scrolled out of sight it still has to be told where it's let go.
  @override
  bool get wantKeepAlive => _held;

  void _hold(bool held) {
    _held = held;
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = Theme.of(context).colorScheme;
    return DragTarget<String>(
      // What's held is over itself to begin with.
      onWillAcceptWithDetails: (details) => details.data != widget.page && !widget.lifted,
      onMove: (details) {
        if (widget.lifted) return;
        final box = context.findRenderObject()! as RenderBox;
        final newer = box.globalToLocal(details.offset).dx < box.size.width / 2;
        if (newer == _newer) return;
        unawaited(HapticFeedback.selectionClick());
        setState(() => _newer = newer);
      },
      onLeave: (_) => setState(() => _newer = null),
      onAcceptWithDetails: (_) {
        final newer = _newer;
        setState(() => _newer = null);
        if (newer != null) widget.onDrop(newer: newer);
      },
      builder: (context, _, _) => Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          LongPressDraggable<String>(
            data: widget.page,
            maxSimultaneousDrags: widget.fixed ? 0 : 1,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            // Above the finger, so that where it goes can be seen.
            feedback: FractionalTranslation(
              translation: const Offset(-0.5, -0.86),
              child: Opacity(opacity: 0.94, child: widget.load),
            ),
            onDragStarted: () {
              _hold(true);
              widget.onLift();
            },
            onDragUpdate: (details) => widget.onCarry(details.globalPosition),
            onDragEnd: (_) {
              _hold(false);
              widget.onPut();
            },
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: widget.lifted ? 0.35 : 1,
              child: widget.child,
            ),
          ),
          if (_newer case final newer?)
            Positioned(
              top: 4,
              bottom: 40,
              left: newer ? -3 : null,
              right: newer ? null : -3,
              child: Container(
                width: 6,
                decoration: ShapeDecoration(color: colors.primary, shape: const StadiumBorder()),
              ),
            ),
        ],
      ),
    );
  }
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
