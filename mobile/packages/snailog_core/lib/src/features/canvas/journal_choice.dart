part of 'canvas_page.dart';

/// The shelf, from a place that isn't about it. Null when it can't be opened, which is said.
Future<Shelf?> openShelf(BuildContext context) async {
  final tell = voiceOf(context);
  try {
    return await Shelf.open();
  } on Object catch (error) {
    debugPrint('journal: can’t be opened: $error');
    tell(tr('That didn’t work. Try again in a moment.'));
    return null;
  }
}

/// Which journal something new goes into. With only one there's nothing to ask. Null when
/// it doesn't go anywhere after all.
Future<Book?> chooseJournal(BuildContext context, Shelf shelf) async {
  if (shelf.journals.length == 1) return shelf.journals.single;
  return showModalBottomSheet<Book>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _JournalChoice(shelf),
  );
}

/// One of many planners, or of [only] some of them; [title] says what for.
Future<Book?> choosePlanner(
  BuildContext context,
  Shelf shelf, {
  Iterable<Book>? only,
  String? title,
}) => showModalBottomSheet<Book>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _JournalChoice(
    shelf,
    planners: true,
    only: only == null ? null : {for (final book in only) book.id},
    title: title,
  ),
);

/// The books, the most used first. What was done lately counts for more: half as much for
/// every month that's gone by. A new one counts as used on the day it was made.
List<Book> booksByUse(Shelf shelf) {
  final now = DateTime.now();
  double worth(DateTime? at) => at == null
      ? 0
      : math.pow(0.5, math.max(0, now.difference(at).inHours) / (30 * 24)).toDouble();

  final books = shelf.books;
  final use = {for (final book in books) book.id: worth(madeAt(book.id))};
  final home = <String, String>{
    for (final book in books)
      for (final page in book.pages) page: book.id,
  };
  void add(String page, double much) {
    if (home[page] case final book?) use[book] = use[book]! + much;
  }

  for (final page in home.keys) {
    add(page, worth(madeAt(page)));
  }
  // Every time one of its pages was open and worked at.
  for (final key in shelf.times.keys) {
    add(pageOfPiece(key), worth(pieceBegan(key)));
  }
  final place = {for (final (index, book) in books.indexed) book.id: index};
  return [...books]..sort((a, b) {
    final more = use[b.id]!.compareTo(use[a.id]!);
    if (more != 0) return more;
    if (a.id == shelf.book || b.id == shelf.book) return a.id == shelf.book ? -1 : 1;
    return place[a.id]!.compareTo(place[b.id]!);
  });
}

/// Those with [wanted] in their name, whichever case it's in.
List<Book> _named(List<Book> books, String wanted) {
  final looked = wanted.toLowerCase();
  return looked.isEmpty
      ? books
      : [
          for (final book in books)
            if (book.name.toLowerCase().contains(looked)) book,
        ];
}

/// From here on a list of books has a place to search in.
const _manyBooks = 9;

class _JournalChoice extends ConsumerStatefulWidget {
  const _JournalChoice(this.shelf, {this.planners = false, this.only, this.title});

  final Shelf shelf;

  /// Those instead of the journals.
  final bool planners;

  /// The ids of those there are to choose from; null for all.
  final Set<String>? only;
  final String? title;

  @override
  ConsumerState<_JournalChoice> createState() => _JournalChoiceState();
}

class _JournalChoiceState extends ConsumerState<_JournalChoice> {
  /// For the pictures on the covers; there's no page open here.
  late final CanvasEditor _editor;
  late final List<Book> _all = [
    for (final book in booksByUse(widget.shelf))
      if (widget.shelf.isPlanner(book) == widget.planners)
        if (widget.only?.contains(book.id) ?? true) book,
  ];
  String _wanted = '';

  @override
  void initState() {
    super.initState();
    _editor = CanvasEditor(widget.shelf, pro: ref.read(hasEverythingProvider));
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final books = _named(_all, _wanted);
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                widget.title ??
                    (widget.planners ? tr('In which planner?') : tr('In which journal?')),
                style: _heading(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: SearchBox(
                hint: widget.planners ? tr('Search planners') : tr('Search journals'),
                onChanged: (wanted) => setState(() => _wanted = wanted),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                child: books.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          tr('Nothing matches'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      )
                    : InParts(
                        // Another search begins at its first ones again.
                        key: ValueKey(_wanted),
                        count: books.length,
                        first: 5,
                        more: 10,
                        builder: (context, shown) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final book in books.take(shown))
                              _JournalRow(
                                _editor,
                                book,
                                key: ValueKey(book.id),
                                onTap: () => Navigator.pop(context, book),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JournalRow extends StatelessWidget {
  const _JournalRow(
    this.editor,
    this.book, {
    required this.onTap,
    this.change = false,
    this.about,
    this.leads = true,
    super.key,
  });

  final CanvasEditor editor;
  final Book book;
  final VoidCallback? onTap;

  /// It's the one that's chosen, and it can be another.
  final bool change;

  /// What's said under its name, instead of how large it is.
  final String? about;

  /// A tap goes on from here, and isn't only a choice.
  final bool leads;

  static const _room = Size(62, 82);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final page = book.size.page;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              ExcludeSemantics(
                child: SizedBox.fromSize(
                  size: _room,
                  child: Center(
                    child: _Cover(
                      editor,
                      book,
                      scale: math.min(_room.width / page.width, _room.height / page.height),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      about ??
                          (editor.shelf.isPlanner(book)
                              ? tr('Planner')
                              : tr('Pages: {count}', {'count': book.pages.length})),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (change)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    tr('Change'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else if (onTap != null && leads)
                Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
