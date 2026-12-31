part of 'canvas_page.dart';

/// What to call [tab] for whoever can't see it.
String _spokenTab(PageTab tab) => tab.word.isEmpty ? _colourName(tab.colour) : tab.word;

String _colourName(TabColour colour) => switch (colour) {
  TabColour.red => tr('red'),
  TabColour.yellow => tr('yellow'),
  TabColour.green => tr('green'),
  TabColour.blue => tr('blue'),
  TabColour.purple => tr('purple'),
  TabColour.pink => tr('pink'),
};

/// A tab as it sticks out above a page: beside what's on it, never over it.
class _Tongue extends StatelessWidget {
  const _Tongue(this.tab, {this.small = false});

  final PageTab tab;
  final bool small;

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35);
  static double _letters({required bool small}) => small ? 12 : 13;

  static double high(BuildContext context, {bool small = false}) =>
      _scaler(context).scale(_letters(small: small)) * 1.25 + (small ? 6 : 8);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Material(
      color: tab.colour.color,
      elevation: 2,
      shadowColor: const Color(0x884A3420),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
      child: Container(
        height: high(context, small: small),
        constraints: const BoxConstraints(minWidth: 38),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Center(
          widthFactor: 1,
          child: Text(
            tab.word,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: _scaler(context),
            style: TextStyle(
              fontSize: _letters(small: small),
              height: 1.2,
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The room above a page, with its tab in it if it has one.
class _TabRoom extends StatelessWidget {
  const _TabRoom(this.tab, {this.small = false});

  final PageTab? tab;
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
    height: _Tongue.high(context, small: small),
    padding: const EdgeInsets.only(left: 6, right: 10),
    alignment: Alignment.bottomRight,
    child: switch (tab) {
      final tab? => _Tongue(tab, small: small),
      null => null,
    },
  );
}

/// The colour of a tab, in a list of them.
class _Swatch extends StatelessWidget {
  const _Swatch(this.colour);

  final TabColour colour;

  @override
  Widget build(BuildContext context) => Container(
    width: 15,
    height: 15,
    decoration: BoxDecoration(
      color: colour.color,
      borderRadius: BorderRadius.circular(4.5),
      border: Border.all(color: const Color(0xFF9A7B4F), width: 1.4),
    ),
  );
}

/// A tab lying by itself: beside the name of its page.
class _TabMark extends StatelessWidget {
  const _TabMark(this.tab);

  final PageTab tab;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${tr('Marked')}: ${_spokenTab(tab)}',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: tab.colour.color, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            const Icon(Icons.bookmark_rounded, size: 14, color: AppTheme.ink),
            Flexible(
              child: Text(
                tab.word.isEmpty ? tr('Marked') : tab.word,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A kind of tab to choose, with how many pages have it.
class _TabChip extends StatelessWidget {
  const _TabChip({required this.onTap, this.tab, this.count, this.on = false, this.field = false});

  /// Null for all of them.
  final PageTab? tab;
  final int? count;
  final bool on;

  /// On a sheet, which is as light as this would be.
  final bool field;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = on ? colors.onPrimary : colors.onSurface;
    final words = [
      if (tab == null) tr('All') else if (tab!.word.isNotEmpty) tab!.word,
      if (count case final count?) '$count',
    ].join(' ');
    return Semantics(
      button: true,
      selected: on,
      label: [
        if (tab case final tab?) _spokenTab(tab) else tr('All'),
        if (count case final count?) tr('Pages: {count}', {'count': count}),
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on
            ? colors.primary
            : field
            ? colors.surfaceContainerHighest
            : colors.surfaceContainerLow,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                if (tab case final tab?) _Swatch(tab.colour),
                if (words.isNotEmpty)
                  Text(
                    words,
                    maxLines: 1,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: ink),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// To see only the pages with one kind of tab. Not there while they all have the same.
class _TabChips extends StatelessWidget {
  const _TabChips(this.kinds, {required this.only, required this.onOnly, this.beside = 22});

  final List<(PageTab, int)> kinds;
  final PageTab? only;
  final ValueChanged<PageTab?> onOnly;

  /// Free at the left and right.
  final double beside;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: math.max(44, MediaQuery.textScalerOf(context).scale(15) * 1.7),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: beside),
      itemCount: kinds.length + 1,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, index) {
        final (tab, count) = index == 0
            ? (null, kinds.fold(0, (sum, one) => sum + one.$2))
            : kinds[index - 1];
        return _TabChip(tab: tab, count: count, on: tab == only, onTap: () => onOnly(tab));
      },
    ),
  );
}

/// The pages with a tab, above all others of the journal. They're there as well, in their own
/// places: here they're only seen sooner.
class _MarkedPages extends StatelessWidget {
  const _MarkedPages({
    required this.shelf,
    required this.book,
    required this.marked,
    required this.chosen,
    required this.only,
    required this.open,
    required this.onOnly,
    required this.onOpen,
    required this.onTap,
    required this.onHold,
  });

  final Shelf shelf;
  final Book book;

  /// The one furthest on in the journal first.
  final List<String> marked;

  /// Those that are chosen; null while nobody's choosing.
  final Set<String>? chosen;

  /// The one kind of tab that's seen; null for all.
  final PageTab? only;

  /// Or folded away, to the line it begins with.
  final bool open;
  final ValueChanged<PageTab?> onOnly;
  final ValueChanged<bool> onOpen;
  final ValueChanged<String> onTap;
  final void Function(String page, int number) onHold;

  static const _wide = 112.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kinds = shelf.tabsOn(marked);
    // The last page with it can have lost it in the meantime.
    final only = kinds.any((one) => one.$1 == this.only) ? this.only : null;
    final seen = [
      for (final page in marked)
        if (only == null || shelf.tabOf(page) == only) page,
    ];
    final line = MediaQuery.textScalerOf(context).scale(14) * 1.5;
    final high = _wide * book.size.height / book.size.width;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            onTap: () => onOpen(!open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 16, 8),
              child: Row(
                children: [
                  Expanded(child: Text(tr('Marked'), style: _heading(context))),
                  Text(
                    '${marked.length}',
                    semanticsLabel: tr('Pages: {count}', {'count': marked.length}),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(Icons.expand_more_rounded, size: 28),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) ...[
          if (kinds.length > 1) ...[
            _TabChips(kinds, only: only, onOnly: onOnly),
            const SizedBox(height: 10),
          ],
          SizedBox(
            height: _Tongue.high(context, small: true) + high + line * 2 + 8,
            child: ListView.builder(
              // Another kind begins at the left.
              key: ValueKey(only),
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              itemExtent: _wide + 14,
              itemCount: seen.length,
              itemBuilder: (_, index) => _one(context, seen[index], line: line, high: high),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 2),
          child: Text(tr('All pages'), style: _heading(context)),
        ),
      ],
    );
  }

  Widget _one(BuildContext context, String page, {required double line, required double high}) {
    final number = book.pages.indexOf(page) + 1;
    final plainName = tr('Page {number}', {'number': number});
    final name = shelf.nameOf(page);
    final picked = chosen?.contains(page) ?? false;
    final tab = shelf.tabOf(page)!;
    Text text(String what, FontWeight weight) => Text(
      what,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 14, height: 1.4, fontWeight: weight),
    );
    return Semantics(
      button: true,
      selected: chosen == null ? null : picked,
      label: [plainName, if (name.isNotEmpty) name, _spokenTab(tab)].join(', '),
      excludeSemantics: true,
      onTap: () => onTap(page),
      onLongPress: () => onHold(page, number),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(page),
        onLongPress: () => onHold(page, number),
        child: Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TabRoom(tab, small: true),
              SizedBox(
                height: high,
                child: _Sheet(
                  edge: picked ? Theme.of(context).colorScheme.primary : null,
                  child: _PageThumb(shelf, page, book.size),
                ),
              ),
              const SizedBox(height: 6),
              if (name.isNotEmpty) text(name, FontWeight.w700),
              // Smaller with large letters, but never without its number.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: text(plainName, name.isEmpty ? FontWeight.w700 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _Marking<T extends ConsumerStatefulWidget> on _Makers<T> {
  /// Asks for a tab for [pages] and puts it on; or takes theirs off. Null when nothing was done.
  Future<(PageTab?, Undo)?> _markPages(Book book, List<String> pages) async {
    final shelf = _maker.shelf;
    final said = await showModalBottomSheet<({PageTab? tab})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _TabSheet(shelf, book, pages),
    );
    if (said == null || !mounted) return null;
    final undo = await _stored(context, () => shelf.mark(pages, said.tab));
    return undo == null ? null : (said.tab, undo);
  }
}

/// The tab for a page, or for several at once: its colour and a word on it.
class _TabSheet extends StatefulWidget {
  const _TabSheet(this.shelf, this.book, this.pages);

  final Shelf shelf;
  final Book book;
  final List<String> pages;

  @override
  State<_TabSheet> createState() => _TabSheetState();
}

class _TabSheetState extends State<_TabSheet> {
  late final Set<PageTab?> _now = {for (final page in widget.pages) widget.shelf.tabOf(page)};

  /// What's there to choose at once: tabs that were used, and some to begin with.
  late final List<PageTab> _known = () {
    final used = [
      for (final (tab, _) in widget.shelf.tabsOn(widget.shelf.labels.keys))
        if (tab.word.isNotEmpty) tab,
    ];
    final words = {for (final tab in used) tab.word};
    return [
      ...used.take(12),
      if (used.length < 3)
        for (final tab in [
          PageTab(TabColour.red, tr('Important')),
          PageTab(TabColour.yellow, tr('To finish')),
          PageTab(TabColour.pink, tr('Favourite')),
        ])
          if (!words.contains(tab.word)) tab,
    ];
  }();

  late final PageTab? _first = _now.length == 1 ? _now.single : null;
  late TabColour _colour = _first?.colour ?? TabColour.red;
  late final _word = TextEditingController(text: _first?.word);

  PageTab get _tab => PageTab(_colour, _word.text.trim());

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  void _keep() => Navigator.pop<({PageTab? tab})>(context, (tab: _tab));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final size = widget.book.size;
    final page = widget.pages.first;
    final count = widget.pages.length;
    const wide = 96.0;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  width: wide,
                  child: Column(
                    children: [
                      _TabRoom(_tab, small: true),
                      SizedBox(
                        height: wide * size.height / size.width,
                        child: _Sheet(child: _PageThumb(widget.shelf, page, size)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      _now.every((tab) => tab != null)
                          ? tr('Edit tab')
                          : count == 1
                          ? tr('Mark page {number}', {
                              'number': widget.book.pages.indexOf(page) + 1,
                            })
                          : tr('Mark pages ({count})', {'count': count}),
                      style: _heading(context),
                    ),
                    Text(
                      tr(
                        'You’ll find it at the top, under “Marked”. In the journal it stays where it is.',
                      ),
                      style: theme.textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final colour in TabColour.values)
                _ColourTile(
                  colour,
                  on: colour == _colour,
                  onTap: () => setState(() => _colour = colour),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _word,
            maxLength: PageTab.longest,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _keep(),
            decoration: InputDecoration(
              labelText: tr('Word on the tab'),
              helperText: tr('You can leave it empty'),
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              spacing: 8,
              children: [
                for (final tab in _known)
                  _TabChip(
                    tab: tab,
                    field: true,
                    on: tab == _tab,
                    onTap: () => setState(() {
                      _colour = tab.colour;
                      _word.text = tab.word;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _keep,
            child: Text(_first == null ? tr('Put the tab on') : tr('Save')),
          ),
          if (_now.any((tab) => tab != null)) ...[
            const SizedBox(height: 4),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: colors.error),
              onPressed: () => Navigator.pop<({PageTab? tab})>(context, (tab: null)),
              child: Text(tr('Take the tab off')),
            ),
          ],
        ],
      ),
    );
  }
}

class _ColourTile extends StatelessWidget {
  const _ColourTile(this.colour, {required this.on, required this.onTap});

  final TabColour colour;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: _colourName(colour),
    child: Material(
      color: colour.color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(
          color: on ? Theme.of(context).colorScheme.onSurface : const Color(0xFF9A7B4F),
          width: on ? 3 : 1.4,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(
          dimension: 46,
          child: on ? const Icon(Icons.check_rounded, color: AppTheme.ink) : null,
        ),
      ),
    ),
  );
}
