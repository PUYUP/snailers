part of 'canvas_page.dart';

/// Which other planners are on the pages of one: those whose pages are about fewer days. Gives
/// their ids in the order they're there; null when nothing was decided.
class _GatherSheet extends ConsumerStatefulWidget {
  const _GatherSheet(this.shelf, this.each, this.chosen, {this.book});

  final Shelf shelf;

  /// What a page of the one they're gathered in is for.
  final PlanEach each;
  final List<String> chosen;

  /// That one; null as long as it isn't there.
  final String? book;

  @override
  ConsumerState<_GatherSheet> createState() => _GatherSheetState();
}

class _GatherSheetState extends ConsumerState<_GatherSheet> {
  /// For the pictures on the covers.
  late final CanvasEditor _editor;
  late final List<Book> _all = () {
    final there = {for (final one in widget.shelf.toGather(widget.each, but: widget.book)) one.id};
    final books = [
      for (final book in booksByUse(widget.shelf))
        if (there.contains(book.id)) book,
    ];
    // What's chosen is seen first, and stays where it is while someone's at it.
    bool on(Book book) => widget.chosen.contains(book.id);
    return [...books.where(on), ...books.where((book) => !on(book))];
  }();
  late final List<String> _on = [
    for (final id in widget.chosen)
      if (_all.any((book) => book.id == id)) id,
  ];
  String _wanted = '';

  @override
  void initState() {
    super.initState();
    _editor = CanvasEditor(widget.shelf, pro: ref.read(hasEverythingProvider));
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  void _tap(Book book) {
    if (!_on.contains(book.id) && _on.length >= PlanLook.mostGathered) return;
    setState(() => _on.remove(book.id) ? null : _on.add(book.id));
  }

  Widget _row(Book book) {
    final on = _on.contains(book.id);
    return Semantics(
      checked: on,
      child: Row(
        children: [
          Expanded(
            child: _JournalRow(
              _editor,
              book,
              key: ValueKey(book.id),
              about: eachInWords(widget.shelf.plans.eachOf(book.id)),
              leads: false,
              onTap: () => _tap(book),
            ),
          ),
          ExcludeSemantics(
            child: Checkbox(value: on, onChanged: (_) => _tap(book)),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.bodyLarge;
    final books = _named(_all, _wanted);
    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(tr('Gather from other planners'), style: _heading(context)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(
                _all.isEmpty
                    ? tr(
                        'There’s no planner with smaller pages yet. Make one for each day first, then it can be gathered here.',
                      )
                    : tr(
                        'Their moods, habits, schedule and tasks are on these pages as well. You change them in their own planner, and nobody else sees them here.',
                      ),
                style: text,
              ),
            ),
            if (_all.length >= _manyBooks)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: SearchBox(
                  hint: tr('Search planners'),
                  onChanged: (wanted) => setState(() => _wanted = wanted),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: books.isEmpty && _all.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          tr('Nothing matches'),
                          textAlign: TextAlign.center,
                          style: text,
                        ),
                      )
                    : InParts(
                        key: ValueKey(_wanted),
                        count: books.length,
                        first: 6,
                        builder: (context, shown) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [for (final book in books.take(shown)) _row(book)],
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, _all.isEmpty ? null : [..._on]),
                child: Text(_all.isEmpty ? tr('Close') : tr('Save')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<List<String>?> _askGathered(
  BuildContext context,
  Shelf shelf,
  PlanEach each,
  List<String> chosen, {
  String? book,
}) => showModalBottomSheet<List<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _GatherSheet(shelf, each, chosen, book: book),
);

/// "Work, Hobby" and how many more there are.
String _namesOf(Shelf shelf, Iterable<String> planners) {
  final names = [for (final one in planners) ?shelf.bookById(one)?.name];
  const most = 2;
  return [
    names.take(most).join(', '),
    if (names.length > most) '+${names.length - most}',
  ].join(' ');
}

/// What a planner has on a day, or in a month, in the sheet of another one: to look at, and a tap
/// leads to where it is. The rows are made when they're seen.
List<Widget Function(BuildContext context)> _gatheredOn(
  CanvasEditor editor,
  GatheredPlanner from,
  int index, {
  required void Function(PlanPlace place) onOpen,
}) {
  final day = from.days.isEmpty ? null : from.days[index];
  final month = from.months.isEmpty ? null : from.months[index];
  final mood = day?.mood ?? month?.mood;
  final habits = [
    if (day != null)
      for (final (habit, kept) in day.habits)
        if (kept) (habit, ''),
    if (month != null)
      for (final habit in from.habits)
        if (month.habits[habit.id] case (final kept, final wanted)? when kept > 0)
          (habit, '$kept/$wanted'),
  ];
  final entries = [...?day?.plans, ...?day?.tasks.values];
  if (mood == null && habits.isEmpty && entries.isEmpty && (month?.planned ?? 0) == 0) {
    return const [];
  }
  final on = day?.day;
  return [
    (context) => ListTile(
      contentPadding: const EdgeInsets.only(left: 20, right: 14),
      horizontalTitleGap: 10,
      minLeadingWidth: 0,
      leading: mood == null
          ? Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(color: from.color, shape: BoxShape.circle),
            )
          : Semantics(
              label: '${tr('Mood')}, ${moodName(mood)}',
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: from.color, width: 2.4),
                ),
                child: _FacePicture(
                  editor,
                  mood.name,
                  day?.faces[mood.name] ?? from.moodFace(mood),
                  felt: true,
                  main: from.color,
                  side: 34,
                ),
              ),
            ),
      title: Text(
        from.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: _readable(context, from.color),
        ),
      ),
      subtitle: month == null || month.planned == 0
          ? null
          : Text(tr('Planned: {count}', {'count': month.planned})),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => onOpen((planner: from.planner, day: on)),
    ),
    if (habits.isNotEmpty)
      (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Wrap(
          spacing: 14,
          runSpacing: 8,
          children: [
            for (final (habit, count) in habits)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  _FacePicture(
                    editor,
                    habit.id,
                    from.habitFace(habit),
                    felt: true,
                    main: from.color,
                    side: 30,
                  ),
                  Flexible(
                    child: Text(
                      count.isEmpty ? habit.name : '${habit.name} $count',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    for (final one in entries)
      (context) => ListTile(
        contentPadding: const EdgeInsets.only(left: 20, right: 20),
        horizontalTitleGap: 8,
        dense: true,
        leading: SizedBox(
          width: 50,
          child: one.kind == PlanKind.task
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: _TaskBox(
                    editor.smalls,
                    done: one.done,
                    faces: one.boxesOver(from.faces),
                    look: PlanLook(main: from.color),
                    size: 22,
                    label: one.done ? tr('Done') : null,
                  ),
                )
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    clockTime(one.begins ?? 0),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
        ),
        title: Text(
          one.text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 16, decoration: one.done ? TextDecoration.lineThrough : null),
        ),
        onTap: () => onOpen((planner: from.planner, day: one.day)),
      ),
  ];
}

/// Where a tap leads to: a page of another planner. Without a day it's the one of what was open.
typedef PlanPlace = ({String planner, DateTime? day});

/// [color] of a planner as it can be read on a sheet, which can be dark.
Color _readable(BuildContext context, Color color) {
  final theme = Theme.of(context);
  return PlanPage.seenOn(
    theme.brightness == Brightness.dark ? lighter(color) : color,
    theme.colorScheme.surfaceContainerLow,
  );
}

/// Every habit that's gathered on a page, also those it has no row for: how often each was kept up.
/// Gives the planner of the one that's tapped.
class _GatheredHabits extends StatelessWidget {
  const _GatheredHabits(this.editor, this.out);

  final CanvasEditor editor;
  final PlanPage out;

  @override
  Widget build(BuildContext context) {
    final all = [
      for (final from in out.gathered)
        for (final habit in from.habits) (from, habit),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
          child: Text(tr('Habits'), style: _heading(context)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            spanInWords(context, out.look.each, out.plan.day),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 18),
            itemCount: all.length,
            itemBuilder: (context, index) {
              final (from, habit) = all[index];
              final (kept, wanted) = from.countOf(habit);
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                leading: _FacePicture(
                  editor,
                  habit.id,
                  from.habitFace(habit),
                  felt: kept > 0 ? true : null,
                  main: from.color,
                  side: 40,
                ),
                title: Text(
                  habit.name,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  from.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _readable(context, from.color),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                trailing: Text(
                  tr('{x} of {count} days', {'x': kept, 'count': wanted}),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                onTap: () => Navigator.pop<PlanPlace>(context, (planner: from.planner, day: null)),
              );
            },
          ),
        ),
      ],
    );
  }
}
