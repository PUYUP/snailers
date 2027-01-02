part of 'canvas_page.dart';

/// A page that's seen: what's planned on it, and what lies there.
typedef _DaySeen = ({DateTime day, PlanPage out, Leaf leaf});

/// A line that's written on by hand.
class _OnHand {
  _OnHand({
    required this.slot,
    required this.entry,
    required this.rows,
    required this.row,
    required this.isDirect,
    this.lines = 1,
  }) : said = [if (rows.length < 2) entry.text else ...entry.text.split('\n')],
       _read = [if (entry.text.isNotEmpty) ...rows];

  final String slot;

  /// As it was when it was opened; or a new one.
  final PlanEntry entry;

  /// How many lines it has on the page, as it was opened.
  final int lines;

  /// What's in each row; of the one that's written on it's the pad that knows it.
  List<List<Stroke>> rows;
  int row;

  /// A pen just wrote there: nobody asked for the line, and nothing else has to be said of it.
  bool isDirect;

  /// What was read in each row, as far as it was; and the ink it was read from.
  final List<String> said;
  final List<List<Stroke>> _read;

  /// What it can say as well.
  List<String> others = const [];

  /// There's ink that isn't kept yet.
  bool changed = false;

  /// As it was before the first change was kept.
  Undo? back;

  /// Letters that were there: what's written is in their place.
  String get typed => entry.hand == null ? entry.text : '';

  String saidIn(int row) => row < said.length ? said[row] : '';

  /// [text] is what it says in [row], where [ink] is.
  void says(int row, String text, List<Stroke> ink) {
    while (said.length <= row) {
      said.add('');
    }
    while (_read.length <= row) {
      _read.add(const []);
    }
    said[row] = text;
    _read[row] = ink;
  }

  /// Whether that's what was read there, and not something written since.
  bool isRead(int row, List<Stroke> ink) =>
      !ink.any(HandReader.isRead) ||
      saidIn(row).isNotEmpty && row < _read.length && Hand.alike(_read[row], ink);

  /// All of it, if all of it was read.
  String textOf(Hand hand) {
    final all = [for (var row = 0; row < hand.rows.length; row++) saidIn(row)];
    for (final (row, strokes) in hand.rows.indexed) {
      if (!isRead(row, strokes)) return '';
    }
    return all.join('\n').trim();
  }

  // ---- With a phone in hand it's written on a sheet, and its rows come from that.

  HandSheet? sheet;

  /// How large a millimetre of the sheet is, and how high all of it is.
  double dot = 1, high = 0;

  /// How far down the top of it is to begin with, and where each of [rows] begins.
  double from = 0;
  List<int> starts = const [];

  /// What was on it when it was opened: as long as that's there, [rows] are what they were.
  List<Stroke> first = const [];

  /// What [rows] were made of last.
  List<Stroke>? folded;

  /// The screen it was made for.
  (Size, EdgeInsets)? screen;
}

/// What the fingers and the pen on the page are doing.
enum _Ing { nothing, waiting, writing, rubbing, moving, pinching }

class _Fingers {
  final Map<int, Offset> at = {};
  int? pen;
  Offset began = Offset.zero;
  Duration since = Duration.zero;
  _Ing ing = _Ing.nothing;

  /// The line it's on; none for the page itself.
  HandLine? line;

  /// Turned around, or with its button held.
  bool rubs = false;
  double far = 0;

  /// When a stroke on the line ended last.
  Duration? rested;

  // Of a page that's moved: what of it was held, and how it was then.
  Offset held = Offset.zero;
  double scale = 1, apart = 1, glide = 0;

  void rest() {
    at.clear();
    pen = null;
    line = null;
    ing = _Ing.nothing;
  }

  /// That line is closed. What just came down on another one goes on there.
  void leaveLine() {
    line = rested = null;
    if (ing == _Ing.writing || ing == _Ing.rubbing) ing = _Ing.nothing;
  }
}

/// Takes those pointers that are about ink, before anything else on the page can.
class _InkGesture extends OneSequenceGestureRecognizer {
  _InkGesture(this.takes, this.onEvent);

  bool Function(PointerDownEvent event) takes;
  ValueChanged<PointerEvent> onEvent;

  @override
  bool isPointerAllowed(PointerDownEvent event) => takes(event) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolvePointer(event.pointer, GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    onEvent(event);
    stopTrackingIfPointerNoLongerDown(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'ink';
}

/// A pen that goes along a line of the page, with a phone in hand, means to write there. Up or
/// down it moves the page, as a finger does.
class _PenToLine extends HorizontalDragGestureRecognizer {
  _PenToLine(this.takes)
    : super(supportedDevices: const {PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus}) {
    dragStartBehavior = DragStartBehavior.down;
  }

  bool Function(Offset at) takes;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      takes(event.localPosition) && super.isPointerAllowed(event);

  @override
  String get debugDescription => 'pen to line';
}

bool _isPen(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.stylus || kind == PointerDeviceKind.invertedStylus;

/// Writing in a planner by hand, on the page itself.
extension _ByHand on _PlannerPageState {
  /// So high a line has to be on the screen to write on it; and to do that well with a finger.
  static const _least = 30.0, _well = 76.0;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  /// How an entry is opened: as it was written, and where nothing is, as the last time.
  bool _isByHand(String slot) {
    // Who can't see the page hears what's there and types.
    if (MediaQuery.accessibleNavigationOf(context)) return false;
    final entry = _seen?.out.spots[slot]?.entry;
    return entry?.hand != null || (entry?.text.isEmpty ?? true) && _pens.byHand;
  }

  // --------------------------------------------------------------- where things are ----

  /// Where the page of [day] begins, on all of what's seen.
  Offset _originOf(DateTime day) => !_two || day == _first ? Offset.zero : Offset(_wideOf, 0);
  double get _wideOf => _lens.size.width / (_two ? 2 : 1);

  Offset _onAll(Offset window) => (window - _lens.at) / _lens.scale;

  /// A point of the window as one of the page, in millimetres.
  Offset _onPage(Offset window) => (_onAll(window) - _originOf(_day)) / _dot;

  /// The line that's written on.
  HandLine? get _line {
    final open = _onHand;
    if (open == null) return null;
    return _lineOf(open.slot, open.row, math.max(open.rows.length, open.row + 1));
  }

  HandLine? _lineOf(String slot, int row, [int rows = 1]) {
    final words = _seen?.out.lineAt(slot, now: _wordsAt(slot), rows: rows);
    return words == null ? null : HandLine(words, row);
  }

  double _highOf(HandLine line) => Hand.high * line.times * _dot * _lens.scale;

  /// How many rows of a note there are to write on.
  int _rowsOf(String slot) {
    if (slot != PlanPage.noteId) return 1;
    final there = _onHand?.slot == slot
        ? math.max(_onHand!.rows.length, _onHand!.row + 1)
        : _seen!.out.spots[slot]?.entry?.hand?.rows.length ?? 0;
    return math.max(_seen!.out.noteRows, there);
  }

  /// The line that [page] is on, if it's on one; [typed] when there are letters on it.
  ({HandSpot spot, bool typed})? _lineUnder(Offset page) {
    final seen = _seen;
    if (seen == null) return null;
    ({HandSpot spot, bool typed})? best;
    var least = double.infinity;
    for (final MapEntry(key: slot, value: spot) in seen.out.spots.entries) {
      final rows = _rowsOf(slot);
      final line = _lineOf(slot, 0, rows);
      if (line == null) continue;
      final at = line.from(page);
      if (at.dx < line.band.left || at.dx > line.band.right) continue;
      final row = (at.dy / Hand.high).floor().clamp(0, rows - 1);
      // What goes on below its line is all of it that line.
      final more = seen.out.tallOf(slot) - Hand.high;
      final down = at.dy - row * Hand.high - (at.dy - Hand.high / 2).clamp(0.0, more);
      if (down < line.band.top || down > line.band.bottom) continue;
      final away = (down - Hand.high / 2).abs();
      if (away >= least) continue;
      least = away;
      final entry = spot.entry;
      best = (
        spot: (slot: slot, row: row),
        typed: entry != null && entry.hand == null && entry.text.isNotEmpty,
      );
    }
    return best;
  }

  /// Something else is there that does something: a box, an hour, a face.
  bool _isToTap(Offset page) {
    for (final one in _within(_seen!)) {
      if (const {'say', 'rule', 'task', 'line', 'note', 'under', 'grid'}.contains(roleOf(one.id))) {
        continue;
      }
      final at = one.pose.inside(page);
      if (at.dx.abs() <= one.size.width / 2 &&
          at.dy.abs() <= one.size.height / 2 &&
          _doing(one) != null) {
        return true;
      }
    }
    return false;
  }

  // ---------------------------------------------------------------- opening a line ----

  /// [called] when someone asked for the line: a pen that just writes there doesn't move the
  /// page.
  void _beginInk(HandSpot spot, {bool called = true}) {
    final seen = _seen;
    final at = seen?.out.spots[spot.slot];
    if (seen == null || at == null) return;
    // What was just written there may not be kept yet: it's the same entry still.
    final entry = _pendingInk[(seen.day, spot.slot)] ?? _entryAt(at, seen.day);
    final rows = [...?entry.hand?.rows];
    _focus.unfocus();
    if (!_isWindow) _cameFrom = _whereNow();
    _again(() {
      _slot = spot.slot;
      _onHand = _OnHand(
        slot: spot.slot,
        entry: entry,
        rows: rows,
        row: spot.row,
        isDirect: !called,
        lines: seen.out.linesOf(spot.slot),
      );
      _inWindow = !_tablet;
    });
    final open = _onHand!;
    if (_tablet) {
      _pad.open(spot, spot.row < rows.length ? rows[spot.row] : const []);
    } else {
      _pad.open((slot: spot.slot, row: 0), _lay(open, rows));
      open
        ..first = _pad.strokes
        ..from = _seenFrom(open, spot.row)
        ..row = math.max(0, math.min(spot.row, rows.length - 1));
    }
    if (_reader.model != HandModel.here) unawaited(_askForReader());
    if (!called) {
      _lens.glide.value = 0;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _onHand?.slot == spot.slot) _toLine();
    });
  }

  /// Another row of the note that's open.
  void _toRow(int row) {
    final open = _onHand!;
    if (open.sheet != null) return _sheetKey.currentState?.reveal(_seenFrom(open, row));
    if (row == open.row) return;
    _hush();
    _takeRow(open);
    _again(() => open.row = row);
    _pad.open((slot: open.slot, row: row), row < open.rows.length ? open.rows[row] : const []);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_onHand, open)) _toLine(again: true);
    });
  }

  /// What's on the pad goes back to its row.
  static void _keepRow(_OnHand open, List<Stroke> strokes) {
    while (open.rows.length <= open.row) {
      open.rows.add(const []);
    }
    open.rows[open.row] = strokes;
  }

  void _takeRow(_OnHand open) {
    if (open.sheet != null) return _fold(open);
    if (open.row < open.rows.length || _pad.strokes.isNotEmpty) _keepRow(open, _pad.strokes);
  }

  /// All that's written on [open] now, null for nothing.
  Hand? _inkOf(_OnHand open) {
    _takeRow(open);
    return Hand([...open.rows]).kept;
  }

  bool _isInked(_OnHand open) =>
      _pad.strokes.isNotEmpty ||
      _pad.now != null && !_pad.isFree ||
      open.entry.hand != null ||
      open.rows.any((row) => row.isNotEmpty);

  /// How near and where the page is now, where the window of it will be.
  ({double dot, Offset at})? _whereNow() {
    final box = _paperKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    return (
      dot: _dot * _lens.scale,
      at: box.localToGlobal(Offset.zero) + _lens.at - Offset(0, top),
    );
  }

  /// As near to the line that it can be written on well, with its hour or its box beside it.
  void _toLine({bool again = false}) {
    final (line, open) = (_line, _onHand);
    if (line == null || open == null) return;
    if (open.sheet != null) return _showLine(line, open, again: again);
    final high = Hand.high * line.times * _dot;
    final window = _lens.window;
    final now = high * _lens.scale;
    final fits = _tablet ? 44.0 : _well;
    final scale = again && now >= fits * 0.6
        ? _lens.scale
        : high >= fits && _tablet
        ? math.max(1.0, _lens.scale)
        : math.max(1.0, math.min(fits, window.height * 0.3) / high);
    final rect = line.words.bounds;
    final middle = line.onPage(Offset(0, Hand.high / 2));
    final left = open.slot == PlanPage.noteId ? rect.left : _leftOf(open.slot, rect);
    final from = Offset(left, middle.dy) * _dot + _originOf(_day);
    final at = Offset(
      _tablet && scale <= 1.02 ? _lens.at.dx : 12 - from.dx * scale,
      _tablet && scale <= 1.02 ? _lens.at.dy : window.height * 0.46 - from.dy * scale,
    );
    final end = Hand.widthOf(_pad.strokes);
    // On to where it ends, when that isn't seen.
    final seen = line.room - math.max(0.0, _hiddenOf(line, scale, _lens._within(scale, at).$2));
    final by = _pad.strokes.isEmpty || end < seen * 0.97 ? 0.0 : end - seen * 0.55;
    final pan = math.min(by, math.max(0.0, line.room - seen));
    unawaited(
      _lens.to(
        scale,
        at - Offset(pan * line.times * _dot * scale, 0),
        glide: by - pan,
        still: _still,
      ),
    );
  }

  /// How much of [line] is on the right of the window when the page is [scale] times as large and
  /// at [at], in its millimetres.
  double _hiddenOf(HandLine line, double scale, Offset at) {
    final end =
        (line.onPage(Offset(line.room, Hand.high / 2)) * _dot + _originOf(_day)) * scale + at;
    return (end.dx - (_lens.window.width - 10)) / (line.times * _dot * scale);
  }

  /// What was written last is near the end of what's seen: there's room again.
  void _goAlong() {
    final line = _line;
    if (line == null || _pad.strokes.isEmpty || _pad.isBusy || _pens.erasing) return;
    final glide = _lens.glide.value;
    final begins = line.from(_onPage(Offset(10, _lens.window.height / 2))).dx;
    final hidden = math.max(0.0, _hiddenOf(line, _lens.scale, _lens.at));
    final to = line.room - hidden;
    final from = math.max(0.0, begins);
    if (to - from < line.room * 0.15) return;
    final by = glided(_pad.strokes.last.bounds.right - glide, (from: from, to: to));
    if (by <= 0) return;
    final pan = math.min(by, hidden);
    unawaited(
      _lens.to(
        _lens.scale,
        _lens.at - Offset(pan * line.times * _dot * _lens.scale, 0),
        glide: glide + by - pan,
        still: _still,
      ),
    );
  }

  /// The pen is put away. What's on the line is kept by who calls it.
  void _closeInk() {
    _hush();
    if (_onHand?.sheet?.lettersIn(_pad.strokes) case final high?) _pens.saw(high);
    _pad.open(null, const []);
    _onHand = null;
    _fingers.leaveLine();
  }

  /// Back to how the page was seen before someone wrote on it.
  Future<void> _leaveWindow() async {
    if (_tablet || !_inWindow) {
      _inWindow = false;
      return;
    }
    _again(() => _closing = true);
    final (scale, at) = _home ?? (1.0, Offset.zero);
    await _lens.to(scale, at, anywhere: true, still: _still);
    if (!mounted) return;
    _again(() {
      _closing = _inWindow = false;
      _home = null;
      _lens.put(1, Offset.zero);
      _lens.glide.value = 0;
    });
  }

  // --------------------------------------------------------------- pens and fingers ----

  Widget _inkLayer(Widget child) => RawGestureDetector(
    excludeFromSemantics: true,
    gestures: {
      _InkGesture: GestureRecognizerFactoryWithHandlers<_InkGesture>(
        () => _InkGesture(_takes, _inkEvent),
        (one) => one
          ..takes = _takes
          ..onEvent = _inkEvent,
      ),
      if (!_tablet)
        _PenToLine: GestureRecognizerFactoryWithHandlers<_PenToLine>(
          () => _PenToLine(_isToWrite),
          (one) => one
            ..takes = _isToWrite
            ..onStart = (at) {
              final under = _lineUnder(_onPage(at.localPosition));
              if (under != null) {
                unawaited(_write(under.spot.slot, row: under.spot.row, byHand: true));
              }
            },
        ),
    },
    // Where the whole window is for it, also beside the page: a word can go past its edge.
    behavior: _isWindow ? HitTestBehavior.opaque : null,
    child: child,
  );

  bool _takes(PointerDownEvent event) {
    if (_seen == null || _closing) return false;
    if (_onHand != null) return true;
    // On a phone it's written on a sheet.
    if (!_tablet) return false;
    final pen = _isPen(event.kind);
    if (!pen && !_pens.withFinger) return false;
    if (_two) return true;
    final page = _onPage(event.localPosition);
    if (_slot != null) {
      // The letters that are typed there: that's for the cursor.
      final typed = _wordsAt(_slot!);
      if (typed != null && typed.bounds.inflate(3).contains(page)) return false;
    }
    if (pen) return true;
    // A finger that writes still turns pages and scrolls where there's nothing to write on.
    final under = _lineUnder(page);
    if (under == null || under.typed || _isToTap(page)) return false;
    final line = _lineOf(under.spot.slot, 0);
    return line != null && _highOf(line) >= _least;
  }

  static double _pressed(PointerEvent event) => _Stage._pressed(event);

  void _inkEvent(PointerEvent event) {
    switch (event) {
      case PointerDownEvent():
        _inkDown(event);
      case PointerMoveEvent():
        _inkMove(event);
      case PointerUpEvent():
        _inkUp(event);
      case PointerCancelEvent():
        _pad.cancel();
        _looseNow.clear();
        _fingers.rest();
    }
  }

  void _inkDown(PointerDownEvent event) {
    final (f, pen, at) = (_fingers, _isPen(event.kind), event.localPosition);
    if (pen) {
      _pens.sawPen();
      // The hand that holds it came first.
      if (f.at.isNotEmpty) _pad.cancel();
      f
        ..rest()
        ..pen = event.pointer;
    } else if (f.pen != null) {
      return;
    }
    f.at[event.pointer] = at;
    if (f.at.length == 2) {
      if (f.ing == _Ing.writing && f.far > 30) {
        // The side of a hand, next to a finger that writes.
        f.at.remove(event.pointer);
        return;
      }
      _pad.cancel();
      _hold(_Ing.pinching);
      return;
    }
    if (f.at.length > 2) return;
    if (_tablet) _hush();
    _lens.still();
    f
      ..began = at
      ..since = event.timeStamp
      ..far = 0
      ..line = null
      ..rubs =
          _pens.erasing || event.kind == PointerDeviceKind.invertedStylus || _Stage._button(event)
      ..ing = _Ing.waiting;
    if (_two && !(_line != null && _isOn(_line!, _onPage(at), event.timeStamp))) {
      final day = _onAll(at).dx < _wideOf ? _first : _each.after(_first, 1);
      if (day != _day && _other?.day == day) {
        unawaited(_finish());
        _workOn(day);
      }
    }
    final line = _tablet ? _line : null;
    if (line == null || _pens.hasPen && !pen && !_pens.withFinger) return;
    final page = _onPage(at);
    if (!_isOn(line, page, event.timeStamp) || _isToTap(page)) return;
    f.line = line;
    _start(page, pen ? _pressed(event) : null);
  }

  /// Where [page] is for the pad: on the line, as far as that went along, or on the page.
  Offset _padAt(Offset page) => switch (_fingers.line) {
    final line? => line.from(page) + Offset(_lens.glide.value, 0),
    null => page,
  };

  /// Whether a pen that comes down at [page], at [time], goes on with [line]: also past its end,
  /// in the middle of a word. A moment later the line has gone along, and what's beside it is
  /// something else: another column, or the day next to this one.
  bool _isOn(HandLine line, Offset page, Duration time) {
    final (at, band) = (line.from(page), line.band);
    if (at.dy < band.top || at.dy > band.bottom || at.dx < band.left) return false;
    if (at.dx <= band.right) return true;
    final rested = _fingers.rested;
    return rested != null &&
        (time - rested).inMilliseconds < 900 &&
        _pad.strokes.isNotEmpty &&
        at.dx <= _pad.strokes.last.bounds.right - _lens.glide.value + 14;
  }

  void _start(Offset page, double? pressure) {
    final f = _fingers;
    if (f.rubs) {
      f.ing = _Ing.rubbing;
      return _rubAt(page);
    }
    f.ing = _Ing.writing;
    _pad.begin(_padAt(page), pressure: pressure, free: f.line == null);
  }

  void _hold(_Ing ing) {
    final f = _fingers;
    final all = f.at.values.toList();
    f
      ..ing = ing
      ..scale = _lens.scale
      ..glide = _lens.glide.value
      ..apart = all.length < 2 ? 1 : math.max(1, (all[0] - all[1]).distance)
      ..held = _onAll(all.length < 2 ? f.began : (all[0] + all[1]) / 2);
  }

  void _inkMove(PointerMoveEvent event) {
    final (f, at) = (_fingers, event.localPosition);
    final before = f.at[event.pointer];
    if (before == null) return;
    f.at[event.pointer] = at;
    f.far += (at - before).distance;
    final pen = event.pointer == f.pen;
    switch (f.ing) {
      case _Ing.writing:
        final page = _onPage(at);
        _pad.go(_padAt(page), pressure: pen ? _pressed(event) : null);
      case _Ing.rubbing:
        _rubAt(_onPage(at));
      case _Ing.moving || _Ing.pinching:
        _drag();
      case _Ing.waiting:
        if ((at - f.began).distance < (pen ? 2 : 7)) return;
        _decide(pen: pen, pressure: pen ? _pressed(event) : null);
        if (f.ing == _Ing.writing) {
          final page = _onPage(at);
          _pad.go(_padAt(page), pressure: pen ? _pressed(event) : null);
        }
      case _Ing.nothing:
        return;
    }
  }

  /// It's more than a tap: what it is depends on where it began.
  void _decide({required bool pen, double? pressure}) {
    final f = _fingers;
    if (!pen && !_pens.withFinger) return _hold(_Ing.moving);
    final page = _onPage(f.began);
    final under = _lineUnder(page);
    if (!_tablet) {
      // It only moves here, or a pen wants to write on another line.
      if (!pen || under == null || under.typed || under.spot.slot == _onHand?.slot) {
        return _hold(_Ing.moving);
      }
      f.ing = _Ing.nothing;
      return unawaited(_write(under.spot.slot, row: under.spot.row, byHand: true));
    }
    if (under != null && !under.typed) {
      final line = _lineOf(under.spot.slot, under.spot.row, _rowsOf(under.spot.slot));
      if (line != null && _highOf(line) < _least) {
        // Too small to write on: it's seen larger first.
        f.ing = _Ing.nothing;
        return unawaited(_write(under.spot.slot, row: under.spot.row, byHand: true));
      }
      if (_onHand?.slot == under.spot.slot) {
        _toRow(under.spot.row);
      } else if (!f.rubs || _seen!.out.spots[under.spot.slot]?.entry?.hand != null) {
        if (_slot != null) unawaited(_finish());
        _beginInk(under.spot, called: false);
      }
      f.line = _onHand?.slot == under.spot.slot ? _line : null;
      if (f.line case final line? when line.from(page).dy > line.band.bottom) {
        // Where it goes on below: its end is there to write at.
        f
          ..ing = _Ing.nothing
          ..line = null;
        _again(() => _onHand!.isDirect = false);
        return _toLine();
      }
    }
    if (f.line == null && !(Offset.zero & _book!.size.page).contains(page)) {
      // There's no paper there.
      f.ing = _Ing.nothing;
      return;
    }
    _start(page, pressure);
  }

  void _drag() {
    final f = _fingers;
    final all = f.at.values.toList();
    final two = all.length > 1;
    final at = two ? (all[0] + all[1]) / 2 : all.single;
    final scale = two
        ? (f.scale * (all[0] - all[1]).distance / f.apart).clamp(1.0, _Lens.most)
        : f.scale;
    final want = at - f.held * scale;
    _away = null;
    _lens.hold(scale, want);
    final line = _tablet ? _line : null;
    if (line == null) return;
    // Where the page doesn't go any further, what's written on the line does.
    final over = (want.dx - _lens.at.dx) / (line.times * _dot * scale);
    final most = math.max(0.0, Hand.widthOf(_pad.strokes) - line.room * 0.5);
    _lens.glide.value = (f.glide - over).clamp(0.0, math.max(f.glide, most));
  }

  void _rubAt(Offset page) {
    final f = _fingers;
    final dot = _dot * _lens.scale;
    if (f.line case final line?) _pad.rub(_padAt(page), rubberOn(dot * line.times));
    final near = rubberOn(dot);
    var did = false;
    for (final thing in _seen!.leaf.things) {
      if (thing is! Loose || isPlanned(thing.id) || thing.locked) continue;
      final now = _looseNow.containsKey(thing.id) ? _looseNow[thing.id] : thing;
      if (now == null) continue;
      final spot = now.pose.inside(page);
      final left = [
        for (final one in now.strokes)
          if (!one.touches(spot, near / now.pose.scale)) one,
      ];
      if (left.length == now.strokes.length) continue;
      _looseNow[thing.id] = left.isEmpty ? null : now.keeping(left);
      did = true;
    }
    if (did) _again();
  }

  void _inkUp(PointerUpEvent event) {
    final (f, at) = (_fingers, event.localPosition);
    if (f.at.remove(event.pointer) == null) return;
    final pen = event.pointer == f.pen;
    if (pen) f.pen = null;
    final page = _onPage(at);
    switch (f.ing) {
      case _Ing.writing:
        final line = f.line;
        f.rested = line == null ? null : event.timeStamp;
        if (line != null && f.far < 3 && !line.strict.contains(line.from(page))) {
          // Beside the line: on the next one, and not a dot.
          final under = _lineUnder(page);
          if (under != null && under.spot != _pad.spot) {
            _pad.cancel();
            f.ing = _Ing.nothing;
            return _tapped(page, _dot);
          }
        }
        if (_pad.end(_padAt(page)) != null) {
          _loosens = Timer(const Duration(milliseconds: 900), () => unawaited(_keepLoose()));
          if (_onHand != null) _inkRests();
        } else {
          _onHand?.changed = true;
          _inkRests();
        }
      case _Ing.rubbing:
        if (_pad.rubbed()) _onHand?.changed = true;
        if (_looseNow.isNotEmpty) unawaited(_keepRubbed());
        _inkRests();
      case _Ing.waiting:
        _tapped(page, _dot);
      case _Ing.moving:
        final way = at - f.began;
        final time = (event.timeStamp - f.since).inMilliseconds;
        // As anywhere else, a page is turned with a swipe.
        if (!_lens.isClose && way.dx.abs() > 60 && way.dx.abs() > way.dy.abs() * 2 && time < 700) {
          unawaited(_to(_each.after(_first, (way.dx < 0 ? 1 : -1) * (_two ? 2 : 1))));
        }
      case _Ing.pinching || _Ing.nothing:
        break;
    }
    f.ing = _Ing.nothing;
  }

  // --------------------------------------------------------- after something was written ----

  void _hush() {
    for (final one in [_glides, _reads, _keeps]) {
      one?.cancel();
    }
  }

  void _inkRests() {
    _again();
    _hush();
    final open = _onHand;
    if (open == null) return;
    if (open.sheet == null) {
      _glides = Timer(const Duration(milliseconds: 450), _goAlong);
    } else {
      final (row, seen) = (open.row, _seen!);
      _fold(open);
      final now = _roomy(seen);
      if (!identical(now, seen)) _again(() => _seen = now);
      if (open.row != row || !identical(now, seen)) _toLine(again: true);
    }
    _reads = Timer(const Duration(milliseconds: 650), () => unawaited(_readLine()));
    _keeps = Timer(const Duration(seconds: 2), () => unawaited(_keepInkNow()));
  }

  /// Without closing the line: the phone can be put away, or go out.
  Future<void> _keepInkNow() async {
    unawaited(_keepLoose());
    final open = _onHand;
    if (open == null || !open.changed) return _finishing;
    final ink = _inkOf(open);
    // With everything rubbed out there's more to come, or the line is closed.
    if (ink == null) return;
    open.changed = false;
    await _next(() => _keepInk(open, ink));
  }

  Future<void> _keepInk(_OnHand open, Hand? ink, {bool leaving = false}) async {
    final entries = _shelf.plans.entries;
    final there = _seen?.out.spots[open.slot]?.entry;
    final had = entries[open.entry.id] ?? (there?.id == open.entry.id ? there : null);
    if (ink == null) {
      // Nothing was written over those letters, or all of it was rubbed out.
      if (!leaving || had?.hand == null) return;
      return mounted ? await _drop(had!) : await _shelf.dropEntry(had!).then((_) {});
    }
    final same = Hand.same(ink, had?.hand);
    final text = open.textOf(ink);
    if (!same || text.isNotEmpty && text != had!.text) {
      final now = (had ?? open.entry).but(text: text, hand: () => ink);
      final undo = mounted
          ? await _stored(context, () => _shelf.putEntry(now))
          : await _shelf.putEntry(now);
      if (undo == null) {
        open.changed = true;
        return;
      }
      open.back ??= undo;
      if (mounted) await _look();
    }
    if (!leaving) return;
    if (open.back case final back? when open.typed.isNotEmpty && mounted) {
      _undoneFrom(context, _shelf)(
        tr('Your handwriting is there in place of “{text}”.', {'text': _cut(open.typed)}),
        back,
      );
    }
    if (text.isEmpty) unawaited(_readInk());
  }

  static String _cut(String text) =>
      text.length <= 40 ? text : '${text.substring(0, 39).trimRight()}…';

  /// What was drawn beside the lines stays on the page. Each of it once: what's on its way
  /// there already isn't taken along again.
  Future<void> _keepLoose() {
    _loosens?.cancel();
    return _loosely = _loosely.then((_) => _keepLooseNow(), onError: (_) => _keepLooseNow());
  }

  Future<void> _keepLooseNow() async {
    final (book, seen, strokes) = (_editor == null ? null : _book, _seen, _pad.loose);
    if (book == null || seen == null || strokes.isEmpty || _pad.isFree && _pad.now != null) return;
    final ink = Loose.drawn(freshId(), [
      for (final one in strokes)
        one.nib == Nib.marker ? one : one.coloured(seen.out.inkSeen(one.color)),
    ]);
    // Not kept, when the phone is full: it's tried again with the next one.
    if (!await _putLoose(book, seen.day, {ink.id: ink})) return;
    _pad.did(LooseDeed({ink.id: null}, {ink.id: ink}));
    _pad.loose = [
      for (final one in _pad.loose)
        if (!strokes.contains(one)) one,
    ];
    _again();
  }

  Future<void> _keepRubbed() async {
    final (book, seen, now) = (_book, _seen, {..._looseNow});
    if (book == null || seen == null) return;
    _pad.did(
      LooseDeed({
        for (final one in seen.leaf.things)
          if (now.containsKey(one.id)) one.id: one as Loose,
      }, now),
    );
    await _putLoose(book, seen.day, now);
    now.keys.forEach(_looseNow.remove);
    _again();
  }

  Future<bool> _putLoose(Book book, DateTime day, Map<String, Loose?> ink) async {
    var kept = false;
    await _next(() async {
      kept =
          await (mounted
              ? _stored(context, () => _shelf.putLoose(book, day, ink))
              : _shelf.putLoose(book, day, ink)) !=
          null;
      if (mounted) await _look();
    });
    return kept;
  }

  /// The page is left.
  void _endInk() {
    _hush();
    _loosens?.cancel();
    final (book, seen) = (_editor == null ? null : _book, _seen);
    if (book != null && seen != null && _pad.loose.isNotEmpty) {
      final ink = Loose.drawn(freshId(), _pad.loose);
      _shelf.putLoose(book, seen.day, {ink.id: ink}).ignore();
    }
    _pad.dispose();
  }

  /// Takes back what was done with the pen last, or with [again] does it once more; also on a
  /// line that's closed since.
  Future<void> _turnBack({bool again = false}) async {
    if (_pad.loose.isNotEmpty) await _keepLoose();
    final deed = _pad.turnBack(again: again);
    if (deed == null || !mounted) return;
    unawaited(HapticFeedback.selectionClick());
    switch (deed) {
      case LineDeed(:final spot, :final before, :final after):
        if (_pad.spot != spot) {
          await _write(spot.slot, row: spot.row, byHand: true);
          if (!mounted || _pad.spot != spot) return;
          // Its rows were others then.
          if (_onHand case final open? when open.sheet != null) {
            _again(() => open.sheet = open.sheet!.fresh);
          }
        }
        _pad.show(again ? after : before);
        if (_onHand case final open? when open.sheet != null) _fits(open);
        _onHand?.changed = true;
        _inkRests();
      case LooseDeed(:final before, :final after):
        final (book, seen) = (_book, _seen);
        if (book != null && seen != null) await _putLoose(book, seen.day, again ? after : before);
    }
  }

  // --------------------------------------------------------------------- reading it ----

  Future<void> _askForReader() async {
    final model = await _reader.look();
    if (model != HandModel.missing || !mounted) return;
    // Over Wi-Fi it comes by itself.
    if (await _reader.fetch() && mounted) {
      unawaited(_readLine());
      unawaited(_readInk());
    }
  }

  /// With [others] also what was read already: for what else it can say.
  Future<void> _readLine({bool others = false}) async {
    final open = _onHand;
    if (open == null) return;
    final strokes = _pad.strokes;
    _takeRow(open);
    final rows = [...open.rows];
    for (final (row, ink) in rows.indexed) {
      // On a sheet what comes after it can be otherwise as well.
      final isRead = open.sheet != null && open.isRead(row, ink);
      if (open.sheet == null ? row != open.row : isRead && (!others || row != open.row)) continue;
      final found = await _reader.read(ink, before: row == 0 ? '' : open.saidIn(row - 1));
      if (!mounted || !identical(_onHand, open)) return;
      if (!identical(strokes, _pad.strokes)) return;
      _again(() {
        open.others = found;
        if (!isRead) open.says(row, HandReader.best(found, said: open.saidIn(row)), ink);
      });
    }
  }

  static final Set<String> _tried = {};

  /// What nobody could read yet: the reader wasn't here, or it was written on another phone.
  Future<void> _readInk() async {
    if (_editor == null || !_shelf.plans.hasUnread) return;
    final model = await _reader.look();
    if (!mounted || model != HandModel.here) return;
    final shelf = _shelf;
    while (await shelf.readInk(_reader.readAll, tried: _tried) > 0 && mounted) {
      await _look();
    }
  }

  /// What the phone takes it for, to put that right.
  Future<void> _sayWhat() async {
    final open = _onHand;
    if (open == null) return;
    await _readLine(others: true);
    final ink = _inkOf(open);
    if (ink == null || !mounted) return;
    final said = open.textOf(ink);
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ReadAs(
        ink,
        said: said,
        others: ink.rows.length == 1 ? open.others : const [],
        ground: _seen!.out.look.paper,
      ),
    );
    if (text == null || !mounted || !identical(_onHand, open)) return;
    final rows = text.split('\n');
    _again(() {
      for (var row = 0; row < math.max(rows.length, open.said.length); row++) {
        // With other rows than there are of ink, all of it is said in the first.
        open.says(
          row,
          rows.length <= ink.rows.length
              ? rows.elementAtOrNull(row) ?? ''
              : row == 0
              ? rows.join(' ')
              : '',
          ink.rows.elementAtOrNull(row) ?? const [],
        );
      }
      open.others = [text, ...open.others.where((one) => one != text)];
    });
    final had = _shelf.plans.entries[open.entry.id] ?? open.entry;
    await _stored(context, () => _shelf.putEntry(had.but(text: text, hand: () => ink)));
    if (mounted) await _look();
  }

  // ---------------------------------------------------------------- what's at hand ----

  /// The line that [spot] is about, as it is after what's written on it was kept.
  Future<PlanSpot> _keptFirst(PlanSpot spot) async {
    final slot = _slot;
    if (_onHand == null || slot == null) return spot;
    final its = identical(_seen?.out.spots[slot], spot);
    await _finish();
    return its ? _seen?.out.spots[slot] ?? spot : spot;
  }

  /// On to the next line; from an empty one the pen is put away.
  Future<void> _nextLine() async {
    final (open, seen) = (_onHand, _seen);
    if (open == null || seen == null) return;
    if (_pad.strokes.isEmpty && open.typed.isEmpty) return _finish();
    if (open.slot == PlanPage.noteId) {
      // All of it is on the sheet.
      if (open.sheet != null) return _finish();
      // Twice as many rows as there are lines: closer than that nobody can read it.
      final most = math.min(Hand.mostRows, seen.out.noteRows * 2);
      return open.row + 1 < math.max(most, open.rows.length) ? _toRow(open.row + 1) : _finish();
    }
    final next = _PlannerPageState._after(open.slot, seen.out);
    final typed = next != null && (seen.out.spots[next]?.entry?.text.isNotEmpty ?? false);
    return next == null || typed && !_isByHand(next) ? _finish() : _write(next, byHand: true);
  }

  Future<void> _typeInstead() async {
    final slot = _slot;
    if (slot == null) return;
    _pens.byHand = false;
    await _write(slot, byHand: false);
  }

  /// Off the page: a line, or what's in one row of a note.
  Future<void> _binLine() async {
    final open = _onHand;
    if (open == null) return;
    if (open.slot != PlanPage.noteId) return _takeOff(open.slot);
    if (_pad.strokes.isEmpty) return;
    final sheet = open.sheet;
    _pad.put(sheet == null ? const [] : sheet.without(_pad.strokes, sheet.rowNow(_pad.strokes)));
    open.changed = true;
    _inkRests();
  }

  String get _dayTitle => spanInWords(context, _each, _day);

  List<Widget> get _inkActions => [
    if (!_tablet || _two)
      ..._turns
    else if (_close)
      IconButton(
        tooltip: tr('The whole page'),
        onPressed: () => unawaited(_lens.to(1, Offset.zero)),
        icon: const Icon(Icons.fit_screen_outlined),
      ),
  ];

  List<Widget> get _turns => [
    for (final (again, icon, label) in [
      (false, Icons.undo_rounded, tr('Undo')),
      (true, Icons.redo_rounded, tr('Redo')),
    ])
      ListenableBuilder(
        listenable: _pad,
        builder: (_, _) => IconButton(
          tooltip: label,
          onPressed: (again ? _pad.toRedo : _pad.toUndo) == null && (again || _pad.loose.isEmpty)
              ? null
              : () => unawaited(_turnBack(again: again)),
          icon: Icon(icon),
        ),
      ),
  ];

  /// What was read on the line, or what there is to know about that.
  Widget _readRow({bool short = false}) => ListenableBuilder(
    listenable: Listenable.merge([_reader, _pad]),
    builder: (context, _) {
      final open = _onHand;
      if (open == null) return const SizedBox();
      final said = open.saidIn(open.row);
      final (text, act) = switch (_reader.model) {
        _ when _pad.strokes.isEmpty => (
          open.typed.isEmpty
              ? tr('Nothing on this line yet')
              : tr('What you write comes in place of “{text}”', {'text': _cut(open.typed)}),
          null,
        ),
        HandModel.here when said.isNotEmpty => (
          tr('Read as “{text}”', {'text': said}),
          () => unawaited(_sayWhat()),
        ),
        HandModel.here => (tr('It’s read as soon as you pause'), null),
        HandModel.missing when _reader.isComing && _wanted => (
          tr('Your phone is learning to read it…'),
          null,
        ),
        HandModel.missing => (
          tr('To read it: download {count} MB once', {'count': HandReader.megabytes}),
          () {
            _again(() => _wanted = true);
            final tell = voiceOf(context);
            unawaited(
              _reader.fetch(now: true).then((here) {
                if (!mounted) return;
                _again(() => _wanted = false);
                if (!here) return tell(tr('It didn’t come. Try again in a while.'));
                unawaited(_readLine());
                unawaited(_readInk());
              }),
            );
          },
        ),
        _ => (
          said.isEmpty ? tr('Tap to say what it reads') : tr('Read as “{text}”', {'text': said}),
          () => unawaited(_sayWhat()),
        ),
      };
      return Semantics(
        button: act != null,
        liveRegion: true,
        child: InkWell(
          onTap: act,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: short ? MainAxisSize.min : MainAxisSize.max,
              children: [
                const SizedBox(width: 4),
                const Icon(Icons.text_fields_rounded, size: 20),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: act == null ? FontWeight.w500 : FontWeight.w700,
                    ),
                  ),
                ),
                if (act != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    _reader.model == HandModel.missing
                        ? Icons.download_rounded
                        : Icons.edit_outlined,
                    size: 18,
                  ),
                ],
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget get _linePills {
    final spot = _seen?.out.spots[_slot];
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        _Pill(
          icon: Icons.keyboard_outlined,
          label: tr('Type'),
          field: true,
          onTap: () => unawaited(_typeInstead()),
        ),
        if (spot != null) ..._pillsOf(spot),
      ],
    );
  }

  List<Widget> get _lineEnds => [
    IconButton(
      tooltip: _slot == PlanPage.noteId ? tr('Clear this row') : tr('Take this line off'),
      onPressed: () => unawaited(_binLine()),
      icon: const Icon(Icons.delete_outline_rounded),
    ),
    IconButton.filled(
      tooltip: !_tablet && _slot == PlanPage.noteId ? tr('Done') : tr('Done, next line'),
      style: AppTheme.mainIcon(context),
      onPressed: () => unawaited(_nextLine()),
      icon: const Icon(Icons.check_rounded),
    ),
  ];

  // ----------------------------------------------------------------- over the page ----

  /// What's under the pen, in the place of what's on the page there.
  List<Widget> _inkOver(double scale) {
    final (line, open, seen) = (_line, _onHand, _seen!);
    final asked = line != null && !open!.isDirect;
    if (!_tablet) return _sheetOver(line, scale);
    return [
      if (asked && !_closing)
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: HandBandPainter(
                line,
                scale,
                pad: _pad,
                color: seen.out.isDark ? null : const Color(0xFFFFE9BD).of(context),
                hint: _isInked(open) || open.typed.isNotEmpty ? null : _hint(line.room),
              ),
            ),
          ),
        ),
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: HandPadPainter(
                _pad,
                dot: scale,
                line: line,
                ink: line?.words.style.color ?? Hand.ink,
                solid: line?.words.style.solid ?? false,
                seen: seen.out.isDark ? seen.out.inkSeen : null,
                glide: _lens.glide,
              ),
            ),
          ),
        ),
      ),
    ];
  }

  ui.Paragraph _hint(double room) =>
      (ui.ParagraphBuilder(
              ui.ParagraphStyle(
                fontFamily: 'packages/snailog_core/PlusJakartaSans',
                fontWeight: FontWeight.w600,
                fontSize: HandBandPainter.fine * 3.4,
                maxLines: 1,
                ellipsis: '…',
              ),
            )
            ..pushStyle(
              ui.TextStyle(
                color: _seen!.out.isDark
                    ? const Color(0xB3FFFFFF)
                    : const Color(0xFF7A5A33).of(context),
              ),
            )
            ..addText(tr('Write here')))
          .build()
        ..layout(ui.ParagraphConstraints(width: room * HandBandPainter.fine));

  // ------------------------------------------------------------- the page in a window ----

  /// All there is below the bar at the top, with the page in it: as large as it can be on a
  /// tablet, as wide as a phone.
  Widget _windowOf(Book book, BoxConstraints box) {
    final page = book.size;
    final window = box.biggest;
    final tall = window.height + MediaQuery.viewInsetsOf(context).bottom - 20;
    final wide = _tablet
        ? math.min((window.width - 32) / (_two ? 2 : 1), tall * page.width / page.height)
        // Not wider than that when it lies down: of a page so large there'd be one line to see.
        : math.min(window.width, 560.0);
    final size = Size(wide * (_two ? 2 : 1), wide * page.height / page.width);
    final taller = _lens.window.height != window.height;
    _dot = wide / page.width;
    _lens.fit(size, window);
    if (_cameFrom case (:final dot, :final at)?) {
      _cameFrom = null;
      _home = (dot / _dot, at);
      _lens.put(dot / _dot, at);
    }
    if (taller && _slot != null) {
      // The keyboard came, or went: what's written is still to be seen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _slot == null) return;
        if (_onHand != null) return _toLine();
        if (_wordsAt(_slot!) case final words?) _closeTo(words);
      });
    }
    final pages = [
      if (_two && _other != null && _first != _day) _other!,
      _seen!,
      if (_two && _other != null && _first == _day) _other!,
    ];
    return GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (at) {
        final speed = at.primaryVelocity ?? 0;
        if (speed.abs() > 250) {
          unawaited(_to(_each.after(_first, (speed < 0 ? 1 : -1) * (_two ? 2 : 1))));
        }
      },
      child: _Magnified(
        _lens,
        onHand: () => _away = null,
        size: size,
        window: window,
        ink: _inkLayer,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          child: SizedBox(
            key: ValueKey(_two ? _first : _seen!.day),
            width: size.width,
            height: size.height,
            child: Stack(
              children: [
                for (final (index, one) in pages.indexed)
                  Positioned(
                    key: ValueKey(one.day),
                    left: wide * index,
                    top: 0,
                    child: _paper(one, wide),
                  ),
                if (pages.length == 2)
                  Positioned(
                    left: wide - 22,
                    top: 0,
                    width: 44,
                    height: size.height,
                    child: const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0x00785A3C), Color(0x38785A3C), Color(0x00785A3C)],
                          ),
                        ),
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

  /// A tablet: the page with the pens below it, or beside it when it lies down.
  Widget _desk(Widget Function(BuildContext, BoxConstraints) page, {Widget? bar}) {
    final more = _besides;
    final paper = Column(
      children: [
        Expanded(child: LayoutBuilder(builder: page)),
        if (more.isNotEmpty && MediaQuery.viewInsetsOf(context).bottom < 80)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: more),
          ),
        ?bar,
      ],
    );
    final tools = MediaQuery.viewInsetsOf(context).bottom >= 80
        ? null
        : _PenBar(
            _pens,
            down: _two,
            onAdd: () => unawaited(_add()),
            onDecorate: () => unawaited(_decorate()),
            turns: _turns,
          );
    return SafeArea(
      top: false,
      child: _two
          ? Row(
              children: [
                Expanded(child: paper),
                if (tools != null)
                  Padding(padding: const EdgeInsets.fromLTRB(0, 4, 14, 14), child: tools),
              ],
            )
          : Column(
              children: [
                Expanded(child: paper),
                if (tools != null)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 14), child: tools),
              ],
            ),
    );
  }

  /// What's said about the page that isn't on it.
  List<Widget> get _besides {
    final (book, seen) = (_book, _seen);
    if (book == null || seen == null || _slot != null) return const [];
    final today = dateOf(DateTime.now());
    final left = _day == _each.startOf(today)
        ? _shelf.plans.leftBefore(book.id, today)
        : const <PlanEntry>[];
    return [
      if (left.isNotEmpty)
        _Pill(
          icon: Icons.move_down_rounded,
          label: tr('Not done yet: {count}. Take to today', {'count': left.length}),
          onTap: () => unawaited(_takeAlong(left)),
        ),
      if (seen.out.isCut)
        _Pill(label: tr('Read the whole note'), onTap: () => unawaited(_writeNote())),
      if (seen.out.more > 0)
        _Pill(
          label: tr('{count} more on this day', {'count': seen.out.more}),
          onTap: () => unawaited(_list()),
        ),
    ];
  }

  /// The name of the planner and the days beside it, in one bar.
  Widget get _wideTitle => Row(
    children: [
      Flexible(child: Text(_book!.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      const SizedBox(width: 12),
      Expanded(
        flex: 3,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: _week(_book!),
          ),
        ),
      ),
    ],
  );

  /// On a tablet what there is to say about a line is at the top: the page has the rest.
  Widget get _inkTitle => Row(
    spacing: 8,
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 15),
            child: _readRow(short: true),
          ),
        ),
      ),
      _linePills,
      ..._lineEnds,
    ],
  );

  /// What there is to put on the page.
  Future<void> _add() async {
    await _finish();
    if (!mounted || _seen == null) return;
    final act = await _asked<VoidCallback>(
      (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (icon, label, act) in [
            (Icons.more_time_rounded, tr('Add a plan'), _new),
            (Icons.add_task_rounded, tr('Add a task'), _newTask),
            if (_each != PlanEach.year && _seen!.out.sections.contains(PlanSection.habit))
              (Icons.event_repeat_rounded, tr('Habits'), _habits),
          ])
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(icon),
              title: Text(label),
              onTap: () => Navigator.pop<VoidCallback>(sheet, act),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
    if (mounted) act?.call();
  }
}

/// What [entry] says, in letters or as it was written by hand.
class _Written extends StatelessWidget {
  const _Written(this.entry, {this.rows = 2, this.style, this.color});

  final PlanEntry entry;
  final int rows;
  final TextStyle? style;

  /// Of ink that has none.
  final Color? color;

  @override
  Widget build(BuildContext context) => switch (entry.hand) {
    null => Text(entry.text, maxLines: rows, overflow: TextOverflow.ellipsis, style: style),
    final hand => Semantics(
      label: entry.said,
      child: Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: Opacity(
          opacity: entry.done ? 0.6 : 1,
          child: InkPicture(hand, color: color, struck: entry.done),
        ),
      ),
    ),
  };
}

/// Handwriting on its own, as high as it says; as wide as there's room.
class InkPicture extends StatelessWidget {
  const InkPicture(
    this.hand, {
    this.high = 30,
    this.color,
    this.ground,
    this.struck = false,
    super.key,
  });

  final Hand hand;

  /// Of each row.
  final double high;
  final Color? color;

  /// What it's on; that of the app when it isn't said.
  final Color? ground;

  /// It's done: there's a line through it.
  final bool struck;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final colors = Theme.of(context).colorScheme;
      final dot = high / Hand.high;
      // What's too long for one row is on more of them, as on the page.
      final shown = hand.folded((box.maxWidth - 4) / dot).hand;
      final wide = math.max(1.0, shown.width) * dot + 4;
      final fits = math.min(1.0, box.maxWidth / wide);
      return CustomPaint(
        size: Size(wide * fits, high * shown.rows.length * fits),
        painter: _InkPicturePainter(
          shown,
          dot * fits,
          color ?? colors.onSurface,
          ground ?? colors.surface,
          struck: struck,
        ),
      );
    },
  );
}

class _InkPicturePainter extends CustomPainter {
  const _InkPicturePainter(this.hand, this.dot, this.color, this.ground, {this.struck = false});

  final bool struck;

  final Hand hand;
  final double dot;
  final Color color;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(dot);
    final dark = ground.computeLuminance() < 0.3;
    for (final row in hand.rows) {
      for (final marks in const [true, false]) {
        for (final one in row) {
          if ((one.nib == Nib.marker) != marks) continue;
          final seen = !dark || marks || one.color == Hand.ink
              ? one
              : one.coloured(PlanPage.seenOn(one.color, ground));
          paintHandStroke(canvas, seen, color);
        }
      }
      if (struck && row.isNotEmpty) {
        canvas.drawLine(
          const Offset(0, Hand.foot - 2.3),
          Offset(Hand.widthOf(row), Hand.foot - 2.3),
          Paint()
            ..color = color
            ..strokeWidth = 0.7,
        );
      }
      canvas.translate(0, Hand.high);
    }
  }

  @override
  bool shouldRepaint(_InkPicturePainter old) =>
      !identical(old.hand, hand) ||
      old.struck != struck ||
      old.dot != dot ||
      old.color != color ||
      old.ground != ground;
}

/// What handwriting was read as, to put that right. Gives the text; the ink stays as it is.
class _ReadAs extends StatefulWidget {
  const _ReadAs(this.hand, {required this.said, required this.others, required this.ground});

  final Hand hand;
  final String said;
  final List<String> others;
  final Color ground;

  @override
  State<_ReadAs> createState() => _ReadAsState();
}

class _ReadAsState extends State<_ReadAs> {
  late final _text = TextEditingController(text: widget.said);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) {
    final others = widget.others.where((one) => one != widget.said).take(4).toList();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Read as'), style: _heading(context)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: widget.ground,
              borderRadius: BorderRadius.circular(16),
            ),
            constraints: const BoxConstraints(maxHeight: 180),
            child: SingleChildScrollView(
              child: InkPicture(
                widget.hand,
                high: 44,
                color: PlanPage.inkOn(widget.ground),
                ground: widget.ground,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('ink-text'),
            controller: _text,
            autofocus: widget.said.isEmpty,
            minLines: 1,
            maxLines: widget.hand.rows.length > 1 ? 4 : 1,
            maxLength: widget.hand.rows.length > 1 ? _NotePage.most : 500,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('Write…'), counterText: ''),
            onSubmitted: (_) => _done(),
          ),
          if (others.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final one in others)
                  _Pill(label: one, field: true, onTap: () => setState(() => _text.text = one)),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(
            tr('This text is for reminders and for searching. Your handwriting stays as it is.'),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 14),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('Cancel')),
                ),
              ),
              Expanded(
                child: FilledButton(onPressed: _done, child: Text(tr('Save'))),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The pens as they look, with the colour they have.
class _PenPicture extends CustomPainter {
  const _PenPicture(this.pen, this.color, this.ink);

  final HandPen pen;
  final Color color;

  /// Of its outline.
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / 42);
    final edge = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round;
    void shape(List<double> points, Color color, {bool edged = true}) {
      final path = Path()..moveTo(points[0], points[1]);
      for (var i = 2; i < points.length; i += 2) {
        path.lineTo(points[i], points[i + 1]);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = color);
      if (edged) canvas.drawPath(path, edge);
    }

    const white = Color(0xFFFFFFFF);
    switch (pen) {
      case HandPen.pen:
        shape(const [12, 44, 12, 16, 18, 4, 24, 16, 24, 44], white);
        shape(const [15.5, 9, 18, 3, 20.5, 9], color, edged: false);
        canvas.drawRect(const Rect.fromLTRB(12.6, 20, 23.4, 25), Paint()..color = color);
      case HandPen.pencil:
        shape(const [12, 44, 12, 16, 18, 4, 24, 16, 24, 44], const Color(0xFFF6C667));
        shape(const [12, 16, 18, 4, 24, 16], const Color(0xFFF4E3CC));
        shape(const [15.7, 8.6, 18, 4, 20.3, 8.6], color, edged: false);
      case HandPen.brush:
        shape(const [13, 44, 13, 22, 23, 22, 23, 44], const Color(0xFFB9835A));
        final hair = Path()
          ..moveTo(12, 22)
          ..cubicTo(12, 15, 15, 13, 18, 3)
          ..cubicTo(21, 13, 24, 15, 24, 22)
          ..close();
        canvas
          ..drawPath(hair, Paint()..color = color)
          ..drawPath(hair, edge);
      case HandPen.marker:
        shape(const [10, 44, 10, 20, 26, 20, 26, 44], Color.lerp(color, white, 0.45)!);
        shape(const [13, 20, 13, 11, 23, 6, 23, 20], color);
    }
  }

  @override
  bool shouldRepaint(_PenPicture old) => old.pen != pen || old.color != color || old.ink != ink;
}

class _PenButton extends StatelessWidget {
  const _PenButton({
    required this.label,
    required this.on,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Material(
        color: on ? Theme.of(context).colorScheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(width: 50, height: 52, child: child),
        ),
      ),
    ),
  );
}

List<Widget> _penButtons(BuildContext context, PenCase pens, {bool marker = true}) => [
  for (final pen in HandPen.values)
    if (marker || pen != HandPen.marker)
      _PenButton(
        label: nibLabel(pen.nib),
        on: !pens.erasing && pens.pen == pen,
        onTap: () => pens.take(pen),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: CustomPaint(
            size: const Size(37, 43),
            painter: _PenPicture(pen, pens.colourOf(pen), Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ),
];

Widget _eraserButton(PenCase pens) => _PenButton(
  label: tr('Erase'),
  on: pens.erasing,
  onTap: pens.erase,
  child: const Icon(Icons.auto_fix_normal_rounded, size: 27),
);

/// All pens beside each other, and the eraser.
class _PenRow extends StatelessWidget {
  const _PenRow(this.pens, {required this.marker});

  final PenCase pens;
  final bool marker;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pens,
    builder: (context, _) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        ..._penButtons(context, pens, marker: marker),
        Container(width: 1, height: 34, color: Theme.of(context).colorScheme.outlineVariant),
        _eraserButton(pens),
      ],
    ),
  );
}

/// Whether a finger writes or moves the page, where there's a pen as well.
class _FingerSwitch extends StatelessWidget {
  const _FingerSwitch(this.pens, {this.down = false, this.wrapped = false});

  final PenCase pens;

  /// The words are below it, or in two rows beside it.
  final bool down, wrapped;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pens,
    builder: (context, _) {
      final on = pens.withFinger;
      final colors = Theme.of(context).colorScheme;
      final label = on ? tr('Finger writes') : tr('Finger moves the page');
      final ink = on ? colors.onPrimary : colors.onSurface;
      final all = [
        Icon(on ? Icons.gesture_rounded : Icons.pan_tool_outlined, size: 21, color: ink),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: down
                ? 80
                : wrapped
                ? 100
                : 220,
          ),
          child: Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
            style: TextStyle(fontSize: 12.5, height: 1.15, fontWeight: FontWeight.w600, color: ink),
          ),
        ),
      ];
      void turn() => pens.withFinger = !on;
      return Semantics(
        button: true,
        toggled: on,
        label: label,
        excludeSemantics: true,
        onTap: turn,
        child: Material(
          color: on ? colors.primary : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: turn,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              width: down ? 84 : null,
              padding: EdgeInsets.symmetric(horizontal: down ? 2 : 10, vertical: 7),
              child: down
                  ? Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: all)
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 7,
                      children: all,
                    ),
            ),
          ),
        ),
      );
    },
  );
}

/// All there is to write with, on a tablet: in a row below the page, or [down] beside it.
class _PenBar extends StatelessWidget {
  const _PenBar(
    this.pens, {
    required this.down,
    required this.onAdd,
    required this.onDecorate,
    required this.turns,
  });

  final PenCase pens;
  final bool down;
  final VoidCallback onAdd;
  final VoidCallback onDecorate;
  final List<Widget> turns;

  Widget _dot(BuildContext context, Color color) {
    final on = pens.colour == color && !pens.erasing;
    return Semantics(
      button: true,
      selected: on,
      label: '${tr('Colour')} ${codeOf(color)}',
      excludeSemantics: true,
      onTap: () => pens.dip(color),
      child: GestureDetector(
        onTap: () => pens.dip(color),
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: down ? 42 : 38,
          height: 42,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: on
                ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2.6)
                : null,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0x383C230F)),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _mix(BuildContext context) async {
    if (await mixColour(context, pens.colour) case final color?) pens.dip(color);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pens,
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final own = pens.pen.colours;
      final between = down
          ? Container(width: 36, height: 1, color: colors.outlineVariant)
          : Container(width: 1, height: 36, color: colors.outlineVariant);
      final all = [
        IconButton.filled(
          tooltip: tr('Add'),
          style: AppTheme.mainIcon(context),
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded),
        ),
        between,
        ..._penButtons(context, pens),
        between,
        // The one in hand is always there, also when it was mixed.
        for (final color in [...own.take(3), own.contains(pens.colour) ? null : pens.colour])
          if (color != null) _dot(context, color),
        if (own.indexOf(pens.colour) > 2)
          _dot(context, pens.colour)
        else if (own.contains(pens.colour))
          _dot(context, own[3]),
        IconButton(
          tooltip: tr('Mix a colour'),
          onPressed: () => unawaited(_mix(context)),
          icon: const Icon(Icons.palette_outlined),
        ),
        between,
        _eraserButton(pens),
        ...turns,
        between,
        _FingerSwitch(pens, down: down, wrapped: !down),
        IconButton(
          tooltip: tr('Decorate the page'),
          onPressed: onDecorate,
          icon: const Icon(Icons.brush_outlined),
        ),
      ];
      return Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            scrollDirection: down ? Axis.vertical : Axis.horizontal,
            child: down
                ? ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight, minWidth: 92),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: all,
                      ),
                    ),
                  )
                : ConstrainedBox(
                    constraints: BoxConstraints(minWidth: box.maxWidth, minHeight: 76),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: all),
                    ),
                  ),
          ),
        ),
      );
    },
  );
}
