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
  const _FormPick(this.form, {required this.color, required this.onTap});

  final FrameForm form;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = form.size;
    return _Pick(
      label: _formLabel(form),
      onTap: onTap,
      child: CustomPaint(size: size * (40 / size.longestSide), painter: _FormPainter(form, color)),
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
