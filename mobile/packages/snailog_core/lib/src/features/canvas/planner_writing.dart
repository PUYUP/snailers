part of 'canvas_page.dart';

/// Where someone writes with a phone in hand: plain paper, as wide as the screen. It never moves
/// under the pen. Once the last line is nearly full and the pen rests, it goes to the top.
class _WritingSheet extends ConsumerStatefulWidget {
  const _WritingSheet({
    required this.pad,
    required this.pens,
    required this.sheet,
    required this.dot,
    required this.high,
    required this.from,
    required this.paper,
    required this.onDown,
    required this.onRest,
    this.isNote = false,
    this.style,
    this.seen,
    super.key,
  });

  final HandPad pad;
  final PenCase pens;
  final HandSheet sheet;

  /// How large one of its millimetres is, and how high all of it is.
  final double dot, high;

  /// How far down the top of it is to begin with.
  final double from;
  final Color paper;

  /// Whether its lines are those of a note, and not one line.
  final bool isNote;

  /// Of ink that has no colour of its own.
  final WordStyle? style;

  /// Another colour where that one can't be seen; only on dark paper.
  final Color Function(Color color)? seen;

  final VoidCallback onDown;

  /// Something was written, or rubbed out.
  final VoidCallback onRest;

  /// How far what's written is from its sides.
  static const inset = 12.0;

  @override
  ConsumerState<_WritingSheet> createState() => _WritingSheetState();
}

class _WritingSheetState extends ConsumerState<_WritingSheet>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// What's at the top, in its millimetres.
  late final _top = AnimationController.unbounded(vsync: this, value: widget.from);
  late final Phone _phone;
  Timer? _goes;

  // What the fingers and the pen do here.
  final Map<int, Offset> _at = {};
  int? _pen;
  _Ing _ing = _Ing.nothing;
  double _far = 0;

  /// Of a sheet that's moved: where that began, and what was at the top then.
  double _held = 0, _before = 0;
  Rect? _told;

  HandPad get _pad => widget.pad;
  double get _shown => widget.high / widget.dot;
  double get _end => widget.sheet.endOf(_pad.strokes);

  /// How high another line is, as large as the last one is written.
  double get _line => widget.sheet.highOf(_pad.strokes);

  /// With the last line at the top the others are free; and there's room for one at least.
  double get _free => math.max(0, math.max(_end - _line, _end + _line * 1.02 - _shown));
  double get _most => math.max(_free, _end - _line * 0.4);

  @override
  void initState() {
    super.initState();
    _phone = ref.read(phoneProvider);
    WidgetsBinding.instance.addObserver(this);
    _pad.addListener(_padChanged);
  }

  @override
  void didUpdateWidget(_WritingSheet old) {
    super.didUpdateWidget(old);
    if (identical(old.sheet, widget.sheet)) return;
    // Another line, or a screen that was turned.
    _goes?.cancel();
    _rest();
    _top.value = widget.from;
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pad.removeListener(_padChanged);
    _goes?.cancel();
    _top.dispose();
    unawaited(_phone.edges(null));
    super.dispose();
  }

  /// Rubbed out, or taken back: what's left is still to be seen.
  void _padChanged() {
    if (_ing == _Ing.nothing && _top.value > _most + 0.01 && !_top.isAnimating) reveal(_free);
  }

  void reveal(double from) {
    final to = from.clamp(0.0, _most);
    if ((to - _top.value).abs() < 0.01) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _top.value = to;
      return;
    }
    unawaited(
      _top.animateTo(to, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic),
    );
  }

  /// How full the last line is.
  double get _full => widget.sheet.filled(_pad.strokes, widget.sheet.lastOf(_pad.strokes));

  /// The pen rests: with the last line nearly full there's room again below it. In a note any line
  /// can be the end of something.
  void _goOn() {
    if (!mounted || _pad.isBusy || _ing != _Ing.nothing) return;
    if (_end + _line * 0.9 <= _top.value + _shown) return;
    if (_full >= 0.6) return reveal(_free);
    if (widget.isNote) _goes = Timer(const Duration(seconds: 1), _goNext);
  }

  void _goNext() {
    if (mounted && !_pad.isBusy && _ing == _Ing.nothing) reveal(_free);
  }

  Offset _mm(Offset at) =>
      Offset(at.dx - _WritingSheet.inset, at.dy) / widget.dot + Offset(0, _top.value);

  void _rest() {
    _at.clear();
    _pen = null;
    _ing = _Ing.nothing;
  }

  void _event(PointerEvent event) {
    switch (event) {
      case PointerDownEvent():
        _down(event);
      case PointerMoveEvent():
        _move(event);
      case PointerUpEvent():
        _up(event);
      case PointerCancelEvent():
        _pad.cancel();
        _rest();
    }
  }

  void _down(PointerDownEvent event) {
    final (pen, at) = (_isPen(event.kind), event.localPosition);
    if (pen) {
      widget.pens.sawPen();
      // The hand that holds it came first.
      if (_at.isNotEmpty) _pad.cancel();
      _rest();
      _pen = event.pointer;
    } else if (_pen != null) {
      return;
    }
    if (_at.length == 1 && (_ing == _Ing.writing || _ing == _Ing.rubbing) && _far > 30) {
      // The side of a hand, next to a finger that writes.
      return;
    }
    _at[event.pointer] = at;
    if (_at.length > 2) return;
    if (_at.length == 2) {
      _pad.cancel();
      return _hold(_Ing.pinching);
    }
    _goes?.cancel();
    _far = 0;
    if (!pen && widget.pens.hasPen && !widget.pens.withFinger) return _hold(_Ing.moving);
    widget.onDown();
    // It stays where it is now.
    if (_top.isAnimating) _top.stop();
    final pressure = pen ? _Stage._pressed(event) : null;
    if (widget.pens.erasing ||
        event.kind == PointerDeviceKind.invertedStylus ||
        _Stage._button(event)) {
      _ing = _Ing.rubbing;
      return _pad.rub(_mm(at), rubberOn(widget.dot));
    }
    _ing = _Ing.writing;
    _pad.begin(_mm(at), pressure: pressure);
  }

  void _hold(_Ing ing) {
    _top.stop();
    _ing = ing;
    _held = _middle;
    _before = _top.value;
  }

  double get _middle => _at.values.fold(0.0, (sum, one) => sum + one.dy) / _at.length;

  void _move(PointerMoveEvent event) {
    final before = _at[event.pointer];
    if (before == null) return;
    final at = event.localPosition;
    _at[event.pointer] = at;
    _far += (at - before).distance;
    switch (_ing) {
      case _Ing.writing:
        _pad.go(_mm(at), pressure: event.pointer == _pen ? _Stage._pressed(event) : null);
      case _Ing.rubbing:
        _pad.rub(_mm(at), rubberOn(widget.dot));
      case _Ing.moving || _Ing.pinching:
        _top.value = (_before - (_middle - _held) / widget.dot).clamp(0, _most);
      case _Ing.waiting || _Ing.nothing:
        break;
    }
  }

  void _up(PointerUpEvent event) {
    if (_at.remove(event.pointer) == null) return;
    if (event.pointer == _pen) _pen = null;
    final ing = _ing;
    _ing = _Ing.nothing;
    switch (ing) {
      case _Ing.writing:
        _pad.end(_mm(event.localPosition));
        // At the very end of a line there's nothing more to come on it.
        _goes = Timer(Duration(milliseconds: _full > 0.86 ? 350 : 600), _goOn);
        widget.onRest();
      case _Ing.rubbing:
        if (_pad.rubbed()) widget.onRest();
      case _Ing.moving || _Ing.pinching:
        _at.clear();
      case _Ing.waiting || _Ing.nothing:
        break;
    }
  }

  /// A line can begin where a swipe back does.
  void _tellEdges() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final dots = MediaQuery.devicePixelRatioOf(context);
    final from = box.localToGlobal(Offset.zero) * dots;
    final at = Rect.fromLTWH(
      0,
      from.dy,
      MediaQuery.sizeOf(context).width * dots,
      box.size.height * dots,
    );
    if (at == _told) return;
    _told = at;
    unawaited(_phone.edges(at));
  }

  ui.Paragraph _say(String words, Color color, double room) =>
      (ui.ParagraphBuilder(
              ui.ParagraphStyle(
                fontFamily: 'packages/snailog_core/PlusJakartaSans',
                fontWeight: FontWeight.w600,
                // As large whatever the rows are.
                fontSize: HandBandPainter.fine * 16 / widget.dot,
                maxLines: 1,
                ellipsis: '…',
              ),
            )
            ..pushStyle(ui.TextStyle(color: color))
            ..addText(words))
          .build()
        ..layout(ui.ParagraphConstraints(width: room * HandBandPainter.fine));

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _tellEdges());
    final ink = PlanPage.inkOn(widget.paper);
    final room = widget.sheet.room;
    return Semantics(
      container: true,
      label: tr('What you write'),
      child: RawGestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        gestures: {
          _InkGesture: GestureRecognizerFactoryWithHandlers<_InkGesture>(
            () => _InkGesture((_) => true, _event),
            (one) => one.onEvent = _event,
          ),
        },
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(double.infinity, widget.high),
            painter: HandSheetPainter(
              _pad,
              widget.sheet,
              dot: widget.dot,
              inset: _WritingSheet.inset,
              top: _top,
              paper: widget.paper,
              edge: ink.withValues(alpha: 0.2),
              hint: _say(tr('Write here'), ink.withValues(alpha: 0.55), room),
              more: _say(tr('Go on here'), ink.withValues(alpha: 0.42), room),
              ink: widget.style?.color ?? ink,
              solid: widget.style?.solid ?? false,
              seen: widget.seen,
            ),
          ),
        ),
      ),
    );
  }
}

/// What's written on the line that's open, on the page as it will be there.
@visibleForTesting
class WrittenPainter extends CustomPainter {
  const WrittenPainter(this.words, this.dot);

  final Words words;

  /// How large a millimetre of the page is.
  final double dot;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(dot);
    paintThing(canvas, words, (_) => null);
  }

  @override
  bool shouldRepaint(WrittenPainter old) => !identical(old.words, words) || old.dot != dot;
}

/// Writing in a planner with a phone in hand: on a sheet at the bottom of the screen, with the
/// page above it, where the result is seen right away.
extension _OnSheet on _PlannerPageState {
  /// It lies down, or there's another app beside it: most of what there is to write with goes in
  /// one row.
  bool get _isLow {
    final media = MediaQuery.of(context);
    return !_tablet &&
        (media.size.width > media.size.height ||
            media.size.height - media.viewPadding.vertical - kToolbarHeight < 440);
  }

  /// How wide a line can be, how high each is about, and how many there's room for.
  ({double wide, double row, int rows}) _sheetSize({required bool note}) {
    final media = MediaQuery.of(context);
    final body = media.size.height - media.viewPadding.vertical - kToolbarHeight;
    final wide = media.size.width - media.viewPadding.horizontal - 20 - 2 * _WritingSheet.inset;
    // A pen writes smaller than a finger.
    final row = _pens.hasPen && !_pens.withFinger
        ? 60.0
        : _isLow
        ? 64.0
        : 74.0;
    final part = _isLow
        ? 0.5
        : note
        ? 0.46
        : 0.36;
    final rows = (body * part / row).floor().clamp(_isLow ? 1 : 2, note ? 5 : 4);
    return (wide: wide, row: row, rows: rows);
  }

  /// How far a row of the note goes, when there are [rows] of them.
  double _noteRoom(int rows) {
    final words = _seen!.out.lineAt(PlanPage.noteId, now: _wordsAt(PlanPage.noteId), rows: rows);
    return words == null ? 200 : HandLine(words, 0).room;
  }

  /// [rows] on a sheet for this screen: what's on it then.
  List<Stroke> _lay(_OnHand open, List<List<Stroke>> rows) {
    final note = open.slot == PlanPage.noteId;
    final size = _sheetSize(note: note);
    final page = note ? _noteRoom(rows.length) : null;
    var room = size.wide / (size.row / Hand.high);
    final square = HandSheet.isSquare(appLanguage.code);
    final usual = _pens.letters ?? usualHigh;
    var laid = HandSheet.of(rows, room, page: page, square: square, usual: usual);
    if (laid.needs > room) {
      // A word that's wider than the screen: all of it is smaller.
      room = laid.needs + 0.5;
      laid = HandSheet.of(rows, room, page: page, square: square, usual: usual);
    }
    final media = MediaQuery.of(context);
    open
      ..sheet = laid.sheet
      ..starts = laid.starts
      ..dot = size.wide / room
      ..high = size.row * size.rows
      ..folded = laid.strokes
      ..screen = (media.size, media.viewPadding);
    return laid.strokes;
  }

  /// What of the sheet to have at the top, for what's on [row] in the planner: as much of what
  /// was written last as there's room for, and a free line below that.
  double _seenFrom(_OnHand open, int row) {
    final (sheet, strokes) = (open.sheet!, _pad.strokes);
    final rows = sheet.rowsOf(strokes);
    if (rows.isEmpty) return 0;
    final isFull = sheet.filled(strokes, rows.length - 1) > 0.6;
    final end = rows.last.end + (isFull ? sheet.highOf(strokes) : 0);
    final from = math.max<double>(0, end - open.high / open.dot);
    final its = open.slot == PlanPage.noteId ? open.starts.elementAtOrNull(row) : null;
    return its == null || its >= rows.length ? from : math.min(from, rows[its].from);
  }

  /// What's on the sheet, in the rows that it has in the planner.
  void _fold(_OnHand open) {
    final (sheet, strokes) = (open.sheet!, _pad.strokes);
    if (identical(strokes, open.folded)) return;
    final had = open.rows;
    open.folded = strokes;
    if (identical(strokes, open.first)) {
      // Nothing was done to it, or it was taken back.
      open.rows = [...?open.entry.hand?.rows];
    } else if (open.slot == PlanPage.noteId) {
      final (:rows, :starts) = sheet.flowed(
        strokes,
        least: _seen!.out.noteRows,
        roomFor: _noteRoom,
      );
      open
        ..rows = rows
        ..starts = starts;
    } else {
      open.rows = [if (strokes.isNotEmpty) sheet.joined(strokes)];
    }
    final last = open.rows.length - 1;
    open.row = math.max(0, last);
    for (var row = last; row >= 0; row--) {
      if (row < had.length && Hand.alike(open.rows[row], had[row])) continue;
      open.row = row;
      break;
    }
  }

  /// What's on the sheet fits on it, also when the screen was turned since it was written.
  void _fits(_OnHand open) {
    final (sheet, strokes) = (open.sheet!, _pad.strokes);
    if (Hand.widthOf(strokes) > sheet.room + 2 * _WritingSheet.inset / open.dot) _layAgain(open);
  }

  void _layAgain(_OnHand open) {
    final untouched = identical(_pad.strokes, open.first);
    _fold(open);
    final strokes = _lay(open, open.rows);
    if (untouched) open.first = strokes;
    _again(() => _pad.show(strokes));
    open.from = _seenFrom(open, open.starts.length);
  }

  /// The line that's written on is seen with its hour or its box, as large as can be read.
  void _showLine(HandLine line, _OnHand open, {required bool again}) {
    final window = _lens.window;
    final rect = line.words.bounds;
    final left = open.slot == PlanPage.noteId ? rect.left : _leftOf(open.slot, rect);
    final most = (window.width - 24) / (math.max(1.0, rect.right - left) * _dot);
    final scale = (28 / (Hand.high * line.times * _dot)).clamp(1.0, math.max<double>(1, most));
    // With all that goes on below it, as far as there's room for that: then it's the end that's
    // seen.
    final note = open.slot == PlanPage.noteId;
    final more = note ? 0.0 : (_seen!.out.tallOf(open.slot) - Hand.high) * line.times * _dot;
    final y = line.onPage(Offset(0, Hand.high / 2)).dy * _dot;
    if (again) {
      final (top, end) = (y * _lens.scale + _lens.at.dy, (y + more) * _lens.scale + _lens.at.dy);
      if (top > window.height * (more > 0 ? 0.05 : 0.15) && end < window.height * 0.85) return;
    }
    final room = window.height * 0.3;
    final middle = more * scale / 2 <= room ? y + more / 2 : y + more - room / scale;
    unawaited(
      _lens.to(
        scale,
        Offset(12 - left * _dot * scale, window.height * 0.46 - middle * scale),
        still: _still,
      ),
    );
  }

  /// Whether a pen that's put down at [at] on the page begins to write there.
  bool _isToWrite(Offset at) {
    if (_seen == null || _closing || _slot != null) return false;
    final page = _onPage(at);
    final under = _lineUnder(page);
    return under != null && !under.typed && !_isToTap(page);
  }

  /// What the open line says, as it will be on the page.
  Words? get _written {
    final (open, seen) = (_onHand!, _seen!);
    final ink = _inkOf(open);
    if (_previewed case (:final rows, :final leaf, :final words)
        when identical(rows, open.rows) && identical(leaf, seen.leaf)) {
      return words;
    }
    final words = ink == null ? null : seen.out.inkAt(open.slot, ink, now: _wordsAt(open.slot));
    _previewed = (rows: open.rows, leaf: seen.leaf, words: words);
    return words;
  }

  List<Widget> _sheetOver(HandLine? line, double scale) {
    final seen = _seen!;
    if (line == null || _closing) return const [];
    final words = _written;
    return [
      Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(
            painter: HandBandPainter(
              line,
              scale,
              pad: _pad,
              color: seen.out.isDark ? null : const Color(0xFFFFE9BD).of(context),
              high: _onHand!.slot == PlanPage.noteId ? Hand.high : seen.out.tallOf(_onHand!.slot),
            ),
          ),
        ),
      ),
      if (words != null)
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(child: CustomPaint(painter: WrittenPainter(words, scale))),
          ),
        ),
    ];
  }

  // ------------------------------------------------------------------ below the page ----

  /// All there is to write with, and the sheet at the very bottom: nothing is under the hand
  /// there.
  Widget get _inkPanel {
    final open = _onHand!;
    final media = MediaQuery.of(context);
    if (open.screen != (media.size, media.viewPadding)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_onHand, open)) _layAgain(open);
      });
    }
    final seen = _seen!;
    return _SlidesUp(
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: SafeArea(
          top: false,
          maintainBottomViewPadding: true,
          minimum: const EdgeInsets.only(bottom: 10),
          child: ListenableBuilder(
            listenable: _pens,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isLow) _lowTools else ..._tools,
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                  child: _WritingSheet(
                    key: _sheetKey,
                    pad: _pad,
                    pens: _pens,
                    sheet: open.sheet!,
                    dot: open.dot,
                    high: open.high,
                    from: open.from,
                    paper: seen.out.look.paper,
                    isNote: open.slot == PlanPage.noteId,
                    style: _wordsAt(open.slot)?.style,
                    seen: seen.out.isDark ? seen.out.inkSeen : null,
                    onDown: _hush,
                    onRest: () {
                      open.changed = true;
                      _inkRests();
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

  bool get _hasBoth => _pens.hasPen || _pens.withFinger;

  Widget get _colours => ColourRow(
    chosen: _pens.colour,
    colors: _pens.pen.colours,
    height: 46,
    inset: 0,
    onColor: _pens.dip,
  );

  List<Widget> get _tools => [
    for (final (double top, Widget one) in [
      (
        6.0,
        Row(
          spacing: 8,
          children: [
            Expanded(child: _readRow()),
            if (_hasBoth) _FingerSwitch(_pens, wrapped: true),
          ],
        ),
      ),
      (2.0, _PenRow(_pens, marker: true)),
      (2.0, _colours),
      (
        4.0,
        Row(
          spacing: 6,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(fit: BoxFit.scaleDown, child: _linePills),
              ),
            ),
            ..._lineEnds,
          ],
        ),
      ),
    ])
      Padding(padding: EdgeInsets.fromLTRB(14, top, 14, 0), child: one),
  ];

  /// In one row, that goes along when there's more than fits.
  Widget get _lowTools => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
    child: Row(
      spacing: 14,
      children: [
        SizedBox(width: 268, child: _PenRow(_pens, marker: true)),
        SizedBox(width: 300, child: _colours),
        if (_hasBoth) _FingerSwitch(_pens, wrapped: true),
        _linePills,
      ],
    ),
  );

  Widget get _lowTitle => Row(
    spacing: 6,
    children: [
      Expanded(
        child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 15), child: _readRow()),
      ),
      ..._lineEnds,
    ],
  );
}

/// Comes up from below when it appears.
class _SlidesUp extends StatelessWidget {
  const _SlidesUp({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 0.0 : 0.4, end: 0.0),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    builder: (_, down, child) => FractionalTranslation(translation: Offset(0, down), child: child),
    child: child,
  );
}
