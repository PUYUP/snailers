part of 'canvas_page.dart';

/// Whatever [page] is: a day of a planner is filled in there, any other page is open to
/// decorate.
Widget _placeOf(String page) => switch (planIn(page)) {
  (final book, final day) => PlannerPage(book, day: day),
  null => CanvasPage(page: page),
};

/// A planner, open at a day, a week or a month: a tap on a line writes there, a tap on a box ticks it off. What
/// lies on the page to decorate it stays where it is.
class PlannerPage extends ConsumerStatefulWidget {
  const PlannerPage(this.book, {this.day, super.key});

  /// Its id.
  final String book;

  /// Today, if it isn't said.
  final DateTime? day;

  @override
  ConsumerState<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends ConsumerState<PlannerPage>
    with _Makers, _OnShelf, _Moves, SingleTickerProviderStateMixin {
  /// The first one of the page that's open.
  late DateTime _day = dateOf(widget.day ?? DateTime.now());

  /// What's on the screen, and which day that is: the next one takes a moment.
  _DaySeen? _seen;

  /// On a tablet that lies down two pages are beside each other, as in a book: this is the one
  /// that isn't worked on. The left one begins on [_first].
  _DaySeen? _other;
  late DateTime _first = _day;
  bool _two = false;
  DateTime get _beside => _day == _first ? _each.after(_first, 1) : _first;
  int _turn = 0;
  bool _forth = true;

  late final AppLifecycleListener _life;

  Shelf get _shelf => _editor!.shelf;
  Book? get _book => _shelf.bookById(widget.book);
  String get _page => _shelf.pageOf(widget.book, _day);
  PlanEach get _each => _shelf.plans.eachOf(widget.book);
  bool get _wide => _each != PlanEach.day;

  @override
  void initState() {
    super.initState();
    // Taken along from here: once the page is left nobody can be asked for them any more.
    _pad;
    _reader;
    _life = AppLifecycleListener(
      onPause: () => unawaited(_onHand == null ? _finish() : _keepInkNow()),
      onResume: () {
        if (_editor != null) unawaited(_look());
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    _endInk();
    _lens.dispose();
    _typing.dispose();
    _focus.dispose();
    _weeks.dispose();
    super.dispose();
  }

  @override
  void _opened() {
    _day = _first = _each.startOf(_day);
    unawaited(_look());
    unawaited(_readInk());
  }

  @override
  void _arrived() {
    if (!mounted) return;
    // Thrown away on another device.
    if (_book == null && (ModalRoute.of(context)?.isCurrent ?? false)) {
      return Navigator.pop(context);
    }
    unawaited(_look());
  }

  Future<void> _look() async {
    final book = _book;
    if (book == null || !_shelf.isPlanner(book)) return;
    final (turn, day, two) = (++_turn, _day, _two);
    bool late() => !mounted || turn != _turn;
    final all = <_DaySeen>[];
    for (final day in [day, if (two) _beside]) {
      if (_shelf.coming.contains(planPage(book.id, day))) {
        // Made on another phone, and not on this one yet.
        await _shelf.onComing
            ?.call(planPage(book.id, day))
            .timeout(const Duration(seconds: 6), onTimeout: () {});
        if (late()) return;
      }
      await _shelf.atWork;
      final (out, leaf) = await _shelf.dayOn(book, day);
      if (late()) return;
      all.add((day: day, out: out, leaf: leaf));
    }
    setState(() {
      _seen = _roomy(all.first);
      _other = two ? all.last : null;
    });
    final fonts = {
      for (final (day: _, :out, :leaf) in all)
        for (final one in [...leaf.things, ...out.written.values])
          if (one is Words && !fontIsHere(one.style.font, bold: one.style.bold))
            (one.style.font, one.style.bold),
    };
    for (final (font, bold) in fonts) {
      if (await fetchFont(font, bold: bold) && mounted) setState(() => drawnAgain++);
    }
  }

  Future<void> _to(DateTime any) async {
    final day = _each.startOf(any);
    if (day == _day) return;
    await _finish();
    if (!mounted) return;
    if (_two && _other?.day == day) return _workOn(day);
    _pad.forget();
    setState(() {
      _forth = day.isAfter(_day);
      _day = _first = day;
    });
    _showWeek();
    await _look();
  }

  /// The other one of two pages that are beside each other.
  void _workOn(DateTime day) {
    if (day == _day || _other?.day != day) return;
    setState(() {
      final seen = _seen;
      _seen = _other;
      _other = seen;
      _day = day;
    });
    _showWeek();
  }

  // ---------------------------------------------------------- the row above the page ----

  /// How many pages are beside each other there: the days of a week, some weeks, half a year, or
  /// some years.
  int get _across => switch (_each) {
    PlanEach.day => 7,
    PlanEach.week => 4,
    PlanEach.month => 6,
    PlanEach.year => 4,
  };

  /// Years begin with last year, so that those to plan for are beside this one.
  int get _before => _each == PlanEach.year ? -(DateTime.now().year - 1) % _across : 0;
  int _weekOf(DateTime day) => (_each.numberOf(day) + _before) ~/ _across;
  late final _weeks = PageController(initialPage: _weekOf(_day));

  void _showWeek() {
    if (!_weeks.hasClients) return;
    final week = _weekOf(_day);
    if (((_weeks.page ?? week) - week).abs() > 3) return _weeks.jumpToPage(week);
    unawaited(
      _weeks.animateToPage(
        week,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  // ------------------------------------------------------------------------- writing ----

  /// The name of the thing that's written in now.
  String? _slot;
  final _typing = TextEditingController();
  final _focus = FocusNode();
  Future<void>? _finishing;

  /// What was written on lines that aren't kept yet: it's seen there already. By hand it's null
  /// where everything was rubbed out.
  final Map<(DateTime, String), String> _pending = {};
  final Map<(DateTime, String), PlanEntry> _pendingInk = {};

  // By hand: see `planner_ink.dart`.
  late final PenCase _pens = ref.read(penCaseProvider);
  late final HandPad _pad = HandPad(_pens);
  late final HandReader _reader = ref.read(handReaderProvider);
  final _fingers = _Fingers();
  _OnHand? _onHand;
  Timer? _glides, _reads, _keeps, _loosens;
  Future<void> _loosely = Future.value();
  final Map<String, Loose?> _looseNow = {};
  bool _inWindow = false, _closing = false;

  /// The reader is fetched because someone asked for it, not only when there's Wi-Fi.
  bool _wanted = false;
  ({double dot, Offset at})? _cameFrom;
  (double, Offset)? _home;
  final _paperKey = GlobalKey();
  final _sheetKey = GlobalKey<_WritingSheetState>();
  ({List<List<Stroke>> rows, Leaf leaf, Words? words})? _previewed;
  ({Leaf of, String how, Leaf leaf})? _shown;
  void _again([VoidCallback? what]) {
    if (mounted) setState(what ?? () {});
  }

  /// Opens the line called [slot]: by hand, or for the keyboard. When it isn't said which, as it
  /// was written before, or as the last empty one was.
  Future<void> _write(String slot, {int row = 0, bool? byHand}) async {
    if (_seen?.out.spots[slot] == null || _closing) return;
    final hand = (byHand ?? _isByHand(slot)) && _seen!.out.lineAt(slot) != null;
    if (!hand && slot == PlanPage.noteId) return _writeNote();
    if (_slot == slot && (_onHand != null) == hand) {
      return hand ? _toRow(row) : _focus.requestFocus();
    }
    final name = (_day, slot);
    if (_pending.containsKey(name) || !hand && _pendingInk.containsKey(name)) await _finishing;
    if (!mounted || _seen?.out.spots[slot] == null) return;
    _slot == null
        ? _begin(slot, row: row, byHand: hand)
        : await _finish(then: slot, row: row, byHand: hand);
  }

  void _begin(String slot, {int row = 0, bool byHand = false}) {
    if (byHand) return _beginInk((slot: slot, row: row));
    _sure = false;
    setState(() {
      _slot = slot;
      _typing.text = _pending[(_day, slot)] ?? _seen!.out.spots[slot]?.entry?.text ?? '';
      _typing.selection = TextSelection.collapsed(offset: _typing.text.length);
    });
    if (_wordsAt(slot) case final words?) _closeTo(words);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _slot != null) _focus.requestFocus();
    });
  }

  /// Keeps what was written, and goes on to another line right away if there's one: who types
  /// on doesn't wait for it.
  Future<void> _finish({String? then, int row = 0, bool byHand = false}) async {
    final (slot, seen, open) = (_slot, _seen, _onHand);
    if (slot == null || seen == null) return _finishing;
    final (text, sure) = (_typing.text.trim(), _sure);
    final name = (seen.day, slot);
    final ink = open == null ? null : _inkOf(open);
    final pending = open?.entry.but(
      // Nothing was written over the letters that are there.
      text: ink == null && open.entry.hand == null ? null : '',
      hand: () => ink,
    );
    pending == null ? _pending[name] = text : _pendingInk[name] = pending;
    if (open != null) _closeInk();
    if (then != null) {
      if (byHand) _focus.unfocus();
      _begin(then, row: row, byHand: byHand);
    } else {
      setState(() => _slot = null);
      _focus.unfocus();
      _backAway();
    }
    await _next(
      () => open == null ? _keep(slot, seen, text, sure: sure) : _keepInk(open, ink, leaving: true),
      () {
        if (pending == null) {
          _pending.remove(name);
        } else if (identical(_pendingInk[name], pending)) {
          // Or it was opened and closed again in the meantime.
          _pendingInk.remove(name);
        }
      },
    );
  }

  /// One after the other: what's kept next can be about the same line.
  Future<void> _next(Future<void> Function() what, [VoidCallback? after]) {
    final before = _finishing;
    late final Future<void> work;
    work =
        () async {
          await before;
          await what();
        }().whenComplete(() {
          after?.call();
          if (identical(_finishing, work)) _finishing = null;
          _again();
          // There was room for something that isn't said after all.
          if (_slot == null && _finishing == null && mounted && _seen?.out.draft != null) {
            unawaited(_look());
          }
        });
    return _finishing = work;
  }

  /// Somebody said that what's typed is how it's to be, not only closed the line.
  bool _sure = false;

  /// [seen] with as many lines for what's being written now as that takes: what's below it makes
  /// room. On a tablet, where the pen is on the page itself, nothing moves until it's put away.
  _DaySeen _roomy(_DaySeen seen) {
    final (slot, open) = (_slot, _onHand);
    if (slot == null || seen.day != _day) return seen;
    final ink = open == null ? null : _inkOf(open);
    final out = seen.out.drafting((
      slot: slot,
      text: open == null ? _typing.text.trim() : open.typed,
      hand: ink,
      lines: open == null || !_tablet ? null : open.lines,
    ));
    return identical(out, seen.out) ? seen : (day: seen.day, out: out, leaf: out.over(seen.leaf));
  }

  void _typed() {
    final seen = _seen;
    if (_slot == null || _onHand != null || seen == null) return;
    final now = _roomy(seen);
    if (!identical(now, seen)) _again(() => _seen = now);
  }

  /// A note can be long: it's written on a page of its own.
  Future<void> _writeNote() async {
    await _finish();
    final (book, seen) = (_book, _seen);
    if (book == null || seen == null || !mounted) return;
    final spot = seen.out.spots[PlanPage.noteId];
    if (spot == null) return;
    PlanEntry? now() => _shelf.plans.on(book.id, seen.day).note;
    final title = spanInWords(context, _each, seen.day);
    final inked = now()?.hand != null;
    Undo? back;
    Future<void> keep(String text) async {
      final had = now();
      if (text == (had?.text ?? '')) return;
      if (text.isEmpty) return had?.hand == null ? _drop(had!) : null;
      final entry = (had ?? _entryAt(spot, seen.day)).but(text: text, hand: () => null);
      final undo = mounted
          ? await _stored(context, () => _shelf.putEntry(entry))
          : await _shelf.putEntry(entry);
      back ??= undo;
    }

    var byHand = false;
    final text = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => _NotePage(
          title: title,
          text: now()?.text ?? '',
          look: _shelf.plans.looks[book.id]!,
          onKeep: (text) => unawaited(keep(text)),
          onHand: seen.out.lineAt(PlanPage.noteId) == null ? null : () => byHand = true,
        ),
      ),
    );
    if (text != null) await keep(text);
    if (!mounted) return;
    if (back case final undo? when inked) {
      _undoneFrom(context, _shelf)(tr('Typed in place of your handwriting.'), undo);
    }
    await _look();
    if (!byHand || !mounted) return;
    _pens.byHand = true;
    await _write(PlanPage.noteId, byHand: true);
  }

  // ------------------------------------------------------------------- up close ----

  late final _lens = _Lens(this)..addListener(_seenClose);
  bool _close = false;

  void _seenClose() {
    if (_close != _lens.isClose && mounted) setState(() => _close = _lens.isClose);
  }

  /// How it was looked at before a line was written on that's too small to read.
  (double, Offset)? _away;

  /// How large a millimetre is on the screen, when all of the page is seen.
  double _dot = 1;

  /// So near to where [words] are written that they can be read, with their hour beside them.
  void _closeTo(Words words) {
    final letters = words.style.size * words.pose.scale * _dot;
    final scale = math.max(_lens.scale, letters >= 14 ? 1.0 : 17 / letters);
    if (scale == 1 && !_isWindow) return;
    _away ??= (_lens.scale, _lens.at);
    final written = words.bounds;
    final from = Offset(_leftOf(words.id, written), written.center.dy) * _dot + _originOf(_day);
    unawaited(
      _lens
          .to(scale, Offset(12 - from.dx * scale, _lens.window.height * 0.36 - from.dy * scale))
          .then((_) {
            final field = _fieldKey.currentContext;
            if (field == null || !field.mounted) return;
            unawaited(
              Scrollable.ensureVisible(
                field,
                alignment: 0.4,
                duration: const Duration(milliseconds: 160),
              ),
            );
          }),
    );
  }

  /// Where the line of [slot] begins: at its hour or its box, if that's still beside it.
  double _leftOf(String slot, Rect written) {
    final row = slot.split('.').last;
    final beside = [
      for (final one in _seen!.leaf.things)
        if (one.id == 'plan.hour.$row' && slot.startsWith('plan.say.') ||
            one.id == 'plan.box.$row' && slot.startsWith('plan.task.'))
          one.bounds,
    ].firstOrNull;
    if (beside == null || beside.bottom < written.top || beside.top > written.bottom) {
      return written.left;
    }
    final left = math.min(beside.left, written.left);
    return written.left - left < _book!.size.width * 0.2 ? left : written.left;
  }

  final _fieldKey = GlobalKey();

  /// Nothing is written any more: as it was before, unless someone moved the page since.
  void _backAway() {
    if (_inWindow) {
      _away = null;
      unawaited(_leaveWindow());
      return;
    }
    if (_away case (final scale, final at)?) unawaited(_lens.to(scale, at));
    _away = null;
  }

  /// The line below, of the same part of the page.
  static String? _after(String slot, PlanPage out) {
    final from = out.spots[slot];
    final all = [
      for (final MapEntry(:key, :value) in out.spots.entries)
        if (value.kind == from?.kind && value.day == from?.day) key,
    ];
    final at = all.indexOf(slot) + 1;
    return at < all.length ? all[at] : null;
  }

  /// [sure] when it's to be there in place of handwriting, too: closing it says nothing.
  Future<void> _keep(String slot, _DaySeen seen, String text, {bool sure = false}) async {
    final spot = seen.out.spots[slot];
    if (spot == null) return;
    final had = spot.entry;
    final inked = had?.hand != null;
    if (inked ? text.isEmpty || !sure && text == had!.text : text == (had?.text ?? '')) return;
    final now = _entryAt(spot, seen.day).but(text: text, hand: () => null);
    if (!mounted) {
      // Somewhere else already: it's kept all the same.
      await (text.isEmpty ? _shelf.dropEntry(had!) : _shelf.putEntry(now));
      return;
    }
    if (text.isEmpty) return _drop(had!);
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.putEntry(now));
    if (inked && undo != null) tell(tr('Typed in place of your handwriting.'), undo);
    if (mounted) await _look();
  }

  PlanEntry _entryAt(PlanSpot spot, DateTime day) =>
      spot.entry ??
      PlanEntry(
        id: freshId(),
        planner: widget.book,
        day: spot.day ?? day,
        kind: spot.kind,
        begins: spot.begins,
        place: spot.place,
      );

  Future<void> _drop(PlanEntry one) async {
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.dropEntry(one));
    if (undo == null || !mounted) return;
    tell(tr('Taken off the plan.'), undo);
    await _look();
  }

  /// [day] is that of the page, when it isn't said.
  Future<void> _change(Future<Undo> Function(Book book, DateTime day) what, [DateTime? day]) async {
    await _finish();
    final (book, seen) = (_book, _seen);
    if (!mounted || book == null || seen == null) return;
    unawaited(HapticFeedback.lightImpact());
    await _stored(context, () => what(book, day ?? seen.day));
    if (mounted) await _look();
  }

  Future<void> _tick(String slot) async {
    final one = _seen?.out.spots['plan.task.$slot']?.entry;
    // Nothing to do there yet.
    if (one == null) return _write('plan.task.$slot');
    await _tickOff(one);
  }

  Future<void> _tickOff(PlanEntry one) =>
      _change((_, _) => _shelf.putEntry(one.but(done: !one.done)));

  Future<void> _habit(String id, [DateTime? on]) => _change(
    (book, day) => _shelf.keepHabit(book, day, id, kept: !_shelf.plans.isKept(book.id, id, day)),
    on,
  );

  Future<void> _mood(DayMood mood, [DateTime? on]) => _change(
    (book, day) => _shelf.feel(book, day, _shelf.plans.moodOf(book.id, day) == mood ? null : mood),
    on,
  );

  /// All about one thing: its hour, its bell and how often it comes back. With what was
  /// written so far, if it's being written now. False when what was there is gone: that's
  /// told on the page.
  Future<bool> _about(PlanSpot which) async {
    final spot = await _keptFirst(which);
    final (book, seen) = (_book, _seen);
    if (book == null || seen == null) return false;
    final typed = _slot != null && identical(seen.out.spots[_slot], spot);
    // The line it's on, if it's on one.
    final line = [
      for (final MapEntry(:key, :value) in seen.out.spots.entries)
        if (identical(value, spot)) key,
    ].firstOrNull;
    final entry = _entryAt(spot, seen.day);
    final text = typed ? _typing.text.trim() : entry.text;
    if (typed) {
      _focus.unfocus();
      setState(() => _slot = null);
    } else {
      await _finish();
    }
    if (!mounted) return false;
    final tell = _undoneFrom(context, _shelf);
    final asked = await showModalBottomSheet<_Planned>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PlanSheet(
        entry: entry.but(text: text),
        isNew: spot.entry == null,
        isLine: line != null,
        each: _each,
        editor: _editor,
        routine: _shelf.plans.routines[entry.routine],
      ),
    );
    if (!mounted) return false;
    if (asked == null) {
      // Closed without a word: what was typed before isn't lost.
      if (typed && text != entry.text && !(text.isEmpty && entry.hand != null)) {
        await (text.isEmpty
            ? _drop(entry)
            : _stored(context, () => _shelf.putEntry(entry.but(text: text, hand: () => null))));
      }
      if (mounted) await _look();
      return true;
    }
    final now = asked.now;
    final marks = {
      // With another hour the line goes along.
      if (!_wide &&
          now != null &&
          now.kind == PlanKind.plan &&
          now.day == seen.day &&
          now.begins != spot.begins &&
          asked.weekdays == null &&
          line != null)
        PlanPage.lineMark(PlanKind.plan, PlanPage.slotOf(spot.begins ?? 0), there: false),
    };
    final Future<Undo> Function() what;
    if (now != null && now.isBlank) {
      final at = now.begins ?? 0;
      what = asked.weekdays == null
          ? () => _shelf.setLines(book, now.day, {
              ...marks,
              PlanPage.lineMark(PlanKind.plan, PlanPage.slotOf(at), there: true),
            })
          : () => _shelf.setHours(book, seen.day, off: line == null ? null : spot.begins, on: at);
    } else {
      final changes = asked.changes(_shelf.plans, spot.entry);
      what = () => marks.isEmpty
          ? _shelf.plan(changes, on: book, day: now?.day ?? seen.day)
          : _shelf.setLines(book, seen.day, marks, changes: changes);
    }
    final undo = await _stored(context, what);
    if (undo == null || !mounted) return false;
    if (asked.now == null) tell(tr('Taken off the plan.'), undo);
    if (asked.now case final now? when _each.startOf(now.day) != seen.day) {
      tell(tr('Moved to {day}.', {'day': dayInWords(context, now.day)}), undo);
      // The day it was on looks otherwise as well.
      unawaited(_shelf.renewStale().onError((_, _) => false));
    }
    if (asked.now?.remind != null) unawaited(askToRing(ref));
    await _look();
    return asked.now != null;
  }

  /// Something new at an hour that has no line yet, or at least nothing on it.
  Future<void> _new() async {
    await _finish();
    if (!mounted || _seen == null) return;
    if (_wide) {
      await _about(_newOn(PlanKind.plan, _likely));
      return;
    }
    final spots = [
      for (final spot in _seen!.out.spots.values)
        if (spot.kind == PlanKind.plan) spot,
    ];
    final now = DateTime.now();
    final from = _day == dateOf(now) ? math.min(23, now.hour + 1) : 9;
    int? free(Iterable<PlanSpot> taken) {
      final hours = {for (final spot in taken) (spot.begins ?? 0) ~/ 60};
      return [
        for (var hour = from; hour < 24; hour++)
          if (!hours.contains(hour)) hour,
      ].firstOrNull;
    }

    final hour = free(spots) ?? free(spots.where((spot) => spot.entry != null)) ?? from;
    await _about(PlanSpot(PlanKind.plan, begins: hour * 60));
  }

  /// Another task: on the first line that's free, or on one more.
  Future<void> _newTask() async {
    await _finish();
    final (book, seen) = (_book, _seen);
    if (book == null || seen == null || !mounted) return;
    if (_wide) {
      await _about(_newOn(PlanKind.task, _likely));
      return;
    }
    if (seen.out.freeTask case final row?) return _write('plan.task.$row');
    final row = seen.out.plan.tasks.keys.fold(-1, math.max) + 1;
    await _stored(
      context,
      () =>
          _shelf.setLines(book, seen.day, {PlanPage.lineMark(PlanKind.task, '$row', there: true)}),
    );
    if (mounted) await _look();
    if (!mounted) return;
    final name = 'plan.task.$row';
    // More than there's room for: it's on the list of that day.
    await (_seen?.out.spots[name] == null
        ? _about(PlanSpot(PlanKind.task, place: row))
        : _write(name));
  }

  /// The day something new is most likely about: today if it's on the page, or else the first
  /// one. It can be another one still.
  DateTime get _likely {
    final today = dateOf(DateTime.now());
    return _each.startOf(today) == _day ? today : _day;
  }

  /// Something new on [day]: after what's there. What's to be done in a year is for one of its
  /// months.
  PlanSpot _newOn(PlanKind kind, DateTime on) {
    final day = kind == PlanKind.task ? _each.partOf(on) : on;
    return kind == PlanKind.task
        ? PlanSpot(kind, place: _shelf.plans.rowAfter(widget.book, day), day: day)
        : PlanSpot(
            kind,
            begins: _shelf.plans.hourAfter(widget.book, day, DateTime.now()),
            day: day,
          );
  }

  /// All of one day, on a page with more of them: to fill in, to look at and to tick off. After
  /// something was written it's there again.
  Future<void> _oneDay(DateTime day) async {
    await _finish();
    while (mounted && _book != null && _seen != null) {
      final asked = await _asked<Object>(
        (_) => _DaySheet(
          _editor!,
          widget.book,
          day,
          look: () => _seen!.out,
          onMood: (mood) => _mood(mood, day),
          onHabit: (habit) => _habit(habit, day),
          onDone: _tickOff,
          fresh: (kind) => _newOn(kind, day),
        ),
      );
      if (!mounted) return;
      switch (asked) {
        case final PlanSpot spot:
          if (!await _about(spot)) return;
        case final PlanPlace place:
          await _toSource(place);
        default:
          return;
      }
    }
  }

  // ----------------------------------------------------------- what's from other planners ----

  /// The page of another planner, where what's gathered here is changed.
  Future<void> _toSource(PlanPlace place) async {
    await _finish();
    if (!mounted || _shelf.bookById(place.planner) == null) return;
    // It would be over what's written there, and about this one.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => PlannerPage(place.planner, day: place.day ?? _likely)),
    );
    if (mounted) await _look();
  }

  Future<void> _gather() async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    final before = _shelf.plans.looks[book.id]!.gathers;
    final now = await _askGathered(context, _shelf, _each, before, book: book.id);
    if (now == null || listEquals(now, before) || !mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.gather(book, now, _day));
    if (undo == null || !mounted) return;
    tell(
      now.isEmpty
          ? tr('Nothing is gathered here any more.')
          : tr('Gathered from {names}', {'names': _namesOf(_shelf, now)}),
      undo,
    );
    await _look();
  }

  /// All habits that are gathered, with how often they were kept up.
  Future<void> _gatheredHabits() async {
    await _finish();
    if (!mounted || _seen == null) return;
    final place = await _asked<PlanPlace>((_) => _GatheredHabits(_editor!, _seen!.out));
    if (place != null && mounted) await _toSource(place);
  }

  /// What a tap on something that's gathered does: it leads to where that is.
  ({String label, bool? on, VoidCallback act})? _leading(String id, PlanPage out) {
    if (id == 'plan.gotmore.names') {
      return (label: tr('Gather from other planners'), on: null, act: () => unawaited(_gather()));
    }
    if (id == 'plan.gotmore.habit') {
      return (label: tr('Habits'), on: null, act: () => unawaited(_gatheredHabits()));
    }
    final origin = out.origins[id];
    if (origin == null) return null;
    final name = _shelf.bookById(origin.planner)?.name ?? '';
    if (origin.habit case final habit? when out.dayOf(id) == null) {
      final from = out.gathered.firstWhere((one) => one.planner == origin.planner);
      final (kept, wanted) = from.countOf(habit);
      return (
        label: [
          habit.name,
          tr('{x} of {count} days', {'x': kept, 'count': wanted}),
          name,
        ].join(', '),
        on: null,
        act: () => unawaited(_gatheredHabits()),
      );
    }
    final part = out.dayOf(id);
    // In a month and a year they're too small for a finger: all of that day is seen first.
    if (part != null && _each != PlanEach.week) {
      return (
        label: [_partInWords(part.day), name, ?origin.entry?.said].join(', '),
        on: null,
        act: () => unawaited(_oneDay(part.day)),
      );
    }
    return (
      label: [
        name,
        ?origin.entry?.said,
        ?origin.habit?.name,
        if (part != null) dayInWords(context, part.day),
      ].join(', '),
      on: origin.entry?.kind == PlanKind.task ? origin.entry!.done : null,
      act: () =>
          unawaited(_toSource((planner: origin.planner, day: part == null ? null : origin.day))),
    );
  }

  String _partInWords(DateTime day) =>
      _each == PlanEach.year ? monthOfYear(day.year, day.month) : dayInWords(context, day);

  /// The days on this page that a habit was kept up, large enough to tick them off.
  Future<void> _habitDays(Habit habit) async {
    await _finish();
    if (!mounted || _seen == null) return;
    final change = await _asked<bool>(
      (_) => _HabitDays(
        _editor!,
        habit,
        look: () => _seen!.out,
        onDay: (day) => _habit(habit.id, day),
      ),
    );
    if ((change ?? false) && mounted) await _habits();
  }

  /// The line that's written on goes off the page, with what it says. The others close up.
  Future<void> _takeOff(String slot) async {
    // By hand it's kept first: then it can be put back as well.
    if (_onHand != null) await _finish();
    final (book, seen) = (_book, _seen);
    final spot = seen?.out.spots[slot];
    if (book == null || seen == null || spot == null || !mounted) return;
    final (entry, plan) = (spot.entry, spot.kind == PlanKind.plan);
    final hours = _shelf.plans.looks[book.id]!.hours;
    final routine = _shelf.plans.routines[entry?.routine];
    var only = true;
    if (routine != null) {
      final which = await _askWhichDays(context);
      if (which == null) return;
      only = which;
    } else if (entry == null && plan && hours.length > 1 && hours.contains(spot.begins)) {
      final which = await _askWhich(
        context,
        tr('This line is on every day. Where do you want it off?'),
        one: tr('Only this day'),
        all: tr('Every day'),
      );
      if (which == null) return;
      only = which;
    }
    if (!mounted) return;
    final tell = _undoneFrom(context, _shelf);
    _focus.unfocus();
    setState(() => _slot = null);
    _backAway();
    await _finishing;
    if (!mounted) return;
    final marks = {
      // Where there are more days, what has an hour only has a line as long as it's there.
      if (!_wide || !plan)
        PlanPage.lineMark(
          spot.kind,
          plan ? PlanPage.slotOf(spot.begins ?? 0) : slot.split('.').last,
          there: false,
        ),
    };
    final undo = await _stored(
      context,
      () => entry == null && !only
          ? _shelf.setHours(book, seen.day, off: spot.begins)
          : _shelf.setLines(
              book,
              seen.day,
              marks,
              changes: entry == null
                  ? const {}
                  : routine == null
                  ? {'entry ${entry.id}': null}
                  : _Planned(null, routine: routine, only: only).changes(_shelf.plans, entry),
            ),
    );
    if (undo == null || !mounted) return;
    tell(tr('The line is off the page.'), undo);
    await _look();
  }

  Future<void> _takeAlong(List<PlanEntry> left) async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final today = _each.partOf(DateTime.now());
    final undo = await _stored(context, () => _shelf.takeAlong(left, book, today));
    if (undo == null || !mounted) return;
    tell(tr('They’re on today’s page now.'), undo);
    await _look();
  }

  // ----------------------------------------------------------------------- elsewhere ----

  Future<void> _decorate() async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    final page = await _stored(context, () => _shelf.openDay(book, _day));
    if (page == null || !mounted) return;
    await _toPage(page);
    if (!mounted) return;
    if (_book == null) return Navigator.pop(context);
    // Someone can have gone on to another day there.
    if (planIn(_shelf.page) case (final its, final day)? when its == widget.book) {
      if (day != _day) return _to(day);
    }
    await _look();
  }

  Future<void> _mark() async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final did = await _markPages(book, [_page]);
    if (did == null || !mounted) return;
    // A tab holds on to a page, also with nothing on it.
    if (did.$1 != null) await _stored(context, () => _shelf.openDay(book, _day));
    if (did.$1 == null) tell(tr('The tab is off.'), did.$2);
    if (mounted) setState(() {});
  }

  Future<void> _calendar() async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    final day = await Navigator.push<DateTime>(
      context,
      MaterialPageRoute(builder: (_) => _CalendarPage(_shelf, book, _day)),
    );
    if (day != null && mounted) await _to(day);
  }

  Future<void> _habits() async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    final gather = await _asked<bool>((_) => _HabitSheet(_editor!, book, _day));
    if (!mounted) return;
    await _look();
    if (gather ?? false) await _gather();
  }

  Future<void> _style() async {
    final book = _book!;
    final (before, boxes) = (_shelf.plans.looks[book.id]!, _shelf.plans.boxesOf(book.id));
    final now = await Navigator.push<_PlanStyle>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _PlanStylePage(_editor!, look: before, boxes: boxes, book: book.id, sample: _seen),
      ),
    );
    if (now == null || !mounted) return;
    if (sameLook(now.look, before) && _sameBoxes(now.boxes, boxes)) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.restyle(book, now.look, _day, now.boxes));
    if (undo == null || !mounted) return;
    tell(tr('Every page has the new style.'), undo);
    await _look();
  }

  /// Days, months, figures and headings, written by hand once.
  Future<void> _penWords() async {
    final book = _book;
    if (book == null) return;
    final look = _shelf.plans.looks[book.id]!;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _PennedPage(
          _shelf,
          look: look,
          onUse: look.penned
              ? null
              : () async =>
                    _stored(context, () => _shelf.restyle(book, look.but(penned: true), _day)),
        ),
      ),
    );
    if (mounted) await _look();
  }

  /// How the moods look, on every page.
  Future<void> _moods() async {
    final (plans, book) = (_shelf.plans, _book);
    if (book == null) return;
    final now = await _pickFaces(
      context,
      _editor!,
      _moodsAs((faced) => plans.faceOf(book.id, faced)),
      main: plans.looks[widget.book]!.main,
      start: plans.moodOf(book.id, _day)?.name,
    );
    if (now.isEmpty || !mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.showFaces(book, now));
    if (undo == null || !mounted) return;
    tell(tr('They all look like this now, on every page.'), undo);
    await _look();
  }

  /// The same for the boxes before tasks, and their ticks.
  Future<void> _boxes() async {
    final (plans, book) = (_shelf.plans, _book);
    if (book == null) return;
    final look = plans.looks[book.id]!;
    final now = await _pickFaces(
      context,
      _editor!,
      _boxesAs(look.usual, (faced) => plans.faceOf(book.id, faced)),
      main: look.main,
      start: tickedBox,
    );
    if (now.isEmpty || !mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.showFaces(book, now));
    if (undo == null || !mounted) return;
    tell(tr('They all look like this now, on every page.'), undo);
    await _look();
  }

  Future<void> _all() async {
    if (_book case final book?) await _shelf.bringGathered(book);
    if (!mounted) return;
    final day = await Navigator.push<DateTime>(
      context,
      MaterialPageRoute(builder: (_) => JournalPagesPage(widget.book)),
    );
    if (!mounted) return;
    if (_book == null) return Navigator.pop(context);
    day == null ? await _look() : await _to(day);
  }

  Future<void> _options() async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    await _bookSheet(
      book,
      first: [
        if (_shelf.tabOf(_page) == null)
          (Icons.bookmark_border_rounded, tr('Mark this page'), () => unawaited(_mark()))
        else
          (Icons.bookmark_rounded, tr('Edit tab'), () => unawaited(_mark())),
        if (_wide)
          (Icons.merge_rounded, tr('Gather from other planners'), () => unawaited(_gather())),
        (Icons.auto_stories_outlined, tr('All pages'), () => unawaited(_all())),
        (Icons.format_paint_outlined, tr('Planner style'), () => unawaited(_style())),
        (Icons.draw_outlined, tr('Days and headings by hand'), () => unawaited(_penWords())),
        if (_seen?.out.sections.contains(PlanSection.mood) ?? false)
          (Icons.emoji_emotions_outlined, tr('Mood'), () => unawaited(_moods())),
        if (_seen?.out.sections.contains(PlanSection.task) ?? false)
          (Icons.check_box_outlined, tr('Tick boxes'), () => unawaited(_boxes())),
      ],
      onEdit: () => unawaited(() async {
        await _toCover(book);
        if (mounted) setState(() {});
      }()),
      onThrow: () => unawaited(() async {
        if (await _throwBook(book) && mounted) Navigator.pop(context);
      }()),
    );
  }

  /// All of a day that has more than its page has lines for.
  Future<void> _list() => _sheet((sheet) {
    final plan = _seen!.out.plan;
    void open(PlanEntry one) {
      Navigator.pop(sheet);
      unawaited(_about(PlanSpot(one.kind, entry: one, begins: one.begins, place: one.place)));
    }

    return _DayList(_editor!.smalls, plan, look: _seen!.out.look, onTap: open);
  });

  // --------------------------------------------------------------------- on the page ----

  /// What a tap on [thing] does, and how that's called; null when it does nothing.
  ({String label, bool? on, VoidCallback act})? _doing(Boxed thing, [_DaySeen? on]) {
    final out = (on ?? _seen)!.out;
    if (isGathered(thing.id)) return _leading(thing.id, out);
    final [_, role, slot, ...] = thing.id.split('.');
    String when(PlanSpot spot) => clockTime(spot.begins ?? 0);
    final its = _wide ? out.dayOf(thing.id) : null;
    if (its != null) {
      final day = _partInWords(its.day);
      // What's written in a month is too small for a finger.
      if (_each == PlanEach.month || const {'when', 'more', 'mood', 'face'}.contains(role)) {
        final said = [...its.plans, ...its.tasks.values].map((one) => one.said);
        return (
          label: switch (role) {
            'mood' ||
            'face' => [tr('Mood'), if (its.mood case final mood?) moodName(mood), day].join(', '),
            _ => [day, ...said].join(', '),
          },
          on: null,
          act: () => unawaited(_oneDay(its.day)),
        );
      }
      if (role == 'kept') {
        final id = slot.substring(slot.indexOf('-') + 1);
        for (final (habit, kept) in its.habits) {
          if (habit.id == id) {
            return (
              label: '${habit.name}, $day',
              on: kept,
              act: () => unawaited(_habit(id, its.day)),
            );
          }
        }
        return null;
      }
      if (role == 'rule' && !out.spots.containsKey('plan.say.$slot')) {
        return (
          label: '${tr('Add to the schedule')}, $day',
          on: null,
          act: () => unawaited(_about(_newOn(PlanKind.plan, its.day))),
        );
      }
    }
    switch (role) {
      case 'say' || 'rule' || 'hour' || 'bell':
        final name = 'plan.say.$slot';
        final spot = out.spots[name];
        if (spot == null) return null;
        final text = spot.entry?.said ?? tr('Write here');
        final asks = role != 'say' && role != 'rule' && spot.entry != null;
        return (
          label: [
            // A month has a line for each of its plans, whatever their day is.
            if (_each == PlanEach.year) dayInWords(context, spot.day ?? _day),
            when(spot),
            asks ? tr('Time and reminder') : text,
          ].join(', '),
          on: null,
          act: () => unawaited(asks ? _about(spot) : _write(name)),
        );
      case 'task' || 'line':
        final name = 'plan.task.$slot';
        if (out.spots[name] case final spot?) {
          return (
            label: [
              tr('Task'),
              spot.entry?.said ?? tr('Write here'),
              if (spot.day case final day? when _wide) _partInWords(day),
            ].join(', '),
            on: null,
            act: () => unawaited(_write(name)),
          );
        }
      case 'box' || 'tick':
        final one = out.spots['plan.task.$slot']?.entry;
        return (
          label: one?.said ?? tr('Task'),
          on: one?.done ?? false,
          act: () => unawaited(_tick(slot)),
        );
      case 'note' || 'under':
        return (
          label: '${tr('Notes')}, ${out.plan.note?.said ?? tr('Write here')}',
          on: null,
          act: () => unawaited(_write('plan.note.0')),
        );
      case 'habit' || 'icon' || 'dots' || 'tally' when _wide:
        for (final habit in out.habits) {
          if (habit.id == slot) {
            return (label: habit.name, on: null, act: () => unawaited(_habitDays(habit)));
          }
        }
      case 'habit' || 'icon':
        for (final (habit, kept) in out.plan.habits) {
          if (habit.id == slot) {
            return (label: habit.name, on: kept, act: () => unawaited(_habit(slot)));
          }
        }
      case 'mood' || 'face':
        if (DayMood.values.asNameMap()[slot] case final mood?) {
          return (
            label: moodName(mood),
            on: out.plan.mood == mood,
            act: () => unawaited(_mood(mood)),
          );
        }
      case 'title' when slot == PlanSection.plan.name:
        return (label: tr('Add to the schedule'), on: null, act: () => unawaited(_new()));
      case 'title' when slot == PlanSection.habit.name:
        return (label: tr('Change the habits'), on: null, act: () => unawaited(_habits()));
      case 'grid':
        return (label: tr('Calendar'), on: null, act: () => unawaited(_finish()));
      case 'day' || 'date':
        return (label: tr('Calendar'), on: null, act: () => unawaited(_calendar()));
    }
    return null;
  }

  /// Everything there is to tap, wherever it lies.
  List<Boxed> _within(_DaySeen on) {
    final (day: _, :out, :leaf) = on;
    final here = {for (final one in leaf.things) one.id};
    return [
      for (final one in leaf.things)
        if (one is Boxed && isPlanned(one.id)) one,
      // Where nothing's written yet.
      for (final MapEntry(:key, :value) in out.written.entries)
        if (!here.contains(key)) value,
    ];
  }

  /// A finger isn't exact: what's nearest counts. What someone stuck over it isn't in the way.
  void _tapped(Offset at, double scale) {
    // On a line that's written on by hand it's known which row of it.
    if (_lineUnder(at) case (spot: (:final slot, :final row), typed: _)
        when _isByHand(slot) && !_isToTap(at)) {
      return unawaited(_write(slot, row: row, byHand: true));
    }
    Boxed? nearest;
    var (least, size) = (16 / scale / _lens.scale, double.infinity);
    for (final one in _within(_seen!)) {
      final inside = one.pose.inside(at);
      final beside = Offset(
        math.max(0, inside.dx.abs() - one.size.width / 2),
        math.max(0, inside.dy.abs() - one.size.height / 2),
      );
      final away = beside.distance * one.pose.scale;
      final area = one.size.width * one.size.height;
      if (away > least || (away == least && area >= size) || _doing(one) == null) continue;
      (nearest, least, size) = (one, away, area);
    }
    if (nearest == null) {
      // A hand that lies on the page doesn't put the pen away.
      if (_onHand == null) unawaited(_finish());
    } else if (roleOf(nearest.id) == 'grid') {
      final day = _seen!.out.dayAt(nearest, at);
      unawaited(day == null ? _finish() : _oneDay(day.day));
    } else {
      _doing(nearest)!.act();
    }
  }

  /// What's on the page of [view] but for what's under a pen or the keyboard now.
  Leaf _leafOf(_DaySeen view) {
    final (:day, :out, :leaf) = view;
    final mine = day == _day;
    final open = mine ? _onHand : null;
    // Letters that are there stay until something is written over them.
    final slot = !mine || _slot == null || open != null && !_isInked(open) ? null : _slot;
    final pending = {
      for (final MapEntry(key: (on, id), value: text) in _pending.entries)
        if (on == day && id != slot)
          id: text.isEmpty ? null : _wordsAt(id, view)?.changed(text: text, hand: () => null),
      for (final MapEntry(key: (on, id), value: one) in _pendingInk.entries)
        if (on == day && id != slot)
          id: switch ((_wordsAt(id, view), one.hand)) {
            (final words, final hand?) => out.inkAt(id, hand, now: words),
            // Nothing was written over those letters, or all of the ink was rubbed out.
            (final words, _) => words?.hand == null ? words : null,
          },
    };
    final loose = mine ? _looseNow : const <String, Loose?>{};
    if (slot == null && pending.isEmpty && loose.isEmpty) return leaf;
    final how = [
      slot,
      ...pending.values.map(identityHashCode),
      ...loose.values.map(identityHashCode),
    ].join(' ');
    if (_shown case (:final of, how: final before, leaf: final shown)
        when identical(of, leaf) && pending.isEmpty && before == how) {
      return shown;
    }
    final shown = Leaf(
      paper: leaf.paper,
      things: [
        for (final one in leaf.things)
          if (one.id != slot && !pending.containsKey(one.id))
            if (loose.containsKey(one.id)) ?loose[one.id] else one,
        for (final one in pending.values)
          if (one != null && (one.text.isNotEmpty || one.hand != null)) one,
      ],
    );
    _shown = (of: leaf, how: how, leaf: shown);
    return shown;
  }

  Widget _paper(_DaySeen view, double wide) {
    final (:day, :out, leaf: _) = view;
    final mine = day == _day;
    final size = _book!.size;
    final scale = wide / size.width;
    final written = !mine || _slot == null || _onHand != null ? null : _wordsAt(_slot!);
    return SizedBox(
      width: wide,
      height: size.height * scale,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (at) {
              _workOn(day);
              _tapped(at.localPosition / scale, scale);
            },
            child: LeafThumb(
              leaf: _leafOf(view),
              size: size,
              pictures: _editor!.picture,
              news: _editor,
              height: size.height * scale,
            ),
          ),
          if (mine) ..._inkOver(scale),
          for (final one in _within(view))
            if (!_silent.contains(roleOf(one.id)))
              if (_doing(one, view) case final doing?)
                Positioned.fromRect(
                  rect: one.bounds.topLeft * scale & one.bounds.size * scale,
                  child: IgnorePointer(
                    child: Semantics(
                      container: true,
                      button: true,
                      checked: doing.on,
                      label: doing.label,
                      onTap: mine
                          ? doing.act
                          : () {
                              _workOn(day);
                              _doing(one)?.act();
                            },
                    ),
                  ),
                ),
          if (written != null) _field(out.typedAt(_slot!, written) ?? written, scale),
        ],
      ),
    );
  }

  /// Those that would say again what another one says already.
  Set<String> get _silent => {
    ...const {'rule', 'line', 'under', 'tick', 'icon', 'face', 'grid', 'dots', 'more', 'tally'},
    ...const {'gotrule', 'gotline', 'gotbox', 'gottick', 'gothour', 'gotface', 'gotspot'},
    ...const {'goticon', 'gotdots', 'gottally'},
    if (_each == PlanEach.month) ...const {'say', 'task', 'mood', 'gotsay', 'gottask', 'gotmood'},
  };

  Words? _wordsAt(String slot, [_DaySeen? on]) {
    final (day: _, :out, :leaf) = (on ?? _seen)!;
    return leaf.things.whereType<Words>().where((one) => one.id == slot).firstOrNull ??
        out.written[slot];
  }

  /// What's written looks as it will on the page, and is where it will be: also when that's on
  /// more lines than one.
  Widget _field(Words words, double scale) {
    final Words(:style, :pose, size: box) = words;
    final letters = style.size * pose.scale * scale;
    final wide = box.width * pose.scale * scale;
    final apart = style.size * style.rows;
    final isOne = box.height < apart * 1.5;
    final high = isOne ? 1.2 : style.rows;
    final face = fontStyle(
      style.font,
      bold: style.bold,
    ).copyWith(fontSize: letters, height: high, color: style.color);
    final first = pose.outside(Offset(0, isOne ? 0 : (apart - box.height) / 2));
    return Positioned(
      left: first.dx * scale - wide / 2 - 4,
      top: first.dy * scale - letters * high / 2 - 4,
      width: wide + 8,
      child: Transform.rotate(
        angle: pose.turn,
        alignment: Alignment.topCenter,
        origin: Offset(0, letters * high / 2 + 4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            // As large as on the page, which doesn't grow with the letters of the phone.
            child: MediaQuery.withNoTextScaling(
              key: _fieldKey,
              child: TextField(
                key: const Key('plan-text'),
                controller: _typing,
                focusNode: _focus,
                style: face,
                strutStyle: StrutStyle.fromTextStyle(face, forceStrutHeight: true),
                textAlign: style.align,
                maxLength: 500,
                maxLines: null,
                keyboardType: TextInputType.text,
                inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                cursorColor: Theme.of(context).colorScheme.primary,
                scrollPadding: const EdgeInsets.all(48),
                decoration:
                    InputDecoration.collapsed(
                      hintText: tr('Write…'),
                      hintStyle: face.copyWith(color: style.color.withValues(alpha: 0.4)),
                    ).copyWith(
                      counterText: '',
                      filled: false,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                onChanged: (_) => _typed(),
                // Or the keyboard goes away and comes back.
                onEditingComplete: () {},
                onSubmitted: (_) {
                  _sure = true;
                  unawaited(_finish(then: _after(words.id, _seen!.out)));
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What else there is to say about a line: its hour and its bell, or how often it's to be
  /// done and its sign.
  List<Widget> _pillsOf(PlanSpot spot) {
    final entry = spot.entry;
    void about() => unawaited(_about(spot));
    return [
      if (spot.kind == PlanKind.plan) ...[
        _Pill(
          icon: Icons.schedule_rounded,
          label: clockTime(spot.begins ?? 0),
          spoken: '${tr('Time')}, ${clockTime(spot.begins ?? 0)}',
          field: true,
          onTap: about,
        ),
        _Pill(
          icon: entry?.remind == null
              ? Icons.notifications_none_rounded
              : Icons.notifications_active_rounded,
          label: tr('Remind me'),
          on: entry?.remind != null,
          field: true,
          onTap: about,
        ),
      ] else if (spot.kind == PlanKind.task) ...[
        _Pill(
          icon: Icons.repeat_rounded,
          label: tr('Repeat'),
          on: entry?.routine != null,
          field: true,
          onTap: about,
        ),
        _Pill(
          icon: Icons.emoji_emotions_outlined,
          label: tr('Icon'),
          on: entry?.boxes.isNotEmpty ?? false,
          field: true,
          onTap: about,
        ),
      ],
    ];
  }

  /// Above the keyboard: what belongs to the line that's written.
  Widget _bar(PlanSpot spot) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: _lineRow(
        pills: [
          if (_seen!.out.lineAt(_slot!) != null)
            _Pill(
              icon: Icons.draw_outlined,
              label: tr('Write'),
              spoken: tr('Write by hand'),
              field: true,
              onTap: () {
                _pens.byHand = true;
                unawaited(_write(_slot!, byHand: true));
              },
            ),
          ..._pillsOf(spot),
        ],
        onDone: () {
          _sure = true;
          unawaited(_finish());
        },
      ),
    ),
  );

  Widget _lineRow({required List<Widget> pills, required VoidCallback onDone}) => Row(
    spacing: 8,
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(spacing: 8, children: pills),
          ),
        ),
      ),
      IconButton(
        tooltip: tr('Take this line off'),
        onPressed: () => unawaited(_takeOff(_slot!)),
        icon: const Icon(Icons.delete_outline_rounded),
      ),
      IconButton.filled(
        tooltip: tr('Done'),
        style: AppTheme.mainIcon(context),
        onPressed: onDone,
        icon: const Icon(Icons.check_rounded),
      ),
    ],
  );

  /// Large enough for a page as it is on paper.
  bool get _tablet => MediaQuery.sizeOf(context).shortestSide >= Breakpoints.medium;

  /// The page has all there is below the bar at the top, and is moved about in it. On a phone
  /// that's only so while someone writes by hand.
  bool get _isWindow => _tablet || _inWindow;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final two = _tablet && screen.width > screen.height * 1.12;
    if (two != _two) {
      _two = two;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editor != null) unawaited(_look());
      });
    }
    final there = _editor != null && _book != null;
    final inking = _onHand != null;
    final onLine = inking && (!_tablet || !_onHand!.isDirect);
    return PopScope(
      canPop: _slot == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_finish());
      },
      child: Scaffold(
        backgroundColor: _table(context),
        // The keyboard of what was read is over a sheet, not below it.
        resizeToAvoidBottomInset: _tablet || !inking,
        appBar: AppBar(
          backgroundColor: _table(context),
          leading: onLine ? BackButton(onPressed: () => unawaited(_finish())) : null,
          titleSpacing: onLine ? 4 : null,
          title: !there
              ? null
              : onLine && _tablet
              ? _inkTitle
              : onLine && _isLow
              ? _lowTitle
              : onLine
              ? Text(_dayTitle)
              : _tablet
              ? _wideTitle
              : Text(_book!.name),
          actions: [
            if (there)
              if (onLine)
                ..._inkActions
              else ...[
                if (_close)
                  IconButton(
                    tooltip: tr('The whole page'),
                    onPressed: () {
                      _away = null;
                      unawaited(_lens.to(1, Offset.zero));
                    },
                    icon: const Icon(Icons.fit_screen_outlined),
                  )
                else if (_day != _each.startOf(DateTime.now()))
                  IconButton(
                    tooltip: tr('Today'),
                    onPressed: () => unawaited(_to(dateOf(DateTime.now()))),
                    icon: const Icon(Icons.today_rounded),
                  ),
                IconButton(
                  tooltip: tr('Calendar'),
                  onPressed: _calendar,
                  icon: const Icon(Icons.calendar_month_rounded),
                ),
                IconButton(
                  tooltip: tr('What to do with this planner'),
                  onPressed: _options,
                  icon: const Icon(Icons.more_vert_rounded),
                ),
              ],
            const SizedBox(width: 8),
          ],
        ),
        body: _whenOpen((editor) {
          final book = _book;
          if (book == null) return const SizedBox();
          final spot = _slot == null ? null : _seen?.out.spots[_slot];
          final typing = spot != null && !inking;
          Widget page(BuildContext context, BoxConstraints box) => _seen == null
              ? const Center(child: CircularProgressIndicator())
              : _isWindow
              ? _windowOf(book, box)
              : _dayOf(book, box);
          if (_tablet) return _desk(page, bar: typing ? _bar(spot) : null);
          return Column(
            children: [
              if (!_inWindow && MediaQuery.viewInsetsOf(context).bottom < 80) _week(book),
              Expanded(child: LayoutBuilder(builder: page)),
              if (typing) _bar(spot) else if (inking) _inkPanel,
            ],
          );
        }),
      ),
    );
  }

  Widget _week(Book book) => SizedBox(
    height: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35).scale(40) + 26,
    child: PageView.builder(
      controller: _weeks,
      itemBuilder: (context, week) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            for (var i = 0; i < _across; i++)
              Expanded(
                child: () {
                  final day = _each.numbered(week * _across + i - _before);
                  return _DayCell(
                    _each,
                    day,
                    on: day == _day || _two && day == _beside,
                    today: day == _each.startOf(DateTime.now()),
                    filled: _shelf.plans.isPageFilled(book.id, day),
                    tab: _shelf.tabOf(planPage(book.id, day)),
                    onTap: () => unawaited(_to(day)),
                  );
                }(),
              ),
          ],
        ),
      ),
    ),
  );

  /// Which planners are gathered here, and the way to others.
  Widget get _gathers {
    final chosen = _shelf.plans.looks[widget.book]!.gathers.where(
      (one) => _shelf.bookById(one) != null,
    );
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => unawaited(_gather()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 10, 13),
          child: Row(
            spacing: 12,
            children: [
              const Icon(Icons.merge_rounded, size: 24),
              Expanded(
                child: Text(
                  chosen.isEmpty
                      ? tr('Gather from other planners')
                      : tr('Gathered from {names}', {'names': _namesOf(_shelf, chosen)}),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dayOf(Book book, BoxConstraints box) {
    final theme = Theme.of(context);
    final wide = math.min(box.maxWidth - 28, 560.0);
    _dot = wide / book.size.width;
    final tab = _shelf.tabOf(planPage(book.id, _seen!.day));
    final today = dateOf(DateTime.now());
    final now = _each.startOf(today);
    final left = _day == now && _seen!.day == now
        ? _shelf.plans.leftBefore(book.id, today)
        : const <PlanEntry>[];
    final more = _seen!.out.more;
    final none = !_shelf.plans.entries.values.any((one) => one.planner == book.id);
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragEnd: (at) {
        final speed = at.primaryVelocity ?? 0;
        if (speed.abs() > 250) unawaited(_to(_each.after(_day, speed < 0 ? 1 : -1)));
      },
      child: SingleChildScrollView(
        key: const PageStorageKey('planner-page'),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
        child: Center(
          child: SizedBox(
            width: wide,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tab == null ? const SizedBox(height: 8) : _TabRoom(tab),
                _Magnified(
                  _lens,
                  onHand: () => _away = null,
                  key: _paperKey,
                  size: Size(wide, wide * book.size.height / book.size.width),
                  ink: _inkLayer,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, shown) => FadeTransition(
                      opacity: shown,
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(
                            (child.key == ValueKey(_seen!.day)) == _forth ? 0.12 : -0.12,
                            0,
                          ),
                          end: Offset.zero,
                        ).animate(shown),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(key: ValueKey(_seen!.day), child: _paper(_seen!, wide)),
                  ),
                ),
                if (_seen!.out.isCut)
                  TextButton(onPressed: _writeNote, child: Text(tr('Read the whole note'))),
                if (more > 0)
                  TextButton(
                    onPressed: _list,
                    child: Text(tr('{count} more on this day', {'count': more})),
                  ),
                if (left.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _LeftOver(left, onTake: () => _takeAlong(left)),
                ],
                if (none)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _each == PlanEach.month
                          ? tr(
                              'Tap a day to fill it in. Pull with two fingers to see the page larger.',
                            )
                          : _each == PlanEach.year
                          ? tr('Tap a line to write what you want to do in that month.')
                          : tr(
                              'Tap a line to write on it, a box to tick it off. Pull with two fingers to see it larger.',
                            ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                const SizedBox(height: 12),
                if (_slot == null) ...[
                  if (_wide) ...[_gathers, const SizedBox(height: 8)],
                  _Doings(ground: theme.colorScheme.surfaceContainerLow, [
                    (Icons.more_time_rounded, tr('Add a plan'), _new),
                    (Icons.add_task_rounded, tr('Add a task'), _newTask),
                  ]),
                  const SizedBox(height: 8),
                  _Doings(ground: theme.colorScheme.surfaceContainerLow, [
                    (Icons.brush_outlined, tr('Decorate the page'), _decorate),
                    // Without any there's nothing of them on the page to tap. Those of a year are
                    // all from other planners.
                    if (_each != PlanEach.year && _seen!.out.sections.contains(PlanSection.habit))
                      (Icons.event_repeat_rounded, tr('Habits'), _habits),
                  ]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How near the page is looked at: [scale] times as large, its corner at [at].
class _Lens extends ChangeNotifier {
  _Lens(TickerProvider on)
    : _run = AnimationController(vsync: on, duration: const Duration(milliseconds: 240)) {
    _run.addListener(() {
      final t = Curves.easeOutCubic.transform(_run.value);
      glide.value = ui.lerpDouble(_glideFrom, _glideTo, t)!;
      _set(ui.lerpDouble(_from.$1, _to.$1, t)!, Offset.lerp(_from.$2, _to.$2, t)!);
    });
  }

  final AnimationController _run;
  (double, Offset) _from = (1, Offset.zero), _to = (1, Offset.zero);

  static const most = 8.0;
  double scale = 1;
  Offset at = Offset.zero;

  /// Of the page as a whole, and of the window it's seen through.
  Size size = Size.zero, window = Size.zero;

  /// How far the line that's written on went along to the left, in its own millimetres.
  final glide = ValueNotifier<double>(0);
  double _glideFrom = 0, _glideTo = 0;

  bool get isClose => scale > 1.02;

  (double, Offset) _within(double scale, Offset at) {
    final near = scale.clamp(1.0, most);
    // What's smaller than the window is in the middle of it.
    double along(double at, double size, double window) =>
        size <= window ? (window - size) / 2 : at.clamp(window - size, 0);
    return (
      near,
      Offset(
        along(at.dx, size.width * near, window.width),
        along(at.dy, size.height * near, window.height),
      ),
    );
  }

  /// It was put somewhere on purpose, outside of what can be seen of it otherwise.
  bool _put = false;

  /// For a page of [size] in a [window]: to be told while it's laid out.
  void fit(Size size, Size window) {
    if (size == this.size && window == this.window) return;
    this
      ..size = size
      ..window = window;
    if (_run.isAnimating || _put) return;
    final (near, there) = _within(scale, at);
    _place(near, there);
  }

  void _place(double scale, Offset at) {
    this
      ..scale = scale
      ..at = at;
  }

  /// There from now on, without saying so: to be told while it's laid out.
  void put(double scale, Offset at) {
    _run.stop();
    _place(scale, at);
    _put = true;
  }

  /// Nobody moves it any more but a hand.
  void still() => _run.stop();

  void _set(double scale, Offset at) {
    _place(scale, at);
    notifyListeners();
  }

  /// By hand: right away.
  void hold(double scale, Offset at) {
    _run.stop();
    _put = false;
    final (near, there) = _within(scale, at);
    _set(near, there);
  }

  /// With [anywhere] also to where it can't be moved by hand. [still] for who doesn't want
  /// anything to move: it's there right away.
  Future<void> to(
    double scale,
    Offset at, {
    double glide = 0,
    bool anywhere = false,
    bool still = false,
  }) async {
    _put = anywhere;
    _from = (this.scale, this.at);
    _to = anywhere ? (scale, at) : _within(scale, at);
    _glideFrom = this.glide.value;
    _glideTo = glide;
    if (_from == _to && _glideFrom == _glideTo) return;
    if (still) {
      _run.stop();
      this.glide.value = glide;
      return _set(_to.$1, _to.$2);
    }
    await _run.forward(from: 0).orCancel.onError<TickerCanceled>((_, _) {});
  }

  @override
  void dispose() {
    _run.dispose();
    glide.dispose();
    super.dispose();
  }
}

/// Two fingers are for the page, whatever else would like them; and one is as well once it's
/// looked at up close.
class _LensGesture extends ScaleGestureRecognizer {
  _LensGesture(this._lens);

  final _Lens _lens;
  Offset? _down;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    // Those that were down already: this one is counted later.
    _down = pointerCount == 0 ? event.position : null;
    if (pointerCount > 0) resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && _lens.isClose) {
      if (_down case final down? when (event.position - down).distance > 6) {
        _down = null;
        resolve(GestureDisposition.accepted);
      }
    }
    super.handleEvent(event);
  }
}

/// The page through a [_Lens]: pulled larger with two fingers and moved with one, inside the
/// room it has as a whole.
class _Magnified extends StatefulWidget {
  const _Magnified(
    this.lens, {
    required this.size,
    required this.onHand,
    required this.child,
    this.window,
    this.ink,
    super.key,
  });

  final _Lens lens;

  /// Of the page; and of what it's seen through, where that isn't as large.
  final Size size;
  final Size? window;

  /// Puts what takes pens around it.
  final Widget Function(Widget child)? ink;

  /// Someone moved it by hand.
  final VoidCallback onHand;
  final Widget child;

  @override
  State<_Magnified> createState() => _MagnifiedState();
}

class _MagnifiedState extends State<_Magnified> {
  double _scale = 1;

  /// What's under the fingers, on the page.
  Offset _held = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final window = widget.window;
    final lens = widget.lens..fit(widget.size, window ?? widget.size);
    final ink = widget.ink ?? (child) => child;
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        _LensGesture: GestureRecognizerFactoryWithHandlers<_LensGesture>(
          () => _LensGesture(lens),
          (one) => one
            ..onStart = (at) {
              _scale = lens.scale;
              _held = (at.localFocalPoint - lens.at) / lens.scale;
            }
            ..onUpdate = (at) {
              // One finger on a page that's seen whole does nothing here.
              if (at.pointerCount < 2 && !lens.isClose) return;
              widget.onHand();
              final scale = (_scale * at.scale).clamp(1.0, _Lens.most);
              lens.hold(scale, at.localFocalPoint - _held * scale);
            }
            ..onEnd = (_) {
              if (!lens.isClose) lens.hold(1, Offset.zero);
            },
        ),
      },
      child: ink(
        ListenableBuilder(
          listenable: lens,
          builder: (context, child) {
            final page = Transform(
              transform: Matrix4.identity()
                ..translateByDouble(lens.at.dx, lens.at.dy, 0, 1)
                ..scaleByDouble(lens.scale, lens.scale, 1, 1),
              child: child,
            );
            if (window != null) {
              return ClipRect(
                child: SizedBox.fromSize(
                  size: window,
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: widget.size.width,
                    maxWidth: widget.size.width,
                    minHeight: widget.size.height,
                    maxHeight: widget.size.height,
                    child: page,
                  ),
                ),
              );
            }
            return ClipRRect(
              clipBehavior: lens.isClose ? Clip.antiAlias : Clip.none,
              borderRadius: BorderRadius.circular(6),
              child: page,
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// A note, with all the room there is to write it. What's on it when it's left is kept.
class _NotePage extends StatefulWidget {
  const _NotePage({
    required this.title,
    required this.text,
    required this.look,
    required this.onKeep,
    this.onHand,
  });

  /// The day it's of, or all of them.
  final String title;
  final String text;
  final PlanLook look;

  /// The app is put away: it's kept already.
  final ValueChanged<String> onKeep;

  /// It's to be written by hand instead: on the page itself, after this one is left.
  final VoidCallback? onHand;

  static const most = 5000;

  @override
  State<_NotePage> createState() => _NotePageState();
}

class _NotePageState extends State<_NotePage> {
  late final _text = TextEditingController(text: widget.text);
  late final _life = AppLifecycleListener(onPause: () => widget.onKeep(_text.text.trim()));

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void dispose() {
    _life.dispose();
    _text.dispose();
    super.dispose();
  }

  void _leave() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final ink = PlanPage.inkOn(look.paper);
    final face = fontStyle(look.text)
        .copyWith(fontSize: 21 * (planFonts[look.text]?.$1 ?? 0.9) / 0.9, height: 1.45, color: ink);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: Scaffold(
        backgroundColor: look.paper,
        appBar: AppBar(
          backgroundColor: look.paper,
          foregroundColor: ink,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Notes')),
              Text(
                widget.title,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: ink),
              ),
            ],
          ),
          actions: [
            if (widget.onHand case final onHand?)
              IconButton(
                tooltip: tr('Write by hand'),
                onPressed: () {
                  onHand();
                  _leave();
                },
                icon: const Icon(Icons.draw_outlined),
              ),
            const SizedBox(width: 4),
            IconButton.filled(
              tooltip: tr('Done'),
              style: AppTheme.mainIcon(context),
              onPressed: _leave,
              icon: const Icon(Icons.check_rounded),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: SafeArea(
          child: TextField(
            key: const Key('plan-note'),
            controller: _text,
            autofocus: true,
            expands: true,
            maxLines: null,
            maxLength: _NotePage.most,
            textAlignVertical: TextAlignVertical.top,
            textCapitalization: TextCapitalization.sentences,
            style: face,
            cursorColor: PlanPage.seenOn(look.main, look.paper),
            // Only when it's about to matter.
            buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                currentLength < _NotePage.most * 0.9 ? null : Text('$currentLength/$maxLength'),
            decoration: InputDecoration(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              hintText: tr('Write…'),
              hintStyle: face.copyWith(color: ink.withValues(alpha: 0.45)),
            ),
          ),
        ),
      ),
    );
  }
}

/// A day in the row at the top, or a week, month or year.
class _DayCell extends StatelessWidget {
  const _DayCell(
    this.each,
    this.day, {
    required this.on,
    required this.today,
    required this.filled,
    required this.tab,
    required this.onTap,
  });

  final PlanEach each;
  final DateTime day;
  final bool on;
  final bool today;
  final bool filled;
  final PageTab? tab;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = on ? colors.onPrimary : colors.onSurface;
    final (above, below, now) = switch (each) {
      PlanEach.day => (shortWeekday(day.weekday - 1), '${day.day}', tr('Today')),
      PlanEach.week => (
        shortMonth(day.month),
        '${day.day}–${dayAfter(day, 6).day}',
        tr('This week'),
      ),
      PlanEach.month => ('${day.year}', shortMonth(day.month), tr('This month')),
      PlanEach.year => (tr('Year'), '${day.year}', tr('This year')),
    };
    return Semantics(
      button: true,
      selected: on,
      label: [
        spanInWords(context, each, day),
        if (today) now,
        if (tab case final tab?) _spokenTab(tab) else if (filled) tr('Filled in'),
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
          decoration: BoxDecoration(
            color: on ? colors.primary : null,
            borderRadius: BorderRadius.circular(16),
            border: today && !on ? Border.all(color: colors.primary, width: 1.6) : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  above,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ink),
                ),
                Text(
                  below,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  width: 18,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: tab?.colour.color ?? (filled ? (on ? ink : colors.primary) : null),
                    borderRadius: BorderRadius.circular(3),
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

/// What wasn't done before today.
class _LeftOver extends StatelessWidget {
  const _LeftOver(this.left, {required this.onTake});

  final List<PlanEntry> left;
  final VoidCallback onTake;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Not done yet:'),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            Text(
              left.map((one) => one.said).join(', '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
      const SizedBox(width: 10),
      TextButton(
        onPressed: onTake,
        child: Text(
          tr('Take to today'),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
      ),
    ],
  );
}

/// All that's planned on a day, also what its page has no line for.
class _DayList extends StatelessWidget {
  const _DayList(this.pictures, this.plan, {required this.look, required this.onTap});

  final SmallPictures pictures;
  final DayPlan plan;
  final PlanLook look;
  final ValueChanged<PlanEntry> onTap;

  @override
  Widget build(BuildContext context) {
    final all = [...plan.plans, ...plan.tasks.values];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(dayInWords(context, plan.day), style: _heading(context)),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 20),
            itemCount: all.length,
            itemBuilder: (context, index) {
              final one = all[index];
              return ListTile(
                leading: one.begins == null
                    ? _TaskBox(
                        pictures,
                        done: one.done,
                        faces: one.boxesOver(plan.faces),
                        look: look,
                      )
                    : Text(
                        clockTime(one.begins!),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                title: _Written(one, rows: 3),
                trailing: one.remind == null ? null : const Icon(Icons.notifications_rounded),
                onTap: () => onTap(one),
              );
            },
          ),
        ),
      ],
    );
  }
}
