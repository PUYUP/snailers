part of 'canvas_page.dart';

/// What there is to choose the looks of: all moods, some habits, or the two that boxes are made of.
typedef _Subjects = Map<Faced, ({String name, Face face, Face usual})>;

_Subjects _moodsAs(Face Function(Faced faced) face) => {
  for (final mood in DayMood.values)
    mood.name: (name: moodName(mood), face: face(mood.name), usual: Face.usual(mood)),
};

/// The two of a box. [usual] is how they look when nobody picks anything: in a planner what that
/// has of its own, and for one task what there is on the rest of its page.
_Subjects _boxesAs(Face Function(Faced faced) usual, Face Function(Faced faced) face) => {
  for (final part in ofBoxes) part: (name: _partName(part), face: face(part), usual: usual(part)),
};

/// What something is picked for: every page of a planner, the one that's open, or one task.
enum _Reach { planner, page, task }

String _partName(Faced part) =>
    part == emptyBox ? tr('As long as it isn’t ticked') : tr('When it’s ticked');

/// Opens the choice of how [all] of them look, and gives those that are other ones after it, however
/// it was closed. They're put to use in one go: that can be on hundreds of pages. With [onReach] it
/// can be for the page as well as for the task.
Future<Map<Faced, Face>> _pickFaces(
  BuildContext context,
  CanvasEditor editor,
  _Subjects all, {
  required Color main,
  _Reach reach = _Reach.planner,
  ValueChanged<_Reach>? onReach,
  Faced? start,
  bool colours = false,
  bool asks = true,
}) async {
  final now = {for (final MapEntry(:key, :value) in all.entries) key: value.face};
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.86,
      child: _FaceSheet(
        editor,
        all,
        now,
        main: main,
        reach: reach,
        onReach: onReach,
        start: start ?? all.keys.first,
        colours: colours,
      ),
    ),
  );
  final other = {
    for (final MapEntry(:key, :value) in now.entries)
      if (!value.isLike(all[key]!.face)) key: value,
  };
  if (reach != _Reach.planner || !asks || other.isEmpty || !context.mounted) return other;
  final sure = await surely(
    context,
    undo: true,
    title: tr('Use this on every page?'),
    action: tr('Use on every page'),
    keep: tr('Leave it as it was'),
    points: [
      (Icons.auto_stories_outlined, tr('On every page of this planner, also those to come.')),
      (Icons.push_pin_outlined, tr('Pages where you chose something else yourself keep that.')),
    ],
  );
  return sure ? other : const {};
}

enum _FacePart { emoji, shapes, stickers, colours }

class _FaceSheet extends StatefulWidget {
  const _FaceSheet(
    this.editor,
    this.all,
    this.faces, {
    required this.main,
    required this.reach,
    required this.onReach,
    required this.start,
    required this.colours,
  });

  final CanvasEditor editor;
  final _Subjects all;

  /// Changed as they're picked.
  final Map<Faced, Face> faces;

  /// The colour of the planner.
  final Color main;

  final _Reach reach;
  final ValueChanged<_Reach>? onReach;
  final Faced start;
  final bool colours;

  @override
  State<_FaceSheet> createState() => _FaceSheetState();
}

class _FaceSheetState extends State<_FaceSheet> {
  late Faced _one = widget.start;
  late _FacePart _part = widget.colours ? _FacePart.colours : _partOf(_face);
  late _Reach _reach = widget.reach;
  final _typed = TextEditingController();
  String? _emojis;

  /// The box before a task, and its tick.
  late final bool _boxes = ofBoxes.contains(widget.start);

  /// Not moods but habits: each has its two states, whatever the others are.
  late final bool _habits = !_boxes && moodCalled(widget.start) == null;

  Face get _face => widget.faces[_one]!;

  static _FacePart _partOf(Face face) => face.sign != null
      ? _FacePart.emoji
      : face.line != null || face.isPlain
      ? _FacePart.shapes
      : _FacePart.stickers;

  @override
  void dispose() {
    _typed.dispose();
    _along.dispose();
    super.dispose();
  }

  void _set(Face face) => setState(() => widget.faces[_one] = face);

  void _show(String picture, [double ratio = 1]) {
    unawaited(HapticFeedback.selectionClick());
    _set(_face.but(picture: picture, ratio: ratio));
  }

  static final _letter = RegExp(r'^[\p{L}\p{N}\p{P}\s]', unicode: true);

  /// What a keyboard has is more than any list: the first emoji that's typed is taken.
  void _type(String text) {
    final sign = text.characters.where((one) => !_letter.hasMatch(one)).firstOrNull;
    if (sign == null) return;
    _typed.clear();
    FocusScope.of(context).unfocus();
    if (sign.length <= 40) _show(Face.emoji(sign));
  }

  Widget _subject(Faced one) {
    final colors = Theme.of(context).colorScheme;
    final on = one == _one;
    void pick() => setState(() => _one = one);
    return Semantics(
      button: true,
      selected: on,
      label: widget.all[one]!.name,
      excludeSemantics: true,
      onTap: pick,
      child: Material(
        color: on ? colors.surfaceContainerHighest : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: on ? BorderSide(color: colors.primary, width: 2.4) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: pick,
          child: SizedBox(
            width: 64,
            height: 60,
            child: Center(
              child: _boxes
                  ? _boxPicture(done: one == tickedBox)
                  : _FacePicture(
                      widget.editor,
                      one,
                      widget.faces[one]!,
                      felt: true,
                      main: widget.main,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// The box as it is now, or with [but] for the one that's being chosen.
  Widget _boxPicture({required bool done, Face? but, double side = 46}) => _BoxPicture(
    widget.editor.smalls,
    {...widget.faces, _one: ?but},
    main: widget.main,
    done: done,
    side: side,
  );

  /// Side by side as on the page; there can be more habits than go beside each other.
  Widget get _subjects {
    final all = [...widget.all.keys];
    if (all.length == 1) return Center(child: _subject(all.single));
    if (all.length <= 5) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [for (final one in all) Expanded(child: _subject(one))]),
      );
    }
    return SizedBox(
      height: 60,
      child: ListView(
        controller: _along,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [for (final one in all) _subject(one)],
      ),
    );
  }

  late final _along = ScrollController(
    initialScrollOffset: math.max(0, ([...widget.all.keys].indexOf(_one) - 2) * 64.0),
  );

  Widget _pick({
    required String label,
    required bool on,
    required VoidCallback onTap,
    required Widget child,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? colors.primaryContainer : Colors.transparent,
        shape: CircleBorder(
          side: on ? BorderSide(color: colors.primary, width: 2.4) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(dimension: 54, child: Center(child: child)),
        ),
      ),
    );
  }

  /// It's likely to say what's to be done: shopping, or a pill.
  bool get _isAbout => _habits || _reach == _Reach.task && _one == emptyBox;

  List<(String, List<String>)> get _signs => [
    if (_isAbout) (tr('Activities'), _activities),
    if (_boxes) (tr('Ticks'), _one == emptyBox ? _empties : _ticks),
    ..._emoji,
    if (!_isAbout) (tr('Activities'), _activities),
  ];

  Widget get _allEmoji => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
        child: TextField(
          key: const Key('face-emoji'),
          controller: _typed,
          onChanged: _type,
          decoration: InputDecoration(
            hintText: tr('Or type any emoji here'),
            prefixIcon: const Icon(Icons.keyboard_outlined),
            isDense: true,
          ),
        ),
      ),
      Expanded(
        child: _AllSheet<String>(
          title: '',
          width: 62,
          height: 60,
          kind: _emojis,
          onKind: (kind) => _emojis = kind,
          kinds: _signs,
          groups: _signs,
          pick: (sign) => _pick(
            label: sign,
            on: _face.sign == sign,
            onTap: () => _show(Face.emoji(sign)),
            child: RawImage(
              image: widget.editor.small(Face.emoji(sign)),
              width: 36,
              height: 36,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ),
    ],
  );

  /// Without the signs of the page itself.
  late final List<String> _shapes = () {
    final moods = [for (final mood in DayMood.values) mood.name];
    final others = [
      for (final name in planIcons.keys)
        if (!const {'bell', 'check', 'cross'}.contains(name) && !moods.contains(name)) name,
    ];
    return _habits ? [...others, ...moods] : [...moods, ...others];
  }();

  /// What the planner has of its own comes first; of those there's each only once.
  Widget get _allBoxes {
    final own = {
      if (_one == emptyBox) ...{
        Face.box(round: false).picture: tr('Square box'),
        Face.box(round: true).picture: tr('Round box'),
      } else
        for (final (tick, name) in _tickNames) Face.ticked(tick).picture: name,
    };
    final others = [
      for (final name in _shapes)
        if (_one == emptyBox || name != PlanTick.shell.name) Face.drawnBy(name),
    ];
    return _AllSheet<String>(
      title: '',
      width: 72,
      height: 70,
      groups: [
        ('', [...own.keys, ...others]),
      ],
      pick: (picture) => _pick(
        label: own[picture] ?? tr('Icon {number}', {'number': others.indexOf(picture) + 1}),
        on: _face.picture == picture,
        onTap: () => _show(picture),
        child: _boxPicture(
          done: _one == tickedBox,
          but: _face.but(picture: picture),
          side: 40,
        ),
      ),
    );
  }

  /// Whether a tick is in its box or there instead of it. Of two pictures it's always the second.
  Widget get _inBox => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
    child: Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (alone, label) in [(false, tr('In the box')), (true, tr('In place of the box'))])
          _Pill(
            label: label,
            field: true,
            on: _face.alone == alone,
            onTap: () => _set(_face.but(alone: alone)),
          ),
      ],
    ),
  );

  Widget get _boxColours {
    final empty = _one == emptyBox;
    final now = empty ? _face.color : _face.chosen;
    void set(Color? color) =>
        _set(empty ? _face.but(color: () => color) : _face.but(chosen: () => color));
    final lined = _face.isPlain || _face.line != null;
    return ListView(
      padding: const EdgeInsets.only(top: 16, bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            spacing: 14,
            children: [
              _boxPicture(done: !empty, side: 54),
              if (lined)
                _Pill(
                  label: tr('As the planner'),
                  field: true,
                  on: now == null,
                  onTap: () => set(null),
                )
              else
                Expanded(child: Text(tr('Emoji and stickers keep their own colours.'))),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (lined) _ColorRow(key: const Key('face-color'), chosen: now, onColor: set),
      ],
    );
  }

  Widget get _allShapes => _AllSheet<String>(
    title: '',
    width: 72,
    height: 70,
    groups: [('', _shapes)],
    pick: (name) => _pick(
      label: tr('Icon {number}', {'number': _shapes.indexOf(name) + 1}),
      on: _face.line == name,
      onTap: () => _show(Face.drawnBy(name)),
      child: _FacePicture(
        widget.editor,
        _one,
        Face(Face.drawnBy(name)),
        felt: null,
        main: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );

  Widget get _allColours {
    final habits = _habits;
    Widget caption(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
    );
    Widget how({required bool? felt, Widget? beside}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        spacing: 14,
        children: [
          _FacePicture(widget.editor, _one, _face, felt: felt, main: widget.main, side: 54),
          ?beside,
        ],
      ),
    );
    Widget plain({required bool on, required VoidCallback onTap}) => Flexible(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: _Pill(label: tr('As the planner'), field: true, on: on, onTap: onTap),
      ),
    );
    // Only a sticker or an emoji that's in no circle has nothing to colour.
    final lined = habits || _face.line != null;
    final keeps = Text(tr('Emoji and stickers keep their own colours.'));
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        caption(habits ? tr('When it’s ticked') : tr('When it’s the one you chose')),
        how(
          felt: true,
          beside: habits
              ? plain(
                  on: _face.chosen == null,
                  onTap: () => _set(_face.but(chosen: () => null)),
                )
              : null,
        ),
        _ColorRow(
          key: const Key('face-chosen'),
          chosen: _face.chosen,
          colors: [for (final mood in DayMood.values) Face.usual(mood).chosen!, ..._colors],
          onColor: (color) => _set(_face.but(chosen: () => color)),
        ),
        caption(habits ? tr('As long as it isn’t ticked') : tr('As long as none is chosen')),
        how(
          felt: null,
          beside: lined
              ? plain(
                  on: _face.color == null,
                  onTap: () => _set(_face.but(color: () => null)),
                )
              : Expanded(child: keeps),
        ),
        if (lined)
          _ColorRow(
            key: const Key('face-color'),
            chosen: _face.color,
            onColor: (color) => _set(_face.but(color: () => color)),
          ),
        if (habits) ...[
          if (_face.line == null)
            Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 0), child: keeps),
          if (widget.all.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: FilledButton.tonalIcon(
                onPressed: _alikeColours
                    ? null
                    : () => setState(() {
                        for (final MapEntry(:key, :value) in {...widget.faces}.entries) {
                          widget.faces[key] = value.but(
                            color: () => _face.color,
                            chosen: () => _face.chosen,
                          );
                        }
                      }),
                icon: const Icon(Icons.done_all_rounded),
                label: Text(tr('These colours for all habits')),
              ),
            ),
        ] else ...[
          caption(tr('When it’s another one')),
          how(felt: false),
        ],
      ],
    );
  }

  bool get _alikeColours =>
      widget.faces.values.every((one) => one.color == _face.color && one.chosen == _face.chosen);

  bool get _isUsual =>
      widget.faces.entries.every((one) => one.value.isLike(widget.all[one.key]!.usual));

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
          child: Row(
            children: [
              // As high as the button that comes with the first change.
              const SizedBox(height: 48),
              Expanded(
                child: Text(
                  _habits || _boxes
                      ? widget.all[_one]!.name
                      : '${tr('Mood')}: ${widget.all[_one]!.name}',
                  style: _heading(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_reach != _Reach.page && !_isUsual)
                IconButton(
                  tooltip: tr('As it was to begin with'),
                  onPressed: () => setState(() {
                    for (final MapEntry(:key, :value) in widget.all.entries) {
                      widget.faces[key] = value.usual;
                    }
                    if (_part != _FacePart.colours) _part = _partOf(_face);
                  }),
                  icon: const Icon(Icons.settings_backup_restore_rounded),
                ),
            ],
          ),
        ),
        if (widget.onReach case final onReach?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _row([
              for (final (reach, label) in [
                (_Reach.task, tr('Only this task')),
                (_Reach.page, tr('All on this page')),
              ])
                _Pill(
                  label: label,
                  field: true,
                  on: reach == _reach,
                  onTap: () {
                    setState(() => _reach = reach);
                    onReach(reach);
                  },
                ),
            ], inset: 20),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(switch (_reach) {
              _Reach.planner => tr('On every page of this planner, also those to come.'),
              _Reach.page => tr('Only on this page. With “All alike” it’s on every page.'),
              _Reach.task => tr('Only this task'),
            }, style: Theme.of(context).textTheme.bodyMedium),
          ),
        _subjects,
        if (_one == tickedBox && !_face.isPlain && widget.faces[emptyBox]!.isPlain) _inBox,
        const SizedBox(height: 10),
        _row([
          for (final (part, label) in [
            (_FacePart.emoji, tr('Emoji')),
            (_FacePart.shapes, tr('Shapes')),
            (_FacePart.stickers, tr('Stickers')),
            (_FacePart.colours, tr('Colours')),
          ])
            _Pill(
              label: label,
              field: true,
              on: part == _part,
              onTap: () => setState(() => _part = part),
            ),
        ], inset: 20),
        const SizedBox(height: 6),
        Expanded(
          child: switch (_part) {
            _FacePart.emoji => _allEmoji,
            _FacePart.shapes => _boxes ? _allBoxes : _allShapes,
            _FacePart.stickers => _allStickers(
              widget.editor,
              title: '',
              on: _face.picture,
              onSticker: (id) => _show(id, _ratioOf(widget.editor, id)),
            ),
            _FacePart.colours => _boxes ? _boxColours : _allColours,
          },
        ),
      ],
    ),
  );
}

/// A mood or a habit, as it is on a page.
class _FacePicture extends StatelessWidget {
  const _FacePicture(
    this.editor,
    this.faced,
    this.face, {
    required this.felt,
    required this.main,
    this.side = 46,
  });

  final CanvasEditor editor;
  final Faced faced;
  final Face face;
  final bool? felt;
  final Color main;
  final double side;

  @override
  Widget build(BuildContext context) {
    // Only a line, without anything behind it: it has to be seen in the dark as well.
    final main = felt ?? false ? this.main : _readable(context, this.main);
    return CustomPaint(
      size: Size.square(side),
      painter: _FacePainter(
        PlanPage.facedThings(faced, face, felt: felt, main: main),
        (on: felt, main: main, faces: [face], wide: moodCalled(faced) == null ? 36 : 31),
        pictures: editor.small,
        age: drawnAgain,
        news: editor.smalls,
      ),
    );
  }
}

/// The box before a task as it is on a page, ticked off or not.
class _BoxPicture extends StatelessWidget {
  const _BoxPicture(
    this.pictures,
    this.faces, {
    required this.main,
    required this.done,
    this.side = 46,
    this.paper,
  });

  final SmallPictures pictures;

  /// Both: the box and its tick.
  final Map<Faced, Face> faces;
  final Color main;
  final bool done;
  final double side;

  /// What it's shown on, which is as light in the dark; null for a sheet.
  final Color? paper;

  @override
  Widget build(BuildContext context) {
    final main = paper == null ? _readable(context, this.main) : this.main;
    return CustomPaint(
      size: Size.square(side),
      painter: _FacePainter(
        PlanPage.boxed(
          PlanLook(main: main, paper: paper ?? Theme.of(context).colorScheme.surfaceContainerLow),
          faces: faces,
          done: done,
        ),
        (on: done, main: main, faces: [for (final part in ofBoxes) ?faces[part]], wide: 15),
        pictures: pictures.call,
        age: drawnAgain,
        news: pictures,
      ),
    );
  }
}

/// The box of a task in a list: as on its page, when someone chose how it looks there.
class _TaskBox extends StatelessWidget {
  const _TaskBox(
    this.pictures, {
    required this.done,
    required this.faces,
    required this.look,
    this.size = 24,
    this.color,
    this.label,
    this.paper,
  });

  final SmallPictures pictures;
  final bool done;

  /// Those of its planner, and its own over them: see [Plans.boxesOf] and [PlanEntry.boxesOver].
  final Map<Faced, Face> faces;
  final PlanLook look;
  final double size;

  /// Of the usual one.
  final Color? color;
  final String? label;
  final Color? paper;

  @override
  Widget build(BuildContext context) {
    final picked = ofBoxes.any(
      (part) => switch (faces[part]) {
        null => false,
        final face => !face.isPlain || face.color != null || face.chosen != null,
      },
    );
    if (!picked) {
      return Icon(
        done ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
        size: size,
        color: color,
        semanticLabel: label,
      );
    }
    return Semantics(
      label: label,
      child: _BoxPicture(
        pictures,
        {for (final part in ofBoxes) part: faces[part] ?? look.usual(part)},
        main: look.main,
        done: done,
        // There's room around it for an emoji, as around an icon.
        side: size * 1.2,
        paper: paper,
      ),
    );
  }
}

class _FacePainter extends CustomPainter {
  const _FacePainter(
    this.things,
    this.look, {
    required this.pictures,
    required this.age,
    Listenable? news,
  }) : super(repaint: news);

  final List<Thing> things;
  final ({bool? on, Color main, List<Face> faces, double wide}) look;
  final Pictures pictures;
  final int age;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / look.wide);
    for (final one in things) {
      paintThing(canvas, one, pictures, once: true);
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.age != age ||
      old.look.on != look.on ||
      old.look.main != look.main ||
      old.look.faces.length != look.faces.length ||
      old.look.faces.indexed.any((one) => !one.$2.isLike(look.faces[one.$1]));
}

/// What there is to choose the looks of with what's chosen on the page.
_Subjects _chosenIn(CanvasEditor editor) {
  final (plans, book) = (editor.shelf.plans, editor.shelf.current.id);
  final one = editor.faced.first;
  return ofBoxes.contains(one)
      ? _boxesAs(
          editor.boxedTasks.isEmpty ? plans.looks[book]!.usual : editor.faceOf,
          editor.faceNow,
        )
      : moodCalled(one) == null
      ? _habitsAs(plans.habitsWith(book, editor.day!), editor.faceOf)
      : _moodsAs(editor.faceOf);
}

/// Opens the choice of how what's chosen looks: on this page only, or the box of the task it's
/// before.
Future<void> _pickHere(BuildContext context, CanvasEditor editor, {bool colours = false}) async {
  final (chosen, all, tasks) = (editor.faced, _chosenIn(editor), editor.boxedTasks);
  final (plans, book, day) = (editor.shelf.plans, editor.shelf.current.id, editor.day!);
  var reach = tasks.isEmpty ? _Reach.page : _Reach.task;
  final now = await _pickFaces(
    context,
    editor,
    all,
    main: plans.looks[book]!.main,
    reach: reach,
    onReach: tasks.isEmpty ? null : (to) => reach = to,
    start: chosen.contains(emptyBox)
        ? (editor.onTicked ? tickedBox : emptyBox)
        : all.keys.where(chosen.contains).firstOrNull,
    colours: colours,
  );
  if (!context.mounted) return;
  if (reach == _Reach.task) {
    if (now.isEmpty) return;
    final changes = await _boxesFor(context, plans, tasks, now, editor.faceOf);
    if (changes != null) await editor.changeHere(changes);
    return;
  }
  final changes = <String, Json?>{
    for (final MapEntry(key: faced, value: its) in all.entries)
      if (now[faced] ?? its.face case final face when !face.isLike(editor.faceOf(faced)))
        if (Plans.faceChange(book, faced, face, day) case (final name, final data)) name: data,
    // They go along with the page.
    for (final one in tasks)
      if (one.boxes.isNotEmpty) 'entry ${one.id}': one.but(boxes: const {}).toJson(),
  };
  if (changes.isNotEmpty) await editor.changeHere(changes);
}

/// What makes the boxes of [tasks] look like [faces], where the rest of their page has [usual];
/// null when it's left as it is. Of what comes back it's asked for which days.
Future<Map<String, Json?>?> _boxesFor(
  BuildContext context,
  Plans plans,
  List<PlanEntry> tasks,
  Map<Faced, Face> faces,
  Face Function(Faced faced) usual,
) async {
  bool? only;
  if (tasks.any((one) => plans.routines.containsKey(one.routine))) {
    only = await _askWhichDays(context);
    if (only == null) return null;
  }
  final changes = <String, Json?>{};
  for (final one in tasks) {
    final now = one.but(boxes: _ownBoxes({...one.boxes, ...faces}, usual));
    final routine = plans.routines[one.routine];
    changes.addAll(
      _Planned(
        now,
        weekdays: routine?.weekdays,
        routine: routine,
        only: only ?? false,
      ).changes(plans, one),
    );
  }
  return changes;
}

/// Those of [boxes] that are another than [usual]: the others go along with their planner.
Map<Faced, Face> _ownBoxes(Map<Faced, Face> boxes, Face Function(Faced faced) usual) => {
  for (final MapEntry(:key, :value) in boxes.entries)
    if (!value.isLike(usual(key))) key: value,
};

/// What's at hand while moods, habits or boxes are chosen on the page.
class _FaceTray extends StatelessWidget {
  const _FaceTray(this.editor);

  final CanvasEditor editor;

  bool get _boxes => editor.faced.contains(emptyBox);

  Color get _main => editor.shelf.plans.looks[editor.shelf.current.id]!.main;

  @override
  Widget build(BuildContext context) {
    final all = _chosenIn(editor);
    final chosen = [...all.keys.where(editor.faced.contains)];
    // Its habit was taken away meanwhile.
    if (chosen.isEmpty) return const SizedBox();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 5,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            _boxes
                ? (editor.boxedTasks.length == 1 ? editor.boxedTasks.single.said : tr('Tick boxes'))
                : chosen.map((one) => all[one]!.name).join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
        SizedBox(
          height: 48,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              spacing: 10,
              children: [
                if (_boxes)
                  _BoxPicture(
                    editor.smalls,
                    {for (final MapEntry(:key, :value) in all.entries) key: value.face},
                    main: _main,
                    done: editor.onTicked,
                  )
                else
                  _FacePicture(
                    editor,
                    chosen.first,
                    all[chosen.first]!.face,
                    felt: true,
                    main: _main,
                  ),
                _Pill(
                  icon: Icons.emoji_emotions_outlined,
                  label: tr('Change the icon'),
                  field: true,
                  onTap: () => unawaited(_pickHere(context, editor)),
                ),
                _Pill(
                  icon: Icons.palette_outlined,
                  label: tr('Colours'),
                  field: true,
                  onTap: () => unawaited(_pickHere(context, editor, colours: true)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

_Subjects _habitsAs(List<Habit> habits, Face Function(Faced faced) face) => {
  for (final one in habits) one.id: (name: one.name, face: face(one.id), usual: one.usual),
};

/// Those that are likely; any other one can be typed.
List<(String, List<String>)> get _emoji => [
  (tr('Faces'), _faces),
  (tr('Hearts'), _hearts),
  (tr('Animals'), _animals),
  (tr('Weather and plants'), _weather),
  (tr('Food'), _foods),
];

final _faces =
    '😭 😢 😥 😞 😔 😟 🙁 ☹️ 😣 😖 😫 😩 🥺 😤 😠 😡 🤬 😨 😰 😱 🤯 😳 😵 🥴 🤒 🤕 🤢 🤧 😴 😪 🥱 '
            '😐 😑 😶 🫥 🫤 😕 🤔 🙄 😬 😏 🙂 😊 ☺️ 😌 😉 😀 😃 😄 😁 😆 😅 🤣 😂 😋 😜 🤪 😎 🤩 '
            '🥳 😇 🥰 😍 😘 🤗 🤭 🫠 🥹 🤠 🤓 😷 👻 💀 🤖 👽 💩'
        .split(' ');
final _hearts = '❤️ 🧡 💛 💚 💙 💜 🩷 🩵 🤍 🩶 🖤 🤎 💔 ❤️‍🩹 💖 💗 💓 💕 💝 ⭐ 🌟 ✨ 💫 🔥 💯 👍 👎 👌 🙏 💪 👏 🎉 🎈'
    .split(' ');
final _animals =
    '🐌 🐱 😿 🙀 😾 😺 😸 😻 🐶 🐻 🐼 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🙈 🙉 🙊 🐔 🐧 🐥 🦆 🦉 🐺 🐴 🦄 🐝 🐛 🦋 🐞 🐢 '
            '🐙 🐠 🐬 🐳 🦭 🐘 🦒 🐇 🐿️ 🦔'
        .split(' ');
final _weather = '⛈️ 🌧️ 🌦️ ☁️ ⛅ 🌤️ ☀️ 🌈 ❄️ 🌪️ 💨 🌙 🌑 🌒 🌓 🌔 🌕 🌱 🌿 🍀 🍃 🍂 🍁 🥀 🌵 🌷 🌸 🌼 🌻 🌺 🌹 🌳 🌴'
    .split(' ');
final _foods =
    '☕ 🍵 🧋 🍰 🎂 🍩 🍪 🍫 🍬 🍭 🍦 🍓 🍎 🍌 🍉 🍇 🍒 🍑 🍋 🥑 🌶️ 🍕 🍔 🍟 🍜 🍣 🍙 🍳 🥐 🍞'
        .split(' ');

/// For boxes: before something is done, and after.
final _empties = '⬜ 🔲 ⚪ ⭕ 🤍 🌱 🥚 🌑 ☁️ 🐚 🌰 🎁 📍 🔔 ⏳'.split(' ');
final _ticks =
    '✅ ✔️ ☑️ 💯 🌸 🌼 🌻 🍀 ⭐ 🌟 ✨ ❤️ 💖 🔥 🎉 👍 👏 💪 🏆 🥇 🐌 🐾 🐣 🦋 🌈 🌕 🍓 🍪 🧁 🎀 💎 👑'
        .split(' ');
final _activities =
    '💧 🥤 📖 🏃 🚶 🧘 🏋️ 🚴 🏊 ⚽ 🤸 💤 🛌 ⏰ 🌅 💊 🩺 🦷 🪥 🧴 🚿 🧼 🥗 🍽️ 🧹 🧺 🪴 🐕 ✍️ 📓 📚 🎨 🧶 🎸 🎹 🎧 📷 💻 📵 💰 🛒 🧠 '
            '🎯 ✅ 🙏 🕌 ⛪ 🛕 📿 📞 👨‍👩‍👧 🚭 🎮 🚗 ✈️'
        .split(' ');
