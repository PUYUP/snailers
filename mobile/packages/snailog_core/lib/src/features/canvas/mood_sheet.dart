part of 'canvas_page.dart';

/// Opens the choice of how the moods look, and gives those that are other ones after it, however
/// it was closed. They're put to use in one go: that can be on hundreds of pages.
Future<Map<DayMood, MoodFace>> _pickMoods(
  BuildContext context,
  CanvasEditor editor, {
  required Map<DayMood, MoodFace> faces,
  required Color main,
  required bool everywhere,
  DayMood start = DayMood.awful,
  bool colours = false,
}) async {
  final now = {...faces};
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.86,
      child: _MoodSheet(
        editor,
        now,
        main: main,
        everywhere: everywhere,
        start: start,
        colours: colours,
      ),
    ),
  );
  return {
    for (final MapEntry(:key, :value) in now.entries)
      if (!value.isLike(faces[key]!)) key: value,
  };
}

enum _MoodPart { emoji, shapes, stickers, colours }

class _MoodSheet extends StatefulWidget {
  const _MoodSheet(
    this.editor,
    this.faces, {
    required this.main,
    required this.everywhere,
    required this.start,
    required this.colours,
  });

  final CanvasEditor editor;

  /// Changed as they're picked.
  final Map<DayMood, MoodFace> faces;

  /// The colour of the planner.
  final Color main;

  /// On every page, or on one only.
  final bool everywhere;
  final DayMood start;
  final bool colours;

  @override
  State<_MoodSheet> createState() => _MoodSheetState();
}

class _MoodSheetState extends State<_MoodSheet> {
  late DayMood _mood = widget.start;
  late _MoodPart _part = widget.colours ? _MoodPart.colours : _partOf(_face);
  final _typed = TextEditingController();
  String? _emojis;

  MoodFace get _face => widget.faces[_mood]!;

  static _MoodPart _partOf(MoodFace face) => face.sign != null
      ? _MoodPart.emoji
      : face.line != null
      ? _MoodPart.shapes
      : _MoodPart.stickers;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _set(MoodFace face) => setState(() => widget.faces[_mood] = face);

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
    if (sign.length <= 40) _show(MoodFace.emoji(sign));
  }

  Widget _level(DayMood mood) {
    final colors = Theme.of(context).colorScheme;
    final on = mood == _mood;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        label: moodName(mood),
        excludeSemantics: true,
        onTap: () => setState(() => _mood = mood),
        child: Material(
          color: on ? colors.surfaceContainerHighest : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: on ? BorderSide(color: colors.primary, width: 2.4) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _mood = mood),
            child: SizedBox(
              height: 60,
              child: Center(
                child: _MoodPicture(
                  widget.editor,
                  mood,
                  widget.faces[mood]!,
                  felt: true,
                  main: widget.main,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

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

  Widget get _allEmoji => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
        child: TextField(
          key: const Key('mood-emoji'),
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
          kinds: _moodEmoji,
          groups: _moodEmoji,
          pick: (sign) => _pick(
            label: sign,
            on: _face.sign == sign,
            onTap: () => _show(MoodFace.emoji(sign)),
            child: RawImage(
              image: widget.editor.small(MoodFace.emoji(sign)),
              width: 36,
              height: 36,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ),
    ],
  );

  /// Signs of the page itself aren't moods. The faces come first.
  static final _shapes = [
    for (final mood in DayMood.values) mood.name,
    for (final name in planIcons.keys)
      if (!const {'bell', 'check', 'cross'}.contains(name) &&
          !DayMood.values.asNameMap().containsKey(name))
        name,
  ];

  Widget get _allShapes => _AllSheet<String>(
    title: '',
    width: 72,
    height: 70,
    groups: [('', _shapes)],
    pick: (name) => _pick(
      label: tr('Icon {number}', {'number': _shapes.indexOf(name) + 1}),
      on: _face.line == name,
      onTap: () => _show(MoodFace.drawnBy(name)),
      child: _MoodPicture(
        widget.editor,
        _mood,
        MoodFace(MoodFace.drawnBy(name), chosen: _face.chosen),
        felt: null,
        main: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );

  Widget get _allColours {
    Widget caption(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
    );
    Widget how({required bool? felt}) =>
        _MoodPicture(widget.editor, _mood, _face, felt: felt, main: widget.main, side: 54);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        caption(tr('When it’s the one you chose')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(alignment: Alignment.centerLeft, child: how(felt: true)),
        ),
        _ColorRow(
          key: const Key('mood-chosen'),
          chosen: _face.chosen,
          colors: [for (final mood in DayMood.values) MoodFace.usual(mood).chosen, ..._colors],
          onColor: (color) => _set(_face.but(chosen: color)),
        ),
        caption(tr('As long as none is chosen')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            spacing: 14,
            children: [
              how(felt: null),
              if (_face.line == null)
                Expanded(child: Text(tr('Emoji and stickers keep their own colours.')))
              else
                _Pill(
                  label: tr('As the planner'),
                  field: true,
                  on: _face.color == null,
                  onTap: () => _set(_face.but(color: () => null)),
                ),
            ],
          ),
        ),
        if (_face.line != null)
          _ColorRow(
            key: const Key('mood-color'),
            chosen: _face.color,
            onColor: (color) => _set(_face.but(color: () => color)),
          ),
        caption(tr('When it’s another one')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Align(alignment: Alignment.centerLeft, child: how(felt: false)),
        ),
      ],
    );
  }

  bool get _isUsual =>
      widget.faces.entries.every((one) => one.value.isLike(MoodFace.usual(one.key)));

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
                  '${tr('Mood')}: ${moodName(_mood)}',
                  style: _heading(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (widget.everywhere && !_isUsual)
                IconButton(
                  tooltip: tr('All five as they were to begin with'),
                  onPressed: () => setState(() {
                    for (final mood in DayMood.values) {
                      widget.faces[mood] = MoodFace.usual(mood);
                    }
                    if (_part != _MoodPart.colours) _part = _partOf(_face);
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
                ? tr('On every page of all your planners.')
                : tr('Only on this page. With “All alike” it’s on every page.'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [for (final mood in DayMood.values) _level(mood)]),
        ),
        const SizedBox(height: 10),
        _row([
          for (final (part, label) in [
            (_MoodPart.emoji, tr('Emoji')),
            (_MoodPart.shapes, tr('Shapes')),
            (_MoodPart.stickers, tr('Stickers')),
            (_MoodPart.colours, tr('Colours')),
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
            _MoodPart.emoji => _allEmoji,
            _MoodPart.shapes => _allShapes,
            _MoodPart.stickers => _allStickers(
              widget.editor,
              title: '',
              on: _face.picture,
              onSticker: (id) => _show(id, _ratioOf(widget.editor, id)),
            ),
            _MoodPart.colours => _allColours,
          },
        ),
      ],
    ),
  );
}

/// One of the moods, as it is on a page.
class _MoodPicture extends StatelessWidget {
  const _MoodPicture(
    this.editor,
    this.mood,
    this.face, {
    required this.felt,
    required this.main,
    this.side = 46,
  });

  final CanvasEditor editor;
  final DayMood mood;
  final MoodFace face;
  final bool? felt;
  final Color main;
  final double side;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(side),
    painter: _MoodPainter(
      PlanPage.moodThings(mood, face, felt: felt, main: main),
      (felt: felt, main: main, face: face),
      pictures: editor.small,
      age: drawnAgain,
      news: editor.smalls,
    ),
  );
}

class _MoodPainter extends CustomPainter {
  const _MoodPainter(
    this.things,
    this.look, {
    required this.pictures,
    required this.age,
    Listenable? news,
  }) : super(repaint: news);

  final List<Thing> things;
  final ({bool? felt, Color main, MoodFace face}) look;
  final Pictures pictures;
  final int age;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / 31);
    for (final one in things) {
      paintThing(canvas, one, pictures, once: true);
    }
  }

  @override
  bool shouldRepaint(_MoodPainter old) =>
      old.age != age ||
      old.look.felt != look.felt ||
      old.look.main != look.main ||
      !old.look.face.isLike(look.face);
}

/// What's at hand while a mood is chosen on the page.
class _MoodTray extends StatelessWidget {
  const _MoodTray(this.editor);

  final CanvasEditor editor;

  Future<void> _open(BuildContext context, {bool colours = false}) async {
    final chosen = editor.moods;
    final now = await _pickMoods(
      context,
      editor,
      faces: {for (final mood in DayMood.values) mood: editor.faceOf(mood)},
      main: _main,
      everywhere: false,
      start: DayMood.values.firstWhere(chosen.contains, orElse: () => DayMood.fine),
      colours: colours,
    );
    if (now.isNotEmpty) await editor.showMoods(now);
  }

  Color get _main => editor.shelf.plans.looks[editor.shelf.current.id]!.main;

  @override
  Widget build(BuildContext context) {
    final moods = [...DayMood.values.where(editor.moods.contains)];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 5,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            moods.map(moodName).join(', '),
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
                _MoodPicture(
                  editor,
                  moods.first,
                  editor.faceOf(moods.first),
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

/// Those that are likely for how a day was; any other one can be typed.
List<(String, List<String>)> get _moodEmoji => [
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
