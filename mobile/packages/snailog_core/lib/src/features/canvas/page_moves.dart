part of 'canvas_page.dart';

/// Says at the bottom what was just done, with the way back.
void Function(String text, Undo undo) _undoneFrom(BuildContext context, Shelf shelf) {
  final messenger = ScaffoldMessenger.of(context);
  return (text, undo) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        duration: const Duration(seconds: 8),
        content: Text(text),
        action: SnackBarAction(
          label: tr('Undo'),
          onPressed: () => unawaited(() async {
            try {
              await undo();
            } on Object catch (error) {
              debugPrint('journal: not undone: $error');
              messenger.showSnackBar(SnackBar(content: Text(notKept)));
            }
            // For whatever is on the screen by then.
            shelf.arrived.value++;
          }()),
        ),
      ),
    );
}

/// Asks whether [pages], which have the [numbers], go to the bin: with what it means for others.
Future<bool> _sureToBin(BuildContext context, Shelf shelf, List<String> pages, List<int> numbers) {
  final one = pages.length == 1;
  final seen = pages.where((page) => shelf.postWith(page)?.isShown ?? false).length;
  final days = {'days': Moving.keeps.inDays};
  return surely(
    context,
    undo: true,
    title: one
        ? tr('Put page {number} in the bin?', {'number': numbers.single})
        : tr('Put {count} pages in the bin?', {'count': pages.length}),
    action: tr('Put in the bin'),
    points: [
      if (seen > 0)
        (
          Icons.public_off_rounded,
          one
              ? tr('It’s no longer in the feed either.')
              : tr('In the feed now: {count}. Others no longer see those.', {'count': seen}),
        ),
      (
        Icons.restore_from_trash_outlined,
        one
            ? tr('You can put it back for {days} days.', days)
            : tr('You can put them back for {days} days.', days),
      ),
    ],
  );
}

/// "Page 12 is in the bin.", and what else that means.
String _binned(List<int> numbers, {required bool shown}) => [
  numbers.length == 1
      ? tr('Page {number} is in the bin.', {'number': numbers.single})
      : tr('Pages in the bin: {count}.', {'count': numbers.length}),
  if (shown) tr('It’s no longer in the feed either.'),
].join(' ');

/// Throwing away, moving and copying pages, from wherever they're seen.
mixin _Moves<T extends ConsumerStatefulWidget> on ConsumerState<T>, _Makers<T> {
  Shelf get _moving => _maker.shelf;

  /// Into the bin, after asking: with what it means for others.
  Future<bool> _throw(Book book, List<String> pages) async {
    final numbers = [for (final page in pages) book.pages.indexOf(page) + 1];
    final shown = pages.any((page) => _moving.postWith(page)?.isShown ?? false);
    if (!await _sureToBin(context, _moving, pages, numbers) || !mounted) return false;
    final tell = _undoneFrom(context, _moving);
    final undo = await _stored(context, () => _moving.throwPages(pages));
    if (undo == null) return false;
    tell(_binned(numbers, shown: shown), undo);
    return true;
  }

  /// All of [book], after asking: that's a lot at once.
  Future<bool> _throwBook(Book book) async {
    final pages = book.pages.where((page) => _moving.changedAt(page) != null).length;
    final shown = book.pages.any((page) => _moving.postWith(page)?.isShown ?? false);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Put “{name}” in the bin?', {'name': book.name})),
        content: Text(
          [
            tr('Pages in it: {count}.', {'count': pages}),
            if (_moving.isPlanner(book)) tr('What’s planned, its habits and its moods go with it.'),
            if (_moving.plans.gatherersOf(book.id).any((one) => _moving.bookById(one) != null))
              tr('The planners that gather it don’t show it any more.'),
            tr('You can put it back for {days} days.', {'days': Moving.keeps.inDays}),
            if (shown) tr('It’s no longer in the feed either.'),
          ].join(' '),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Put in the bin')),
          ),
        ],
      ),
    );
    if (!(sure ?? false) || !mounted) return false;
    final tell = _undoneFrom(context, _moving);
    final undo = await _stored(context, () => _moving.throwBook(book));
    if (undo == null) return false;
    tell(tr('“{name}” is in the bin.', {'name': book.name}), undo);
    return true;
  }

  /// Asks where [pages] go to, or copies of them, and brings them there.
  Future<bool> _bring(Book book, List<String> pages, {required bool copy}) async {
    final tell = _undoneFrom(context, _moving);
    final done = await Navigator.push<(String, Undo)>(
      context,
      MaterialPageRoute(builder: (_) => _PlacePage(_maker, book, pages, copy: copy)),
    );
    if (done == null) return false;
    tell(done.$1, done.$2);
    return true;
  }
}

/// Some things that can be done, side by side and of one size.
class _Doings extends StatelessWidget {
  const _Doings(this.all, {this.ground});

  final List<(IconData, String, VoidCallback?)> all;
  final Color? ground;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          for (final (icon, label, onTap) in all)
            Expanded(
              child: Material(
                color: ground ?? colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: Opacity(
                    opacity: onTap == null ? 0.4 : 1,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 9),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 24, color: colors.onSurface),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              maxLines: 1,
                              // All of them alike, also the longest word.
                              textScaler: MediaQuery.textScalerOf(context)
                                  .clamp(maxScaleFactor: all.length > 3 ? 1 : 1.15),
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Where pages go to: which journal, and between which of its pages. They're lifted out of it
/// while that's chosen, so what's seen is how it's going to be.
class _PlacePage extends ConsumerStatefulWidget {
  const _PlacePage(this.editor, this.book, this.pages, {required this.copy});

  final CanvasEditor editor;

  /// Where they are now.
  final Book book;

  /// In the order they have there.
  final List<String> pages;
  final bool copy;

  @override
  ConsumerState<_PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends ConsumerState<_PlacePage> with _Makers {
  late Book _to = widget.book;

  /// The pages of [_to] that stay where they are, without the empty one that a new one is
  /// begun on; null until that's known.
  List<String>? _rest;

  /// Before which of those.
  int _at = 0;

  /// Where they are now, if that's one place.
  int? _now;
  bool _busy = false;
  ScrollController? _scroll;

  @override
  CanvasEditor get _maker => widget.editor;
  Shelf get _shelf => widget.editor.shelf;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final to = _to;
    final blank = await _shelf.blankOf(to);
    if (!mounted || to != _to) return;
    final all = [...to.pages.where((page) => page != blank)];
    final moved = widget.pages.toSet();
    final rest = widget.copy ? all : [...all.where((page) => !moved.contains(page))];
    int? now;
    var at = rest.length;
    if (to == widget.book) {
      if (widget.copy) {
        // Right after the last one that's copied.
        at = all.indexOf(widget.pages.last) + 1;
      } else {
        final first = all.indexOf(widget.pages.first);
        if (listEquals(all.skip(first).take(moved.length).toList(), widget.pages)) now = first;
        at = first;
      }
    }
    setState(() {
      _rest = rest;
      _now = now;
      _at = at;
    });
    // Once it's laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(jump: true));
  }

  Future<void> _other() async {
    final book = await chooseJournal(context, _shelf);
    if (book == null || !mounted || book == _to) return;
    setState(() {
      _to = book;
      _rest = null;
      // Another strip altogether.
      _scroll?.dispose();
      _scroll = null;
    });
    await _look();
  }

  // ---------------------------------------------------------------------- the strip ----

  static const _between = 14.0;
  double _wide = 100;

  /// The place in the middle of the strip.
  void _show({bool jump = false}) {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final position = scroll.position;
    final middle = _at * (_wide + _between) + _wide / 2 + 20 - position.viewportDimension / 2;
    final to = middle.clamp(position.minScrollExtent, position.maxScrollExtent);
    if (jump || (to - position.pixels).abs() > 1600) {
      scroll.jumpTo(to);
    } else {
      unawaited(
        scroll.animateTo(
          to,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _choose(int at, {bool jump = false}) {
    if (_busy) return;
    if (at != _at) unawaited(HapticFeedback.selectionClick());
    setState(() => _at = at);
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(jump: jump));
  }

  bool get _isNow => !widget.copy && _to == widget.book && _at == _now;

  String get _where {
    final count = _rest!.length;
    if (_isNow) return tr('Where it is now');
    if (_at == 0) return tr('At the start');
    if (_at == count) return tr('At the end');
    // By the numbers they have now.
    int number(int index) => _to.pages.indexOf(_rest![index]) + 1;
    return tr('Between page {one} and {two}', {'one': number(_at - 1), 'two': number(_at)});
  }

  // ------------------------------------------------------------------------ doing it ----

  Future<void> _bring() async {
    if (_busy) return;
    if (widget.copy && !_pro) {
      if (_shelf.lackingFor(widget.pages) case final roll?) {
        return _needsPro(
          tr('Not enough washi for a copy'),
          tr('A copy takes as much of {roll} again. With PRO it never runs out.', {
            'roll':
                '“${allRolls.where((one) => one.id == roll).firstOrNull?.name ?? tr('Your own')}”',
          }),
        );
      }
    }
    setState(() => _busy = true);
    final done = await _stored(context, () async {
      if (widget.copy) {
        final (_, undo) = await _shelf.copyPages(widget.pages, _to, _at);
        return undo;
      }
      return _shelf.movePages(widget.pages, _to, _at);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (done == null) return;
    final name = {'name': _to.name};
    Navigator.pop<(String, Undo)>(context, (
      switch ((widget.copy, _to == widget.book)) {
        (true, true) => tr('Copied.'),
        (true, false) => tr('Copied to “{name}”.', name),
        (false, true) => tr('Moved.'),
        (false, false) => tr('Moved to “{name}”.', name),
      },
      done,
    ));
  }

  String get _title {
    final number = widget.book.pages.indexOf(widget.pages.first) + 1;
    final count = {'count': widget.pages.length};
    return switch ((widget.copy, widget.pages.length)) {
      (true, 1) => tr('Copy page {number}', {'number': number}),
      (true, _) => tr('Copy pages ({count})', count),
      (false, 1) => tr('Move page {number}', {'number': number}),
      (false, _) => tr('Move pages ({count})', count),
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(hasEverythingProvider, (_, pro) => widget.editor.pro = pro);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rest = _rest;
    final many = _shelf.journals.length > 1 || !_shelf.journals.contains(_to);
    return Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(backgroundColor: _table(context), title: Text(_title)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Material(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: _JournalRow(
                widget.editor,
                _to,
                key: ValueKey(_to.id),
                change: many,
                onTap: many && !_busy ? _other : null,
              ),
            ),
          ),
          if (_to.size != widget.book.size)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Row(
                spacing: 8,
                children: [
                  const Icon(Icons.photo_size_select_large_rounded, size: 20),
                  Expanded(
                    child: Text(
                      tr('This journal has another size: what’s on the page is made to fit.'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: rest == null
                ? const Center(child: CircularProgressIndicator())
                : LayoutBuilder(builder: (context, box) => _strip(context, box, rest)),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rest != null) ...[
                    Text(
                      _where,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (rest.length > 6)
                      Slider(
                        max: rest.length.toDouble(),
                        value: _at.toDouble(),
                        semanticFormatterCallback: (_) => _where,
                        onChanged: _busy ? null : (at) => _choose(at.round(), jump: true),
                      )
                    else
                      const SizedBox(height: 10),
                    Row(
                      spacing: 10,
                      children: [
                        Expanded(
                          child: _Pill(
                            icon: Icons.first_page_rounded,
                            label: tr('At the start'),
                            on: _at == 0,
                            onTap: () => _choose(0),
                          ),
                        ),
                        Expanded(
                          child: _Pill(
                            icon: Icons.last_page_rounded,
                            label: tr('At the end'),
                            on: _at == rest.length,
                            onTap: () => _choose(rest.length),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: rest == null || _busy || _isNow ? null : _bring,
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : Icon(
                            widget.copy ? Icons.library_add_rounded : Icons.drive_file_move_rounded,
                          ),
                    label: Text(widget.copy ? tr('Copy here') : tr('Move here')),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _strip(BuildContext context, BoxConstraints box, List<String> rest) {
    final size = _to.size;
    // As large as there's room for, with a number below it.
    final number = MediaQuery.textScalerOf(context).scale(14) + 14;
    final high = math.min(box.maxHeight - number - 24, 250.0).clamp(60.0, 250.0);
    _wide = math.min(high * size.width / size.height, math.max(110, box.maxWidth * 0.37));
    final scroll = _scroll ??= ScrollController(
      initialScrollOffset: math.max(0, (_at - 1) * (_wide + _between)),
    );
    final count = rest.length + 1;
    return Center(
      child: SizedBox(
        height: _wide * size.height / size.width + number + 16,
        child: ListView.builder(
          controller: scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 8, 20 - _between, 8),
          itemExtent: _wide + _between,
          itemCount: count,
          itemBuilder: (context, index) {
            if (index == _at) {
              return Padding(
                padding: const EdgeInsets.only(right: _between),
                child: _Carried(
                  _shelf,
                  widget.pages,
                  widget.book.size,
                  copy: widget.copy,
                  label: number,
                ),
              );
            }
            final place = index < _at ? index : index - 1;
            final page = rest[place];
            return Padding(
              padding: const EdgeInsets.only(right: _between),
              child: _StripPage(
                number: _to.pages.indexOf(page) + 1,
                label: number,
                // On the side where the finger is.
                onPlace: (after) => _choose(after ? place + 1 : place),
                before: index < _at,
                child: _PageThumb(_shelf, page, size),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A page that stays: tapped, those that move go before it, or after it.
class _StripPage extends StatelessWidget {
  const _StripPage({
    required this.number,
    required this.label,
    required this.before,
    required this.onPlace,
    required this.child,
  });

  final int number;
  final double label;

  /// It's before the ones that move: tapped, they come nearer to the start.
  final bool before;
  final void Function(bool after) onPlace;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tr('Page {number}', {'number': number}),
    excludeSemantics: true,
    onTap: () => onPlace(!before),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Tapped on, they take its place: what's tapped is where they go.
      onTap: () => onPlace(!before),
      child: Column(
        children: [
          Expanded(child: _Sheet(child: child)),
          SizedBox(
            height: label,
            child: Center(
              child: Text(
                '$number',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Paper with something on it, lying on the table.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.child, this.edge});

  final Widget child;
  final Color? edge;

  @override
  Widget build(BuildContext context) => Material(
    color: const Paper().color,
    elevation: 3,
    shadowColor: const Color(0x884A3420),
    borderRadius: BorderRadius.circular(6),
    clipBehavior: Clip.antiAlias,
    child: Container(
      foregroundDecoration: edge == null
          ? null
          : BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: edge!, width: 3),
            ),
      constraints: const BoxConstraints.expand(),
      child: child,
    ),
  );
}

/// The pages that go somewhere, on a little pile.
class _Carried extends StatelessWidget {
  const _Carried(this.shelf, this.pages, this.size, {this.copy = false, this.label = 0});

  final Shelf shelf;
  final List<String> pages;
  final BookSize size;
  final bool copy;

  /// The room below it, that others have for a number.
  final double label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: tr('Here'),
      child: Column(
        children: [
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                if (pages.length > 1)
                  Transform.rotate(
                    angle: 0.06,
                    child: _Sheet(child: ColoredBox(color: colors.surfaceContainerHighest)),
                  ),
                Transform.rotate(
                  angle: pages.length > 1 ? -0.03 : 0,
                  child: _Sheet(edge: colors.primary, child: _PageThumb(shelf, pages.first, size)),
                ),
                if (pages.length > 1 || copy)
                  Positioned(
                    top: -6,
                    right: -6,
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: colors.primary,
                      child: pages.length > 1
                          ? Text(
                              '${pages.length}',
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontSize: pages.length > 99 ? 11 : 13,
                                fontWeight: FontWeight.w800,
                                color: colors.onPrimary,
                              ),
                            )
                          : Icon(Icons.add_rounded, size: 18, color: colors.onPrimary),
                    ),
                  ),
              ],
            ),
          ),
          if (label > 0)
            SizedBox(
              height: label,
              child: Center(
                child: Icon(Icons.arrow_drop_up_rounded, size: 26, color: colors.primary),
              ),
            ),
        ],
      ),
    );
  }
}
