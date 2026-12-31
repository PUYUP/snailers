part of 'canvas_page.dart';

/// Whatever [page] is: a day of a planner is filled in there, any other page is open to
/// decorate.
Widget _placeOf(String page) => switch (planIn(page)) {
  (final book, final day) => PlannerPage(book, day: day),
  null => CanvasPage(page: page),
};

/// "Wednesday, January 6"; with the year when it's another one.
String _dayInWords(BuildContext context, DateTime day) =>
    '${weekdayNames[day.weekday - 1]}, ${dayAndYear(context, day)}';

/// A planner, open at a day: a tap on a line writes there, a tap on a box ticks it off. What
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

class _PlannerPageState extends ConsumerState<PlannerPage> with _Makers, _OnShelf, _Moves {
  late DateTime _day = dateOf(widget.day ?? DateTime.now());

  /// What's on the screen, and which day that is: the next one takes a moment.
  ({DateTime day, PlanPage out, Leaf leaf})? _seen;
  int _turn = 0;
  bool _forth = true;

  late final AppLifecycleListener _life;

  Shelf get _shelf => _editor!.shelf;
  Book? get _book => _shelf.bookById(widget.book);
  String get _page => planPage(widget.book, _day);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onPause: () => unawaited(_finish()),
      onResume: () {
        if (_editor != null) unawaited(_look());
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    _typing.dispose();
    _focus.dispose();
    _weeks.dispose();
    super.dispose();
  }

  @override
  void _opened() => unawaited(_look());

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
    final (turn, day) = (++_turn, _day);
    bool late() => !mounted || turn != _turn;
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
    setState(() => _seen = (day: day, out: out, leaf: leaf));
    final fonts = {
      for (final one in [...leaf.things, ...out.written.values])
        if (one is Words && !fontIsHere(one.style.font, bold: one.style.bold))
          (one.style.font, one.style.bold),
    };
    for (final (font, bold) in fonts) {
      if (await fetchFont(font, bold: bold) && mounted) setState(() => drawnAgain++);
    }
  }

  Future<void> _to(DateTime day) async {
    if (day == _day) return;
    await _finish();
    if (!mounted) return;
    setState(() {
      _forth = day.isAfter(_day);
      _day = day;
    });
    _showWeek();
    await _look();
  }

  // ----------------------------------------------------------------------- the weeks ----

  /// Weeks are counted from this Monday on.
  static final _first = DateTime(2000, 1, 3);
  static int _weekOf(DateTime day) =>
      DateTime.utc(
        day.year,
        day.month,
        day.day,
      ).difference(DateTime.utc(_first.year, _first.month, _first.day)).inDays ~/
      7;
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

  /// What was written on lines that aren't kept yet: it's seen there already.
  final Map<String, String> _pending = {};

  Future<void> _write(String slot) async {
    if (_slot == slot) return _focus.requestFocus();
    if (_pending.containsKey(slot)) await _finishing;
    if (!mounted || _seen?.out.spots[slot] == null) return;
    _slot == null ? _begin(slot) : await _finish(then: slot);
  }

  void _begin(String slot) {
    setState(() {
      _slot = slot;
      _typing.text = _pending[slot] ?? _seen!.out.spots[slot]?.entry?.text ?? '';
      _typing.selection = TextSelection.collapsed(offset: _typing.text.length);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _slot != null) _focus.requestFocus();
    });
  }

  /// Keeps what was written, and goes on to another line right away if there's one: who types
  /// on doesn't wait for it.
  Future<void> _finish({String? then}) async {
    final (slot, seen) = (_slot, _seen);
    if (slot == null || seen == null) return _finishing;
    final (before, text) = (_finishing, _typing.text.trim());
    _pending[slot] = text;
    if (then != null) {
      _begin(then);
    } else {
      setState(() => _slot = null);
      _focus.unfocus();
    }
    late final Future<void> work;
    work =
        () async {
          await before;
          await _keep(slot, seen, text);
        }().whenComplete(() {
          _pending.remove(slot);
          if (identical(_finishing, work)) _finishing = null;
          if (mounted) setState(() {});
        });
    _finishing = work;
    await work;
  }

  /// The line below, of the same part of the page.
  static String? _after(String slot, PlanPage out) {
    final kind = out.spots[slot]?.kind;
    final all = [
      for (final MapEntry(:key, :value) in out.spots.entries)
        if (value.kind == kind) key,
    ];
    final at = all.indexOf(slot) + 1;
    return at < all.length ? all[at] : null;
  }

  Future<void> _keep(
    String slot,
    ({DateTime day, PlanPage out, Leaf leaf}) seen,
    String text,
  ) async {
    final spot = seen.out.spots[slot];
    if (spot == null) return;
    final had = spot.entry;
    if (text == (had?.text ?? '')) return;
    final now = _entryAt(spot, seen.day).but(text: text);
    if (!mounted) {
      // Somewhere else already: it's kept all the same.
      await (text.isEmpty ? _shelf.dropEntry(had!) : _shelf.putEntry(now));
      return;
    }
    if (text.isEmpty) return _drop(had!);
    await _stored(context, () => _shelf.putEntry(now));
    if (mounted) await _look();
  }

  PlanEntry _entryAt(PlanSpot spot, DateTime day) =>
      spot.entry ??
      PlanEntry(
        id: freshId(),
        planner: widget.book,
        day: day,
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

  Future<void> _change(Future<Undo> Function(Book book, DateTime day) what) async {
    await _finish();
    final (book, seen) = (_book, _seen);
    if (!mounted || book == null || seen == null) return;
    unawaited(HapticFeedback.lightImpact());
    await _stored(context, () => what(book, seen.day));
    if (mounted) await _look();
  }

  Future<void> _tick(int row) async {
    final one = _seen?.out.plan.tasks[row];
    // Nothing to do there yet.
    if (one == null) return _write('plan.task.$row');
    await _change((_, _) => _shelf.putEntry(one.but(done: !one.done)));
  }

  Future<void> _habit(String id) =>
      _change((book, day) => _shelf.keepHabit(book, day, id, kept: !_shelf.plans.isKept(id, day)));

  Future<void> _mood(DayMood mood) => _change(
    (book, day) => _shelf.feel(book, day, _shelf.plans.moodOf(day) == mood ? null : mood),
  );

  /// All about one thing: its hour, its bell and how often it comes back. With what was
  /// written so far, if it's being written now.
  Future<void> _about(PlanSpot spot) async {
    final (book, seen) = (_book, _seen);
    if (book == null || seen == null) return;
    final typed = _slot != null && identical(seen.out.spots[_slot], spot);
    final entry = _entryAt(spot, seen.day);
    final text = typed ? _typing.text.trim() : entry.text;
    if (typed) {
      _focus.unfocus();
      setState(() => _slot = null);
    } else {
      await _finish();
    }
    if (!mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final asked = await showModalBottomSheet<_Planned>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PlanSheet(
        entry: entry.but(text: text),
        isNew: spot.entry == null,
        routine: _shelf.plans.routines[entry.routine],
      ),
    );
    if (!mounted) return;
    if (asked == null) {
      // Closed without a word: what was typed before isn't lost.
      if (typed && text != entry.text) {
        await (text.isEmpty
            ? _drop(entry)
            : _stored(context, () => _shelf.putEntry(entry.but(text: text))));
      }
      if (mounted) await _look();
      return;
    }
    final changes = asked.changes(_shelf.plans, spot.entry);
    final undo = await _stored(
      context,
      () => _shelf.plan(changes, on: book, day: asked.now?.day ?? seen.day),
    );
    if (undo == null || !mounted) return;
    if (asked.now == null) tell(tr('Taken off the plan.'), undo);
    if (asked.now case final now? when now.day != seen.day) {
      tell(tr('Moved to {day}.', {'day': _dayInWords(context, now.day)}), undo);
      // The day it was on looks otherwise as well.
      unawaited(_shelf.renewStale().onError((_, _) => false));
    }
    if (asked.now?.remind != null) unawaited(askToRing(ref));
    await _look();
  }

  /// Something new at an hour that has no line.
  Future<void> _new() {
    final taken = {
      for (final spot in _seen!.out.spots.values)
        if (spot.entry != null) ?spot.begins,
    };
    final now = DateTime.now();
    var hour = _day == dateOf(now) ? math.min(23, now.hour + 1) : 9;
    while (hour < 23 && taken.contains(hour * 60)) {
      hour++;
    }
    return _about(PlanSpot(PlanKind.plan, begins: hour * 60));
  }

  Future<void> _takeAlong(List<PlanEntry> left) async {
    await _finish();
    final book = _book;
    if (book == null || !mounted) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.takeAlong(left, book, _day));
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
    await _sheet((_) => _HabitSheet(_shelf, book, _day));
    if (mounted) await _look();
  }

  Future<void> _style() async {
    final book = _book!;
    final look = await Navigator.push<PlanLook>(
      context,
      MaterialPageRoute(
        builder: (_) => _PlanStylePage(_editor!, look: _shelf.plans.looks[book.id]!, sample: _seen),
      ),
    );
    if (look == null || !mounted) return;
    if (sameLook(look, _shelf.plans.looks[book.id]!)) return;
    final tell = _undoneFrom(context, _shelf);
    final undo = await _stored(context, () => _shelf.restyle(book, look, _day));
    if (undo == null || !mounted) return;
    tell(tr('Every page has the new style.'), undo);
    await _look();
  }

  Future<void> _all() async {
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
        (Icons.auto_stories_outlined, tr('All pages'), () => unawaited(_all())),
        (Icons.format_paint_outlined, tr('Planner style'), () => unawaited(_style())),
        (Icons.task_alt_rounded, tr('Habits'), () => unawaited(_habits())),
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

    return _DayList(plan, onTap: open);
  });

  // --------------------------------------------------------------------- on the page ----

  /// What a tap on [thing] does, and how that's called; null when it does nothing.
  ({String label, bool? on, VoidCallback act})? _doing(Boxed thing) {
    final out = _seen!.out;
    final [_, role, slot, ...] = thing.id.split('.');
    String when(PlanSpot spot) => clockTime(spot.begins ?? 0);
    switch (role) {
      case 'say' || 'rule' || 'hour' || 'bell':
        final name = 'plan.say.$slot';
        final spot = out.spots[name];
        if (spot == null) return null;
        final text = spot.entry?.text ?? tr('Write here');
        final asks = role != 'say' && role != 'rule' && spot.entry != null;
        return (
          label: asks ? '${when(spot)}, ${tr('Time and reminder')}' : '${when(spot)}, $text',
          on: null,
          act: () => unawaited(asks ? _about(spot) : _write(name)),
        );
      case 'task' || 'line':
        final name = 'plan.task.$slot';
        if (out.spots[name] case final spot?) {
          return (
            label: '${tr('Task')}, ${spot.entry?.text ?? tr('Write here')}',
            on: null,
            act: () => unawaited(_write(name)),
          );
        }
      case 'box' || 'tick':
        final row = int.parse(slot);
        final one = out.plan.tasks[row];
        return (
          label: one?.text ?? tr('Task'),
          on: one?.done ?? false,
          act: () => unawaited(_tick(row)),
        );
      case 'note' || 'under':
        return (
          label: '${tr('Notes')}, ${out.plan.note?.text ?? tr('Write here')}',
          on: null,
          act: () => unawaited(_write('plan.note.0')),
        );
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
      case 'day' || 'date':
        return (label: tr('Calendar'), on: null, act: () => unawaited(_calendar()));
    }
    return null;
  }

  /// Everything there is to tap, wherever it lies.
  List<Boxed> get _within {
    final (day: _, :out, :leaf) = _seen!;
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
    Boxed? nearest;
    var (least, size) = (16 / scale, double.infinity);
    for (final one in _within) {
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
      unawaited(_finish());
    } else {
      _doing(nearest)!.act();
    }
  }

  Widget _paper(double wide) {
    final (:day, :out, :leaf) = _seen!;
    final size = _book!.size;
    final scale = wide / size.width;
    final written = _slot == null ? null : _wordsAt(_slot!);
    return SizedBox(
      key: ValueKey(day),
      width: wide,
      height: size.height * scale,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (at) => _tapped(at.localPosition / scale, scale),
            child: LeafThumb(
              leaf: _slot == null && _pending.isEmpty
                  ? leaf
                  : Leaf(
                      paper: leaf.paper,
                      things: [
                        for (final one in leaf.things)
                          if (one.id != _slot && !_pending.containsKey(one.id)) one,
                        if (day == _day)
                          for (final MapEntry(key: id, value: text) in _pending.entries)
                            if (id != _slot && text.isNotEmpty) ?_wordsAt(id)?.changed(text: text),
                      ],
                    ),
              size: size,
              pictures: _editor!.picture,
              news: _editor,
              height: size.height * scale,
            ),
          ),
          for (final one in _within)
            // Its line and its tick say the same again.
            if (!const {'rule', 'line', 'under', 'tick', 'icon', 'face'}.contains(roleOf(one.id)))
              if (_doing(one) case final doing?)
                Positioned.fromRect(
                  rect: one.bounds.topLeft * scale & one.bounds.size * scale,
                  child: IgnorePointer(
                    child: Semantics(
                      container: true,
                      button: true,
                      checked: doing.on,
                      label: doing.label,
                      onTap: doing.act,
                    ),
                  ),
                ),
          if (written != null) _field(written, scale),
        ],
      ),
    );
  }

  Words? _wordsAt(String slot) =>
      _seen!.leaf.things.whereType<Words>().where((one) => one.id == slot).firstOrNull ??
      _seen!.out.written[slot];

  /// What's written looks as it will on the page, and is where it will be.
  Widget _field(Words words, double scale) {
    final Words(:style, :pose, size: box) = words;
    final note = roleOf(words.id) == 'note';
    final letters = math.max(12.5, style.size * pose.scale * scale);
    final row = letters * (note ? style.rows : 1.2);
    final wide = box.width * pose.scale * scale;
    final high = note ? math.max(row, box.height * pose.scale * scale) : row;
    final face = fontStyle(
      style.font,
      bold: style.bold,
    ).copyWith(fontSize: letters, height: note ? style.rows : 1.2, color: style.color);
    return Positioned(
      left: pose.at.dx * scale - wide / 2 - 4,
      top: pose.at.dy * scale - high / 2 - 4,
      width: wide + 8,
      child: Transform.rotate(
        angle: pose.turn,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            // As large as on the page, which doesn't grow with the letters of the phone.
            child: MediaQuery.withNoTextScaling(
              child: TextField(
                key: const Key('plan-text'),
                controller: _typing,
                focusNode: _focus,
                style: face,
                strutStyle: StrutStyle.fromTextStyle(face, forceStrutHeight: true),
                textAlign: style.align,
                maxLines: note ? null : 1,
                minLines: 1,
                maxLength: note ? 2000 : 500,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: note ? TextInputAction.newline : TextInputAction.next,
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
                // Or the keyboard goes away and comes back.
                onEditingComplete: () {},
                onSubmitted: note
                    ? null
                    : (_) => unawaited(_finish(then: _after(words.id, _seen!.out))),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Above the keyboard: what belongs to the line that's written.
  Widget _bar(PlanSpot spot) {
    final entry = spot.entry;
    final plan = spot.kind == PlanKind.plan;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: spot.kind == PlanKind.note
                  ? const SizedBox()
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          spacing: 8,
                          children: [
                            if (plan) ...[
                              _Pill(
                                icon: Icons.schedule_rounded,
                                label: clockTime(spot.begins ?? 0),
                                spoken: '${tr('Time')}, ${clockTime(spot.begins ?? 0)}',
                                field: true,
                                onTap: () => unawaited(_about(spot)),
                              ),
                              _Pill(
                                icon: entry?.remind == null
                                    ? Icons.notifications_none_rounded
                                    : Icons.notifications_active_rounded,
                                label: tr('Remind me'),
                                on: entry?.remind != null,
                                field: true,
                                onTap: () => unawaited(_about(spot)),
                              ),
                            ] else
                              _Pill(
                                icon: Icons.repeat_rounded,
                                label: tr('Repeat'),
                                on: entry?.routine != null,
                                field: true,
                                onTap: () => unawaited(_about(spot)),
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
            IconButton.filled(
              tooltip: tr('Done'),
              onPressed: () => unawaited(_finish()),
              icon: const Icon(Icons.check_rounded),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _slot == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_finish());
    },
    child: Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(
        backgroundColor: _table(context),
        title: Text(_editor == null ? '' : _book?.name ?? ''),
        actions: [
          if (_editor != null && _book != null) ...[
            if (_day != dateOf(DateTime.now()))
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
        return Column(
          children: [
            if (MediaQuery.viewInsetsOf(context).bottom < 80) _week(book),
            Expanded(
              child: _seen == null
                  ? const Center(child: CircularProgressIndicator())
                  : LayoutBuilder(builder: (context, box) => _dayOf(book, box)),
            ),
            if (spot != null) _bar(spot),
          ],
        );
      }),
    ),
  );

  Widget _week(Book book) => SizedBox(
    height: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35).scale(40) + 26,
    child: PageView.builder(
      controller: _weeks,
      itemBuilder: (context, week) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: () {
                  final day = dayAfter(_first, week * 7 + i);
                  return _DayCell(
                    day,
                    on: day == _day,
                    today: day == dateOf(DateTime.now()),
                    filled: _shelf.plans.isFilled(book.id, day),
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

  Widget _dayOf(Book book, BoxConstraints box) {
    final theme = Theme.of(context);
    final wide = math.min(box.maxWidth - 28, 560.0);
    final tab = _shelf.tabOf(planPage(book.id, _seen!.day));
    final today = dateOf(DateTime.now());
    final left = _day == today && _seen!.day == today
        ? _shelf.plans.leftBefore(book.id, today)
        : const <PlanEntry>[];
    final more = _seen!.out.more;
    final none = !_shelf.plans.entries.values.any((one) => one.planner == book.id);
    return GestureDetector(
      excludeFromSemantics: true,
      onHorizontalDragEnd: (at) {
        final speed = at.primaryVelocity ?? 0;
        if (speed.abs() > 250) unawaited(_to(dayAfter(_day, speed < 0 ? 1 : -1)));
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
        child: Center(
          child: SizedBox(
            width: wide,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                tab == null ? const SizedBox(height: 8) : _TabRoom(tab),
                AnimatedSwitcher(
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
                  child: _paper(wide),
                ),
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
                      tr('Tap a line to write on it, and a box to tick it off.'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                const SizedBox(height: 12),
                if (_slot == null)
                  _Doings(ground: theme.colorScheme.surfaceContainerLow, [
                    (Icons.brush_outlined, tr('Decorate the page'), _decorate),
                    tab == null
                        ? (Icons.bookmark_border_rounded, tr('Mark'), _mark)
                        : (Icons.bookmark_rounded, tr('Edit tab'), _mark),
                  ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A day in the row at the top.
class _DayCell extends StatelessWidget {
  const _DayCell(
    this.day, {
    required this.on,
    required this.today,
    required this.filled,
    required this.tab,
    required this.onTap,
  });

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
    return Semantics(
      button: true,
      selected: on,
      label: [
        _dayInWords(context, day),
        if (today) tr('Today'),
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
                  shortWeekday(day.weekday - 1),
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ink),
                ),
                Text(
                  '${day.day}',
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
              left.map((one) => one.text).join(', '),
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
  const _DayList(this.plan, {required this.onTap});

  final DayPlan plan;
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
          child: Text(_dayInWords(context, plan.day), style: _heading(context)),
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
                    ? Icon(
                        one.done ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                      )
                    : Text(
                        clockTime(one.begins!),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                title: Text(one.text, maxLines: 3, overflow: TextOverflow.ellipsis),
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
