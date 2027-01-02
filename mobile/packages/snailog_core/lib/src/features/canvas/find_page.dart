part of 'canvas_page.dart';

/// Looking for a page: by the words on it, its name, its day or a hashtag; or by the month.
class _FindPage extends ConsumerStatefulWidget {
  const _FindPage({this.book});

  /// The journal it was asked from, by its id: that's looked in first.
  final String? book;

  static Future<void> open(BuildContext context, {String? book}) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => _FindPage(book: book)));

  @override
  ConsumerState<_FindPage> createState() => _FindPageState();
}

class _FindPageState extends ConsumerState<_FindPage> with _Makers, _OnShelf {
  Finding? _finding;
  late bool _here = widget.book != null;
  String _wanted = '';
  (int, int)? _month;

  /// Only pages with a tab, or with this one.
  bool _marked = false;
  PageTab? _tab;
  final _scroll = ScrollController();

  Shelf get _shelf => _editor!.shelf;
  Book? get _book => _here ? _shelf.bookById(widget.book) : null;

  @override
  void _opened() {
    _finding = Finding(_shelf)..addListener(_news);
    unawaited(_finding!.look());
  }

  void _news() {
    if (mounted) setState(() {});
  }

  @override
  void _arrived() {
    unawaited(_finding?.look());
    super._arrived();
  }

  @override
  void dispose() {
    _finding?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Another list begins at its top.
  void _other(VoidCallback change) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(change);
  }

  void _all() {
    _month = null;
    _marked = false;
    _tab = null;
  }

  Future<void> _toFound(FoundPage one) async {
    FocusScope.of(context).unfocus();
    await _toPlace(one.page);
    await _finding?.look();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Out of the month first, or of those with a tab.
    canPop: _month == null && !_marked,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _other(_all);
    },
    child: Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(backgroundColor: _table(context), title: Text(tr('Find a page'))),
      body: _whenOpen((editor) => _body(context, _finding!)),
    ),
  );

  Widget _body(BuildContext context, Finding finding) {
    final theme = Theme.of(context);
    final book = _book;
    final byMonth = _wanted.isEmpty && _month == null && !_marked;
    final months = byMonth ? finding.months(book: book) : const <FoundMonth>[];
    final found = byMonth
        ? const <FoundPage>[]
        : finding.find(_wanted, book: book, month: _month, marked: _marked, tab: _tab);
    final marked = byMonth || _marked
        ? finding.find('', book: book, marked: true)
        : const <FoundPage>[];
    final tabs = _marked ? _shelf.tabsOn([for (final one in marked) one.page]) : null;
    final several = _shelf.books.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SearchBox(
            hint: tr('Words, a name, a date or a #tag'),
            onChanged: (wanted) => _other(() => _wanted = wanted),
          ),
        ),
        if ((several && widget.book != null) || _month != null || _marked)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              spacing: 8,
              children: [
                if (_month case (final year, final month))
                  _Pill(
                    icon: Icons.close_rounded,
                    label: monthOfYear(year, month),
                    on: true,
                    onTap: () => _other(() => _month = null),
                  ),
                if (_marked)
                  _Pill(
                    icon: Icons.close_rounded,
                    label: tr('Marked'),
                    on: true,
                    onTap: () => _other(_all),
                  ),
                if (several && widget.book != null) ...[
                  _Pill(
                    label: tr('This journal'),
                    on: _here,
                    onTap: () => _other(() => _here = true),
                  ),
                  _Pill(
                    label: tr('All journals'),
                    on: !_here,
                    onTap: () => _other(() => _here = false),
                  ),
                ],
              ],
            ),
          ),
        if (tabs != null && tabs.length > 1) ...[
          _TabChips(tabs, beside: 16, only: _tab, onOnly: (tab) => _other(() => _tab = tab)),
          const SizedBox(height: 8),
        ],
        // What's written on the pages is still being read.
        SizedBox(
          height: 3,
          child: finding.isReady ? null : const LinearProgressIndicator(minHeight: 3),
        ),
        Expanded(
          child: byMonth
              ? _byMonth(context, months, marked, ready: finding.isReady)
              : ListView.builder(
                  controller: _scroll,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 40),
                  itemCount: found.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Padding(
                        padding: EdgeInsets.fromLTRB(8, found.isEmpty ? 36 : 2, 8, 8),
                        child: Text(
                          found.isNotEmpty
                              ? tr('Pages: {count}', {'count': found.length})
                              : finding.isReady
                              ? tr('Nothing matches')
                              : '',
                          textAlign: found.isEmpty ? TextAlign.center : null,
                          style: theme.textTheme.bodyLarge,
                        ),
                      );
                    }
                    final one = found[index - 1];
                    return _FoundRow(
                      _shelf,
                      one,
                      key: ValueKey(one.page),
                      inBook: book == null && several,
                      onTap: () => unawaited(_toFound(one)),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _byMonth(
    BuildContext context,
    List<FoundMonth> months,
    List<FoundPage> marked, {
    required bool ready,
  }) {
    final first = marked.isEmpty ? 0 : 1;
    if (months.isEmpty && marked.isEmpty) {
      return !ready
          ? const SizedBox()
          : Center(
              child: SingleChildScrollView(
                child: QuietMessage(
                  title: tr('No pages yet'),
                  body: tr('Everything you make is found here by its month and its words.'),
                ),
              ),
            );
    }
    return ListView.builder(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
      itemCount: first + months.length,
      itemBuilder: (context, index) {
        if (index < first) {
          return _PagesCard(
            _shelf,
            tr('Marked'),
            marked,
            key: const ValueKey('marked'),
            onTap: () => _other(() => _marked = true),
          );
        }
        final month = months[index - first];
        return _PagesCard(
          _shelf,
          monthOfYear(month.year, month.month),
          month.pages,
          key: ValueKey((month.year, month.month)),
          onTap: () => _other(() => _month = (month.year, month.month)),
        );
      },
    );
  }
}

/// Pages that belong together, such as those of a month, with the last few of them.
class _PagesCard extends StatelessWidget {
  const _PagesCard(this.shelf, this.title, this.pages, {required this.onTap, super.key});

  final Shelf shelf;
  final String title;
  final List<FoundPage> pages;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${pages.length}',
                      semanticsLabel: tr('Pages: {count}', {'count': pages.length}),
                      style: theme.textTheme.titleMedium,
                    ),
                    Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
                  ],
                ),
                ExcludeSemantics(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      const wide = 52.0;
                      const apart = 8.0;
                      final room = ((box.maxWidth + apart) / (wide + apart)).floor();
                      return Row(
                        spacing: apart,
                        children: [
                          for (final one in pages.take(room))
                            SizedBox(
                              width: wide,
                              height: 74,
                              child: _LittlePage(shelf, one.page, one.book.size),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A page in small, whatever the size of its journal, in the room there is.
class _LittlePage extends StatelessWidget {
  const _LittlePage(this.shelf, this.page, [this.size]);

  final Shelf shelf;
  final String page;
  final BookSize? size;

  @override
  Widget build(BuildContext context) => Center(
    child: _Likeness(
      shelf,
      page,
      size: size,
      frame: (ratio, picture) => AspectRatio(
        aspectRatio: ratio,
        child: _Sheet(child: picture),
      ),
    ),
  );
}

class _FoundRow extends StatelessWidget {
  const _FoundRow(this.shelf, this.one, {required this.inBook, required this.onTap, super.key});

  final Shelf shelf;
  final FoundPage one;

  /// Whether to say which journal it's in.
  final bool inBook;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = shelf.nameOf(one.page);
    final number = tr('Page {number}', {'number': one.number});
    final day = pageDay(context, shelf, one.page);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 62,
                    height: 86,
                    child: _LittlePage(shelf, one.page, one.book.size),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 2),
                      Text(
                        name.isEmpty ? number : name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        [if (name.isNotEmpty) number, ?day, if (inBook) one.book.name].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                      if (shelf.tabOf(one.page) case final tab?) ...[
                        const SizedBox(height: 5),
                        _TabMark(tab),
                      ],
                      if (_backOn(shelf, one.page) case (:final day, :final waits)?) ...[
                        const SizedBox(height: 6),
                        RecallSign(day: day, waits: waits),
                      ],
                      if (one.said.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text.rich(
                          TextSpan(children: _marked(context, colors)),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// What was asked for, standing out.
  List<TextSpan> _marked(BuildContext context, ColorScheme colors) {
    final spans = <TextSpan>[];
    var from = 0;
    for (final (start, end) in one.at) {
      if (start > from) spans.add(TextSpan(text: one.said.substring(from, start)));
      spans.add(
        TextSpan(
          text: one.said.substring(start, end),
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: AppTheme.ink,
            backgroundColor: AppTheme.butter.of(context),
          ),
        ),
      );
      from = end;
    }
    return [...spans, if (from < one.said.length) TextSpan(text: one.said.substring(from))];
  }
}
