part of 'canvas_page.dart';

/// What was chosen about something in a planner.
class _Planned {
  const _Planned(this.now, {this.weekdays, this.routine, this.only = false});

  /// Null to take it away.
  final PlanEntry? now;

  /// The days of the week it comes back on, none for every day; null for once.
  final Set<int>? weekdays;

  /// What it was one day of until now, and whether it's about that day [only].
  final Routine? routine;
  final bool only;

  /// What that is in [plans]. [before] is what was there.
  Map<String, Json?> changes(Plans plans, PlanEntry? before) {
    final (now, routine) = (this.now, this.routine);
    if (routine != null && before != null) {
      if (only) {
        final one = now == null ? before.but(skipped: true) : now.but(id: before.id);
        return {'entry ${before.id}': one.toJson()};
      }
      final day = before.day;
      return {
        'routine ${routine.id}': routine.since.isBefore(day)
            ? routine.endingOn(dayAfter(day, -1)).toJson()
            : null,
        for (final one in plans.entries.values)
          if (one.routine == routine.id && !one.day.isBefore(day)) 'entry ${one.id}': null,
        if (now != null) ..._fresh(now.but(id: freshId(), routine: () => null)),
      };
    }
    return {
      if (before != null && (now == null || weekdays != null)) 'entry ${before.id}': null,
      if (now != null) ..._fresh(now),
    };
  }

  Map<String, Json?> _fresh(PlanEntry now) {
    final weekdays = this.weekdays;
    if (weekdays == null) return {'entry ${now.id}': now.toJson()};
    final one = Routine(
      id: freshId(),
      planner: now.planner,
      kind: now.kind,
      since: now.day,
      text: now.text,
      place: now.place,
      begins: now.begins,
      ends: now.ends,
      remind: now.remind,
      weekdays: weekdays,
      boxes: now.boxes,
      hand: now.hand,
    );
    return {
      'routine ${one.id}': one.toJson(),
      if (now.done && one.isOn(now.day))
        'entry ${one.idOn(now.day)}': one.on(now.day).but(done: true).toJson(),
    };
  }
}

/// Whether something is about one day only; null when it's left as it is.
Future<bool?> _askWhich(
  BuildContext context,
  String title, {
  required String one,
  required String all,
}) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        FilledButton.tonal(onPressed: () => Navigator.pop(context, true), child: Text(one)),
        FilledButton.tonal(onPressed: () => Navigator.pop(context, false), child: Text(all)),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
      ],
    ),
  ),
);

Future<bool?> _askWhichDays(BuildContext context) => _askWhich(
  context,
  tr('It comes back. Which ones?'),
  one: tr('Only this day'),
  all: tr('This one and all after it'),
);

/// All about one thing in a planner: what, when, whether the phone rings for it and how often
/// it comes back. Gives a [_Planned]. A plan without a word is a line to write on later.
class _PlanSheet extends ConsumerStatefulWidget {
  const _PlanSheet({
    required this.entry,
    required this.isNew,
    this.routine,
    this.isLine = false,
    this.each = PlanEach.day,
    this.editor,
    this.shelf,
  });

  final PlanEntry entry;
  final bool isNew;
  final Routine? routine;

  /// It's about a line that's on the page already.
  final bool isLine;

  /// What its page is for. An empty line can only be put on that of a day.
  final PlanEach each;

  /// Of the page it's on.
  final CanvasEditor? editor;

  /// It's written from elsewhere, not on a page: then it's asked in which planner on it.
  final Shelf? shelf;

  @override
  ConsumerState<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends ConsumerState<_PlanSheet> {
  late PlanEntry _now = widget.entry;
  late final _text = TextEditingController(text: widget.entry.text);
  late Set<int>? _weekdays = widget.routine?.weekdays;

  bool get _plan => _now.kind == PlanKind.plan;

  /// For the pictures that a box can be.
  CanvasEditor? _made;
  CanvasEditor get _editor =>
      widget.editor ??
      (_made ??= CanvasEditor(widget.shelf!, pro: ref.read(hasEverythingProvider)));

  @override
  void dispose() {
    _made?.dispose();
    _text.dispose();
    super.dispose();
  }

  // ---- the box before a task

  Plans get _plans => _editor.shelf.plans;
  PlanLook get _look => _plans.looks[_now.planner] ?? const PlanLook();

  /// As it is before all tasks on that page.
  Face _usualFace(Faced part) =>
      _plans.ownFace(part, _now.planner, _look.each.startOf(_now.day)) ??
      _plans.faceOf(_now.planner, part);

  void _boxed(Map<Faced, Face> boxes) {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _now = _now.but(boxes: boxes));
  }

  Future<void> _moreBoxes() async {
    FocusScope.of(context).unfocus();
    final now = await _pickFaces(
      context,
      _editor,
      _boxesAs(_usualFace, (part) => _now.boxes[part] ?? _usualFace(part)),
      main: _look.main,
      reach: _Reach.task,
      start: _now.done ? tickedBox : emptyBox,
    );
    if (now.isEmpty || !mounted) return;
    setState(() => _now = _now.but(boxes: _ownBoxes({..._now.boxes, ...now}, _usualFace)));
  }

  /// What's at hand: what the boxes of other tasks here are, and then what many things to do are
  /// about.
  late List<Map<Faced, Face>> _atHandBoxes = _boxesAtHand;
  List<Map<Faced, Face>> get _boxesAtHand {
    final seen = <String>{};
    return [
      for (final one in [
        if (widget.entry.boxes.isNotEmpty) widget.entry.boxes,
        ..._plans.boxesBefore(_now.planner),
        for (final sign in _errands) {emptyBox: Face(Face.emoji(sign))},
      ])
        if (seen.add(_boxesText(one))) one,
    ];
  }

  static final _errands = '🛒 💊 📞 💰 🧹 🎁 📚 💧 🌱 ✉️'.split(' ');
  static String _boxesText(Map<Faced, Face> boxes) =>
      [for (final part in ofBoxes) jsonEncode(boxes[part]?.toJson())].join();

  Widget _pickBox(String label, Map<Faced, Face> boxes) {
    final colors = Theme.of(context).colorScheme;
    final on = _boxesText(boxes) == _boxesText(_now.boxes);
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: () => _boxed(boxes),
      child: Material(
        color: on ? colors.primaryContainer : Colors.transparent,
        shape: CircleBorder(
          side: on ? BorderSide(color: colors.primary, width: 2.4) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _boxed(boxes),
          child: SizedBox.square(
            dimension: 50,
            child: Center(
              child: _BoxPicture(
                _editor.smalls,
                {for (final part in ofBoxes) part: boxes[part] ?? _usualFace(part)},
                main: _look.main,
                // Another tick only is seen when it's there.
                done: !boxes.containsKey(emptyBox) && boxes.containsKey(tickedBox),
                side: 42,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The box of the planner, what's at hand, and all there is.
  Widget get _boxRow {
    final now = _boxesText(_now.boxes);
    final all = [
      if (_now.boxes.isNotEmpty && !_atHandBoxes.any((one) => _boxesText(one) == now)) _now.boxes,
      ..._atHandBoxes,
    ];
    String named(Map<Faced, Face> boxes, int index) =>
        (boxes[emptyBox] ?? boxes[tickedBox])?.sign ?? tr('Icon {number}', {'number': index + 1});
    return SizedBox(
      height: 50,
      child: Row(
        children: [
          _pickBox(tr('As the planner'), const {}),
          const SizedBox(width: 4),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: all.length,
              // So that the last one is seen in part: there are more.
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, index) => _pickBox(named(all[index], index), all[index]),
            ),
          ),
          const SizedBox(width: 6),
          _Pill(
            icon: Icons.more_horiz_rounded,
            spoken: tr('Emoji, icon or sticker'),
            field: true,
            onTap: () => unawaited(_moreBoxes()),
          ),
        ],
      ),
    );
  }

  Future<int?> _askTime(int start) async {
    FocusScope.of(context).unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: start ~/ 60 % 24, minute: start % 60),
      // As the hours are written on the page.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return picked == null || !mounted ? null : picked.hour * 60 + picked.minute;
  }

  Future<void> _begin() async {
    final at = await _askTime(_now.begins ?? 540);
    if (at == null) return;
    setState(() {
      // As long as it was.
      final long = switch ((_now.begins, _now.ends)) {
        (final begins?, final ends?) => ends - begins,
        _ => null,
      };
      final ends = long == null ? null : at + long;
      _now = _now.but(begins: () => at, ends: () => ends == null || ends > 1440 ? null : ends);
    });
  }

  Future<void> _end() async {
    final begins = _now.begins ?? 540;
    final at = await _askTime(_now.ends ?? math.min(begins + 60, 1439));
    if (at == null || !mounted) return;
    if (at <= begins) return say(context, tr('It can’t end before it begins.'));
    setState(() => _now = _now.but(ends: () => at));
  }

  Future<void> _pickDay() async {
    FocusScope.of(context).unfocus();
    final day = await showDatePicker(
      context: context,
      initialDate: _now.day,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (day == null || !mounted) return;
    setState(() => _now = _now.but(day: _month ? widget.each.partOf(day) : dateOf(day)));
  }

  /// What's to be done in a year is for a month, not for one of its days.
  bool get _month => widget.each == PlanEach.year && !_plan;

  /// At hand, the most used first; with more of them the others are on a list.
  late final List<Book> _planners = [
    if (widget.shelf case final shelf?)
      for (final book in booksByUse(shelf))
        if (shelf.isPlanner(book)) book,
  ];
  static const _atHand = 4;

  Widget _whichPlanner(Shelf shelf) {
    final many = _planners.length > _atHand + 1;
    final here = many ? _planners.take(_atHand).toList() : _planners;
    if (!here.any((one) => one.id == _now.planner)) {
      here[here.length - 1] = _planners.firstWhere((one) => one.id == _now.planner);
    }
    void take(Book book) => setState(() {
      _now = _now.but(planner: book.id);
      _atHandBoxes = _boxesAtHand;
    });
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final book in here)
            _Pill(
              label: book.name,
              field: true,
              on: book.id == _now.planner,
              onTap: () => take(book),
            ),
          if (many)
            _Pill(
              icon: Icons.more_horiz_rounded,
              spoken: tr('In which planner?'),
              field: true,
              onTap: () async {
                FocusScope.of(context).unfocus();
                final book = await choosePlanner(context, shelf);
                if (book != null && mounted) take(book);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _leave({required bool away}) async {
    final text = _text.text.trim();
    final now = away ? null : _now.but(text: text);
    var only = false;
    final routine = widget.routine;
    if (routine != null) {
      final before = widget.entry;
      final same =
          now != null &&
          jsonEncode(now.toJson()) == jsonEncode(before.toJson()) &&
          setEquals(_weekdays, routine.weekdays);
      if (same) return Navigator.pop(context);
      // Another rhythm can only be for those still to come.
      if (now == null || setEquals(_weekdays, routine.weekdays)) {
        final which = await _askWhichDays(context);
        if (which == null || !mounted) return;
        only = which;
      }
    }
    if (!mounted) return;
    Navigator.pop(context, _Planned(now, weekdays: _weekdays, routine: routine, only: only));
  }

  Widget _caption(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  Widget _time(String label, int? at, {required VoidCallback onTap, VoidCallback? onNone}) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Material(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                height: 54,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          at == null ? '–' : clockTime(at),
                          semanticsLabel: at == null ? tr('None') : null,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    if (at != null && onNone != null)
                      IconButton(
                        tooltip: tr('None'),
                        onPressed: onNone,
                        icon: const Icon(Icons.close_rounded, size: 20),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.only(right: 14),
                        child: Icon(Icons.schedule_rounded, size: 21),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Nothing is written: then it can only be a line, on this day or on all of them.
  bool get _bare => _text.text.trim().isEmpty && _now.hand == null;
  bool get _canBare =>
      widget.shelf == null &&
      widget.each == PlanEach.day &&
      _plan &&
      widget.isNew &&
      _now.remind == null &&
      (_weekdays?.isEmpty ?? true);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final weekdays = _weekdays;
    final rings = switch ((_now.begins, _now.remind)) {
      (final begins?, final remind?) => (begins - remind) % 1440,
      _ => null,
    };
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      button: widget.routine == null,
                      hint: widget.routine != null
                          ? null
                          : _month
                          ? tr('Another month')
                          : tr('Another day'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: widget.routine == null ? _pickDay : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              Flexible(
                                child: Text(
                                  _month
                                      ? monthOfYear(_now.day.year, _now.day.month)
                                      : dayInWords(context, _now.day),
                                  style: _heading(context),
                                ),
                              ),
                              if (widget.routine == null)
                                const Icon(Icons.edit_calendar_outlined, size: 21),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (widget.each == PlanEach.week && widget.routine == null) ...[
                    Row(
                      spacing: 5,
                      children: [
                        for (final day in PlanEach.week.daysOf(_now.day))
                          Expanded(
                            child: _WeekdayPick(
                              day.weekday,
                              on: day == _now.day,
                              onTap: () => setState(() => _now = _now.but(day: day)),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (widget.shelf case final shelf? when _planners.length > 1)
                    _whichPlanner(shelf),
                  if (_now.hand case final hand?) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: InkPicture(hand, high: 42),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        tr('Read as'),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                  TextField(
                    key: const Key('plan-what'),
                    controller: _text,
                    autofocus: widget.isNew && widget.entry.text.isEmpty,
                    maxLength: 500,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: _now.hand != null
                          ? tr('Not read yet')
                          : _plan
                          ? tr('What’s planned?')
                          : tr('What’s to be done?'),
                      counterText: '',
                    ),
                  ),
                  if (!_plan) ...[_caption(tr('Tick box')), _boxRow],
                  if (_plan) ...[
                    const SizedBox(height: 14),
                    Row(
                      spacing: 12,
                      children: [
                        _time(tr('Time'), _now.begins, onTap: () => unawaited(_begin())),
                        _time(
                          tr('Until'),
                          _now.ends,
                          onTap: () => unawaited(_end()),
                          onNone: () => setState(() => _now = _now.but(ends: () => null)),
                        ),
                      ],
                    ),
                    _caption(tr('Remind me')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (before, label) in [
                          (null, tr('No')),
                          (0, tr('On time')),
                          (10, tr('{count} minutes before', {'count': 10})),
                          (30, tr('{count} minutes before', {'count': 30})),
                          (60, tr('1 hour before')),
                        ])
                          _Pill(
                            label: label,
                            field: true,
                            on: _now.remind == before,
                            onTap: () => setState(() => _now = _now.but(remind: () => before)),
                          ),
                      ],
                    ),
                  ],
                  // What comes back is for the planners of its days.
                  if (widget.each != PlanEach.year) ...[
                    _caption(tr('Repeat')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _Pill(
                          label: tr('Once'),
                          field: true,
                          on: weekdays == null,
                          onTap: () => setState(() => _weekdays = null),
                        ),
                        _Pill(
                          label: tr('Every day'),
                          field: true,
                          on: weekdays != null && weekdays.isEmpty,
                          onTap: () => setState(() => _weekdays = const {}),
                        ),
                        _Pill(
                          label: tr('Choose days'),
                          field: true,
                          on: weekdays != null && weekdays.isNotEmpty,
                          onTap: () => setState(() {
                            if (_weekdays?.isNotEmpty ?? false) return;
                            _weekdays = {_now.day.weekday};
                          }),
                        ),
                      ],
                    ),
                  ],
                  if (weekdays != null && weekdays.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      spacing: 5,
                      children: [
                        for (var weekday = 1; weekday <= 7; weekday++)
                          Expanded(
                            child: _WeekdayPick(
                              weekday,
                              on: weekdays.contains(weekday),
                              onTap: () => setState(() {
                                final now = {...weekdays};
                                if (!now.remove(weekday)) now.add(weekday);
                                if (now.isNotEmpty) {
                                  _weekdays = now.length == 7 ? const {} : now;
                                }
                              }),
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (rings != null) ...[
                    const SizedBox(height: 16),
                    Row(
                      spacing: 10,
                      children: [
                        Icon(Icons.notifications_active_outlined, color: colors.primary),
                        Expanded(
                          child: Text(
                            tr('Your phone rings at {time}, also without internet.', {
                              'time': clockTime(rings),
                            }),
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: _bare && !_canBare ? null : () => _leave(away: false),
                  child: Text(
                    _bare && _canBare && !widget.isLine ? tr('Add an empty line') : tr('Save'),
                  ),
                ),
                if (!widget.isNew)
                  TextButton(
                    onPressed: () => _leave(away: true),
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    child: Text(tr('Take off the plan')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekdayPick extends StatelessWidget {
  const _WeekdayPick(this.weekday, {required this.on, required this.onTap});

  /// 1 for Monday.
  final int weekday;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: weekdayNames[weekday - 1],
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? colors.primary : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                shortWeekday(weekday - 1),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: on ? colors.onPrimary : colors.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- habits

/// What someone wants to do every day, in this planner. Gives true when those of others are to be
/// gathered.
class _HabitSheet extends StatefulWidget {
  const _HabitSheet(this.editor, this.book, this.day);

  final CanvasEditor editor;
  Shelf get shelf => editor.shelf;
  final Book book;
  final DateTime day;

  @override
  State<_HabitSheet> createState() => _HabitSheetState();
}

class _HabitSheetState extends State<_HabitSheet> {
  /// What was just taken away, and the way back: a snack bar would be behind this.
  Undo? _undo;
  String _did = '';

  /// From today on, or from the day that's open if that was before.
  DateTime get _from {
    final today = dateOf(DateTime.now());
    return widget.day.isBefore(today) ? widget.day : today;
  }

  List<Habit> get _all => widget.shelf.plans.habitsOn(
    widget.book.id,
    widget.day.isBefore(dateOf(DateTime.now())) ? dateOf(DateTime.now()) : widget.day,
  );

  Future<Undo?> _put(Map<String, Json?> changes) async {
    final undo = await _stored(context, () => widget.shelf.plan(changes));
    if (mounted) setState(() => _undo = null);
    return undo;
  }

  Future<void> _edit(Habit? old) async {
    final plans = widget.shelf.plans;
    final said = await showDialog<({String name, Face face, bool away})>(
      context: context,
      builder: (_) => _HabitDialog(
        widget.editor,
        old,
        face: old == null ? null : plans.faceOf(widget.book.id, old.id),
        main: _main,
      ),
    );
    if (said == null || !mounted) return;
    if (said.away) {
      final sure = await surely(
        context,
        undo: true,
        title: tr('Take “{name}” away?', {'name': old!.name}),
        action: tr('Take away'),
        points: [
          (Icons.auto_stories_outlined, tr('It leaves all pages of this planner.')),
          (Icons.check_circle_outline_rounded, tr('The days it was ticked stay.')),
        ],
      );
      if (!sure || !mounted) return;
      final undo = await _put({
        // The days it was kept up stay as they are.
        'habit ${old.key}': plans.wasKept(old)
            ? old.but(until: dayAfter(dateOf(DateTime.now()), -1)).toJson()
            : null,
        if (!plans.wasKept(old))
          if (Plans.faceChange(widget.book.id, old.id, null) case (final name, final data))
            name: data,
      });
      if (undo != null && mounted) _offer(undo, tr('Taken away. The days it was ticked stay.'));
      return;
    }
    final now =
        old?.but(name: said.name, icon: said.face.line) ??
        Habit(
          id: 'habit_${freshId()}',
          planner: widget.book.id,
          name: said.name,
          icon: said.face.line ?? 'star',
          place: _next,
          since: _from,
        );
    final (name, data) = Plans.faceChange(
      widget.book.id,
      now.id,
      said.face.isLike(now.usual) ? null : said.face,
    );
    await _put({'habit ${now.key}': now.toJson(), name: data});
  }

  Color get _main => widget.shelf.plans.looks[widget.book.id]!.main;

  /// What was done last, with the way back.
  void _offer(Undo undo, String did) => setState(() {
    _undo = undo;
    _did = did;
  });

  /// How they look, on every page; [start] first.
  Future<void> _show(Habit start) async {
    final plans = widget.shelf.plans;
    final now = await _pickFaces(
      context,
      widget.editor,
      _habitsAs(_all, (faced) => plans.faceOf(widget.book.id, faced)),
      main: _main,
      start: start.id,
    );
    if (now.isEmpty || !mounted) return;
    final undo = await _stored(context, () => widget.shelf.showFaces(widget.book, now));
    if (undo == null || !mounted) return;
    _offer(undo, tr('They all look like this now, on every page.'));
  }

  int get _next => switch (_all) {
    [] => 0,
    final all => all.last.place + 1,
  };

  /// Those of another planner, as many as there's room for.
  Future<void> _copy(List<Book> elsewhere) async {
    final from = elsewhere.length == 1
        ? elsewhere.single
        : await choosePlanner(
            context,
            widget.shelf,
            only: elsewhere,
            title: tr('Copy from another planner'),
          );
    if (from == null || !mounted) return;
    final count = widget.shelf.habitsToCopy(from, widget.book, _from).length;
    final undo = await _stored(context, () => widget.shelf.copyHabits(from, widget.book, _from));
    if (undo == null || !mounted) return;
    _offer(undo, tr('Copied from “{name}”: {count}.', {'name': from.name, 'count': count}));
  }

  Future<void> _order(int from, int to) async {
    final all = [..._all];
    final one = all.removeAt(from);
    all.insert(to, one);
    await _put({
      for (final (place, habit) in all.indexed)
        if (habit.place != place) 'habit ${habit.key}': habit.but(place: place).toJson(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final theme = Theme.of(context);
    final room = all.length < Habit.most;
    final before = room ? widget.shelf.habitsBefore(widget.book.id, _from) : const <Habit>[];
    final elsewhere = room ? widget.shelf.habitsElsewhere(widget.book, _from) : const <Book>[];
    // Those of planners with smaller pages can be here without being copied.
    final gathers = widget.shelf
        .toGather(widget.shelf.plans.eachOf(widget.book.id), but: widget.book.id)
        .isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(tr('Habits'), style: _heading(context)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            all.isEmpty
                ? tr('There are none now, so they’re not on the page.')
                : tr('Only in this planner. Tap one to change it, or its icon.'),
            style: theme.textTheme.bodyLarge,
          ),
        ),
        Flexible(
          child: ReorderableListView.builder(
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount: all.length,
            onReorderItem: (from, to) => unawaited(_order(from, to)),
            footer: before.isEmpty && elsewhere.isEmpty && !gathers
                ? null
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        if (before.isNotEmpty || elsewhere.isNotEmpty)
                          Text(
                            tr('Add with a tap'),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final one in before)
                              _Pill(
                                icon: Icons.add_rounded,
                                label: one.name,
                                field: true,
                                onTap: () => unawaited(
                                  _put({'habit ${one.key}': one.again(_next).toJson()}),
                                ),
                              ),
                            if (elsewhere.isNotEmpty)
                              _Pill(
                                icon: Icons.copy_rounded,
                                label: elsewhere.length == 1
                                    ? tr('Copy from “{name}”', {'name': elsewhere.single.name})
                                    : tr('Copy from another planner'),
                                field: true,
                                onTap: () => unawaited(_copy(elsewhere)),
                              ),
                            if (gathers)
                              _Pill(
                                icon: Icons.merge_rounded,
                                label: tr('Gather from other planners'),
                                field: true,
                                onTap: () => Navigator.pop(context, true),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
            itemBuilder: (context, index) {
              final one = all[index];
              return ListTile(
                key: ValueKey(one.id),
                contentPadding: const EdgeInsets.only(left: 6, right: 4),
                horizontalTitleGap: 8,
                leading: IconButton(
                  tooltip: '${one.name}, ${tr('Change the icon')}',
                  onPressed: () => unawaited(_show(one)),
                  icon: _FacePicture(
                    widget.editor,
                    one.id,
                    widget.shelf.plans.faceOf(widget.book.id, one.id),
                    felt: true,
                    main: _main,
                    side: 40,
                  ),
                ),
                title: Text(one.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: ReorderableDragStartListener(
                  index: index,
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Icon(Icons.drag_handle_rounded),
                  ),
                ),
                onTap: () => unawaited(_edit(one)),
              );
            },
          ),
        ),
        if (_undo case final undo?)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
            child: Row(
              children: [
                Expanded(child: Text(_did)),
                TextButton(
                  onPressed: () => unawaited(() async {
                    await _stored(context, () => undo().then((_) => true));
                    if (mounted) setState(() => _undo = null);
                  }()),
                  child: Text(tr('Undo')),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: all.length < Habit.most
              ? FilledButton.tonalIcon(
                  onPressed: () => unawaited(_edit(null)),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(tr('New habit')),
                )
              : Text(
                  tr('Up to {count} fit on a page.', {'count': Habit.most}),
                  textAlign: TextAlign.center,
                ),
        ),
      ],
    );
  }
}

class _HabitDialog extends StatefulWidget {
  const _HabitDialog(this.editor, this.old, {required this.face, required this.main});

  final CanvasEditor editor;
  final Habit? old;

  /// How the old one looks now.
  final Face? face;
  final Color main;

  @override
  State<_HabitDialog> createState() => _HabitDialogState();
}

class _HabitDialogState extends State<_HabitDialog> {
  late final _name = TextEditingController(text: widget.old?.name);
  late Face _face = widget.face ?? _usual;

  Face get _usual => widget.old?.usual ?? Face(Face.drawnBy('star'));
  String get _id => widget.old?.id ?? 'habit';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _leave({bool away = false}) =>
      Navigator.pop(context, (name: _name.text.trim(), face: _face, away: away));

  Future<void> _pick({bool colours = false}) async {
    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    final now = await _pickFaces(
      context,
      widget.editor,
      {_id: (name: name.isEmpty ? tr('New habit') : name, face: _face, usual: _usual)},
      main: widget.main,
      colours: colours,
      // It's only put to use with the button here.
      asks: false,
    );
    if (now[_id] case final face? when mounted) setState(() => _face = face);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.old == null ? tr('New habit') : tr('Change the habit')),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            autofocus: widget.old == null,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: tr('What’s the habit?'), counterText: ''),
          ),
          const SizedBox(height: 18),
          Center(
            child: _FacePicture(widget.editor, _id, _face, felt: true, main: widget.main, side: 72),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (icon, label, colours) in [
                (Icons.emoji_emotions_outlined, tr('Change the icon'), false),
                (Icons.palette_outlined, tr('Colours'), true),
              ])
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _Pill(
                    icon: icon,
                    label: label,
                    field: true,
                    onTap: () => unawaited(_pick(colours: colours)),
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
        if (widget.old != null)
          TextButton(
            onPressed: () => _leave(away: true),
            style: TextButton.styleFrom(foregroundColor: colors.error),
            child: Text(tr('Take away')),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(onPressed: _name.text.trim().isEmpty ? null : _leave, child: Text(tr('Save'))),
      ],
    );
  }
}

// ---- the calendar

/// The days of a planner by the month: which are filled in, and which have a tab. One with a
/// month on each page has its months by the year. Gives the day that's tapped, or the first one
/// of the month.
class _CalendarPage extends StatefulWidget {
  const _CalendarPage(this.shelf, this.book, this.day);

  final Shelf shelf;
  final Book book;
  final DateTime day;

  @override
  State<_CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<_CalendarPage> {
  late DateTime _month = DateTime(widget.day.year, widget.day.month);

  PlanEach get _each => widget.shelf.plans.eachOf(widget.book.id);

  /// It has the months of a year, or twelve years from [_first] on.
  bool get _years => _each == PlanEach.month;
  bool get _many => _each == PlanEach.year;
  int get _first {
    // Last year, and then those to plan for.
    final begin = DateTime.now().year - 1;
    return begin + ((_month.year - begin) / 12).floor() * 12;
  }

  void _turn(int by) => setState(
    () => _month = DateTime(
      _month.year + (_many ? by * 12 : 0),
      _month.month +
          by *
              (_years
                  ? 12
                  : _many
                  ? 0
                  : 1),
    ),
  );

  /// Whether the page that begins on [day] is about any of what's shown.
  bool _isShown(DateTime day) => _many
      ? day.year >= _first && day.year < _first + 12
      : _years
      ? day.year == _month.year
      : _each.daysOf(day).any((day) => day.year == _month.year && day.month == _month.month);

  List<Widget> get _yearly => [
    for (var row = 0; row < 4; row++)
      Row(
        children: [
          for (var i = 1; i <= 3; i++)
            Expanded(
              child: () {
                final month = _many
                    ? DateTime(_first + row * 3 + i - 1)
                    : DateTime(_month.year, row * 3 + i);
                return _CalendarDay(
                  month,
                  each: _each,
                  on: month == _each.startOf(widget.day),
                  today: month == _each.startOf(DateTime.now()),
                  filled: widget.shelf.plans.isPageFilled(widget.book.id, month),
                  tab: widget.shelf.tabOf(planPage(widget.book.id, month)),
                  onTap: () => Navigator.pop(context, month),
                );
              }(),
            ),
        ],
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = dateOf(DateTime.now());
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final before = _month.weekday - 1;
    final marked = [
      for (final page in widget.shelf.markedIn(widget.book).reversed)
        if (planIn(page)?.$2 case final day?)
          if (_isShown(day)) (page, day),
    ];
    return Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(
        backgroundColor: _table(context),
        title: Text(
          _many
              ? '$_first–${_first + 11}'
              : _years
              ? '${_month.year}'
              : monthOfYear(_month.year, _month.month),
        ),
        actions: [
          IconButton(
            tooltip: _many
                ? tr('Years before')
                : _years
                ? tr('Year before')
                : tr('Month before'),
            onPressed: () => _turn(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          IconButton(
            tooltip: _many
                ? tr('Next years')
                : _years
                ? tr('Next year')
                : tr('Next month'),
            onPressed: () => _turn(1),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: GestureDetector(
        excludeFromSemantics: true,
        onHorizontalDragEnd: (at) {
          final speed = at.primaryVelocity ?? 0;
          if (speed.abs() > 250) _turn(speed < 0 ? 1 : -1);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
          children: [
            if (_years || _many)
              ..._yearly
            else ...[
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            shortWeekday(i),
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (var week = 0; week * 7 < before + days; week++)
                Row(
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: switch (week * 7 + i - before + 1) {
                          final number when number >= 1 && number <= days => () {
                            final day = DateTime(_month.year, _month.month, number);
                            return _CalendarDay(
                              day,
                              on: _each.startOf(day) == _each.startOf(widget.day),
                              today: day == today,
                              filled: widget.shelf.plans.isFilled(widget.book.id, day),
                              tab: widget.shelf.tabOf(widget.shelf.pageOf(widget.book.id, day)),
                              onTap: () => Navigator.pop(context, day),
                            );
                          }(),
                          _ => const SizedBox(),
                        },
                      ),
                  ],
                ),
            ],
            if (_many
                ? !_isShown(today)
                : today.year != _month.year || !_years && today.month != _month.month)
              Align(
                child: TextButton.icon(
                  onPressed: () => Navigator.pop(context, today),
                  icon: const Icon(Icons.today_rounded),
                  label: Text(tr('Today')),
                ),
              ),
            if (marked.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
                child: Text(
                  _many
                      ? tr('Marked in these years')
                      : _years
                      ? tr('Marked this year')
                      : tr('Marked this month'),
                  style: _heading(context),
                ),
              ),
              for (final (page, day) in marked)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(context, day),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              width: 92,
                              color: widget.shelf.tabOf(page)!.colour.color,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(8),
                              child: Text(
                                widget.shelf.tabOf(page)!.word,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.ink,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: _aboutDay(context, page, day),
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                            const SizedBox(width: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// What the page is called, or else the first thing on it.
  Widget _aboutDay(BuildContext context, String page, DateTime day) {
    final name = widget.shelf.nameOf(page);
    final first = name.isNotEmpty
        ? name
        : [
            for (final plan in widget.shelf.plans.onPage(widget.book.id, day)) ...[
              ...plan.plans,
              ...plan.tasks.values,
              ?plan.note,
            ],
          ].firstOrNull?.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (first != null)
          Text(
            first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        Text(spanInWords(context, _each, day), style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay(
    this.day, {
    this.each = PlanEach.day,
    required this.on,
    required this.today,
    required this.filled,
    required this.tab,
    required this.onTap,
  });

  final DateTime day;

  /// Whether it stands for that day, or for its month or year.
  final PlanEach each;
  bool get _large => each == PlanEach.month || each == PlanEach.year;
  final bool on;
  final bool today;
  final bool filled;
  final PageTab? tab;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final sheet = filled || tab != null;
    return Semantics(
      button: true,
      selected: on,
      label: [
        spanInWords(context, each, day),
        if (today)
          switch (each) {
            PlanEach.month => tr('This month'),
            PlanEach.year => tr('This year'),
            _ => tr('Today'),
          },
        if (tab case final tab?) _spokenTab(tab) else if (filled) tr('Filled in'),
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(2.5),
        child: Material(
          color: sheet
              ? const Color(0xFFFFFDF7)
              : colors.surfaceContainerLow.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: on || today
                ? BorderSide(color: colors.primary, width: on ? 3 : 1.6)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: _large ? 88 : 64,
              child: Stack(
                children: [
                  if (sheet)
                    Positioned(
                      left: 8,
                      right: 8,
                      top: 34,
                      child: Column(
                        spacing: 4,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(height: 2, color: const Color(0xFFD9C7AE)),
                          FractionallySizedBox(
                            widthFactor: 0.6,
                            child: Container(height: 2, color: const Color(0xFFD9C7AE)),
                          ),
                        ],
                      ),
                    ),
                  if (tab case final tab?)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 14,
                      child: ColoredBox(color: tab.colour.color),
                    ),
                  Positioned(
                    left: 8,
                    top: 7,
                    right: 4,
                    // Long months are written smaller, not cut off.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        switch (each) {
                          PlanEach.month => monthNames[day.month - 1],
                          PlanEach.year => '${day.year}',
                          _ => '${day.day}',
                        },
                        maxLines: 1,
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: sheet ? AppTheme.ink : colors.onSurface,
                        ),
                      ),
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
}
