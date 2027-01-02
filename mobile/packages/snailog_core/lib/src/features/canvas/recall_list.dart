part of 'canvas_page.dart';

/// Which of the pages that come back are seen.
enum _Coming {
  all,
  year,
  yearly,
  been;

  String get label => switch (this) {
    all => tr('All'),
    year => tr('This year'),
    yearly => tr('Every year'),
    been => tr('Been here'),
  };
}

/// A reminder in the list: when it comes next, or came, and what it's about.
class _Comer {
  _Comer(this.one, this.book, this.name, this.next, this.waits, this.last);

  final Recall one;

  /// The journal the page is in; null for one on paper.
  final Book? book;
  final String name;
  final DateTime? next;

  /// The day it came, when nobody did anything about it yet.
  final DateTime? waits;
  final DateTime? last;

  DateTime get day => waits ?? next ?? one.day;
  String get bookName => book?.name ?? tr('Paper journal');
}

/// All pages that come back, by month; there can be hundreds.
class ComingBackPage extends ConsumerStatefulWidget {
  const ComingBackPage({super.key});

  @override
  ConsumerState<ComingBackPage> createState() => _ComingBackPageState();
}

class _ComingBackPageState extends ConsumerState<ComingBackPage> with _Makers, _OnShelf {
  Shelf get _shelf => _editor!.shelf;
  _Coming _which = _Coming.all;
  String _wanted = '';
  final _scroll = ScrollController();

  /// From this many on there's something to search in.
  static const _many = 8;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _other(VoidCallback change) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(change);
  }

  Future<void> _see(_Comer one) async {
    if (one.waits == null && one.next != null) return _toPage(one.one.page);
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => BackPage(one.one.id)));
    if (mounted) setState(() {});
  }

  Future<void> _options(_Comer comer) async {
    final over = comer.next == null;
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(comer.name, style: _heading(context)),
            ),
            for (final (icon, label, then, away) in [
              (
                Icons.edit_calendar_outlined,
                over ? tr('Remind me again') : tr('Change the day or the words'),
                () => unawaited(_askRecall(comer.one.page, now: comer.one, again: over)),
                false,
              ),
              (
                Icons.auto_stories_outlined,
                comer.book == null ? tr('Open the journal') : tr('Open in the journal'),
                () => unawaited(_toPage(comer.one.page)),
                false,
              ),
              (
                Icons.notifications_off_outlined,
                over ? tr('Take it off this list') : tr('Cancel this reminder'),
                () => unawaited(
                  _keepRecall(comer.one, null, said: over ? tr('It’s off this list.') : null),
                ),
                true,
              ),
            ])
              _BookChoice(
                icon: icon,
                label: label,
                away: away,
                onTap: () => Navigator.pop(context, then),
              ),
          ],
        ),
      ),
    );
    if (mounted) chosen?.call();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: AppBar(backgroundColor: _table(context), title: Text(tr('Coming back'))),
    body: _whenOpen((_) => _body(context)),
  );

  bool _fits(_Comer one, DateTime now) =>
      switch (_which) {
        _Coming.all => true,
        _Coming.year => one.waits != null || one.next?.year == now.year,
        _Coming.yearly => one.one.yearly,
        _Coming.been => one.last != null,
      } &&
      (_wanted.isEmpty ||
          [
            one.name,
            one.one.words,
            one.bookName,
            wholeDate(one.day),
          ].any((text) => text.toLowerCase().contains(_wanted.toLowerCase().trim())));

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final all = _comers(context, _shelf, now);
    if (all.isEmpty) return const _NothingComes();
    final found = [...all.where((one) => _fits(one, now))];
    // Each part under its name: what waits, the months to come, and what's over, latest first.
    final parts = <(String, List<_Comer>)>[];
    void put(String title, _Comer one) => parts.isNotEmpty && parts.last.$1 == title
        ? parts.last.$2.add(one)
        : parts.add((title, [one]));
    final been = _which == _Coming.been;
    if (been) found.sort((a, b) => b.last!.compareTo(a.last!));
    for (final one in found) {
      final day = been ? one.last! : one.day;
      put(
        !been && one.waits != null
            ? tr('Waiting for you')
            : !been && one.next == null
            ? tr('Been here')
            : day.year == now.year && day.month == now.month
            ? tr('This month')
            : monthOfYear(day.year, day.month),
        one,
      );
    }
    final rows = <Object>[
      for (final (title, some) in parts) ...[(title, some.length), ...some],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.length >= _many)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SearchBox(
              hint: tr('Words, a name or a date'),
              onChanged: (wanted) => _other(() => _wanted = wanted),
            ),
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Row(
            spacing: 8,
            children: [
              for (final which in _Coming.values)
                _Pill(
                  label: which == _Coming.all ? '${which.label} ${all.length}' : which.label,
                  on: which == _which,
                  onTap: () => _other(() => _which = which),
                ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(tr('Nothing matches'), style: theme.textTheme.bodyLarge))
              : ListView.builder(
                  controller: _scroll,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                  itemCount: rows.length,
                  itemBuilder: (context, index) => switch (rows[index]) {
                    (final String title, final int count) => Padding(
                      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text('$count', style: theme.textTheme.titleMedium),
                        ],
                      ),
                    ),
                    final _Comer one => _ComerRow(
                      _shelf,
                      one,
                      been: been,
                      key: ValueKey(one.one.id),
                      onTap: () => unawaited(_see(one)),
                      onMore: () => unawaited(_options(one)),
                    ),
                    _ => const SizedBox.shrink(),
                  },
                ),
        ),
      ],
    );
  }
}

/// Every reminder on a page that's in a journal and on one on paper, in the order they come.
List<_Comer> _comers(BuildContext context, Shelf shelf, DateTime now) {
  if (shelf.recalls.isEmpty) return const [];
  final at = <String, (Book, int)>{
    for (final book in shelf.books)
      for (final (index, page) in book.pages.indexed) page: (book, index + 1),
  };
  final all = [
    for (final one in Recalls.inTurn(shelf.recalls.values, now))
      if (at[one.page] case (final book, final number)?)
        _Comer(
          one,
          book,
          switch (shelf.nameOf(one.page)) {
            '' => tr('Page {number}', {'number': number}),
            final name => name,
          },
          one.nextAfter(now),
          one.waiting(now),
          one.lastBefore(now),
        )
      else if (OnPaper.item(one.page) != null)
        _Comer(
          one,
          null,
          switch (shelf.nameOf(one.page)) {
            '' => tr('Paper journal'),
            final name => name,
          },
          one.nextAfter(now),
          one.waiting(now),
          one.lastBefore(now),
        ),
  ];
  return [...all.where((one) => one.waits != null), ...all.where((one) => one.waits == null)];
}

class _ComerRow extends StatelessWidget {
  const _ComerRow(
    this.shelf,
    this.comer, {
    required this.been,
    required this.onTap,
    required this.onMore,
    super.key,
  });

  final Shelf shelf;
  final _Comer comer;
  final bool been;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final _Comer(:one, :book, :waits) = comer;
    final day = been ? comer.last! : comer.day;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: waits == null ? BorderSide.none : BorderSide(color: colors.primary, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 2, 10),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 52,
                    height: 72,
                    child: _LittlePage(shelf, one.page, book?.size),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        comer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        [
                          been ? _wholeDay(day) : _nearDay(day, one.at),
                          if (one.yearly) tr('each year'),
                          if (book == null) tr('Paper journal'),
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (one.words.isNotEmpty)
                        Text(
                          one.words,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.handwritten(fontSize: 21, color: colors.primary),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Change'),
                  onPressed: onMore,
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How one is made, when there are none.
class _NothingComes extends StatelessWidget {
  const _NothingComes();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          spacing: 14,
          children: [
            const Snail(width: 110),
            Text(
              tr('No page comes back yet'),
              textAlign: TextAlign.center,
              style: _heading(context),
            ),
            Text(
              tr(
                'Hold a page in your journal and choose “{button}”. Your phone rings on that day, and you can write an answer to yourself.',
                {'button': tr('Take me back here')},
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

/// Above the journals: the page that's back, or how many will be. Nothing when there are none.
class _ComingCard extends StatelessWidget {
  const _ComingCard(this.shelf, {required this.onWaiting, required this.onAll});

  final Shelf shelf;
  final ValueChanged<Recall> onWaiting;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final all = [
      for (final one in _comers(context, shelf, now))
        if (one.waits != null || one.next != null) one,
    ];
    if (all.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final first = all.first;
    final waits = first.waits;
    final back = waits == null
        ? null
        : agoOn(waits, shelf.fromDay(first.one)) ?? tr('Your page is back');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        spacing: 8,
        children: [
          if (back != null)
            Material(
              color: colors.primary,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onWaiting(first.one),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Row(
                    spacing: 14,
                    children: [
                      SizedBox(
                        width: 52,
                        height: 72,
                        child: _LittlePage(shelf, first.one.page, first.book?.size),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              back,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colors.onPrimary,
                              ),
                            ),
                            Text(
                              first.one.words.isEmpty ? first.name : first.one.words,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: first.one.words.isEmpty
                                  ? theme.textTheme.bodyLarge?.copyWith(color: colors.onPrimary)
                                  : AppTheme.handwritten(fontSize: 22, color: colors.onPrimary),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: colors.onPrimary),
                    ],
                  ),
                ),
              ),
            ),
          Material(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onAll,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(Icons.history_rounded, color: colors.primary),
                    Expanded(
                      child: Text(
                        tr('Coming back'),
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text('${all.length}', style: theme.textTheme.titleMedium),
                    Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
