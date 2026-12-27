part of 'canvas_page.dart';

/// So many are at hand in the row; the rest is one tap away.
const _atHand = 10;

/// The first of [all], those picked before in front.
List<T> _front<T>(List<T> all, List<T> recent) => [
  ...recent.where(all.contains),
  ...all.where((one) => !recent.contains(one)),
].take(_atHand).toList();

void _picked<T>(List<T> recent, T one) {
  recent
    ..remove(one)
    ..insert(0, one);
  if (recent.length > 6) recent.removeLast();
}

/// The end of a row: to all there is.
class _More extends StatelessWidget {
  const _More({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Pick(
    label: say('Lainnya', 'More'),
    onTap: onTap,
    child: Icon(Icons.grid_view_rounded, size: 30, color: Theme.of(context).colorScheme.primary),
  );
}

String _formLabel(FrameForm form) => switch (form) {
  FrameForm.box => say('Kotak', 'Box'),
  FrameForm.circle => say('Bulat', 'Circle'),
  FrameForm.heart => say('Hati', 'Heart'),
  FrameForm.star => say('Bintang', 'Star'),
  FrameForm.cloud => say('Awan', 'Cloud'),
  FrameForm.banner => say('Pita', 'Banner'),
  FrameForm.tag => say('Label', 'Tag'),
  FrameForm.bubble => say('Balon', 'Bubble'),
  FrameForm.arrow => say('Panah', 'Arrow'),
  FrameForm.flower => say('Bunga', 'Flower'),
  FrameForm.ticket => say('Tiket', 'Ticket'),
  FrameForm.stamp => say('Prangko', 'Stamp'),
  FrameForm.burst => say('Ledakan', 'Burst'),
  FrameForm.moon => say('Bulan', 'Moon'),
  FrameForm.drop => say('Tetes', 'Drop'),
  FrameForm.leaf => say('Daun', 'Leaf'),
  FrameForm.triangle => say('Segitiga', 'Triangle'),
  FrameForm.diamond => say('Wajik', 'Diamond'),
  FrameForm.hexagon => say('Segi enam', 'Hexagon'),
};

class _FormPick extends StatelessWidget {
  const _FormPick(this.form, {required this.color, required this.onTap, this.blend});

  final FrameForm form;
  final Color color;
  final Blend? blend;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = form.size;
    return _Pick(
      label: _formLabel(form),
      onTap: onTap,
      child: CustomPaint(
        size: size * (40 / size.longestSide),
        painter: _FormPainter(form, color, blend),
      ),
    );
  }
}

class _StickerPick extends StatelessWidget {
  const _StickerPick(this.editor, this.id, {required this.onTap, this.onLongPress});

  final CanvasEditor editor;
  final String id;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: say('Stiker', 'Sticker'),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: ListenableBuilder(
          listenable: editor,
          builder: (_, _) =>
              RawImage(image: editor.picture(id), filterQuality: FilterQuality.medium),
        ),
      ),
    ),
  );
}

double _ratioOf(CanvasEditor editor, String sticker) =>
    editor.shelf.stickers.where((one) => one.id == sticker).firstOrNull?.ratio ?? 1;

/// Everything of one kind, group by group.
class _AllSheet extends StatelessWidget {
  const _AllSheet({required this.title, required this.groups, this.height = 84});

  final String title;
  final List<(String, List<Widget>)> groups;
  final double height;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        sliver: SliverToBoxAdapter(child: Text(title, style: _heading(context))),
      ),
      for (final (label, all) in groups)
        if (all.isNotEmpty) ...[
          if (label.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
              sliver: SliverToBoxAdapter(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 74,
                mainAxisExtent: height,
              ),
              itemCount: all.length,
              itemBuilder: (_, index) => Center(child: all[index]),
            ),
          ),
        ],
      const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
    ],
  );
}

Widget _allRolls(CanvasEditor editor, {required ValueChanged<String> onRoll}) => Builder(
  builder: (context) {
    Widget pick(String id, String name) => _RollPick(
      editor,
      id,
      name: name,
      left: editor.left(id),
      on: id == editor.roll,
      onTap: () {
        Navigator.pop(context);
        onRoll(id);
      },
    );
    return _AllSheet(
      title: say('Semua washi', 'All washi'),
      groups: [
        (
          say('Buatanmu', 'Your own'),
          [for (final own in editor.shelf.washi) pick(own.id, say('Buatanmu', 'Your own'))],
        ),
        for (final (label, rolls) in rollsByPack)
          (label, [for (final roll in rolls) pick(roll.id, roll.name)]),
      ],
    );
  },
);

Widget _allStickers(CanvasEditor editor, {required ValueChanged<String> onSticker}) => Builder(
  builder: (context) {
    Widget pick(String id) =>
        SizedBox.square(dimension: 68, child: _StickerPick(editor, id, onTap: () => onSticker(id)));
    return _AllSheet(
      title: say('Semua stiker', 'All stickers'),
      height: 72,
      groups: [
        (
          say('Dari fotomu', 'From your photos'),
          [for (final cut in editor.shelf.stickers.reversed) pick(cut.id)],
        ),
        (say('Dari snailog', 'From snailog'), [for (final id in allStickers) pick(id)]),
      ],
    );
  },
);

/// All fonts, each showing the words they'd be used for.
class _FontSheet extends StatefulWidget {
  const _FontSheet(this.editor, {required this.sample});

  final CanvasEditor editor;
  final String sample;

  @override
  State<_FontSheet> createState() => _FontSheetState();
}

class _FontSheetState extends State<_FontSheet> {
  String? _fetching;
  bool _failed = false;

  Future<void> _use(String font) async {
    setState(() {
      _fetching = font;
      _failed = false;
    });
    final here = await widget.editor.useFont(font);
    if (!mounted) return;
    if (here) return Navigator.pop(context);
    setState(() {
      _fetching = null;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: 32),
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        child: Text(say('Pilih font', 'Pick a font'), style: _heading(context)),
      ),
      if (_failed)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(
            say(
              'Font belum bisa diambil. Pertama kali perlu internet.',
              "The font couldn't be fetched. The first time it needs the internet.",
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 15),
          ),
        ),
      for (final (label, fonts) in fontGroups) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
          child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ),
        for (final font in fonts)
          _FontRow(font, sample: widget.sample, busy: _fetching == font, onTap: () => _use(font)),
      ],
    ],
  );
}

class _FontRow extends StatefulWidget {
  const _FontRow(this.font, {required this.sample, required this.busy, required this.onTap});

  final String font;
  final String sample;
  final bool busy;
  final VoidCallback onTap;

  @override
  State<_FontRow> createState() => _FontRowState();
}

class _FontRowState extends State<_FontRow> {
  late bool _here = fontIsHere(widget.font);
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (!_here) unawaited(_fetch());
  }

  Future<void> _fetch() async {
    final here = await fetchFont(widget.font);
    if (!mounted) return;
    setState(() {
      _here = here;
      _failed = !here;
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: fontLabel(widget.font),
    excludeSemantics: true,
    onTap: widget.onTap,
    child: InkWell(
      onTap: widget.onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 40,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _failed
                    ? const Icon(Icons.cloud_off_rounded, size: 22)
                    : _here
                    ? Text(
                        widget.sample,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: fontStyle(widget.font).copyWith(fontSize: 24, height: 1.3),
                      )
                    : const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
              ),
            ),
            Text(
              widget.busy ? say('Mengambil…', 'Fetching…') : fontLabel(widget.font),
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What only comes with PRO, and what there is without.
class _ProSheet extends StatelessWidget {
  const _ProSheet({required this.title, required this.text, required this.onPro});

  final String title;
  final String text;
  final VoidCallback onPro;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Caveat',
            package: 'snailog_core',
            fontSize: 32,
            height: 1.1,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.4)),
        const SizedBox(height: 4),
        FilledButton(onPressed: onPro, child: Text(say('Lihat snailog PRO', 'See snailog PRO'))),
      ],
    ),
  );
}

/// Making washi out of stickers.
class _WashiMaker extends StatefulWidget {
  const _WashiMaker(this.editor, {this.old});

  final CanvasEditor editor;
  final OwnWashi? old;

  @override
  State<_WashiMaker> createState() => _WashiMakerState();
}

class _WashiMakerState extends State<_WashiMaker> {
  static const _most = 8;

  late final String _id = widget.old?.id ?? 'own_${freshId()}';
  late Color _color = widget.old?.color ?? const Color(0xFFFFE5A6);
  late final List<String> _pictures = [...?widget.old?.pictures];
  late double _size = widget.old?.size ?? 0.8;
  late double _gap = widget.old?.gap ?? 0.15;
  late Lay _lay = widget.old?.lay ?? Lay.straight;

  OwnWashi get _made =>
      OwnWashi(id: _id, color: _color, pictures: _pictures, size: _size, gap: _gap, lay: _lay);

  void _toggle(String id) => setState(() {
    if (!_pictures.remove(id) && _pictures.length < _most) _pictures.add(id);
  });

  Future<void> _keep() async {
    await widget.editor.shelf.keepWashi(_made);
    drawnAgain++;
    if (mounted) Navigator.pop(context, _id);
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final all = [for (final cut in editor.shelf.stickers.reversed) cut.id, ...allStickers];
    return Scaffold(
      appBar: AppBar(title: Text(say('Washi buatanmu', 'Your own washi'))),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              height: 132,
              color: _table(context),
              child: ListenableBuilder(
                listenable: editor,
                builder: (_, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _MadePainter(_made, editor.picture, drawnAgain),
                ),
              ),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _title(say('Warna pita', 'Colour of the tape')),
                        _ColorRow(
                          chosen: _color,
                          onColor: (color) => setState(() => _color = color),
                        ),
                        _title(say('Susunan', 'Arrangement')),
                        _row([
                          for (final (lay, label) in [
                            (Lay.straight, say('Lurus', 'Straight')),
                            (Lay.zigzag, say('Naik turun', 'Up and down')),
                            (Lay.tilted, say('Miring', 'Tilted')),
                          ])
                            _Pill(
                              label: label,
                              on: _lay == lay,
                              field: true,
                              onTap: () => setState(() => _lay = lay),
                            ),
                        ]),
                        for (final (label, value, min, max, set) in [
                          (say('Ukuran', 'Size'), _size, 0.4, 1.0, (double value) => _size = value),
                          (say('Jarak', 'Space'), _gap, 0.0, 1.2, (double value) => _gap = value),
                        ])
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 64,
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Slider(
                                    value: value,
                                    min: min,
                                    max: max,
                                    onChanged: (value) => setState(() => set(value)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        _title(
                          say(
                            'Pilih stiker, boleh digabung (${_pictures.length}/$_most)',
                            'Pick stickers, mix them if you like (${_pictures.length}/$_most)',
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 70,
                      ),
                      itemCount: all.length,
                      itemBuilder: (context, index) {
                        final on = _pictures.contains(all[index]);
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: on
                                ? Border.all(
                                    color: Theme.of(context).colorScheme.primary,
                                    width: 2.5,
                                  )
                                : null,
                          ),
                          child: _StickerPick(editor, all[index], onTap: () => _toggle(all[index])),
                        );
                      },
                    ),
                  ),
                  const SliverPadding(padding: EdgeInsets.only(bottom: 16)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                onPressed: _pictures.isEmpty ? null : _keep,
                child: Text(say('Simpan washi', 'Keep this washi')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The washi being made: a strip as it will lie on the page.
class _MadePainter extends CustomPainter {
  const _MadePainter(this.made, this.pictures, this.age);

  final OwnWashi made;
  final Pictures pictures;
  final int age;

  @override
  void paint(Canvas canvas, Size size) {
    // It isn't on the shelf yet, or looks different there.
    final before = ownWashi[made.id];
    ownWashi[made.id] = made;
    const scale = 4.2;
    canvas.scale(scale);
    final (w, h) = (size.width / scale, size.height / scale);
    paintTape(
      canvas,
      Tape(
        id: 'made',
        roll: made.id,
        width: 15,
        seed: 7,
        line: [Offset(4, h / 2 + 1), Offset(w - 4, h / 2 - 1)],
      ),
      pictures,
    );
    before == null ? ownWashi.remove(made.id) : ownWashi[made.id] = before;
  }

  @override
  bool shouldRepaint(_MadePainter old) => true;
}

enum _WordPart { letters, room, edge, shadow, back }

/// All about how words look, part by part.
class _WordSettings extends StatefulWidget {
  const _WordSettings(this.editor);

  final CanvasEditor editor;

  @override
  State<_WordSettings> createState() => _WordSettingsState();
}

class _WordSettingsState extends State<_WordSettings> {
  _WordPart _part = _WordPart.letters;

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final style = _wordsOf(editor)?.style ?? editor.wordStyle;
    void change(WordStyle Function(WordStyle style) to) => editor.styleWords(to);

    Widget toggle(IconData icon, String label, {required bool on, required VoidCallback onTap}) =>
        _Pill(icon: icon, spoken: label, on: on, field: true, onTap: onTap);
    Widget choice(String label, {required bool on, required VoidCallback onTap}) =>
        _Pill(label: label, on: on, field: true, onTap: onTap);

    final rows = switch (_part) {
      _WordPart.letters => [
        _row([
          toggle(
            Icons.text_decrease_rounded,
            say('Lebih kecil', 'Smaller'),
            on: false,
            onTap: () => change((one) => one.copyWith(size: math.max(3, one.size / 1.15))),
          ),
          toggle(
            Icons.text_increase_rounded,
            say('Lebih besar', 'Larger'),
            on: false,
            onTap: () => change((one) => one.copyWith(size: math.min(40, one.size * 1.15))),
          ),
          toggle(
            Icons.format_bold_rounded,
            say('Tebal', 'Bold'),
            on: style.bold,
            onTap: () => unawaited(editor.useBold(!style.bold)),
          ),
          toggle(
            Icons.format_italic_rounded,
            say('Miring', 'Italic'),
            on: style.italic,
            onTap: () => change((one) => one.copyWith(italic: !style.italic)),
          ),
          toggle(
            Icons.format_underline_rounded,
            say('Garis bawah', 'Underline'),
            on: style.underline,
            onTap: () => change((one) => one.copyWith(underline: !style.underline)),
          ),
          toggle(
            Icons.format_strikethrough_rounded,
            say('Coret', 'Strike through'),
            on: style.strike,
            onTap: () => change((one) => one.copyWith(strike: !style.strike)),
          ),
        ]),
        _ColorRow(
          chosen: style.color,
          onColor: (color) => change((one) => one.copyWith(color: color)),
        ),
      ],
      _WordPart.room => [
        _row([
          for (final (align, icon, label) in [
            (TextAlign.left, Icons.format_align_left_rounded, say('Rata kiri', 'Left')),
            (TextAlign.center, Icons.format_align_center_rounded, say('Rata tengah', 'Centre')),
            (TextAlign.right, Icons.format_align_right_rounded, say('Rata kanan', 'Right')),
          ])
            toggle(
              icon,
              label,
              on: style.align == align,
              onTap: () => change((one) => one.copyWith(align: align)),
            ),
          for (final (much, label) in [(1.0, say('Jelas', 'Solid')), (0.7, '70%'), (0.4, '40%')])
            choice(
              label,
              on: style.opacity == much,
              onTap: () => change((one) => one.copyWith(opacity: much)),
            ),
        ]),
        _row([
          for (final (spacing, label) in [
            (-0.04, say('Huruf rapat', 'Letters close')),
            (0.0, say('Biasa', 'Normal')),
            (0.12, say('Renggang', 'Wide')),
          ])
            choice(
              label,
              on: style.spacing == spacing,
              onTap: () => change((one) => one.copyWith(spacing: spacing)),
            ),
          for (final (rows, label) in [
            (0.95, say('Baris rapat', 'Rows close')),
            (1.2, say('Biasa', 'Normal')),
            (1.6, say('Renggang', 'Wide')),
          ])
            choice(
              label,
              on: style.rows == rows,
              onTap: () => change((one) => one.copyWith(rows: rows)),
            ),
        ]),
      ],
      _WordPart.edge => [
        _row([
          for (final (edge, label) in [
            (0.0, say('Tanpa', 'None')),
            (0.035, say('Tipis', 'Thin')),
            (0.07, say('Sedang', 'Medium')),
            (0.13, say('Tebal', 'Thick')),
          ])
            choice(
              label,
              on: style.edge == edge,
              onTap: () => change((one) => one.copyWith(edge: edge)),
            ),
        ]),
        _ColorRow(
          chosen: style.edgeColor,
          // A colour is asked for: then there's an edge too.
          onColor: (color) => change(
            (one) => one.copyWith(edgeColor: color, edge: one.edge == 0 ? 0.07 : one.edge),
          ),
        ),
      ],
      _WordPart.shadow => [
        _row([
          for (final (shade, label) in [
            (Shade.none, say('Tanpa', 'None')),
            (Shade.soft, say('Lembut', 'Soft')),
            (Shade.hard, say('Tegas', 'Hard')),
            (Shade.glow, say('Menyala', 'Glow')),
          ])
            choice(
              label,
              on: style.shadow == shade,
              onTap: () => change((one) => one.copyWith(shadow: shade)),
            ),
        ]),
        _ColorRow(
          chosen: style.shadowColor,
          onColor: (color) => change(
            (one) => one.copyWith(
              shadowColor: color,
              shadow: one.shadow == Shade.none ? Shade.soft : one.shadow,
            ),
          ),
        ),
      ],
      _WordPart.back => [
        _row([
          for (final (back, label) in [
            (Backing.none, say('Tanpa', 'None')),
            (Backing.label, say('Label', 'Label')),
            (Backing.marker, say('Stabilo', 'Marker')),
          ])
            choice(
              label,
              on: style.back == back,
              onTap: () => change((one) => one.copyWith(back: back)),
            ),
        ]),
        _ColorRow(
          chosen: style.backColor,
          onColor: (color) => change(
            (one) => one.copyWith(
              backColor: color,
              back: one.back == Backing.none ? Backing.label : one.back,
            ),
          ),
        ),
      ],
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            children: [
              for (final (part, label) in [
                (_WordPart.letters, say('Huruf', 'Letters')),
                (_WordPart.edge, say('Garis tepi', 'Outline')),
                (_WordPart.shadow, say('Bayangan', 'Shadow')),
                (_WordPart.back, say('Latar', 'Behind')),
                (_WordPart.room, say('Jarak', 'Spacing')),
              ])
                Semantics(
                  button: true,
                  selected: part == _part,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setState(() => _part = part),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: part == _part
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                          decoration: part == _part ? TextDecoration.underline : null,
                          decorationThickness: 2,
                          decorationColor: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        ...rows,
      ],
    );
  }
}

/// Making paper from a photo: which part of it, and how strong.
class _PaperMaker extends StatefulWidget {
  const _PaperMaker(this.editor, {required this.onPhoto, this.photo, this.old});

  final CanvasEditor editor;
  final ui.Image? photo;
  final PhotoPaper? old;
  final Future<ui.Image?> Function() onPhoto;

  @override
  State<_PaperMaker> createState() => _PaperMakerState();
}

class _PaperMakerState extends State<_PaperMaker> {
  ui.Image? _image;
  Color _average = const Color(0xFFFFFFFF);
  late double _strength = widget.old?.strength ?? 0.35;
  double _zoom = 1;
  Offset _middle = const Offset(0.5, 0.5);
  bool _fresh = false;
  bool _moved = false;
  bool _busy = false;

  (double, Offset, Offset) _began = (1, Offset.zero, Offset.zero);

  Size get _page => widget.editor.book.page;
  Size get _size => Size(_image!.width.toDouble(), _image!.height.toDouble());

  @override
  void initState() {
    super.initState();
    if (widget.photo case final photo?) unawaited(_use(photo));
    if (widget.old case final old?) {
      _image = widget.editor.picture(old.id)?.clone();
      _average = old.average;
    }
  }

  Future<void> _use(ui.Image photo) async {
    final made = await paperOf(photo);
    photo.dispose();
    if (!mounted) return made.image.dispose();
    final before = _image;
    setState(() {
      _image = made.image;
      _average = made.average;
      _zoom = 1;
      _middle = const Offset(0.5, 0.5);
      _fresh = true;
      _busy = false;
    });
    before?.dispose();
  }

  Future<void> _another() async {
    final photo = await widget.onPhoto();
    if (photo == null) return;
    if (!mounted) return photo.dispose();
    setState(() => _busy = true);
    await _use(photo);
  }

  Rect get _part => paperPart(_size, _page, zoom: _zoom, middle: _middle);

  Future<void> _keep() async {
    setState(() => _busy = true);
    final editor = widget.editor;
    final id = widget.old?.id ?? 'paper_${freshId()}';
    List<int>? png;
    // One there was, only stronger or fainter, keeps its picture.
    if (_fresh || _moved) {
      final part = _part;
      final wide = math.min(1080, part.width).round();
      final high = (wide * _page.height / _page.width).round();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        _image!,
        part,
        Rect.fromLTWH(0, 0, wide.toDouble(), high.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(wide, high);
      picture.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      png = bytes?.buffer.asUint8List();
    }
    await editor.shelf.keepPaper(
      PhotoPaper(id: id, average: _average, strength: _strength),
      png: png,
    );
    png == null ? drawnAgain++ : editor.forgetPicture(id);
    if (mounted) Navigator.pop(context, id);
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return Scaffold(
      backgroundColor: _table(context),
      appBar: AppBar(title: Text(say('Kertas dari foto', 'Paper from a photo'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: _page.width / _page.height,
                    child: image == null
                        ? const ColoredBox(
                            color: PhotoPaper.under,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : LayoutBuilder(
                            builder: (context, box) => GestureDetector(
                              onScaleStart: (at) =>
                                  _began = (_zoom, _part.center, at.localFocalPoint),
                              onScaleUpdate: (at) => setState(() {
                                final (zoom, middle, from) = _began;
                                _moved = true;
                                _zoom = (zoom * at.scale).clamp(1.0, 4.0);
                                final dots = _part.width / box.maxWidth;
                                final to = middle - (at.localFocalPoint - from) * dots;
                                _middle = Offset(to.dx / _size.width, to.dy / _size.height);
                              }),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _PhotoPaperPainter(image, _part, _strength),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      say(
                        'Geser atau cubit untuk memilih bagiannya.',
                        'Drag or pinch to choose the part.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    Row(
                      children: [
                        Text(
                          say('Samar', 'Faint'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        Expanded(
                          child: Slider(
                            value: _strength,
                            min: 0.1,
                            onChanged: (value) => setState(() => _strength = value),
                          ),
                        ),
                        Text(
                          say('Asli', 'Real'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    Row(
                      spacing: 12,
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busy ? null : _another,
                            child: Text(say('Ganti foto', 'Other photo')),
                          ),
                        ),
                        Expanded(
                          child: FilledButton(
                            onPressed: _busy || image == null ? null : _keep,
                            child: Text(say('Simpan', 'Keep')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoPaperPainter extends CustomPainter {
  const _PhotoPaperPainter(this.image, this.part, this.strength);

  final ui.Image image;
  final Rect part;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6));
    canvas
      ..drawRRect(
        sheet.shift(const Offset(0, 4)),
        Paint()
          ..color = const Color(0x55462A0A)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      )
      ..clipRRect(sheet)
      ..drawPaint(Paint()..color = PhotoPaper.under)
      ..drawImageRect(
        image,
        part,
        Offset.zero & size,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = const Color(0xFF000000).withValues(alpha: strength),
      );
  }

  @override
  bool shouldRepaint(_PhotoPaperPainter old) =>
      old.image != image || old.part != part || old.strength != strength;
}
