part of 'canvas_page.dart';

/// What there is to choose the looks of: all moods, or some habits.
typedef _Subjects = Map<Faced, ({String name, Face face, Face usual})>;

_Subjects _moodsAs(Face Function(Faced faced) face) => {
  for (final mood in DayMood.values)
    mood.name: (name: moodName(mood), face: face(mood.name), usual: Face.usual(mood)),
};

/// Opens the choice of how [all] of them look, and gives those that are other ones after it, however
/// it was closed. They're put to use in one go: that can be on hundreds of pages.
Future<Map<Faced, Face>> _pickFaces(
  BuildContext context,
  CanvasEditor editor,
  _Subjects all, {
  required Color main,
  required bool everywhere,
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
        everywhere: everywhere,
        start: start ?? all.keys.first,
        colours: colours,
      ),
    ),
  );
  final other = {
    for (final MapEntry(:key, :value) in now.entries)
      if (!value.isLike(all[key]!.face)) key: value,
  };
  if (!everywhere || !asks || other.isEmpty || !context.mounted) return other;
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
    required this.everywhere,
    required this.start,
    required this.colours,
  });

  final CanvasEditor editor;
  final _Subjects all;

  /// Changed as they're picked.
  final Map<Faced, Face> faces;

  /// The colour of the planner.
  final Color main;

  /// On every page, or on one only.
  final bool everywhere;
  final Faced start;
  final bool colours;

  @override
  State<_FaceSheet> createState() => _FaceSheetState();
}

class _FaceSheetState extends State<_FaceSheet> {
  late Faced _one = widget.start;
  late _FacePart _part = widget.colours ? _FacePart.colours : _partOf(_face);
  final _typed = TextEditingController();
  String? _emojis;

  /// Not moods but habits: each has its two states, whatever the others are.
  late final bool _habits = moodCalled(widget.start) == null;

  Face get _face => widget.faces[_one]!;

  static _FacePart _partOf(Face face) => face.sign != null
      ? _FacePart.emoji
      : face.line != null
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
              child: _FacePicture(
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

  late final List<(String, List<String>)> _signs = _habits
      ? [(tr('Activities'), _activities), ..._emoji]
      : [..._emoji, (tr('Activities'), _activities)];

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
                  _habits ? widget.all[_one]!.name : '${tr('Mood')}: ${widget.all[_one]!.name}',
                  style: _heading(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (widget.everywhere && !_isUsual)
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
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            widget.everywhere
                ? tr('On every page of this planner, also those to come.')
                : tr('Only on this page. With “All alike” it’s on every page.'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        _subjects,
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
            _FacePart.shapes => _allShapes,
            _FacePart.stickers => _allStickers(
              widget.editor,
              title: '',
              on: _face.picture,
              onSticker: (id) => _show(id, _ratioOf(widget.editor, id)),
            ),
            _FacePart.colours => _allColours,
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
        (felt: felt, main: main, face: face, wide: moodCalled(faced) == null ? 36 : 31),
        pictures: editor.small,
        age: drawnAgain,
        news: editor.smalls,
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
  final ({bool? felt, Color main, Face face, double wide}) look;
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
      old.look.felt != look.felt ||
      old.look.main != look.main ||
      !old.look.face.isLike(look.face);
}

/// What's at hand while moods or habits are chosen on the page.
class _FaceTray extends StatelessWidget {
  const _FaceTray(this.editor);

  final CanvasEditor editor;

  bool get _habits => moodCalled(editor.faced.first) == null;

  _Subjects get _all => _habits
      ? _habitsAs(
          editor.shelf.plans.habitsWith(editor.shelf.current.id, editor.day!),
          editor.faceOf,
        )
      : _moodsAs(editor.faceOf);

  Future<void> _open(BuildContext context, {bool colours = false}) async {
    final (chosen, all) = (editor.faced, _all);
    final now = await _pickFaces(
      context,
      editor,
      all,
      main: _main,
      everywhere: false,
      start: all.keys.where(chosen.contains).firstOrNull,
      colours: colours,
    );
    if (now.isNotEmpty) await editor.showFaces(now);
  }

  Color get _main => editor.shelf.plans.looks[editor.shelf.current.id]!.main;

  @override
  Widget build(BuildContext context) {
    final all = _all;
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
            chosen.map((one) => all[one]!.name).join(', '),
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
                  onTap: () => unawaited(_open(context)),
                ),
                _Pill(
                  icon: Icons.palette_outlined,
                  label: tr('Colours'),
                  field: true,
                  onTap: () => unawaited(_open(context, colours: true)),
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
final _activities =
    '💧 🥤 📖 🏃 🚶 🧘 🏋️ 🚴 🏊 ⚽ 🤸 💤 🛌 ⏰ 🌅 💊 🩺 🦷 🪥 🧴 🚿 🧼 🥗 🍽️ 🧹 🧺 🪴 🐕 ✍️ 📓 📚 🎨 🧶 🎸 🎹 🎧 📷 💻 📵 💰 🛒 🧠 '
            '🎯 ✅ 🙏 🕌 ⛪ 🛕 📿 📞 👨‍👩‍👧 🚭 🎮 🚗 ✈️'
        .split(' ');
