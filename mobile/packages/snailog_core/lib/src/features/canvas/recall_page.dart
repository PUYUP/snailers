part of 'canvas_page.dart';

/// A page that's back: what someone told themselves then, the page as it is, and what now.
class BackPage extends ConsumerStatefulWidget {
  const BackPage(this.recall, {super.key});

  /// Which one, by its id.
  final String recall;

  @override
  ConsumerState<BackPage> createState() => _BackPageState();
}

class _BackPageState extends ConsumerState<BackPage> with _Makers, _OnShelf {
  Shelf get _shelf => _editor!.shelf;

  /// As it was when this was opened: what's done here changes it.
  Recall? _one;
  Book? _book;

  /// The page that was begun in answer to it.
  String? _answer;

  @override
  void _opened() => _find();

  @override
  void _arrived() {
    _find();
    super._arrived();
  }

  void _find() {
    final one = _shelf.recalls[widget.recall] ?? _one;
    _one = one;
    _book = one == null ? null : _shelf.bookOf(one.page);
  }

  DateTime get _day {
    final now = DateTime.now();
    return _one!.waiting(now) ?? _one!.lastBefore(now) ?? now;
  }

  /// This time it's done with. The way back.
  Future<Undo?> _settle() => _stored(context, () => _shelf.recall(_one!.but(seen: () => _day)));

  void _close() => context.canPop() ? context.pop() : context.go(Routes.canvas);

  Future<void> _enough() async {
    final one = _one!;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _settle();
    if (undo == null || !mounted) return;
    tell(one.yearly ? _seeYou(one) : tr('It stays in your journal as it is.'), undo);
    _close();
  }

  Future<void> _again() async {
    final asked = await _askWhen(context, _shelf, _one!.page, now: _one, again: true);
    final one = asked?.one;
    if (one == null || !mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.recall(one));
    if (undo == null || !mounted) return;
    tell(_seeYou(one), undo);
    await askToRing(ref);
    if (mounted) _close();
  }

  Future<void> _write() async {
    final one = _one!;
    if (OnPaper.item(one.page) case final item?) return _writeOnPaper(item);
    final leaf = await _shelf.read(one.page);
    if (!mounted) return;
    final empty = Recalls.emptied(leaf.things);
    // With nothing on it to take over there's nothing to choose.
    final alike = empty.isEmpty
        ? false
        : await _asked<bool>(
            (_) => _AnswerSheet(_editor!, Leaf(paper: leaf.paper, things: empty), _book!.size),
          );
    if (alike == null || !mounted) return;
    final tell = voiceOf(context);
    final made = await _stored(context, () => _shelf.answer(one.page, alike: alike, pro: _pro));
    if (made == null || !mounted) return;
    await _settle();
    if (made.short) tell(tr('Some washi stayed away: there isn’t enough of it left.'));
    if (mounted) setState(() => _answer = made.page);
  }

  /// To an empty form; what's made there is tied to this one as it's saved.
  Future<void> _writeOnPaper(String item) => context.push<void>(
    Routes.newItem(KindEnum.creation, module: ModuleEnum.journaling, answers: item),
  );

  @override
  Widget build(BuildContext context) {
    if (_answer case final answer?) return _ChainPage(answer, write: true);
    final one = _one;
    final paper = one == null ? null : OnPaper.item(one.page);
    // The form makes way for both beside each other, so it doesn't say when it's done.
    ref.listen(comingBackProvider, (_, _) {
      if (_editor != null) setState(_find);
    });
    final there = _editor != null && one != null && (_book != null || paper != null);
    return Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(
        backgroundColor: _table(context),
        title: Text(
          !there
              ? tr('Take me back here')
              : agoOn(_day, _shelf.fromDay(one)) ?? tr('Your page is back'),
        ),
        actions: [
          if (there)
            IconButton(
              tooltip: paper == null ? tr('Open in the journal') : tr('Open the journal'),
              onPressed: () => unawaited(_toPage(one.page)),
              icon: const Icon(Icons.auto_stories_outlined),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: _whenOpen((_) => there ? _body(one) : _gone()),
    );
  }

  Widget _gone() => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(
            tr('This page isn’t in a journal here any more.'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          FilledButton(onPressed: _close, child: Text(tr('Done'))),
        ],
      ),
    ),
  );

  Widget _body(Recall one) {
    final waits = one.waiting(DateTime.now()) != null;
    final chain = waits ? const <String>[] : _shelf.chainOf(one.page);
    return Column(
      children: [
        if (one.words.isNotEmpty) _Note(one),
        Expanded(
          child: switch (OnPaper.item(one.page)) {
            final item? => _PaperPhotos(item, gone: _gone()),
            null => Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
              child: InteractiveViewer(
                maxScale: 5,
                clipBehavior: Clip.none,
                child: Center(
                  child: _LivelyPage(
                    _shelf,
                    one.page,
                    _book!.size,
                    moves: one.things.toSet(),
                    key: ValueKey(_shelf.timesWritten(one.page)),
                  ),
                ),
              ),
            ),
          },
        ),
        _Panel(
          children: [
            if (waits)
              FilledButton.icon(
                onPressed: () => unawaited(_write()),
                icon: const Icon(Icons.edit_outlined),
                label: Text(tr('Write an answer')),
              )
            else if (chain.length > 1)
              FilledButton.icon(
                onPressed: () => unawaited(_toChain(chain.last)),
                icon: const Icon(Icons.compare_rounded),
                label: Text(tr('Then and now')),
              ),
            Row(
              spacing: 10,
              children: [
                // One that comes every year does so anyway.
                if (!one.yearly || !waits)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_again()),
                      icon: const Icon(Icons.history_rounded),
                      label: Text(tr('Remind me again'), textAlign: TextAlign.center),
                    ),
                  ),
                if (waits)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_enough()),
                      icon: const Icon(Icons.check_rounded),
                      label: Text(
                        one.yearly ? tr('Until next year') : tr('That’s enough'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _toChain(String page) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => _ChainPage(page)));
}

/// What can be done, below a page: as wide as a hand reaches on a tablet.
class _Panel extends StatelessWidget {
  const _Panel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: children,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The words somebody left for themselves, on a slip of paper above the page.
class _Note extends StatelessWidget {
  const _Note(this.one);

  final Recall one;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
    child: Transform.rotate(
      angle: -0.008,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.26,
        ),
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          elevation: 3,
          shadowColor: const Color(0x66462A0A),
          borderRadius: BorderRadius.circular(3),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (one.since case final since?)
                  Text(
                    tr('From you, {date}', {'date': wholeDate(since)}),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                Text(
                  one.words,
                  style: AppTheme.handwritten(
                    fontSize: one.words.length > 120 ? 21 : 26,
                    height: 1.12,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A page on which the things that brought it back move, like a bell that rings.
class _LivelyPage extends StatefulWidget {
  const _LivelyPage(this.shelf, this.page, this.size, {required this.moves, super.key});

  final Shelf shelf;
  final String page;
  final BookSize size;
  final Set<String> moves;

  @override
  State<_LivelyPage> createState() => _LivelyPageState();
}

class _LivelyPageState extends State<_LivelyPage> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  /// The page without them, they by themselves, and where they are.
  ui.Image? _still;
  ui.Image? _moving;
  Rect? _around;

  static const _patience = Duration(seconds: 6);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still == null) unawaited(_draw(MediaQuery.devicePixelRatioOf(context)));
    _begin();
  }

  void _begin() {
    if (_moving == null) return;
    MediaQuery.disableAnimationsOf(context) ? _time.stop() : unawaited(_time.repeat());
  }

  Future<void> _draw(double density) async {
    final _LivelyPage(:shelf, :page, :size, :moves) = widget;
    if (shelf.coming.contains(page)) {
      await shelf.onComing?.call(page).timeout(_patience, onTimeout: () {});
    }
    // Sharp from nearby too, on a tablet as well.
    final wide = math.min(1500, 560 * density).toDouble();
    final leaf = await shelf.read(page);
    final there = [
      for (final thing in leaf.things)
        if (moves.contains(thing.id)) thing,
    ];
    final (still, whole: _) = await shelf.thumbs.draw(
      page,
      size,
      wide,
      print: true,
      only: there.isEmpty ? null : (thing) => !moves.contains(thing.id),
    );
    final moving = there.isEmpty
        ? null
        : (await shelf.thumbs.draw(
            page,
            size,
            wide,
            bare: true,
            only: (thing) => moves.contains(thing.id),
          )).$1;
    if (!mounted) {
      still.dispose();
      moving?.dispose();
      return;
    }
    setState(() {
      _still = still;
      _moving = moving;
      _around = there.isEmpty
          ? null
          : there.map((thing) => thing.bounds).reduce((a, b) => a.expandToInclude(b));
    });
    _begin();
  }

  @override
  void dispose() {
    _time.dispose();
    _still?.dispose();
    _moving?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: widget.size.width / widget.size.height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Paper().color,
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [
          BoxShadow(color: Color(0x4D4A3420), blurRadius: 14, offset: Offset(0, 5)),
        ],
      ),
      child: switch (_still) {
        null => const Center(child: CircularProgressIndicator()),
        final still => ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: CustomPaint(
            painter: _LivelyPainter(
              _time,
              still,
              _moving,
              _around,
              widget.size.page,
              AppPalette.on(context).accent,
            ),
          ),
        ),
      },
    ),
  );
}

class _LivelyPainter extends CustomPainter {
  _LivelyPainter(this.time, this.still, this.moving, this.around, this.page, this.ray)
    : super(repaint: time);

  final Animation<double> time;
  final ui.Image still;
  final ui.Image? moving;
  final Rect? around;
  final Size page;
  final Color ray;

  @override
  void paint(Canvas canvas, Size size) {
    void draw(ui.Image image) => canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    draw(still);
    final (things, box) = (moving, around);
    if (things == null || box == null) return;
    final scale = size.width / page.width;
    final middle = box.center * scale;
    // Rings for a moment, and rests. Without movement only the rays are there.
    const rings = 0.5;
    final moves = time.isAnimating;
    final left = moves ? math.max(0.0, 1 - time.value / rings) : 0.0;
    final turn = left * 0.09 * math.sin(time.value / rings * math.pi * 7);
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(turn)
      ..scale(1 + left * 0.05)
      ..translate(-middle.dx, -middle.dy);
    draw(things);
    canvas.restore();
    final seen = moves ? math.min(1.0, left * 2.4) : 1.0;
    if (seen == 0) return;
    final line = Paint()
      ..color = ray.withValues(alpha: seen)
      ..strokeWidth = math.max(2, size.width * 0.008)
      ..strokeCap = StrokeCap.round;
    final (rx, ry) = (box.width / 2 * scale, box.height / 2 * scale);
    for (final degrees in const [-62, -38, -142, -118, 28, 152]) {
      final way = Offset.fromDirection(degrees * math.pi / 180);
      // On the edge of the box it's around, and a little beyond.
      final reach = math.min(rx / math.max(way.dx.abs(), 0.01), ry / math.max(way.dy.abs(), 0.01));
      final far = size.width * 0.02;
      canvas.drawLine(middle + way * (reach + far), middle + way * (reach + far * 2.8), line);
    }
  }

  @override
  bool shouldRepaint(_LivelyPainter old) =>
      old.still != still || old.moving != moving || old.ray != ray;
}

/// What the answer begins with: the washi and boxes of then, or nothing.
class _AnswerSheet extends StatefulWidget {
  const _AnswerSheet(this.editor, this.alike, this.size);

  final CanvasEditor editor;
  final Leaf alike;
  final BookSize size;

  @override
  State<_AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<_AnswerSheet> {
  bool _alike = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget pick(String title, String text, Leaf leaf, {required bool value}) {
      final on = value == _alike;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: colors.surfaceContainerHighest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: on ? colors.primary : Colors.transparent, width: 3),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() => _alike = value),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                child: Column(
                  children: [
                    LeafThumb(
                      leaf: leaf,
                      size: widget.size,
                      pictures: widget.editor.small,
                      news: widget.editor.smalls,
                      height: 128,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Write an answer'), style: _heading(context)),
          Text(
            tr('A new page in the same journal, tied to this one.'),
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                pick(
                  tr('The same layout'),
                  tr('Washi and boxes where they are, all else new'),
                  widget.alike,
                  value: true,
                ),
                pick(
                  tr('Empty paper'),
                  tr('From the beginning'),
                  Leaf(paper: widget.alike.paper),
                  value: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context, _alike), child: Text(tr('Begin'))),
        ],
      ),
    );
  }
}
