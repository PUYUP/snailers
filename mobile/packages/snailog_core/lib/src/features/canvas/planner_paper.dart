part of 'canvas_page.dart';

/// What the planners say about today: for a look at it without opening one.
class PlannerToday {
  PlannerToday(this.shelf, DateTime now) : day = dateOf(now) {
    planners = [
      for (final book in booksByUse(shelf))
        if (shelf.isPlanner(book)) book,
    ];
    final plans = shelf.plans;
    for (final book in planners) {
      // What's wanted in a month isn't for its first day, and last year's isn't told all year.
      if (plans.eachOf(book.id) == PlanEach.year) continue;
      tasks.addAll(plans.on(book.id, day, faces: false).tasks.values);
      final before = plans.leftBefore(book.id, day);
      if (before.isNotEmpty) left.add((book, before));
    }
    // One that began a moment ago is still what it's about.
    final since = now.difference(day).inMinutes - _late;
    for (var ahead = 0; ahead <= _ahead && next == null; ahead++) {
      final on = dayAfter(day, ahead);
      for (final book in planners) {
        for (final one in plans.on(book.id, on, faces: false).plans) {
          final begins = one.begins ?? 0;
          if (ahead == 0 && begins <= since) continue;
          if (next == null || begins < next!.begins!) next = one.but(begins: () => begins);
          break;
        }
      }
    }
  }

  static const _late = 15, _ahead = 7;

  final Shelf shelf;
  final DateTime day;

  /// The most used first.
  late final List<Book> planners;

  /// Planner after planner, each in the order they were written in.
  final List<PlanEntry> tasks = [];

  /// The first thing with an hour that's still to come, a week from now at the latest.
  PlanEntry? next;

  /// What wasn't done before today, by planner.
  final List<(Book, List<PlanEntry>)> left = [];

  /// From when on something else is to be said, though nobody changed anything.
  DateTime get until {
    final midnight = dayAfter(day);
    final next = this.next;
    if (next == null || next.day != day) return midnight;
    final over = DateTime(day.year, day.month, day.day, 0, next.begins! + _late);
    return over.isBefore(midnight) ? over : midnight;
  }
}

/// Read again when something planned changes, and as the day goes on.
final plannerTodayProvider = FutureProvider.autoDispose<PlannerToday>((ref) async {
  final shelf = await Shelf.open();
  void again() => ref.invalidateSelf();
  if (ref.mounted) {
    shelf.arrived.addListener(again);
    shelf.planned.addListener(again);
    // The phone's clock isn't counted on while it sleeps.
    final life = AppLifecycleListener(onResume: again);
    ref.onDispose(() {
      shelf.arrived.removeListener(again);
      shelf.planned.removeListener(again);
      life.dispose();
    });
  }
  final now = DateTime.now();
  final today = PlannerToday(shelf, now);
  if (ref.mounted) {
    final timer = Timer(today.until.difference(now) + const Duration(seconds: 1), again);
    ref.onDispose(timer.cancel);
  }
  return today;
});

/// The planner on the home page: what's to be done today, to tick off right there, and what
/// comes next. Without a planner it's the way to a first one.
class PlannerPaper extends ConsumerStatefulWidget {
  const PlannerPaper({required this.onOpen, super.key});

  final Future<void> Function(String route) onOpen;

  @override
  ConsumerState<PlannerPaper> createState() => _PlannerPaperState();
}

class _PlannerPaperState extends ConsumerState<PlannerPaper> {
  /// As many tasks as are seen here; there's a page for all of them.
  static const _most = 4;

  /// What's still to be done comes first, as it was when this was opened: nothing moves away
  /// from under a finger.
  List<String>? _order;
  DateTime? _orderOf;

  /// For boxes that someone chose a picture for.
  SmallPictures? _pictures;

  SmallPictures _picturesOf(Shelf shelf) => _pictures ??= SmallPictures(
    (id) async => shelf.has(id) ? shelf.stickerFile(id).readAsBytes() : null,
    drawn: motifPicture,
    most: 24,
  );

  @override
  void dispose() {
    _pictures?.dispose();
    super.dispose();
  }

  /// The planner that something new was written in last.
  String? _lastUsed;

  List<PlanEntry> _inOrder(PlannerToday today) {
    if (_order == null || _orderOf != today.day) {
      _orderOf = today.day;
      _order = [
        for (final done in [false, true])
          for (final one in today.tasks)
            if (one.done == done) one.id,
      ];
    }
    final place = {for (final (index, id) in _order!.indexed) id: index};
    // What came since then is after those that are still to be done.
    final open = today.tasks.where((one) => !one.done && place.containsKey(one.id));
    final last = open.map((one) => place[one.id]!).fold(-1, math.max) + 0.5;
    return _sorted(today.tasks, (one) => place[one.id] ?? last);
  }

  /// Sorted by [by]; those that are equal stay as they were.
  static List<PlanEntry> _sorted(List<PlanEntry> all, num Function(PlanEntry one) by) {
    final some = [for (final (index, one) in all.indexed) (by(one), index, one)];
    some.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final (_, _, one) in some) one];
  }

  Future<void> _to(String route) async {
    await widget.onOpen(route);
    if (!mounted) return;
    setState(() => _order = null);
    ref.invalidate(plannerTodayProvider);
  }

  Future<void> _toDay(PlanEntry one) => _to(Routes.planner(one.planner, one.day));

  /// With one planner straight to its page of today.
  Future<void> _open(PlannerToday today) => _to(
    today.planners.length == 1
        ? Routes.planner(today.planners.single.id, today.day)
        : Routes.planners(make: today.planners.isEmpty),
  );

  Future<void> _tick(PlannerToday today, PlanEntry one) async {
    unawaited(HapticFeedback.lightImpact());
    await _stored(context, () => today.shelf.putEntry(one.but(done: !one.done)));
  }

  Future<void> _add(PlannerToday today, PlanKind kind) async {
    final PlannerToday(:shelf, :planners) = today;
    final plans = shelf.plans;
    final book = planners.where((one) => one.id == _lastUsed).firstOrNull ?? planners.first;
    final tell = _undoneFrom(context, shelf);
    final asked = await showModalBottomSheet<_Planned>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PlanSheet(
        shelf: shelf,
        isNew: true,
        entry: PlanEntry(
          id: freshId(),
          planner: book.id,
          day: today.day,
          kind: kind,
          begins: kind == PlanKind.plan
              ? plans.hourAfter(book.id, today.day, DateTime.now())
              : null,
        ),
      ),
    );
    final typed = asked?.now;
    if (typed == null || !mounted) return;
    final now = kind == PlanKind.task
        ? typed.but(place: plans.rowAfter(typed.planner, typed.day))
        : typed;
    final to = shelf.bookById(now.planner);
    if (to == null) return;
    final undo = await _stored(
      context,
      () => shelf.plan(
        _Planned(now, weekdays: asked!.weekdays).changes(plans, null),
        on: to,
        day: now.day,
      ),
    );
    if (undo == null || !mounted) return;
    _lastUsed = to.id;
    tell(
      now.day == today.day
          ? tr('Added to today.')
          : tr('Added to {day}.', {'day': dayInWords(context, now.day)}),
      undo,
    );
    if (now.remind != null) unawaited(askToRing(ref));
  }

  Future<void> _takeAlong(PlannerToday today) async {
    final tell = _undoneFrom(context, today.shelf);
    final undos = <Undo>[];
    for (final (book, left) in today.left) {
      final undo = await _stored(context, () => today.shelf.takeAlong(left, book, today.day));
      if (undo != null) undos.add(undo);
      if (!mounted) return;
    }
    if (undos.isEmpty) return;
    tell(tr('They’re on today’s page now.'), () async {
      for (final undo in undos.reversed) {
        await undo();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(plannerTodayProvider).value;
    final none = today != null && today.planners.isEmpty;
    final day = dayInWords(context, today?.day ?? dateOf(DateTime.now()));
    return TapedPaper(
      color: AppTheme.sky,
      print: PaperPrint.grid,
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.zigzag,
      tapeAt: const Alignment(-0.6, 0),
      tilt: -0.5,
      label: none ? tr('New planner') : '${tr('Planner')}, $day',
      holdsButton: !none,
      onTap: () => today == null ? null : unawaited(_open(today)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
        child: Theme(
          data: AppTheme.onPaper(context),
          child: Builder(
            builder: (context) => none
                ? _invitation(context)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ExcludeSemantics(child: _head(context, day, today)),
                      const SizedBox(height: 8),
                      if (today != null) ..._ofToday(context, today),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  static final Color _soft = AppTheme.ink.withValues(alpha: 0.72);

  TextStyle? _title(BuildContext context) =>
      Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontSize: 22, height: 1.15, fontWeight: FontWeight.w700, color: AppTheme.ink);
  TextStyle? _small(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall?.copyWith(color: _soft);

  Widget _invitation(BuildContext context) => Row(
    children: [
      const Icon(Icons.event_note_outlined, size: 34, color: AppTheme.ink),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Planner'), style: _title(context)),
            const SizedBox(height: 2),
            Text(tr('Plan your day, week or month'), style: _small(context)),
          ],
        ),
      ),
      const SizedBox(width: 10),
      Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(color: AppTheme.ink, shape: BoxShape.circle),
        child: const Icon(Icons.add_rounded, color: Colors.white),
      ),
    ],
  );

  Widget _head(BuildContext context, String day, PlannerToday? today) {
    final all = today?.tasks.length ?? 0;
    final done = today?.tasks.where((one) => one.done).length ?? 0;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 6,
                children: [
                  const Icon(Icons.event_note_outlined, size: 20, color: AppTheme.ink),
                  Flexible(
                    child: Text(
                      tr('Planner'),
                      style: _small(context)?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(day, style: _title(context)),
            ],
          ),
        ),
        if (all > 0) ...[
          const SizedBox(width: 12),
          SizedBox(
            width: 56,
            height: 52,
            child: Center(child: done == all ? const Snail(width: 54) : _Progress(done, all)),
          ),
        ],
      ],
    );
  }

  static String _twoLines(String label) =>
      label.contains(' ') ? label.replaceFirst(' ', '\n') : '$label\n';

  List<Widget> _ofToday(BuildContext context, PlannerToday today) {
    final tasks = _inOrder(today);
    // Those that aren't seen are of more use when there's more than one of them.
    final seen = tasks.length == _most + 1 ? tasks : tasks.take(_most).toList();
    final several = today.planners.length > 1;
    final names = {for (final book in today.planners) book.id: book.name};
    final left = [for (final (_, some) in today.left) ...some];
    final more = tasks.length - seen.length;
    final quick = [
      (Icons.add_task_rounded, tr('Add a task'), () => _add(today, PlanKind.task)),
      (Icons.more_time_rounded, tr('Add a plan'), () => _add(today, PlanKind.plan)),
      (Icons.menu_book_rounded, tr('My planners'), () => _to(Routes.planners())),
    ];
    // Rather than in small letters.
    final long = quick.any((one) => one.$2.length > 14);
    return [
      if (tasks.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            tr('No tasks for today yet'),
            style: AppTheme.handwritten(fontSize: 21, color: _soft),
          ),
        ),
      for (final one in seen)
        _TaskLine(
          one,
          key: ValueKey(one.id),
          look: today.shelf.plans.looks[one.planner] ?? const PlanLook(main: AppTheme.ink),
          boxes: today.shelf.plans.boxesOf(
            one.planner,
            today.shelf.plans.eachOf(one.planner).startOf(today.day),
          ),
          pictures: _picturesOf(today.shelf),
          planner: several ? names[one.planner] : null,
          onTick: () => unawaited(_tick(today, one)),
          onOpen: () => unawaited(_toDay(one)),
        ),
      if (more > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => unawaited(_toDay(tasks[seen.length])),
            child: Text(tr('+{more} more', {'more': more})),
          ),
        ),
      if (today.next case final next?)
        _NextLine(
          next,
          day: switch (next.day) {
            final day when day == today.day => null,
            final day when day == dayAfter(today.day) => tr('Tomorrow'),
            final day => weekdayNames[day.weekday - 1],
          },
          planner: several ? names[next.planner] : null,
          onOpen: () => unawaited(_toDay(next)),
        ),
      if (left.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              const SizedBox(
                width: 44,
                child: Icon(Icons.history_rounded, size: 22, color: AppTheme.ink),
              ),
              // Beside each other when there's room for that.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        tr('Still to do from before: {count}', {'count': left.length}),
                        style: const TextStyle(fontSize: 14, color: AppTheme.ink),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: () => unawaited(_takeAlong(today)),
                      child: Text(
                        tr('Take to today'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      Row(
        spacing: 8,
        children: [
          for (final (icon, label, then) in quick)
            Expanded(
              child: QuickTile(
                icon: icon,
                label: long ? _twoLines(label) : label,
                spoken: label,
                onTap: () => unawaited(then()),
              ),
            ),
        ],
      ),
    ];
  }
}

/// How much of today's tasks is done, as a ring that goes round.
class _Progress extends StatelessWidget {
  const _Progress(this.done, this.all);

  final int done;
  final int all;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 50,
    child: Stack(
      fit: StackFit.expand,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(end: done / all),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          builder: (_, part, _) => CircularProgressIndicator(
            value: part,
            strokeWidth: 5,
            strokeCap: StrokeCap.round,
            color: AppTheme.orange.of(context),
            backgroundColor: Colors.white,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(9),
          child: FittedBox(
            child: Text(
              '$done/$all',
              style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.ink),
            ),
          ),
        ),
      ],
    ),
  );
}

/// A task: its box ticks it off, its words go to the page it's on.
class _TaskLine extends StatelessWidget {
  const _TaskLine(
    this.one, {
    required this.look,
    required this.boxes,
    required this.pictures,
    required this.onTick,
    required this.onOpen,
    this.planner,
    super.key,
  });

  final PlanEntry one;

  /// That of its planner, and what was picked for the boxes there.
  final PlanLook look;
  final Map<Faced, Face> boxes;
  final SmallPictures pictures;

  /// Its name, when there are more.
  final String? planner;
  final VoidCallback onTick;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Semantics(
        button: true,
        checked: one.done,
        label: one.said,
        excludeSemantics: true,
        onTap: onTick,
        child: InkResponse(
          key: ValueKey('tick-${one.id}'),
          radius: 24,
          onTap: onTick,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: _TaskBox(
                pictures,
                done: one.done,
                faces: one.boxesOver(boxes),
                look: look,
                size: 28,
                color: PlanPage.seenOn(look.main, AppTheme.sky),
                paper: AppTheme.sky,
              ),
            ),
          ),
        ),
      ),
      Expanded(
        child: _SaidLine(one, planner: planner, done: one.done, onTap: onOpen),
      ),
    ],
  );
}

/// What comes next, with its hour; [day] when that isn't today.
class _NextLine extends StatelessWidget {
  const _NextLine(this.one, {required this.day, required this.onOpen, this.planner});

  final PlanEntry one;
  final String? day;
  final String? planner;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const SizedBox.square(
        dimension: 44,
        child: Icon(Icons.schedule_rounded, size: 24, color: AppTheme.ink),
      ),
      Expanded(
        child: _SaidLine(
          one,
          before: [?day, clockTime(one.begins!)].join(' '),
          planner: planner,
          rings: one.remind != null,
          onTap: onOpen,
        ),
      ),
    ],
  );
}

class _SaidLine extends StatelessWidget {
  const _SaidLine(
    this.one, {
    required this.onTap,
    this.before,
    this.planner,
    this.done = false,
    this.rings = false,
  });

  final PlanEntry one;
  final String? before;
  final String? planner;
  final bool done;
  final bool rings;
  final VoidCallback onTap;

  static const _hour = TextStyle(
    fontFamily: 'PlusJakartaSans',
    package: 'snailog_core',
    fontSize: 15,
    fontWeight: FontWeight.w800,
  );

  @override
  Widget build(BuildContext context) {
    final soft = AppTheme.ink.withValues(alpha: 0.72);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (one.hand != null)
                        Row(
                          spacing: 8,
                          children: [
                            if (before case final before?) Text(before, style: _hour),
                            Expanded(child: _Written(one, color: AppTheme.ink)),
                          ],
                        )
                      else
                        Text.rich(
                          TextSpan(
                            children: [
                              if (before case final before?)
                                TextSpan(text: '$before  ', style: _hour),
                              TextSpan(
                                text: one.text,
                                style: AppTheme.handwritten(
                                  fontSize: 22,
                                  height: 1.1,
                                  color: done ? soft : AppTheme.ink,
                                ).copyWith(decoration: done ? TextDecoration.lineThrough : null),
                              ),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (planner case final planner?)
                        Text(
                          planner,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: soft),
                        ),
                    ],
                  ),
                ),
                if (rings)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.notifications_rounded, size: 18, color: AppTheme.ink),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
