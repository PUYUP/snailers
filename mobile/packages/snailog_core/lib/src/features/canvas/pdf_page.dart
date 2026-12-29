part of 'canvas_page.dart';

/// A journal to print or to give away: which pages of it, and the PDF of them.
class _PdfPage extends ConsumerStatefulWidget {
  const _PdfPage(this.editor, this.book, this.pages);

  final CanvasEditor editor;
  final Book book;

  /// Those with something on them, in order.
  final List<String> pages;

  @override
  ConsumerState<_PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends ConsumerState<_PdfPage> {
  final _button = GlobalKey();
  bool _cover = true;
  late RangeValues _range = RangeValues(1, widget.pages.length.toDouble());

  /// The page that's being made; null when none is.
  int? _making;

  /// Counts up when one is begun or stopped: an older one knows it's over by that.
  int _turn = 0;

  /// Made, and not to be made again as long as nothing else is chosen.
  XFile? _made;

  int get _first => _range.start.round();
  int get _last => _range.end.round();
  int get _count => _last - _first + 1 + (_cover ? 1 : 0);
  String get _name => JournalPrint.fileName(widget.book.name, 'pdf');

  @override
  void dispose() {
    _turn++;
    if (_making != null) _awake(false);
    super.dispose();
  }

  void _awake(bool on) => unawaited(WakelockPlus.toggle(enable: on).catchError((Object _) {}));

  void _say(String words) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(words)));
  }

  void _stop() {
    _turn++;
    _awake(false);
    setState(() => _making = null);
  }

  Future<void> _download() async {
    if (!ref.read(hasEverythingProvider)) return unawaited(context.push(Routes.pro));
    if (_made case final made?) return _hand(made);
    final turn = ++_turn;
    bool over() => !mounted || turn != _turn;
    setState(() => _making = 0);
    _awake(true);
    (XFile, List<int>)? result;
    try {
      result = await JournalPrint.pdf(
        widget.editor.shelf,
        widget.book,
        widget.pages.sublist(_first - 1, _last),
        cover: _cover,
        open: ref.read(openBookFileProvider),
        onPage: (at) {
          if (!over()) setState(() => _making = at);
        },
        stopped: over,
      );
    } on Object catch (error, trace) {
      debugPrint('Making the PDF failed: $error\n$trace');
      if (over()) return;
      _stop();
      return _say(tr('Couldn\'t make the book. Try again.'));
    }
    if (over() || result == null) return;
    _stop();
    final (made, missing) = result;
    if (missing.isNotEmpty) {
      final anyway = await _missing(missing);
      if (anyway == null || !mounted) return;
      if (!anyway) return _download();
    }
    _made = made;
    await _hand(made);
  }

  /// It's never handed over with a hole in it that nobody was told of.
  Future<bool?> _missing(List<int> at) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Something is missing')),
      content: Text(
        tr(
          'Not everything on these pages is on this phone yet: {pages}. Check your connection and try again.',
          {
            'pages': [
              for (final one in at)
                _cover && one == 0 ? tr('Cover') : '${one + _first - (_cover ? 1 : 0)}',
            ].join(', '),
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Use it anyway'))),
        FilledButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Try again'))),
      ],
    ),
  );

  Future<void> _hand(XFile pdf) async {
    final box = _button.currentContext?.findRenderObject() as RenderBox?;
    try {
      await ref.read(shareBookProvider)(
        pdf,
        _name,
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error) {
      debugPrint('Sharing the PDF failed: $error');
      _say(tr('Couldn\'t open the PDF. Try again.'));
    }
  }

  /// The page that's being made, or the first one there will be.
  Widget _sight() {
    final size = widget.book.size;
    final at = _making ?? 0;
    if (_cover && at == 0) return _Cover(widget.editor, widget.book, sharp: true, scale: 1);
    final page = widget.pages[_first - 1 + at - (_cover ? 1 : 0)];
    return DecoratedBox(
      decoration: const BoxDecoration(
        boxShadow: [BoxShadow(color: Color(0x294A301C), blurRadius: 10, offset: Offset(0, 4))],
      ),
      child: SizedBox.fromSize(size: size.page, child: _PageThumb(widget.editor.shelf, page, size)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final making = _making;
    final all = widget.pages.length;
    final strong = theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    return Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(backgroundColor: _table(context), title: Text(tr('Download as PDF'))),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: ExcludeSemantics(child: FittedBox(child: _sight())),
                    ),
                  ),
                  Text(
                    making == null
                        ? '${tr('Pages: {count}', {'count': _count})} · ${widget.book.size.label}'
                        : tr('Making page {x} of {count}', {'x': making + 1, 'count': _count}),
                    textAlign: TextAlign.center,
                    style: strong,
                  ),
                  const SizedBox(height: 12),
                  if (making == null) ...[
                    if (all > 1) ...[
                      Text(
                        tr('From page {first} to {last}', {'first': _first, 'last': _last}),
                        style: strong,
                      ),
                      RangeSlider(
                        values: _range,
                        min: 1,
                        max: all.toDouble(),
                        divisions: all - 1,
                        labels: RangeLabels('$_first', '$_last'),
                        onChanged: (range) => setState(() {
                          _range = range;
                          _made = null;
                        }),
                      ),
                    ],
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('With the cover'), style: strong),
                        value: _cover,
                        onChanged: (on) => setState(() {
                          _cover = on;
                          _made = null;
                        }),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      key: _button,
                      onPressed: _download,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 10,
                        children: [
                          Flexible(child: Text(tr('Download PDF'))),
                          if (!ref.watch(hasEverythingProvider)) const ProBadge(),
                        ],
                      ),
                    ),
                  ] else ...[
                    LinearProgressIndicator(
                      value: making / _count,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    const SizedBox(height: 10),
                    TextButton(onPressed: _stop, child: Text(tr('Stop'))),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
