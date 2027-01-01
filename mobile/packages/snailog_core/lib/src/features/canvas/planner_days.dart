part of 'canvas_page.dart';

/// All of one day on a page that has more of them, or of a month in a year, large enough for a
/// finger. Gives what's to be written or looked at up close, a [PlanSpot]; or where that is in
/// another planner, a [PlanPlace].
class _DaySheet extends StatefulWidget {
  const _DaySheet(
    this.editor,
    this.book,
    this.day, {
    required this.look,
    required this.onMood,
    required this.onHabit,
    required this.onDone,
    required this.fresh,
  });

  final CanvasEditor editor;
  final String book;
  final DateTime day;

  /// The page as it is now: it knows how moods and habits look there.
  final PlanPage Function() look;
  final Future<void> Function(DayMood mood) onMood;
  final Future<void> Function(String habit) onHabit;
  final Future<void> Function(PlanEntry one) onDone;

  /// Where something new goes.
  final PlanSpot Function(PlanKind kind) fresh;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  Future<void> _after(Future<void> work) async {
    await work;
    if (mounted) setState(() {});
  }

  void _open(PlanSpot spot) => Navigator.pop<Object>(context, spot);

  Widget _faces(PlanPage out, DayPlan plan) {
    final main = out.look.main;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final mood in DayMood.values)
            Flexible(
              child: Semantics(
                button: true,
                selected: plan.mood == mood,
                label: moodName(mood),
                excludeSemantics: true,
                onTap: () => unawaited(_after(widget.onMood(mood))),
                child: InkResponse(
                  key: ValueKey('mood-${mood.name}'),
                  radius: 30,
                  onTap: () => unawaited(_after(widget.onMood(mood))),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: _FacePicture(
                      widget.editor,
                      mood.name,
                      out.plan.moodFace(mood),
                      felt: plan.mood == null ? null : plan.mood == mood,
                      main: main,
                      side: 48,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _habits(PlanPage out, DayPlan plan) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: Wrap(
      spacing: 6,
      runSpacing: 8,
      children: [
        for (final (habit, kept) in plan.habits)
          Semantics(
            button: true,
            checked: kept,
            label: habit.name,
            excludeSemantics: true,
            onTap: () => unawaited(_after(widget.onHabit(habit.id))),
            child: InkWell(
              key: ValueKey('kept-${habit.id}'),
              borderRadius: BorderRadius.circular(16),
              onTap: () => unawaited(_after(widget.onHabit(habit.id))),
              child: SizedBox(
                // Words that are twice as large aren't broken off.
                width: math.min(MediaQuery.textScalerOf(context).scale(76), 118),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _FacePicture(
                      widget.editor,
                      habit.id,
                      out.plan.habitFace(habit),
                      felt: kept ? true : null,
                      main: out.look.main,
                      side: 48,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      habit.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _entry(PlanEntry one) {
    final colors = Theme.of(context).colorScheme;
    final out = widget.look();
    final year = out.look.each == PlanEach.year;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 12, right: 20),
      horizontalTitleGap: 8,
      leading: SizedBox(
        width: 58,
        child: one.kind == PlanKind.task
            ? IconButton(
                tooltip: one.done ? tr('Done') : tr('Tick it off'),
                isSelected: one.done,
                color: colors.primary,
                iconSize: 28,
                onPressed: () => unawaited(_after(widget.onDone(one))),
                icon: _TaskBox(
                  widget.editor.smalls,
                  done: one.done,
                  faces: one.boxesOver(out.plan.faces),
                  look: out.look,
                  size: 28,
                ),
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  clockTime(one.begins ?? 0),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
      ),
      title: Text(
        one.text,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: one.done
            ? TextStyle(decoration: TextDecoration.lineThrough, color: colors.onSurfaceVariant)
            : null,
      ),
      subtitle: year && one.kind == PlanKind.plan ? Text(dayInWords(context, one.day)) : null,
      trailing: one.remind == null ? null : const Icon(Icons.notifications_rounded),
      onTap: () =>
          _open(PlanSpot(one.kind, entry: one, begins: one.begins, place: one.place, day: one.day)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final out = widget.look();
    final index = out.days.indexWhere((one) => one.day == widget.day);
    final plan = index < 0
        ? widget.editor.shelf.plans.on(widget.book, widget.day)
        : out.days[index];
    bool has(PlanSection section) => out.sections.contains(section);
    final all = [...plan.plans, ...plan.tasks.values];
    final others = [
      if (index >= 0)
        for (final from in out.gathered)
          ..._gatheredOn(
            widget.editor,
            from,
            index,
            onOpen: (place) => Navigator.pop<Object>(context, (
              planner: place.planner,
              day: place.day ?? widget.day,
            )),
          ),
    ];
    final year = out.look.each == PlanEach.year;
    final above = [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
        child: Text(
          year ? monthOfYear(widget.day.year, widget.day.month) : dayInWords(context, widget.day),
          style: _heading(context),
        ),
      ),
      if (has(PlanSection.mood)) _faces(out, plan),
      if (has(PlanSection.habit) && plan.habits.isNotEmpty) _habits(out, plan),
      if (all.isEmpty && others.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text(
            year
                ? tr('Nothing is planned in this month yet.')
                : tr('Nothing is planned on this day yet.'),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: above.length + all.length + others.length,
            itemBuilder: (context, index) => index < above.length
                ? above[index]
                : index < above.length + all.length
                ? _entry(all[index - above.length])
                : others[index - above.length - all.length](context),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: _Doings(ground: Theme.of(context).colorScheme.surfaceContainerHighest, [
            (Icons.more_time_rounded, tr('Add a plan'), () => _open(widget.fresh(PlanKind.plan))),
            (Icons.add_task_rounded, tr('Add a task'), () => _open(widget.fresh(PlanKind.task))),
          ]),
        ),
      ],
    );
  }
}

/// The days on a page that a habit was kept up: a tap on one ticks it, or takes that back. Gives
/// true when the habits themselves are to be changed.
class _HabitDays extends StatefulWidget {
  const _HabitDays(this.editor, this.habit, {required this.look, required this.onDay});

  final CanvasEditor editor;
  final Habit habit;
  final PlanPage Function() look;
  final Future<void> Function(DateTime day) onDay;

  @override
  State<_HabitDays> createState() => _HabitDaysState();
}

class _HabitDaysState extends State<_HabitDays> {
  Future<void> _tap(DateTime day) async {
    await widget.onDay(day);
    if (mounted) setState(() {});
  }

  Widget _day(DayPlan plan, Face face, Color main) {
    final colors = Theme.of(context).colorScheme;
    final id = widget.habit.id;
    final there = plan.habits.any((one) => one.$1.id == id);
    final kept = there && widget.editor.shelf.plans.isKept(widget.habit.planner, id, plan.day);
    final full = face.chosen ?? main;
    final today = plan.day == dateOf(DateTime.now());
    return Semantics(
      button: there,
      checked: there ? kept : null,
      label: dayInWords(context, plan.day),
      excludeSemantics: true,
      onTap: there ? () => unawaited(_tap(plan.day)) : null,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: kept ? full : colors.surfaceContainerHighest.withValues(alpha: there ? 1 : 0.3),
          shape: CircleBorder(
            side: today ? BorderSide(color: colors.primary, width: 2) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('kept-${dayMark(plan.day)}'),
            onTap: there ? () => unawaited(_tap(plan.day)) : null,
            child: AspectRatio(
              aspectRatio: 1,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${plan.day.day}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: kept
                          ? (full.computeLuminance() < 0.36 ? Colors.white : AppTheme.ink)
                          : colors.onSurface.withValues(alpha: there ? 1 : 0.4),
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

  @override
  Widget build(BuildContext context) {
    final out = widget.look();
    final face = out.plan.habitFace(widget.habit);
    final main = out.look.main;
    final ahead = out.plan.day.weekday - 1;
    final weeks = ((ahead + out.days.length) / 7).ceil();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 12,
            children: [
              _FacePicture(widget.editor, widget.habit.id, face, felt: true, main: main, side: 48),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.habit.name, style: _heading(context)),
                    Text(
                      spanInWords(context, out.look.each, out.plan.day),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var weekday = 0; weekday < 7; weekday++)
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      shortWeekday(weekday),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (var week = 0; week < weeks; week++)
            Row(
              children: [
                for (var index = week * 7 - ahead; index < week * 7 - ahead + 7; index++)
                  Expanded(
                    child: index < 0 || index >= out.days.length
                        ? const SizedBox()
                        : _day(out.days[index], face, main),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Align(
            child: TextButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.edit_outlined),
              label: Text(tr('Change the habits')),
            ),
          ),
        ],
      ),
    );
  }
}
