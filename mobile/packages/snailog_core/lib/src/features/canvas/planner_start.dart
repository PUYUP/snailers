part of 'canvas_page.dart';

/// What each page of a new planner is for, and its name; how it looks comes after that. Gives
/// the book once it's there.
class _NewPlannerPage extends ConsumerStatefulWidget {
  const _NewPlannerPage(this.editor);

  final CanvasEditor editor;

  @override
  ConsumerState<_NewPlannerPage> createState() => _NewPlannerPageState();
}

class _NewPlannerPageState extends ConsumerState<_NewPlannerPage> {
  PlanEach _each = PlanEach.day;
  bool _busy = false;
  final _name = TextEditingController();

  Shelf get _shelf => widget.editor.shelf;

  /// The planners whose things are going to be on its pages as well.
  List<String> _gathers = const [];

  /// At hand; with more of them all are on a list.
  static const _atHand = 5;

  void _choose(PlanEach each) => setState(() {
    _each = each;
    _gathers = _usualFor(each);
  });

  /// What a page for [each] gathers unless someone says otherwise: the planners right below it,
  /// as long as they can be taken in at a glance.
  List<String> _usualFor(PlanEach each) {
    for (final below in PlanEach.values.reversed) {
      if (!below.isWithin(each)) continue;
      final all = [
        for (final book in _shelf.planners)
          if (_shelf.plans.eachOf(book.id) == below) book.id,
      ];
      if (all.isNotEmpty) return all.length > _atHand ? const [] : all;
    }
    return const [];
  }

  /// Which ones it gathers: a tap adds one or leaves it out.
  Widget _gathering(List<Book> all) {
    final many = all.length > _atHand;
    final chosen = [for (final id in _gathers) ?_shelf.bookById(id)];
    final here = many
        ? [...chosen, ...all.where((one) => !chosen.contains(one))].take(_atHand - 1).toList()
        : all;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final book in here)
          _Pill(
            icon: _gathers.contains(book.id) ? Icons.check_rounded : Icons.add_rounded,
            label: book.name,
            field: true,
            on: _gathers.contains(book.id),
            onTap: () => setState(
              () => _gathers = _gathers.contains(book.id)
                  ? [
                      for (final id in _gathers)
                        if (id != book.id) id,
                    ]
                  : [..._gathers, book.id],
            ),
          ),
        if (many)
          _Pill(
            icon: Icons.more_horiz_rounded,
            label: _gathers.length > here.where(chosen.contains).length
                ? '+${_gathers.length - here.where(chosen.contains).length}'
                : null,
            spoken: tr('Gather from other planners'),
            field: true,
            onTap: () async {
              FocusScope.of(context).unfocus();
              final now = await _askGathered(context, _shelf, _each, _gathers);
              if (now != null && mounted) setState(() => _gathers = now);
            },
          ),
      ],
    );
  }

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
    final colour = planColourFor(AppPalette.on(context));
    final style = await navigator.push<_PlanStyle>(
      MaterialPageRoute(
        builder: (_) => _PlanStylePage(
          widget.editor,
          look: const PlanLook().but(
            each: _each,
            gathers: _gathers,
            main: colour.main,
            soft: colour.soft,
          ),
        ),
      ),
    );
    if (style == null || !mounted) return;
    final (:look, :boxes) = style;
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
      () => widget.editor.shelf.addPlanner(book, look, today, boxes).then((_) => true),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (made ?? false) navigator.pop(book);
  }

  /// What it's called when nobody says otherwise.
  String get _usual => eachInWords(_each);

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
          onTap: () => _choose(each),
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

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _table(context),
    appBar: AppBar(backgroundColor: _table(context), title: Text(tr('New planner'))),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              children: [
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
                    _pages(
                      PlanEach.year,
                      Icons.date_range_outlined,
                      tr('One year'),
                      tr('Twelve months with room for what you want to do, and how each one went.'),
                    ),
                  ],
                ),
                if (_shelf.toGather(_each) case final all when all.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text(tr('Gather from other planners'), style: _heading(context)),
                  const SizedBox(height: 4),
                  Text(
                    tr(
                      'Their moods, habits, schedule and tasks are on these pages as well. You change them in their own planner, and nobody else sees them here.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 10),
                  _gathering(all),
                ],
                const SizedBox(height: 22),
                TextField(
                  controller: _name,
                  maxLength: 24,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: tr('Name of the book'),
                    hintText: _usual,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  tr(
                    'A page is only there once you fill it in. Empty ones add nothing to the book, and can still be filled in any time.',
                  ),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _next,
                child: Text(tr('Next: its style')),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// How a planner looks, and its boxes where someone picked others than it has itself.
typedef _PlanStyle = ({PlanLook look, Map<Faced, Face> boxes});

bool _sameBoxes(Map<Faced, Face> one, Map<Faced, Face> other) =>
    one.length == other.length &&
    one.entries.every((its) => other[its.key]?.isLike(its.value) ?? false);

List<(PlanTick, String)> get _tickNames => [
  (PlanTick.check, tr('Check mark')),
  (PlanTick.heart, tr('Heart')),
  (PlanTick.star, tr('Star')),
  (PlanTick.cross, tr('Cross')),
  (PlanTick.shell, tr('Shell')),
  (PlanTick.full, tr('Filled')),
];

/// How the pages of a planner look, with one of them to see it on. Gives the look.
class _PlanStylePage extends StatefulWidget {
  const _PlanStylePage(
    this.editor, {
    required this.look,
    this.boxes = const {},
    this.book,
    this.sample,
  });

  final CanvasEditor editor;
  final PlanLook look;
  final Map<Faced, Face> boxes;

  /// The planner it's for; null for a new one.
  final String? book;

  /// A page there is; else one that's filled in as an example, for a new planner.
  final ({DateTime day, PlanPage out, Leaf leaf})? sample;

  @override
  State<_PlanStylePage> createState() => _PlanStylePageState();
}

class _PlanStylePageState extends State<_PlanStylePage> {
  late PlanLook _look = widget.look;
  late Map<Faced, Face> _boxes = widget.boxes;
  int _tab = 0;
  bool _titles = true;
  final Set<String> _fetching = {};

  static const _usualPapers = [
    Color(0xFFFFFDF7),
    Color(0xFFFBF1DC),
    Color(0xFFFDEFF1),
    Color(0xFFEAF4F8),
    Color(0xFFF0F5E6),
  ];

  /// A colour that's being mixed, with the page above it; and how the planner was before.
  ({Color start, bool own, ValueChanged<Color> onColor, PlanLook before})? _mixer;

  void _mix(Color start, {required bool own, required ValueChanged<Color> onColor}) =>
      setState(() => _mixer = (start: start, own: own, onColor: onColor, before: _look));

  /// Null when it's to be as it was.
  void _mixed(Color? color) => setState(() {
    final mixer = _mixer;
    if (mixer != null && color == null) _look = mixer.before;
    _mixer = null;
  });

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
    if (!_isNew && !(sameLook(_look, widget.look) && _sameBoxes(_boxes, widget.boxes))) {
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
    Navigator.pop<_PlanStyle>(context, (look: _look, boxes: _boxes));
  }

  /// The page of today as an example, with something on it.
  List<DayPlan> get _examples {
    final today = dateOf(DateTime.now());
    final each = _look.each;
    if (each == PlanEach.day) return [_example(today)];
    final days = each.partsOf(today);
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
    final own = widget.editor.shelf.plans.habitsOn(widget.book ?? '', day);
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
          if (_look.each != PlanEach.year)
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
    final [first, ...others] = sample?.out.days ?? _examples;
    final plans = widget.editor.shelf.plans;
    final out = PlanPage(
      size: BookSize.a5.page,
      look: _look,
      days: [
        first.showing({
          ...{...first.faces}..removeWhere((faced, _) => ofBoxes.contains(faced)),
          ..._boxes,
          // What was picked for the boxes of that page only stays.
          if (widget.book case final book?)
            for (final part in ofBoxes) part: ?plans.ownFace(part, book, first.day),
        }),
        ...others,
      ],
      gathered:
          sample?.out.gathered ?? widget.editor.shelf.gatheredFor(_look, dateOf(DateTime.now())),
      pattern: sample?.out.pattern ?? const Leaf(),
      pens: plans.pens,
      // On a page that's filled in a part stays that was left out: here it's to be seen that
      // it goes.
      strict: true,
    );
    return out.over(sample?.leaf);
  }

  void _set(PlanLook look) => setState(() => _look = look);

  /// One that the planner has itself: what was picked instead of it goes.
  void _setBox(Faced part, PlanLook look) => setState(() {
    _look = look;
    _boxes = {..._boxes}..remove(part);
  });

  Face _boxFace(Faced part) => _boxes[part] ?? _look.usual(part);

  Future<void> _pickBoxes() async {
    final now = await _pickFaces(
      context,
      widget.editor,
      _boxesAs(_look.usual, _boxFace),
      main: _look.main,
      // That's asked when the whole style is used.
      asks: false,
      start: tickedBox,
    );
    if (now.isEmpty || !mounted) return;
    setState(
      () => _boxes = {
        for (final MapEntry(:key, :value) in {..._boxes, ...now}.entries)
          if (!value.isLike(_look.usual(key))) key: value,
      },
    );
  }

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
    if (_titles) ...[
      _caption(tr('In your own handwriting')),
      _wrap([
        if (widget.editor.shelf.plans.pens.isNotEmpty)
          _Pill(
            label: tr('Show my handwriting'),
            on: _look.penned,
            field: true,
            onTap: () => _set(_look.but(penned: !_look.penned)),
          ),
        _Pill(
          icon: Icons.draw_outlined,
          label: tr('Write days and headings'),
          field: true,
          onTap: () => unawaited(_penWords()),
        ),
      ]),
    ],
  ];

  Future<void> _penWords() async {
    final shelf = widget.editor.shelf;
    final before = shelf.plans.pens.length;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => _PennedPage(shelf, look: _look)),
    );
    if (!mounted) return;
    // What was written is meant to be seen.
    setState(() {
      if (shelf.plans.pens.length > before) _look = _look.but(penned: true);
    });
  }

  void _paint(Color main) => _set(_look.but(main: main, soft: PlanPage.softOf(main)));

  /// Every other colour, beside those that go well together.
  Widget _any({
    required Key key,
    required Color now,
    required List<Color> usual,
    required List<Color> colors,
    required ValueChanged<Color> onColor,
  }) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: MixesHere(
      mix: _mix,
      child: ColourRow(
        key: key,
        inset: 0,
        chosen: usual.contains(now) ? null : now,
        from: now,
        colors: [
          for (final one in colors)
            if (!usual.contains(one)) one,
        ],
        onColor: onColor,
      ),
    ),
  );

  List<Widget> get _colouring => [
    // All of them in one row, on a narrow phone too.
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: planColours.length * 56),
        child: Row(
          children: [
            for (final one in planColours)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: _circle(
                      one.main,
                      half: one.soft,
                      on: one.main == _look.main,
                      label: one.name,
                      onTap: () => _set(_look.but(main: one.main, soft: one.soft)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    _any(
      key: const Key('planner-colour'),
      now: _look.main,
      usual: [for (final one in planColours) one.main],
      colors: _colors,
      onColor: _paint,
    ),
    _caption(tr('Paper')),
    _wrap([
      for (final (index, paper) in _usualPapers.indexed)
        _circle(
          paper,
          on: paper == _look.paper,
          label: '${tr('Paper')} ${index + 1}',
          onTap: () => _set(_look.but(paper: paper)),
        ),
    ]),
    _any(
      key: const Key('planner-paper'),
      now: _look.paper,
      usual: _usualPapers,
      colors: _papers,
      onColor: (color) => _set(_look.but(paper: color)),
    ),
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

  Widget _tile(String name, {required bool on, required VoidCallback onTap, required Face tick}) =>
      Semantics(
        button: true,
        selected: on,
        label: name,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: _look.paper,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: on
                ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 2.6)
                : BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: 58,
              child: Center(
                child: _BoxPicture(
                  widget.editor.smalls,
                  {..._boxes, emptyBox: _boxFace(emptyBox), tickedBox: tick},
                  main: _look.main,
                  done: true,
                  paper: _look.paper,
                ),
              ),
            ),
          ),
        ),
      );

  List<Widget> get _ticking => [
    _wrap([
      for (final (tick, name) in _tickNames)
        _tile(
          name,
          on: _boxFace(tickedBox).tick == tick,
          onTap: () => _setBox(tickedBox, _look.but(tick: tick)),
          tick: Face.ticked(tick),
        ),
      // The one someone picked: to change it, or to see that it's this one.
      if (!_boxFace(tickedBox).isPlain)
        _tile(
          tr('Your own'),
          on: true,
          onTap: () => unawaited(_pickBoxes()),
          tick: _boxFace(tickedBox),
        ),
    ]),
    const SizedBox(height: 12),
    _wrap([
      _Pill(
        icon: Icons.emoji_emotions_outlined,
        label: tr('Emoji, icon or sticker'),
        field: true,
        onTap: () => unawaited(_pickBoxes()),
      ),
    ]),
    const SizedBox(height: 14),
    _wrap([
      _Pill(
        label: tr('Square box'),
        on: _boxFace(emptyBox).isPlain && !_boxFace(emptyBox).isRound,
        field: true,
        onTap: () => _setBox(emptyBox, _look.but(round: false)),
      ),
      _Pill(
        label: tr('Round box'),
        on: _boxFace(emptyBox).isRound,
        field: true,
        onTap: () => _setBox(emptyBox, _look.but(round: true)),
      ),
    ]),
  ];

  /// The parts that have their name above them on these pages.
  List<PlanSection> get _named => [
    for (final section in PlanPage.headedOn(_look.each))
      if (_look.sections.contains(section)) section,
  ];

  Future<void> _rename(PlanSection section) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _PartName(section, now: _look.names[section]),
    );
    if (name == null || !mounted) return;
    final names = {..._look.names}..remove(section);
    if (name.isNotEmpty && name != sectionName(section)) names[section] = name;
    _set(_look.but(names: names));
  }

  List<Widget> get _parts => [
    _wrap([
      for (final section in const [
        PlanSection.plan,
        PlanSection.task,
        PlanSection.habit,
        PlanSection.note,
        PlanSection.mood,
      ])
        _Pill(
          icon: _look.sections.contains(section) ? Icons.check_rounded : Icons.add_rounded,
          label: _look.nameOf(section),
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
    if (_named.isNotEmpty) ...[
      _caption(tr('What they’re called')),
      _wrap([
        for (final section in _named)
          _Pill(
            icon: Icons.edit_outlined,
            label: _look.nameOf(section),
            spoken: '${tr('Another name')}: ${_look.nameOf(section)}',
            field: true,
            onTap: () => unawaited(_rename(section)),
          ),
      ]),
    ],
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

  Widget _page(double high) => Center(
    child: LeafThumb(
      leaf: _leaf,
      size: BookSize.a5,
      pictures: widget.editor.picture,
      news: widget.editor,
      height: high - 22,
    ),
  );

  Widget _panel(Widget child) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
    clipBehavior: Clip.antiAlias,
    child: SafeArea(top: false, child: child),
  );

  /// The page stays in sight while a colour is mixed for it.
  Widget _mixing(({Color start, bool own, ValueChanged<Color> onColor, PlanLook before}) mixer) =>
      Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => box.maxHeight < 60 ? const SizedBox() : _page(box.maxHeight),
            ),
          ),
          _panel(
            SizedBox(
              height: ColourMixer.height,
              child: ColourMixer(
                start: mixer.start,
                own: mixer.own,
                onChanged: mixer.onColor,
                onDone: _mixed,
              ),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _mixer == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _mixed(null);
    },
    child: Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(backgroundColor: _table(context), title: Text(tr('Planner style'))),
      body: switch (_mixer) {
        final mixer? => _mixing(mixer),
        _ => LayoutBuilder(
          builder: (context, box) {
            final high = box.maxHeight * 0.47;
            return Column(
              children: [
                SizedBox(height: high, child: _page(high)),
                Expanded(
                  child: _panel(
                    Column(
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
                            key: PageStorageKey(_tab),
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
              ],
            );
          },
        ),
      },
    ),
  );
}

/// Another name for a part of the pages. Gives it, or nothing for the one it has anyway.
class _PartName extends StatefulWidget {
  const _PartName(this.section, {this.now});

  final PlanSection section;
  final String? now;

  @override
  State<_PartName> createState() => _PartNameState();
}

class _PartNameState extends State<_PartName> {
  late final _name = TextEditingController(text: widget.now ?? sectionName(widget.section));

  @override
  void initState() {
    super.initState();
    _name.selection = TextSelection(baseOffset: 0, extentOffset: _name.text.length);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _leave(String name) => Navigator.pop(context, name.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Another name')),
    content: TextField(
      key: const Key('part-name'),
      controller: _name,
      autofocus: true,
      maxLength: PlanLook.longestName,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(hintText: sectionName(widget.section), counterText: ''),
      onSubmitted: _leave,
    ),
    actions: [
      if (widget.now != null)
        TextButton(onPressed: () => _leave(''), child: Text(tr('As it was to begin with'))),
      TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
      FilledButton(onPressed: () => _leave(_name.text), child: Text(tr('Use'))),
    ],
  );
}
