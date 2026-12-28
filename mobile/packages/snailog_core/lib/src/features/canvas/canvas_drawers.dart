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
    label: tr('See more'),
    onTap: onTap,
    child: Icon(Icons.grid_view_rounded, size: 30, color: Theme.of(context).colorScheme.primary),
  );
}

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
      label: formLabel(form),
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
    label: tr('Sticker'),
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

/// Everything of one kind, group by group, with a row on top to see one group only: those
/// that come with the app, and the hashtags someone gave.
class _AllSheet extends StatefulWidget {
  const _AllSheet({
    required this.title,
    required this.groups,
    this.kinds = const [],
    this.width = 74,
    this.height = 84,
    this.kind,
    this.onKind,
    this.tip,
  });

  final String title;
  final List<(String, List<Widget>)> groups;

  /// To see only a part of it: one's own, by hashtag, by pack.
  final List<(String, List<Widget>)> kinds;
  final double width;
  final double height;

  /// The group looked through the last time.
  final String? kind;
  final ValueChanged<String?>? onKind;
  final String? tip;

  @override
  State<_AllSheet> createState() => _AllSheetState();
}

class _AllSheetState extends State<_AllSheet> {
  late String? _kind = widget.kind;

  @override
  Widget build(BuildContext context) {
    final kinds = [...widget.kinds.where((one) => one.$2.isNotEmpty)];
    // The last one may be gone, with its hashtag.
    final chosen = kinds.where((one) => one.$1 == _kind).firstOrNull;
    final kind = chosen?.$1;
    final seen = chosen == null ? widget.groups.where((one) => one.$2.isNotEmpty) : [chosen];
    void show(String? next) {
      setState(() => _kind = next);
      widget.onKind?.call(next);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(widget.title, style: _heading(context)),
        ),
        // With one kind there's still what isn't of it.
        if (kinds.length > 1 || (kinds.length == 1 && kinds.single.$1.startsWith('#')))
          _row([
            _Pill(label: tr('All'), on: kind == null, field: true, onTap: () => show(null)),
            for (final (label, _) in kinds)
              _Pill(label: label, on: label == kind, field: true, onTap: () => show(label)),
          ], inset: 20),
        if (widget.tip case final tip?)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
            child: Text(tip, style: const TextStyle(fontSize: 13)),
          ),
        Expanded(
          child: CustomScrollView(
            // Another group starts at its top.
            key: ValueKey(kind),
            slivers: [
              for (final (label, all) in seen) ...[
                if (label.isNotEmpty && kind == null)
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
                      maxCrossAxisExtent: widget.width,
                      mainAxisExtent: widget.height,
                    ),
                    itemCount: all.length,
                    itemBuilder: (_, index) => Center(child: all[index]),
                  ),
                ),
              ],
              const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
            ],
          ),
        ),
      ],
    );
  }
}

/// What has each hashtag, of those in [all]; the hashtags most used first.
List<(String, List<String>)> _byTag(
  CanvasEditor editor,
  Iterable<String> all, [
  String Function(String id)? name,
]) {
  final found = <String, List<String>>{};
  for (final id in all) {
    for (final tag in editor.shelf.tags[name?.call(id) ?? id] ?? const <String>{}) {
      (found[tag] ??= []).add(id);
    }
  }
  final tags = [...found.entries]
    ..sort((a, b) {
      final more = b.value.length.compareTo(a.value.length);
      return more != 0 ? more : a.key.compareTo(b.key);
    });
  return [for (final MapEntry(:key, :value) in tags) ('#$key', value)];
}

void _keepKind(CanvasEditor editor, Tool tool, String? kind) =>
    kind == null ? editor.lastKind.remove(tool) : editor.lastKind[tool] = kind;

Widget _allRolls(
  CanvasEditor editor, {
  required ValueChanged<String> onRoll,
  bool collection = false,
}) => ListenableBuilder(
  listenable: editor,
  builder: (context, _) {
    final names = {
      for (final own in editor.shelf.washi) own.id: tr('Your own'),
      for (final roll in allRolls) roll.id: roll.name,
    };
    Widget pick(String id) => _RollPick(
      editor,
      id,
      name: names[id]!,
      left: editor.left(id),
      on: !collection && id == editor.roll,
      onTap: () {
        if (!collection) Navigator.pop(context);
        onRoll(id);
      },
      onLongPress: () => _rollSheet(context, editor, id),
    );
    return _AllSheet(
      title: tr('All washi'),
      tip: tr('Hold one to give it a hashtag.'),
      kind: editor.lastKind[Tool.washi],
      onKind: (kind) => _keepKind(editor, Tool.washi, kind),
      kinds: [
        (tr('Your own'), [for (final own in editor.shelf.washi) pick(own.id)]),
        for (final (tag, ids) in _byTag(editor, names.keys, _rollTag)) (tag, [...ids.map(pick)]),
        for (final (label, rolls) in rollsByPack)
          (label, [for (final roll in rolls) pick(roll.id)]),
      ],
      groups: [
        (tr('Your own'), [for (final own in editor.shelf.washi) pick(own.id)]),
        (tr('From snailog'), [for (final roll in allRolls) pick(roll.id)]),
      ],
    );
  },
);

Widget _allStickers(CanvasEditor editor, {required ValueChanged<String> onSticker}) =>
    ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        Widget pick(String id) => SizedBox.square(
          dimension: 68,
          child: _StickerPick(
            editor,
            id,
            onTap: () => onSticker(id),
            onLongPress: () => _stickerSheet(context, editor, id),
          ),
        );
        final own = editor.shelf.stickers.reversed;
        final cut = [...own.where((one) => !one.isPostage).map((one) => one.id)];
        final postage = [...own.where((one) => one.isPostage).map((one) => one.id)];
        return _AllSheet(
          title: tr('All stickers'),
          tip: tr('Hold one to give it a hashtag.'),
          height: 72,
          kind: editor.lastKind[Tool.stickers],
          onKind: (kind) => _keepKind(editor, Tool.stickers, kind),
          kinds: [
            (tr('From your photos'), [...cut.map(pick)]),
            (tr('Postage stamps'), [...postage.map(pick)]),
            for (final (tag, ids) in _byTag(editor, [...cut, ...postage, ...allStickers]))
              (tag, [...ids.map(pick)]),
            for (final (label, ids) in stickersByPack) (label, [...ids.map(pick)]),
          ],
          groups: [
            (tr('From your photos'), [...cut.map(pick)]),
            (tr('Postage stamps'), [...postage.map(pick)]),
            (tr('From snailog'), [...allStickers.map(pick)]),
          ],
        );
      },
    );

/// The postage stamps made from photos, by hashtag, the newest first.
Widget _allPostage(CanvasEditor editor, {required ValueChanged<String> onStamp}) =>
    ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        Widget pick(String id) => _StickerPick(
          editor,
          id,
          onTap: () => onStamp(id),
          onLongPress: () => _stickerSheet(context, editor, id),
        );
        final all = [
          for (final one in editor.shelf.stickers.reversed)
            if (one.isPostage) one.id,
        ];
        return _AllSheet(
          title: tr('Postage stamps'),
          tip: all.isEmpty
              ? tr('Put a frame on a photo, and what’s in it becomes a stamp.')
              : tr('Hold one to give it a hashtag.'),
          width: 130,
          height: 140,
          kinds: [
            for (final (tag, ids) in _byTag(editor, all)) (tag, [...ids.map(pick)]),
          ],
          groups: [
            ('', [...all.map(pick)]),
          ],
        );
      },
    );

/// Every stamp there is, by kind and hashtag as the stickers are.
Widget _allStamps(CanvasEditor editor, {required ValueChanged<String> onStamp}) =>
    ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        Widget pick(String id) => _StampPick(
          editor,
          id,
          onTap: () => onStamp(id),
          onLongPress: (context) => _stampSheet(context, editor, id),
        );
        final own = editor.shelf.stamps;
        return _AllSheet(
          title: tr('All stamps'),
          tip: tr('Hold one to give it a hashtag.'),
          height: 72,
          kind: editor.lastKind[Tool.pens],
          onKind: (kind) => _keepKind(editor, Tool.pens, kind),
          kinds: [
            (tr('From your photos'), [...own.map(pick)]),
            for (final (tag, ids) in _byTag(editor, [
              ...own,
              ..._dateStamps,
              ...allStickers,
            ], _stampTag))
              (tag, [...ids.map(pick)]),
            (tr('Date stamp'), [..._dateStamps.map(pick)]),
            for (final (label, ids) in stickersByPack) (label, [...ids.map(pick)]),
          ],
          groups: [
            (tr('From your photos'), [...own.map(pick)]),
            (tr('From snailog'), [..._dateStamps.map(pick), ...allStickers.map(pick)]),
          ],
        );
      },
    );

/// Stamps have the pictures of stickers, but hashtags of their own.
String _stampTag(String id) => 'stamp:$id';

Future<void> _stampSheet(BuildContext context, CanvasEditor editor, String id) => _tagSheet(
  context,
  editor,
  _stampTag(id),
  face: CustomPaint(
    size: const Size(64, 64),
    painter: _LinePainter(
      Nib.stamp,
      editor.inks[Nib.stamp]!,
      print: _dateStamps.contains(id) ? '$id:${stampedDay(DateTime.now())}' : id,
      pictures: editor.picture,
      age: drawnAgain,
    ),
  ),
  onDelete: editor.shelf.stamps.contains(id)
      ? () {
          unawaited(editor.shelf.dropStamp(id));
          editor.use(() {
            editor.recentStamps.remove(id);
            if (editor.stamp == id) editor.stamp = _dateStamps.first;
          });
        }
      : null,
);

/// A roll and a sticker can have the same id: this is how the hashtags of a roll are kept.
String _rollTag(String id) => 'washi:$id';
String _paperTag(String id) => 'paper:$id';

/// The hashtags of a sticker or a washi, [face] in small. One of one's own can be thrown away.
Future<void> _tagSheet(
  BuildContext context,
  CanvasEditor editor,
  String id, {
  required Widget face,
  VoidCallback? onDelete,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _TagSheet(editor, id, face: face, onDelete: onDelete),
);

Future<void> _rollSheet(BuildContext context, CanvasEditor editor, String id) => _tagSheet(
  context,
  editor,
  _rollTag(id),
  face: CustomPaint(
    size: const Size(48, 48),
    painter: _RollPainter(id, 1, pictures: editor.picture, age: drawnAgain),
  ),
);

Future<void> _stickerSheet(BuildContext context, CanvasEditor editor, String id) {
  final own = editor.shelf.stickers.where((one) => one.id == id).firstOrNull;
  return _tagSheet(
    context,
    editor,
    id,
    face: SizedBox.square(
      dimension: 72,
      child: RawImage(image: editor.picture(id), filterQuality: FilterQuality.medium),
    ),
    onDelete: own == null
        ? null
        : () {
            unawaited(editor.shelf.dropSticker(own));
            editor.use(() {});
          },
  );
}

class _TagSheet extends StatefulWidget {
  const _TagSheet(this.editor, this.id, {required this.face, this.onDelete});

  final CanvasEditor editor;
  final String id;
  final Widget face;
  final VoidCallback? onDelete;

  @override
  State<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends State<_TagSheet> {
  final _typed = TextEditingController();

  /// In the order they have on opening, so none jumps away from under the finger.
  late final List<String> _all = () {
    final tags = widget.editor.shelf.tags;
    final here = tags[widget.id] ?? const <String>{};
    return [
      ...here,
      ...({for (final all in tags.values) ...all}.difference(here).toList()..sort()),
    ];
  }();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _tag(String word) {
    unawaited(widget.editor.shelf.tag(widget.id, word));
    if (!_all.contains(word)) _all.insert(0, word);
    // The sheet under this one shows them too.
    widget.editor.use(() {}, keepChoice: true);
    setState(() {});
  }

  void _add() {
    final word = Shelf.cleanTag(_typed.text);
    _typed.clear();
    final has = widget.editor.shelf.tags[widget.id] ?? const <String>{};
    if (word.isNotEmpty && !has.contains(word)) _tag(word);
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.editor.shelf.tags[widget.id] ?? const <String>{};
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            spacing: 14,
            children: [
              widget.face,
              Expanded(child: Text(tr('Hashtags'), style: _heading(context))),
              if (widget.onDelete case final delete?)
                IconButton(
                  tooltip: tr('Delete'),
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () {
                    Navigator.pop(context);
                    delete();
                  },
                ),
            ],
          ),
          if (_all.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final tag in _all)
                  FilterChip(
                    label: Text('#$tag'),
                    selected: has.contains(tag),
                    onSelected: (_) => _tag(tag),
                  ),
              ],
            ),
          TextField(
            controller: _typed,
            maxLength: 24,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _add(),
            // Stays open for the next one.
            onEditingComplete: () {},
            decoration: InputDecoration(
              prefixText: '#',
              hintText: tr('cat, travel, food…'),
              counterText: '',
              suffixIcon: IconButton(
                tooltip: tr('Add'),
                icon: const Icon(Icons.add_rounded),
                onPressed: _add,
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                _add();
                Navigator.pop(context);
              },
              child: Text(tr('Done')),
            ),
          ),
        ],
      ),
    );
  }
}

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
        child: Text(tr('Pick a font'), style: _heading(context)),
      ),
      if (_failed)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(
            tr('The font couldn\'t be fetched. The first time it needs the internet.'),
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
              widget.busy ? tr('Fetching…') : fontLabel(widget.font),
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
        FilledButton(onPressed: onPro, child: Text(tr('See snailog PRO'))),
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
  late List<String> _tags = [...?widget.editor.shelf.tags[_rollTag(_id)]];

  OwnWashi get _made =>
      OwnWashi(id: _id, color: _color, pictures: _pictures, size: _size, gap: _gap, lay: _lay);

  void _toggle(String id) => setState(() {
    if (!_pictures.remove(id) && _pictures.length < _most) _pictures.add(id);
  });

  Future<void> _keep() async {
    await tagsTyped(context);
    await widget.editor.shelf.keepWashi(_made);
    await widget.editor.shelf.retag(_rollTag(_id), _tags);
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
      appBar: AppBar(title: Text(tr('Your own washi'))),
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
                        _title(tr('Colour of the tape')),
                        _ColorRow(
                          chosen: _color,
                          onColor: (color) => setState(() => _color = color),
                        ),
                        _title(tr('Arrangement')),
                        _row([
                          for (final (lay, label) in [
                            (Lay.straight, tr('Straight')),
                            (Lay.zigzag, tr('Up and down')),
                            (Lay.tilted, tr('Tilted')),
                          ])
                            _Pill(
                              label: label,
                              on: _lay == lay,
                              field: true,
                              onTap: () => setState(() => _lay = lay),
                            ),
                        ]),
                        for (final (label, value, min, max, set) in [
                          (tr('Size'), _size, 0.4, 1.0, (double value) => _size = value),
                          (tr('Space'), _gap, 0.0, 1.2, (double value) => _gap = value),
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
                        TagSpot(
                          tags: _tags,
                          known: editor.shelf.knownTags,
                          onChanged: (tags) => setState(() => _tags = tags),
                        ),
                        _title(
                          tr('Pick stickers, mix them if you like ({count}/{most})', {
                            'count': _pictures.length,
                            'most': _most,
                          }),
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
                child: Text(tr('Keep this washi')),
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
            tr('Smaller'),
            on: false,
            onTap: () => change((one) => one.copyWith(size: math.max(3, one.size / 1.15))),
          ),
          toggle(
            Icons.text_increase_rounded,
            tr('Larger'),
            on: false,
            onTap: () => change((one) => one.copyWith(size: math.min(40, one.size * 1.15))),
          ),
          toggle(
            Icons.format_bold_rounded,
            tr('Bold'),
            on: style.bold,
            onTap: () => unawaited(editor.useBold(!style.bold)),
          ),
          toggle(
            Icons.format_italic_rounded,
            tr('Italic'),
            on: style.italic,
            onTap: () => change((one) => one.copyWith(italic: !style.italic)),
          ),
          toggle(
            Icons.format_underline_rounded,
            tr('Underline'),
            on: style.underline,
            onTap: () => change((one) => one.copyWith(underline: !style.underline)),
          ),
          toggle(
            Icons.format_strikethrough_rounded,
            tr('Strike through'),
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
            (TextAlign.left, Icons.format_align_left_rounded, tr('Left')),
            (TextAlign.center, Icons.format_align_center_rounded, tr('Centre')),
            (TextAlign.right, Icons.format_align_right_rounded, tr('Right')),
          ])
            toggle(
              icon,
              label,
              on: style.align == align,
              onTap: () => change((one) => one.copyWith(align: align)),
            ),
          for (final (much, label) in [(1.0, tr('Solid')), (0.7, '70%'), (0.4, '40%')])
            choice(
              label,
              on: style.opacity == much,
              onTap: () => change((one) => one.copyWith(opacity: much)),
            ),
        ]),
        _row([
          for (final (spacing, label) in [
            (-0.04, tr('Close letters')),
            (0.0, tr('Normal')),
            (0.12, tr('Wide')),
          ])
            choice(
              label,
              on: style.spacing == spacing,
              onTap: () => change((one) => one.copyWith(spacing: spacing)),
            ),
          for (final (rows, label) in [
            (0.95, tr('Close rows')),
            (1.2, tr('Normal')),
            (1.6, tr('Wide')),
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
            (0.0, tr('None')),
            (0.035, tr('Thin')),
            (0.07, tr('Medium')),
            (0.13, tr('Thick')),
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
            (Shade.none, tr('None')),
            (Shade.soft, tr('Soft')),
            (Shade.hard, tr('Hard')),
            (Shade.glow, tr('Glow')),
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
            (Backing.none, tr('None')),
            (Backing.label, tr('Label')),
            (Backing.marker, tr('Marker')),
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
                (_WordPart.letters, tr('Letters')),
                (_WordPart.edge, tr('Outline')),
                (_WordPart.shadow, tr('Shadow')),
                (_WordPart.back, tr('Behind')),
                (_WordPart.room, tr('Spacing')),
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
  late List<String> _tags = [
    if (widget.old case final old?) ...?widget.editor.shelf.tags[_paperTag(old.id)],
  ];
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
    await tagsTyped(context);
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
    await editor.shelf.retag(_paperTag(id), _tags);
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
      appBar: AppBar(title: Text(tr('Paper from a photo'))),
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
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Drag or pinch to choose the part.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Text(
                            tr('Faint'),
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
                            tr('Real'),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    TagSpot(
                      tags: _tags,
                      known: widget.editor.shelf.knownTags,
                      onChanged: (tags) => setState(() => _tags = tags),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      child: Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _busy ? null : _another,
                              child: Text(tr('Other photo')),
                            ),
                          ),
                          Expanded(
                            child: FilledButton(
                              onPressed: _busy || image == null ? null : _keep,
                              child: Text(tr('Keep')),
                            ),
                          ),
                        ],
                      ),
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
