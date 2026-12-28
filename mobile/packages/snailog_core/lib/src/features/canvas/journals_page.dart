part of 'canvas_page.dart';

/// What can be made of one's own, and is kept in the collection.
enum OwnKind {
  stickers(Icons.content_cut_rounded),
  stamps(Icons.approval_rounded),
  papers(Icons.texture_rounded),
  washi(Icons.album_outlined);

  const OwnKind(this.icon);

  final IconData icon;

  String get label => switch (this) {
    stickers => tr('Stickers'),
    stamps => tr('Stamps'),
    papers => tr('Paper'),
    washi => 'Washi',
  };

  /// For one of them.
  String get one => switch (this) {
    stickers => tr('Sticker'),
    stamps => tr('Ink stamp'),
    papers => tr('Paper'),
    washi => 'Washi',
  };
}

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

  Future<void> _open() async {
    final shelf = await Shelf.open();
    if (!mounted) return;
    setState(
      () =>
          _editor = CanvasEditor(shelf, pro: _everything(ref.read(hasEverythingProvider)))
            ..onPagesFull = _pagesFull,
    );
    _opened();
  }

  void _opened() {}

  /// A page of a journal; what's on this one is looked at again afterwards.
  Future<void> _toPage(String page) async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => CanvasPage(page: page)));
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _editor?.dispose();
    super.dispose();
  }

  Widget _whenOpen(Widget Function(CanvasEditor editor) build) {
    ref.listen(hasEverythingProvider, (_, pro) => _editor?.pro = _everything(pro));
    return switch (_editor) {
      final editor? => build(editor),
      null => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// All journals on this phone, and what to do with something nice that was just found.
class JournalsPage extends ConsumerStatefulWidget {
  const JournalsPage({super.key});

  @override
  ConsumerState<JournalsPage> createState() => _JournalsPageState();
}

class _JournalsPageState extends ConsumerState<JournalsPage> with _Makers, _OnShelf {
  Future<void> _things(OwnKind kind, {bool make = false}) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => CollectionThingsPage(kind: kind, make: make),
    ),
  );

  Future<void> _toBook(Book book) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => JournalPagesPage(book.id)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _newBook() async {
    final editor = _editor!;
    if (!editor.room(1)) return _pagesFull();
    final book = await showModalBottomSheet<Book>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: _NewBook(onMade: (book) => Navigator.pop(context, book)),
      ),
    );
    if (book == null || !mounted) return;
    await editor.shelf.addBook(book);
    if (mounted) await _toBook(book);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Digital journal'))),
    body: _whenOpen((editor) {
      final shelf = editor.shelf;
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
                  if (!editor.pro)
                    Text(
                      tr('{count} of {most} pages used.', {
                        'count': shelf.pageCount,
                        'most': CanvasLimits.freePages,
                      }),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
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
              itemCount: shelf.books.length + 1,
              itemBuilder: (context, index) {
                if (index == shelf.books.length) {
                  return _Small(
                    label: tr('New book'),
                    onTap: _newBook,
                    child: const Expanded(child: Center(child: _Make(Icons.add_rounded))),
                  );
                }
                final book = shelf.books[index];
                return _Small(
                  label: tr('Pages: {count}', {'count': book.pages.length}),
                  onTap: () => _toBook(book),
                  child: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _Cover(book, scale: 0.92, named: true),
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
            Row(
              children: [
                for (final kind in OwnKind.values)
                  if (kind != OwnKind.washi)
                    Expanded(
                      child: _Pick(
                        label: kind.one,
                        spoken: tr('Make from a photo'),
                        onTap: () => onMake(kind, make: true),
                        child: _Make(kind.icon),
                      ),
                    ),
                Expanded(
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
          ],
        ),
      ),
    ),
  );
}

/// What a new book is called, how large it is and its colour.
class _NewBook extends StatefulWidget {
  const _NewBook({required this.onMade});

  final ValueChanged<Book> onMade;

  @override
  State<_NewBook> createState() => _NewBookState();
}

class _NewBookState extends State<_NewBook> {
  final _name = TextEditingController();
  BookSize _size = BookSize.a5;
  Color _cover = _covers[1];
  bool _made = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _make() {
    if (_made) return;
    _made = true;
    final name = _name.text.trim();
    widget.onMade(
      Book(
        id: freshId(),
        name: name.isEmpty ? tr('New journal') : name,
        size: _size,
        color: _cover,
        pages: [freshId()],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      TextField(
        controller: _name,
        maxLength: 24,
        decoration: InputDecoration(labelText: tr('Name of the book'), counterText: ''),
      ),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final size in BookSize.values)
            _Pill(
              label: size.label,
              on: size == _size,
              field: true,
              onTap: () => setState(() => _size = size),
            ),
        ],
      ),
      _ColorRow(
        colors: _covers,
        chosen: _cover,
        onColor: (color) => setState(() => _cover = color),
      ),
      SizedBox(
        width: double.infinity,
        child: FilledButton(onPressed: _make, child: Text(tr('Make the book'))),
      ),
    ],
  );
}

Future<bool> _sureToTear(BuildContext context, int number) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Tear out page {number}?', {'number': number})),
        content: Text(tr('What\'s on it is gone for good.')),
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
  const JournalPagesPage(this.book, {super.key});

  /// Its id.
  final String book;

  @override
  ConsumerState<JournalPagesPage> createState() => _JournalPagesPageState();
}

class _JournalPagesPageState extends ConsumerState<JournalPagesPage> with _Makers, _OnShelf {
  /// The last page, if nothing is on it: then it's the empty one at the start.
  String? _blank;
  bool _read = false;

  Book? get _book => _editor!.shelf.books.where((one) => one.id == widget.book).firstOrNull;

  @override
  void _opened() => unawaited(_look());

  Future<void> _look() async {
    final last = _book?.pages.last;
    if (last == null) return;
    final leaf = await _editor!.shelf.read(last);
    if (!mounted) return;
    setState(() {
      _blank = leaf.isEmpty ? last : null;
      _read = true;
    });
  }

  Future<void> _go(String page) async {
    await _toPage(page);
    // Its last page can have been torn out there.
    if (!mounted) return;
    if (_book == null) return Navigator.pop(context);
    await _look();
  }

  bool _busy = false;
  Future<void> _new() async {
    if (_busy || !_read) return;
    if (_blank case final blank?) return _go(blank);
    final editor = _editor!;
    if (!editor.room(1)) return _pagesFull();
    _busy = true;
    final book = _book!;
    // On the paper of the page before it.
    final before = await editor.shelf.read(book.pages.last);
    final page = await editor.shelf.append(book, Leaf(paper: before.paper));
    _busy = false;
    if (mounted) await _go(page);
  }

  Future<void> _tear(String page, int number) async {
    if (!await _sureToTear(context, number)) return;
    await _editor!.shelf.tear(page);
    if (!mounted) return;
    if (_book == null) return Navigator.pop(context);
    await _look();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: AppBar(
      backgroundColor: _table(context),
      title: Text(_editor == null ? '' : _book?.name ?? ''),
    ),
    body: _whenOpen((editor) {
      final book = _book;
      if (book == null || !_read) return const Center(child: CircularProgressIndicator());
      final pages = [...book.pages.where((page) => page != _blank)];
      final size = book.size;
      return LayoutBuilder(
        builder: (context, box) {
          const label = 40.0;
          final across = math.max(2, (box.maxWidth / 210).floor());
          final wide = (box.maxWidth - 24) / across - 20;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 4),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    pages.isEmpty
                        ? tr('Your first page is waiting.')
                        : tr('Hold a page to tear it out.'),
                    style: Theme.of(context).textTheme.bodyLarge,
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
                  itemCount: pages.length + 1,
                  itemBuilder: (context, index) => index == 0
                      ? _PageTile(
                          label: tr('New page'),
                          onTap: _new,
                          child: const Center(child: _Make(Icons.add_rounded)),
                        )
                      : _PageTile(
                          label: '$index',
                          spoken: tr('Page {number}', {'number': index}),
                          onTap: () => _go(pages[index - 1]),
                          onLongPress: () => _tear(pages[index - 1], index),
                          child: _PageThumb(editor.shelf, pages[index - 1], size),
                        ),
                ),
              ),
            ],
          );
        },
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
  });

  final String label;
  final String? spoken;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: spoken ?? label,
    excludeSemantics: true,
    onTap: onTap,
    onLongPress: onLongPress,
    // The name below it as well.
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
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
              child: Center(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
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
    final file = await widget.shelf.thumbs.of(page, widget.size);
    if (mounted && page == widget.page && file?.path != _file?.path) setState(() => _file = file);
  }

  @override
  Widget build(BuildContext context) => switch (_file) {
    final file? => Image.file(
      file,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => ColoredBox(color: const Paper().color),
    ),
    null => ColoredBox(color: const Paper().color),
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

Widget _allPapers(CanvasEditor editor, {required ValueChanged<PhotoPaper> onPaper}) =>
    ListenableBuilder(
      listenable: editor,
      builder: (context, _) => GridView.extent(
        maxCrossAxisExtent: 130,
        childAspectRatio: 0.68,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 32),
        children: [
          for (final (index, paper) in editor.shelf.papers.indexed)
            _Small(
              label: tr('Photo {number}', {'number': index + 1}),
              onTap: () => onPaper(paper),
              child: Expanded(
                child: FittedBox(
                  child: LeafThumb(
                    leaf: Leaf(
                      paper: Paper(ruling: Ruling.none, photo: paper.id),
                    ),
                    size: BookSize.a5,
                    pictures: editor.picture,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
