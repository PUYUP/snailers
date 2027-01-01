part of 'canvas_page.dart';

/// Words of one kind that can be written by hand once.
typedef _PennedGroup = ({String name, List<String> words, double least});

/// What's on the pages of a planner that looks like [look], without what's planned: the names of
/// days and months, figures and headings. In the order they're known in.
List<_PennedGroup> _pennedOn(PlanLook look) {
  final year = DateTime.now().year;
  final each = look.each;
  final days = {
    for (var month = 1; month <= 12; month++) ...[
      if (each == PlanEach.day && month == 1)
        for (var day = 4; day <= 10; day++) DateTime(year, 1, day),
      each.startOf(DateTime(year, month)),
      // A week can begin in another month, and say both of them.
      each.startOf(DateTime(year, month, 15)),
    ],
  };
  final found = <(String, String)>{
    // Also of a part that only has its heading when there's something in it.
    for (final section in PlanPage.headedOn(each))
      if (look.sections.contains(section))
        for (final word in PlanPage.piecesOf(look.nameOf(section))) ('title', word),
    for (final day in days)
      ...PlanPage(
        size: BookSize.a5.page,
        look: look,
        days: each == PlanEach.day
            ? [DayPlan(day)]
            : [for (final part in each.partsOf(day)) DayPlan(part)],
        strict: true,
      ).pennable,
  };
  bool isFigure(String word) => RegExp(r'^[0-9]$').hasMatch(word);
  final named = [
    for (var day = 0; day < 7; day++) ...[
      ...PlanPage.piecesOf(weekdayNames[day]),
      ...PlanPage.piecesOf(shortWeekday(day)),
      ...PlanPage.piecesOf(weekdayLetter(day)),
    ],
  ].map(Penned.keyOf).toSet();
  final seen = <String>{};
  List<String> only(bool Function(String role, String word) fits) => [
    for (final (role, word) in found)
      if (!isFigure(word) && fits(role, word) && seen.add(Penned.keyOf(word))) word,
  ];
  final headings = only((role, _) => role == 'title');
  final weekdays = only((_, word) => named.contains(Penned.keyOf(word)));
  // Those that are written out, the short ones, and what else there is in a date.
  final months = [
    for (final name in monthNames) ...PlanPage.piecesOf(name),
    for (var month = 1; month <= 12; month++) ...PlanPage.piecesOf(shortMonth(month)),
  ].map(Penned.keyOf).toList();
  int place(String word) => switch (months.indexOf(Penned.keyOf(word))) {
    < 0 => months.length,
    final at => at,
  };
  final dated = only((_, _) => true)..sort((a, b) => place(a).compareTo(place(b)));
  return [
    if (weekdays.isNotEmpty) (name: tr('Days of the week'), words: weekdays, least: 78.0),
    (name: tr('Figures'), words: [for (var one = 0; one < 10; one++) '$one'], least: 54.0),
    if (headings.isNotEmpty) (name: tr('Headings'), words: headings, least: 130.0),
    if (dated.isNotEmpty) (name: tr('Months'), words: dated, least: 96.0),
  ];
}

/// Writes days, figures and headings by hand, each of them once: for every page there is.
class _PennedPage extends ConsumerStatefulWidget {
  const _PennedPage(this.shelf, {required this.look, this.onUse});

  final Shelf shelf;
  final PlanLook look;

  /// The planner shows letters: has it show what's written here instead.
  final Future<void> Function()? onUse;

  @override
  ConsumerState<_PennedPage> createState() => _PennedPageState();
}

class _PennedPageState extends ConsumerState<_PennedPage> {
  late final PenCase _pens = ref.read(penCaseProvider);
  late final HandPad _pad = HandPad(_pens);
  late final _groups = _pennedOn(widget.look);
  late final List<String> _words = [for (final one in _groups) ...one.words];
  late final _life = AppLifecycleListener(onPause: () => unawaited(_keep()));
  late String _word = _words.firstWhere((one) => _handOf(one) == null, orElse: () => _words.first);
  final _cells = <String, GlobalKey>{};
  late bool _used = widget.onUse == null;

  Timer? _rests;
  bool _changed = false;
  Future<void> _keeping = Future.value();

  /// What writes now; and when a pen did last, for the hand that holds it.
  int? _pointer;
  bool _rubs = false;
  Duration? _penned;

  /// How wide the line is, in its millimetres: longer words need more.
  late double _room = _roomFor(_word);

  Hand? _handOf(String word) => widget.shelf.plans.pens[Penned.keyOf(word)];

  double _roomFor(String word) => math.max(
    15,
    math.max(
      word.characters.fold(5, (wide, one) => wide + (one.codeUnitAt(0) > 0x2E80 ? 9 : 4.3)),
      (_handOf(word)?.width ?? 0) + 3,
    ),
  );

  @override
  void initState() {
    super.initState();
    _life;
    _open(_word);
  }

  @override
  void dispose() {
    _rests?.cancel();
    _life.dispose();
    _pad.dispose();
    super.dispose();
  }

  void _open(String word) {
    _word = word;
    _room = _roomFor(word);
    _pad.open((slot: word, row: 0), _handOf(word)?.rows.first ?? const []);
  }

  /// Keeps what's on the pad, one after the other.
  Future<void> _keep() {
    _rests?.cancel();
    if (!_changed) return _keeping;
    _changed = false;
    final (word, strokes) = (_word, _pad.strokes);
    // In the colour of what it stands for, and without the room someone left before it.
    final first = strokes.fold(double.infinity, (left, one) => math.min(left, one.bounds.left));
    final hand = strokes.isEmpty
        ? null
        : Penned(
            word,
            Hand([
              [for (final one in strokes) one.shifted(Offset(0.4 - first, 0)).coloured(Hand.ink)],
            ]),
          );
    final change = {'penned ${Penned.idOf(word)}': hand?.toJson()};
    return _keeping = _keeping.then((_) async {
      await (mounted
          ? _stored(context, () => widget.shelf.plan(change))
          : widget.shelf.plan(change));
      if (mounted) setState(() {});
    });
  }

  void _rest() {
    _changed = true;
    _rests?.cancel();
    _rests = Timer(const Duration(milliseconds: 700), () {
      if (_pointer != null) return;
      unawaited(_keep());
      final wide = Hand.widthOf(_pad.strokes) + 3;
      if (wide > _room) setState(() => _room = wide);
    });
    setState(() {});
  }

  Future<void> _go(String word) async {
    if (word == _word) return;
    unawaited(_keep());
    setState(() => _open(word));
    final cell = _cells[word]?.currentContext;
    if (cell == null) return;
    await Scrollable.ensureVisible(
      cell,
      alignment: 0.6,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  /// The next one that isn't written yet; null when there's none.
  String? get _next {
    final at = _words.indexOf(_word);
    for (final one in _words.skip(at + 1).followedBy(_words.take(at))) {
      if (_handOf(one) == null) return one;
    }
    return null;
  }

  Future<void> _leave() async {
    await _keep();
    if (mounted) Navigator.pop(context);
  }

  void _turnBack({required bool again}) {
    final deed = _pad.turnBack(again: again);
    if (deed is! LineDeed) return;
    unawaited(HapticFeedback.selectionClick());
    if (deed.spot.slot != _word) unawaited(_go(deed.spot.slot));
    _pad.show(again ? deed.after : deed.before);
    _rest();
  }

  // ------------------------------------------------------------------------ the pad ----

  bool _takes(PointerDownEvent event) {
    if (_isPen(event.kind)) return true;
    // The side of the hand, next to a pen.
    final penned = _penned;
    return _pointer == null &&
        (penned == null || (event.timeStamp - penned).inMilliseconds.abs() > 2000);
  }

  /// On the line that's drawn [from] there, so many dots for a millimetre.
  void _write(PointerEvent event, Offset from, double dot) {
    final at = (event.localPosition - from) / dot;
    final pressure = _isPen(event.kind) ? _Stage._pressed(event) : null;
    if (event is PointerDownEvent) {
      if (_isPen(event.kind)) _pens.sawPen();
      _pad.cancel();
      _pointer = event.pointer;
      _rests?.cancel();
      _rubs =
          _pens.erasing || event.kind == PointerDeviceKind.invertedStylus || _Stage._button(event);
      return _rubs ? _pad.rub(at, rubberOn(dot)) : _pad.begin(at, pressure: pressure);
    }
    if (event.pointer != _pointer) return;
    if (_isPen(event.kind)) _penned = event.timeStamp;
    switch (event) {
      case PointerMoveEvent():
        _rubs ? _pad.rub(at, rubberOn(dot)) : _pad.go(at, pressure: pressure);
      case PointerUpEvent():
        _pointer = null;
        if (!_rubs) {
          _pad.end(at);
          _rest();
        } else if (_pad.rubbed()) {
          _rest();
        }
      case PointerCancelEvent():
        _pointer = null;
        _pad.cancel();
    }
  }

  Widget _paper(double high) {
    final look = widget.look;
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      key: const Key('pen-pad'),
      label: _word,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: look.paper,
          child: SizedBox(
            height: high,
            child: LayoutBuilder(
              builder: (context, box) => TweenAnimationBuilder(
                // Another word has its own size at once.
                key: ValueKey(_word),
                tween: Tween(end: math.min(box.maxWidth / _room, high / Hand.high)),
                duration: still ? Duration.zero : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                builder: (context, dot, _) {
                  // In the middle of it, with as much to the left as above.
                  final from = Offset(
                    math.min(16, (box.maxWidth - _room * dot).clamp(0, 16)),
                    (high - Hand.high * dot) / 2,
                  );
                  return RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: {
                      _InkGesture: GestureRecognizerFactoryWithHandlers<_InkGesture>(
                        () => _InkGesture(_takes, (_) {}),
                        (one) => one
                          ..takes = _takes
                          ..onEvent = (event) => _write(event, from, dot),
                      ),
                    },
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _PennedPainter(_pad, dot: dot, from: from, ink: look.main),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------------------------- the words ----

  Widget _cell(String word) {
    final (colors, look) = (Theme.of(context).colorScheme, widget.look);
    final on = word == _word;
    final hand = on
        ? (_pad.strokes.isEmpty
              ? null
              : Hand([
                  [for (final one in _pad.strokes) one.coloured(Hand.ink)],
                ]))
        : _handOf(word);
    return Semantics(
      key: _cells[word] ??= GlobalKey(),
      button: true,
      selected: on,
      label: hand == null ? word : '$word, ${tr('Written by hand')}',
      excludeSemantics: true,
      onTap: () => unawaited(_go(word)),
      child: CustomPaint(
        foregroundPainter: _CellEdge(
          on ? colors.primary : colors.outlineVariant,
          dashed: !on && hand == null,
          shown: on || hand == null,
        ),
        child: Material(
          color: hand != null || on ? look.paper : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => unawaited(_go(word)),
            child: SizedBox(
              height: 52,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: hand != null
                        ? InkPicture(hand, high: 44, color: look.main, ground: look.paper)
                        : Text(
                            word,
                            style: fontStyle(look.title).copyWith(
                              fontSize: 22,
                              color: on ? PlanPage.inkOn(look.paper) : colors.onSurfaceVariant,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _group(_PennedGroup group) {
    final count = group.words.where((one) => _handOf(one) != null).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(group.name, style: _heading(context))),
              Text(
                tr('{used} of {limit}', {'used': count, 'limit': group.words.length}),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final across = math.max(1, (box.maxWidth + 6) ~/ (group.least + 6));
              final wide = ((box.maxWidth + 6) / across - 6).floorToDouble();
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final one in group.words) SizedBox(width: wide, child: _cell(one))],
              );
            },
          ),
        ],
      ),
    );
  }

  /// All of it at once: the next word can be anywhere.
  Widget get _list => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Write it once, it’s on every page. What you haven’t written stays in letters.'),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (!_used)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _Pill(
                icon: Icons.draw_outlined,
                label: tr('Show my handwriting in this planner'),
                onTap: () => unawaited(() async {
                  await widget.onUse?.call();
                  if (mounted) setState(() => _used = true);
                }()),
              ),
            ),
          ),
        const SizedBox(height: 16),
        for (final one in _groups) _group(one),
      ],
    ),
  );

  Widget _desk({required bool beside}) {
    final colors = Theme.of(context).colorScheme;
    final tall = MediaQuery.sizeOf(context).height;
    final next = _next;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: beside
          ? BorderRadius.circular(24)
          : const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: ListenableBuilder(
            listenable: _pad,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Write “{word}”', {'word': _word}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _heading(context),
                      ),
                    ),
                    for (final (again, icon, label) in [
                      (false, Icons.undo_rounded, tr('Undo')),
                      (true, Icons.redo_rounded, tr('Redo')),
                    ])
                      IconButton(
                        tooltip: label,
                        onPressed: (again ? _pad.toRedo : _pad.toUndo) == null
                            ? null
                            : () => _turnBack(again: again),
                        icon: Icon(icon),
                      ),
                    IconButton(
                      tooltip: tr('Clear this row'),
                      onPressed: _pad.strokes.isEmpty
                          ? null
                          : () {
                              _pad.put(const []);
                              _rest();
                            },
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _paper(tall < 700 ? 112 : 148),
                const SizedBox(height: 8),
                _PenRow(_pens, marker: false),
                const SizedBox(height: 8),
                // What it does changes with what's on the pad, and so does how it looks.
                SizedBox(
                  height: 52,
                  child: _pad.strokes.isEmpty && next != null
                      ? OutlinedButton(
                          onPressed: () => unawaited(_go(next)),
                          child: Text(tr('Skip')),
                        )
                      : FilledButton(
                          onPressed: () => unawaited(next == null ? _leave() : _go(next)),
                          child: Text(
                            next == null ? tr('Done') : tr('Next: {word}', {'word': next}),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final beside = size.width > size.height && size.width >= 700;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Days and headings'))),
        body: beside
            ? SafeArea(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: _list),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(0, 0, 16, 16),
                      child: SizedBox(
                        width: math.min(440, size.width * 0.5),
                        child: SingleChildScrollView(child: _desk(beside: true)),
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                children: [
                  Expanded(child: _list),
                  _desk(beside: false),
                ],
              ),
      ),
    );
  }
}

/// The line a word is written on.
class _PennedPainter extends CustomPainter {
  _PennedPainter(this.pad, {required this.dot, required this.from, required this.ink})
    : super(repaint: pad);

  final HandPad pad;
  final double dot;
  final Offset from;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final foot = from.dy + Hand.foot * dot;
    canvas
      ..drawLine(
        Offset(14, foot),
        Offset(size.width - 14, foot),
        Paint()
          ..color = ink.withValues(alpha: 0.3)
          ..strokeWidth = 1.4,
      )
      ..save()
      ..translate(from.dx, from.dy)
      ..scale(dot);
    for (final one in [...pad.strokes, ?pad.now]) {
      paintHandStroke(canvas, one.coloured(Hand.ink), ink, solid: true);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PennedPainter old) =>
      old.pad != pad || old.dot != dot || old.from != from || old.ink != ink;
}

/// Around a word: dashes while it isn't written.
class _CellEdge extends CustomPainter {
  const _CellEdge(this.color, {required this.dashed, required this.shown});

  final Color color;
  final bool dashed;
  final bool shown;

  @override
  void paint(Canvas canvas, Size size) {
    if (!shown) return;
    final edge = Path()
      ..addRRect(
        RRect.fromRectAndRadius((Offset.zero & size).deflate(1), const Radius.circular(11)),
      );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = dashed ? 1.5 : 2.2
      ..color = color;
    if (!dashed) return canvas.drawPath(edge, paint);
    for (final part in edge.computeMetrics()) {
      for (var at = 0.0; at < part.length; at += 9) {
        canvas.drawPath(part.extractPath(at, at + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_CellEdge old) =>
      old.color != color || old.dashed != dashed || old.shown != shown;
}
