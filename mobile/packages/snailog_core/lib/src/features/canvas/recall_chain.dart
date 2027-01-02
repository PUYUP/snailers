part of 'canvas_page.dart';

/// A page and what was written in answer to it, side by side; over the years that can be many.
class _ChainPage extends ConsumerStatefulWidget {
  const _ChainPage(this.page, {this.write = false});

  /// One of them: the one that's seen at the right.
  final String page;

  /// It was only just begun: to it first.
  final bool write;

  @override
  ConsumerState<_ChainPage> createState() => _ChainPageState();
}

class _ChainPageState extends ConsumerState<_ChainPage> with _Makers, _OnShelf {
  Shelf get _shelf => _editor!.shelf;
  List<String> _chain = const [];
  late String _right = widget.page;
  final _years = ScrollController();

  @override
  void _opened() {
    _look();
    if (widget.write) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_edit(widget.page)));
    }
  }

  @override
  void _arrived() {
    _look();
    super._arrived();
  }

  void _look() {
    _chain = _shelf.chainOf(widget.page);
    if (!_chain.contains(_right)) _right = _chain.lastOrNull ?? widget.page;
  }

  @override
  void dispose() {
    _years.dispose();
    super.dispose();
  }

  Future<void> _edit(String page) async {
    if (!mounted) return;
    await _toPage(page);
    if (mounted) setState(_look);
  }

  /// The one at the right, and the one before it.
  int get _at => math.max(_chain.length > 1 ? 1 : 0, _chain.indexOf(_right));

  /// What each of them is called in the row: its year, or more of it when that isn't enough.
  List<String> _names() {
    final days = [for (final page in _chain) _shelf.dayOf(page) ?? DateTime(1970)];
    for (final say in <String Function(DateTime day)>[
      (day) => '${day.year}',
      shortMonthOfYear,
      shortDay,
    ]) {
      final all = [...days.map(say)];
      if (all.toSet().length == all.length) return all;
    }
    return [for (final (index, _) in days.indexed) '${index + 1}'];
  }

  Recall? get _next => _shelf
      .recallsOn(_chain.last)
      .where((one) => one.nextAfter(DateTime.now()) != null)
      .firstOrNull;

  /// The last of them comes back as well.
  Future<void> _goOn() => _askRecall(_chain.last, now: _next);

  BookSize _sizeOf(String page) => _shelf.bookOf(page)?.size ?? BookSize.a5;

  Future<void> _large(String page) async {
    final edit = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _LargePage(_shelf, page, _sizeOf(page))),
    );
    if (edit ?? false) await _edit(page);
  }

  Future<void> _share() {
    final pages = _pair;
    final books = [for (final page in pages) _shelf.bookOf(page)!];
    final picture = _SideBySide(_shelf, [
      for (final (index, page) in pages.indexed)
        (page: page, size: books[index].size, text: _dayWords(page)),
    ]);
    return Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SharePage(
          name: tr('Then and now'),
          first: 0,
          chosen: const [0],
          items: [
            ShareItem(
              label: tr('Then and now'),
              aspectRatio: picture.ratio,
              thumb: (_) => Image(image: picture, fit: BoxFit.cover),
              picture: (_) => picture,
              file: JournalPrint.fileName(books.last.name, 'jpg', page: 1),
              whole: () => picture.whole,
            ),
          ],
        ),
      ),
    );
  }

  List<String> get _pair => _chain.length < 2 ? _chain : [_chain[_at - 1], _chain[_at]];

  String _dayWords(String page) => switch (_shelf.dayOf(page)) {
    final day? => wholeDate(day),
    null => '',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: AppBar(backgroundColor: _table(context), title: Text(tr('Then and now'))),
    body: _whenOpen((_) => _chain.isEmpty ? const SizedBox.shrink() : _body(context)),
  );

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final pair = _pair;
    final next = _next;
    final names = _names();
    final last = _chain.last;
    return Column(
      children: [
        SingleChildScrollView(
          controller: _years,
          scrollDirection: Axis.horizontal,
          // The latest ones are what's looked for.
          reverse: _chain.length > 3,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Row(
            children: [
              for (final (index, page) in _chain.indexed) ...[
                _Year(
                  names[index],
                  on: pair.contains(page),
                  // With the one after it; the last one with the one before.
                  onTap: () =>
                      setState(() => _right = _chain[math.min(index + 1, _chain.length - 1)]),
                ),
                _Link(there: index < _chain.length - 1),
              ],
              _Year(
                next == null
                    ? '${DateTime.now().year + 1}'
                    : '${next.nextAfter(DateTime.now())!.year}',
                on: false,
                there: false,
                set: next != null,
                onTap: () => unawaited(_goOn()),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: ConstrainedBox(
                  // Beside each other, also where there's room for more.
                  constraints: BoxConstraints(
                    maxWidth: math.min(
                      1100,
                      10 +
                          box.maxHeight *
                              pair.fold(
                                0,
                                (sum, page) => sum + (_sizeOf(page).width / _sizeOf(page).height),
                              ),
                    ),
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      for (final (index, page) in pair.indexed)
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: _Side(
                                  _shelf,
                                  page,
                                  _sizeOf(page),
                                  onTap: () => unawaited(_large(page)),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                pair.length > 1 && index == 0
                                    ? tr('Then')
                                    : page == last
                                    ? tr('Now')
                                    : names[_chain.indexOf(page)],
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                _dayWords(page),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
          child: Text(
            tr('Tap a page to see it large.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
        ),
        _Panel(
          children: [
            FilledButton.icon(
              onPressed: () => unawaited(_goOn()),
              icon: const Icon(Icons.history_rounded),
              label: Text(
                next == null
                    ? tr('Go on next year')
                    : tr('Comes back on {day}', {'day': shortDay(next.nextAfter(DateTime.now())!)}),
                textAlign: TextAlign.center,
              ),
            ),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_share()),
                    icon: const Icon(Icons.ios_share_rounded),
                    label: Text(tr('Share'), textAlign: TextAlign.center),
                  ),
                ),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_toOwnJournal(_shelf.bookOf(last))),
                    icon: const Icon(Icons.auto_stories_outlined),
                    label: Text(tr('Open the journal'), textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _toOwnJournal(Book? book) async {
    if (book == null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => JournalPagesPage(book.id)),
    );
    if (mounted) setState(_look);
  }
}

/// One of the years in the row. One that's still to come has only an outline.
class _Year extends StatelessWidget {
  const _Year(
    this.name, {
    required this.on,
    required this.onTap,
    this.there = true,
    this.set = true,
  });

  final String name;
  final bool on;
  final bool there;

  /// The phone rings then; otherwise it's only a thought.
  final bool set;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = on ? colors.onPrimary : colors.onSurface;
    return Semantics(
      button: true,
      selected: on,
      label: there ? name : '$name, ${tr('Take me back here')}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on
            ? colors.primary
            : there
            ? colors.surfaceContainerLow
            : Colors.transparent,
        shape: StadiumBorder(
          side: there ? BorderSide.none : BorderSide(color: colors.primary, width: 1.6),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 44,
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 5,
              children: [
                if (!there)
                  Icon(
                    set ? Icons.notifications_active_outlined : Icons.add_rounded,
                    size: 17,
                    color: ink,
                  ),
                Text(
                  name,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.there});

  final bool there;

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 3,
    color: Theme.of(context).colorScheme.primary.withValues(alpha: there ? 1 : 0.35),
  );
}

class _Side extends StatefulWidget {
  const _Side(this.shelf, this.page, this.size, {required this.onTap});

  final Shelf shelf;
  final String page;
  final BookSize size;
  final VoidCallback onTap;

  @override
  State<_Side> createState() => _SideState();
}

class _SideState extends State<_Side> {
  /// Anew when something else is on it since.
  late (String, int) _of = _now;
  late _SharpPage _picture = _sharp;

  (String, int) get _now => (widget.page, widget.shelf.timesWritten(widget.page));
  _SharpPage get _sharp => _SharpPage(widget.shelf, widget.page, widget.size);

  @override
  void didUpdateWidget(_Side old) {
    super.didUpdateWidget(old);
    if (_of == _now) return;
    _of = _now;
    _picture = _sharp;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.shelf.nameOf(widget.page),
    child: AspectRatio(
      aspectRatio: widget.size.width / widget.size.height,
      child: Material(
        color: const Paper().color,
        elevation: 4,
        shadowColor: const Color(0x884A3420),
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Image(
            image: _picture,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const SizedBox.expand(),
          ),
        ),
      ),
    ),
  );
}

/// A page as large as the screen, to come close to with two fingers. Gives true to work on it.
class _LargePage extends StatefulWidget {
  const _LargePage(this.shelf, this.page, this.size);

  final Shelf shelf;
  final String page;
  final BookSize size;

  @override
  State<_LargePage> createState() => _LargePageState();
}

class _LargePageState extends State<_LargePage> {
  late final _picture = _SharpPage(widget.shelf, widget.page, widget.size);

  @override
  Widget build(BuildContext context) {
    final name = widget.shelf.nameOf(widget.page);
    return Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(
        backgroundColor: _table(context),
        title: Text(name.isEmpty ? pageDay(context, widget.shelf, widget.page) ?? '' : name),
        actions: [
          IconButton(
            tooltip: tr('Open in the journal'),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.auto_stories_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: InteractiveViewer(
          maxScale: 5,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: AspectRatio(
                aspectRatio: widget.size.width / widget.size.height,
                child: Image(image: _picture, filterQuality: FilterQuality.medium),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two pages beside each other with their days below them, in one picture.
// ignore: must_be_immutable
class _SideBySide extends ImageProvider<_SideBySide> {
  _SideBySide(this.shelf, this.pages);

  final Shelf shelf;
  final List<({String page, BookSize size, String text})> pages;
  bool whole = true;

  static const _high = 1400.0, _around = 60.0, _below = 110.0;

  double _wideOf(BookSize size) => _high * size.width / size.height;
  double get _width =>
      pages.fold(0.0, (sum, one) => sum + _wideOf(one.size)) + _around * (pages.length + 1);
  double get ratio => _width / (_high + _around + _below);

  @override
  Future<_SideBySide> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_SideBySide key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(_draw().then((image) => ImageInfo(image: image)));

  Future<ui.Image> _draw() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final all = Size(_width, _high + _around + _below);
    canvas.drawRect(Offset.zero & all, Paint()..color = const Color(0xFFF6EDE0));
    final images = <ui.Image>[];
    var left = _around;
    for (final (:page, :size, :text) in pages) {
      final wide = _wideOf(size);
      final (image, whole: whole) = await shelf.thumbs.draw(page, size, wide, print: true);
      images.add(image);
      this.whole &= whole;
      final at = Rect.fromLTWH(left, _around, wide, _high);
      canvas
        ..drawRect(
          at.shift(const Offset(0, 8)),
          Paint()
            ..color = const Color(0x554A3420)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
        )
        ..drawImageRect(
          image,
          Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
          at,
          Paint()..filterQuality = FilterQuality.medium,
        );
      final words = TextPainter(
        text: TextSpan(
          text: text,
          style: AppTheme.handwritten(fontSize: 64, height: 1, color: AppTheme.ink),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: wide);
      words
        ..paint(
          canvas,
          Offset(at.center.dx - words.width / 2, at.bottom + (_below - words.height) / 2),
        )
        ..dispose();
      left += wide + _around;
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(all.width.round(), all.height.round());
    picture.dispose();
    for (final one in images) {
      one.dispose();
    }
    return image;
  }
}
