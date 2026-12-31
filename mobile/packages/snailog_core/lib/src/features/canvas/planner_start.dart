part of 'canvas_page.dart';

/// What kind of book a new one is, and its name; how it looks comes after that. Gives the book
/// once it's there.
class _NewBookPage extends ConsumerStatefulWidget {
  const _NewBookPage(this.editor);

  final CanvasEditor editor;

  @override
  ConsumerState<_NewBookPage> createState() => _NewBookPageState();
}

class _NewBookPageState extends ConsumerState<_NewBookPage> {
  bool _planner = false;
  PlanEach _each = PlanEach.day;
  bool _busy = false;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final typed = _name.text.trim();
    final navigator = Navigator.of(context);
    if (!_planner) {
      final book = await navigator.push<Book>(
        MaterialPageRoute(builder: (_) => _BookPage(widget.editor, name: typed)),
      );
      if (book != null && mounted) navigator.pop(book);
      return;
    }
    final look = await navigator.push<PlanLook>(
      MaterialPageRoute(
        builder: (_) => _PlanStylePage(widget.editor, look: const PlanLook().but(each: _each)),
      ),
    );
    if (look == null || !mounted) return;
    setState(() => _busy = true);
    final id = freshId();
    final today = dateOf(DateTime.now());
    final book = Book(
      id: id,
      name: typed.isEmpty ? _usual : typed,
      size: BookSize.a5,
      cover: Cover(color: look.main, print: CoverPrint.dots),
      pages: [planPage(id, look.each.startOf(today))],
    );
    final made = await _stored(
      context,
      () => widget.editor.shelf.addPlanner(book, look, today).then((_) => true),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (made ?? false) navigator.pop(book);
  }

  /// What it's called when nobody says otherwise.
  String get _usual => switch (_each) {
    PlanEach.day => tr('Day planner'),
    PlanEach.week => tr('Week planner'),
    PlanEach.month => tr('Month planner'),
  };

  /// What a page of the planner is for: that stays as it is once it's made.
  Widget _pages(PlanEach each, IconData icon, String name, String about) {
    final colors = Theme.of(context).colorScheme;
    final on = each == _each;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: on ? BorderSide(color: colors.primary, width: 2.6) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _each = each),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              spacing: 14,
              children: [
                Icon(icon, size: 28, color: colors.primary),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      Text(about, style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kind({required bool planner, required String name, required String about}) {
    final colors = Theme.of(context).colorScheme;
    final on = planner == _planner;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: on ? BorderSide(color: colors.primary, width: 2.6) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _planner = planner),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    planner ? Icons.event_note_outlined : Icons.auto_stories_outlined,
                    size: 40,
                    color: colors.primary,
                  ),
                  const SizedBox(height: 10),
                  Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(about, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: AppBar(backgroundColor: _table(context), title: Text(tr('New book'))),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              children: [
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      _kind(
                        planner: false,
                        name: tr('Journal'),
                        about: tr('Free pages: what’s on them is up to you.'),
                      ),
                      _kind(
                        planner: true,
                        name: tr('Planner'),
                        about: tr('A page for each day, week or month, ready to fill in.'),
                      ),
                    ],
                  ),
                ),
                if (_planner) ...[
                  const SizedBox(height: 22),
                  Text(tr('One page is for'), style: _heading(context)),
                  const SizedBox(height: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      _pages(
                        PlanEach.day,
                        Icons.calendar_view_day_outlined,
                        tr('One day'),
                        tr('Hours, tasks and a note: room for a full day.'),
                      ),
                      _pages(
                        PlanEach.week,
                        Icons.calendar_view_week_outlined,
                        tr('One week'),
                        tr('Seven days beside each other, to write on right away.'),
                      ),
                      _pages(
                        PlanEach.month,
                        Icons.calendar_view_month_outlined,
                        tr('One month'),
                        tr('All days at a glance: tap one to fill it in.'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 22),
                TextField(
                  controller: _name,
                  maxLength: 24,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: tr('Name of the book'),
                    hintText: _planner ? _usual : tr('New journal'),
                    counterText: '',
                  ),
                ),
                if (_planner) ...[
                  const SizedBox(height: 16),
                  Text(
                    tr(
                      'A page is only there once you fill it in. Empty ones add nothing to the book, and can still be filled in any time.',
                    ),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _next,
                child: Text(_planner ? tr('Next: its style') : tr('Next: its cover')),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// How the pages of a planner look, with one of them to see it on. Gives the look.
class _PlanStylePage extends StatefulWidget {
  const _PlanStylePage(this.editor, {required this.look, this.book, this.sample});

  final CanvasEditor editor;
  final PlanLook look;

  /// The planner it's for; null for a new one.
  final String? book;

  /// A page there is; else one that's filled in as an example, for a new planner.
  final ({DateTime day, PlanPage out, Leaf leaf})? sample;

  @override
  State<_PlanStylePage> createState() => _PlanStylePageState();
}

class _PlanStylePageState extends State<_PlanStylePage> {
  late PlanLook _look = widget.look;
  int _tab = 0;
  bool _titles = true;
  final Set<String> _fetching = {};

  static const _papers = [
    Color(0xFFFFFDF7),
    Color(0xFFFBF1DC),
    Color(0xFFFDEFF1),
    Color(0xFFEAF4F8),
    Color(0xFFF0F5E6),
  ];

  bool get _isNew => widget.sample == null;

  @override
  void initState() {
    super.initState();
    for (final font in {_look.title, _look.text}) {
      unawaited(_fetch(font));
    }
  }

  Future<bool> _fetch(String font) async {
    final here = await fetchFont(font);
    if (mounted) setState(() => drawnAgain++);
    return here;
  }

  Future<void> _pick(String font) async {
    final titles = _titles;
    if (!fontIsHere(font)) {
      setState(() => _fetching.add(font));
      final here = await _fetch(font);
      if (!mounted) return;
      setState(() => _fetching.remove(font));
      if (!here) return say(context, tr('This font has to be fetched once, with internet.'));
    }
    setState(() => _look = titles ? _look.but(title: font) : _look.but(text: font));
  }

  /// It's on all pages of a planner that's there: asked first, unless it's as it was.
  Future<void> _use() async {
    if (!_isNew && !sameLook(_look, widget.look)) {
      final sample = widget.sample!;
      final others = widget.editor.shelf.books
          .where((book) => book.id == widget.book)
          .expand((book) => book.pages)
          .where((page) => (planIn(page)?.$2 ?? sample.day) != sample.day)
          .length;
      final sure = await surely(
        context,
        undo: true,
        title: tr('Use this style for the whole planner?'),
        action: tr('Use this style'),
        points: [
          (
            Icons.auto_stories_outlined,
            [
              tr('On every page of this planner, also those to come.'),
              ?_filledIn(others),
            ].join(' '),
          ),
          (
            Icons.push_pin_outlined,
            tr('What you planned stays, and so does what you moved or coloured yourself.'),
          ),
        ],
      );
      if (!sure || !mounted) return;
    }
    Navigator.pop(context, _look);
  }

  /// The page of today as an example, with something on it.
  List<DayPlan> get _examples {
    final today = dateOf(DateTime.now());
    final each = _look.each;
    if (each == PlanEach.day) return [_example(today)];
    final days = each.daysOf(today);
    return [
      for (final (index, day) in days.indexed)
        // The first one knows how moods and habits look.
        _example(day, some: index),
    ];
  }

  /// Something on every part of the page, to see them by. Of [some] days after each other not
  /// each has the same.
  DayPlan _example(DateTime day, {int? some}) {
    PlanEntry one(PlanKind kind, int at, String text, {bool done = false, int? remind}) =>
        PlanEntry(
          id: 'e$at',
          planner: '',
          day: day,
          kind: kind,
          text: text,
          begins: kind == PlanKind.plan ? at : null,
          place: at,
          done: done,
          remind: remind,
        );
    final habits = [
      for (final (id, icon) in [('a', 'glass'), ('b', 'book'), ('c', 'shoe'), ('d', 'moon')])
        (Habit(id: id, name: '', icon: icon), id == 'a' || id == 'b'),
    ];
    final own = widget.editor.shelf.plans.habitsOn(day);
    if (some != null) {
      final kinds = [
        one(PlanKind.plan, 540, tr('morning walk')),
        one(PlanKind.task, 0, tr('order a cake'), done: true),
        one(PlanKind.plan, 720, tr('lunch with a friend')),
        one(PlanKind.task, 0, tr('water the plants')),
      ];
      final here = [if (some % 7 != 6) kinds[some % 4], if (some % 5 == 1) kinds[(some + 1) % 4]];
      return DayPlan(
        day,
        plans: [
          for (final one in here)
            if (one.kind == PlanKind.plan) one,
        ],
        tasks: {
          for (final (row, one) in here.where((one) => one.kind == PlanKind.task).indexed) row: one,
        },
        note: some == 0 ? one(PlanKind.note, 2, tr('gift idea: watercolours')) : null,
        habits: [
          for (final (at, habit)
              in (own.isEmpty ? [for (final (one, _) in habits) one] : own).indexed)
            (habit, (some * 3 + at * 2) % 7 < 4 - at % 2),
        ],
        mood: some > 4 ? null : DayMood.values[4 - some % 3],
        faces: some == 0 ? widget.editor.shelf.plans.on('', day).faces : const {},
      );
    }
    return DayPlan(
      day,
      plans: [
        one(PlanKind.plan, 360, tr('morning walk'), remind: 10),
        one(PlanKind.plan, 720, tr('lunch with a friend')),
      ],
      tasks: {
        0: one(PlanKind.task, 0, tr('order a cake'), done: true),
        1: one(PlanKind.task, 1, tr('water the plants')),
      },
      note: one(PlanKind.note, 2, tr('gift idea: watercolours')),
      habits: own.isEmpty ? habits : [for (final (at, habit) in own.indexed) (habit, at < 2)],
      mood: DayMood.happy,
      faces: widget.editor.shelf.plans.on('', day).faces,
    );
  }

  Leaf get _leaf {
    final sample = widget.sample;
    final out = PlanPage(
      size: BookSize.a5.page,
      look: _look,
      days: sample?.out.days ?? _examples,
      pattern: sample?.out.pattern ?? const Leaf(),
      // On a page that's filled in a part stays that was left out: here it's to be seen that
      // it goes.
      strict: true,
    );
    return out.over(sample?.leaf);
  }

  void _set(PlanLook look) => setState(() => _look = look);

  Widget _caption(String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  Widget _circle(
    Color color, {
    required bool on,
    required String label,
    required VoidCallback onTap,
    Color? half,
  }) => Semantics(
    button: true,
    selected: on,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkResponse(
      onTap: onTap,
      radius: 28,
      child: Container(
        width: 48,
        height: 48,
        padding: const EdgeInsets.all(3.5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: on
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.outlineVariant,
            width: on ? 3 : 1.2,
          ),
        ),
        child: ClipOval(
          child: Row(
            children: [
              Expanded(
                child: ColoredBox(color: color, child: const SizedBox.expand()),
              ),
              if (half != null)
                Expanded(
                  child: ColoredBox(color: half, child: const SizedBox.expand()),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _wrap(List<Widget> all) => Wrap(spacing: 8, runSpacing: 8, children: all);

  List<Widget> get _lettering => [
    _wrap([
      _Pill(
        label: tr('Headings'),
        on: _titles,
        field: true,
        onTap: () => setState(() => _titles = true),
      ),
      _Pill(
        label: tr('What you write'),
        on: !_titles,
        field: true,
        onTap: () => setState(() => _titles = false),
      ),
    ]),
    const SizedBox(height: 14),
    _wrap([
      for (final font in planFonts.keys)
        _fetching.contains(font)
            ? const SizedBox(
                width: 90,
                height: 44,
                child: Center(
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
              )
            : _Pill(
                label: fontLabel(font),
                face: fontStyle(font),
                field: true,
                on: font == (_titles ? _look.title : _look.text),
                onTap: () => unawaited(_pick(font)),
              ),
    ]),
  ];

  List<Widget> get _colouring => [
    _wrap([
      for (final one in planColours)
        _circle(
          one.main,
          half: one.soft,
          on: one.main == _look.main,
          label: one.name,
          onTap: () => _set(_look.but(main: one.main, soft: one.soft)),
        ),
    ]),
    _caption(tr('Paper')),
    _wrap([
      for (final (index, paper) in _papers.indexed)
        _circle(
          paper,
          on: paper == _look.paper,
          label: '${tr('Paper')} ${index + 1}',
          onTap: () => _set(_look.but(paper: paper)),
        ),
    ]),
    const SizedBox(height: 12),
    _wrap([
      for (final (ruling, label) in [
        (Ruling.none, tr('Plain')),
        (Ruling.dots, tr('Dots')),
        (Ruling.lines, tr('Lines')),
        (Ruling.grid, tr('Grid')),
      ])
        _Pill(
          label: label,
          field: true,
          on: ruling == _look.ruling,
          onTap: () => _set(_look.but(ruling: ruling)),
        ),
    ]),
  ];

  List<Widget> get _ticking => [
    _wrap([
      for (final (tick, name) in [
        (PlanTick.check, tr('Check mark')),
        (PlanTick.heart, tr('Heart')),
        (PlanTick.star, tr('Star')),
        (PlanTick.cross, tr('Cross')),
        (PlanTick.shell, tr('Shell')),
        (PlanTick.full, tr('Filled')),
      ])
        Semantics(
          button: true,
          selected: tick == _look.tick,
          label: name,
          excludeSemantics: true,
          onTap: () => _set(_look.but(tick: tick)),
          child: Material(
            color: _look.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: tick == _look.tick
                  ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 2.6)
                  : BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _set(_look.but(tick: tick)),
              child: SizedBox.square(
                dimension: 58,
                child: CustomPaint(painter: _TickPainter(_look.but(tick: tick))),
              ),
            ),
          ),
        ),
    ]),
    const SizedBox(height: 14),
    _wrap([
      _Pill(
        label: tr('Square box'),
        on: !_look.round,
        field: true,
        onTap: () => _set(_look.but(round: false)),
      ),
      _Pill(
        label: tr('Round box'),
        on: _look.round,
        field: true,
        onTap: () => _set(_look.but(round: true)),
      ),
    ]),
  ];

  List<Widget> get _parts => [
    _wrap([
      for (final (section, label) in [
        (PlanSection.plan, tr('Schedule')),
        (PlanSection.task, tr('Tasks')),
        (PlanSection.habit, tr('Habits')),
        (PlanSection.note, tr('Notes')),
        (PlanSection.mood, tr('Mood')),
      ])
        _Pill(
          icon: _look.sections.contains(section) ? Icons.check_rounded : Icons.add_rounded,
          label: label,
          field: true,
          on: _look.sections.contains(section),
          onTap: () {
            final now = {..._look.sections};
            if (!now.remove(section)) now.add(section);
            // A page with nothing on it is a journal.
            if (now.isNotEmpty) _set(_look.but(sections: now));
          },
        ),
    ]),
    if (_look.each == PlanEach.day && _look.sections.contains(PlanSection.plan)) ...[
      _caption(tr('Hours with a line of their own')),
      _wrap([
        for (final (label, hours) in [
          (tr('All 24 hours'), [for (var hour = 0; hour < 24; hour++) hour * 60]),
          (tr('Every 2 hours'), [for (var hour = 6; hour < 24; hour += 2) hour * 60]),
        ])
          _Pill(
            label: label,
            field: true,
            on: listEquals(_look.hours, hours),
            onTap: () => _set(_look.but(hours: hours)),
          ),
      ]),
      const SizedBox(height: 10),
      _wrap([
        for (var hour = 0; hour < 24; hour++)
          _Pill(
            label: '$hour'.padLeft(2, '0'),
            spoken: clockTime(hour * 60),
            field: true,
            on: _look.hours.contains(hour * 60),
            onTap: () {
              final now = {..._look.hours};
              if (!now.remove(hour * 60)) now.add(hour * 60);
              if (now.isNotEmpty) _set(_look.but(hours: [...now]..sort()));
            },
          ),
      ]),
      const SizedBox(height: 10),
      Text(
        tr('Something at another time gets a line by itself.'),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: AppBar(backgroundColor: _table(context), title: Text(tr('Planner style'))),
    body: LayoutBuilder(
      builder: (context, box) {
        final high = box.maxHeight * 0.47;
        return Column(
          children: [
            SizedBox(
              height: high,
              child: Center(
                child: LeafThumb(
                  leaf: _leaf,
                  size: BookSize.a5,
                  pictures: widget.editor.picture,
                  news: widget.editor,
                  height: high - 22,
                ),
              ),
            ),
            Expanded(
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                clipBehavior: Clip.antiAlias,
                child: SafeArea(
                  top: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: FilterTabs(
                          labels: [tr('Fonts'), tr('Colour'), tr('Ticks'), tr('Parts')],
                          selected: _tab,
                          onSelected: (tab) => setState(() => _tab = tab),
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          key: ValueKey(_tab),
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                          children: switch (_tab) {
                            0 => _lettering,
                            1 => _colouring,
                            2 => _ticking,
                            _ => _parts,
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                        child: FilledButton(
                          onPressed: () => unawaited(_use()),
                          child: Text(_isNew ? tr('Make the planner') : tr('Use this style')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// A box that's ticked off, the way it is on the page.
class _TickPainter extends CustomPainter {
  _TickPainter(this.look);

  final PlanLook look;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / 17);
    for (final one in PlanPage.ticked(look)) {
      paintThing(canvas, one, (_) => null);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) => !sameLook(old.look, look);
}
