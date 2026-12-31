part of 'canvas_page.dart';

/// So many are at hand in the row; the rest is one tap away.
const _atHand = 10;

/// The first of [all], those picked before in front.
List<T> _front<T>(List<T> all, List<T> recent) =>
    {...recent.where(all.contains), ...all}.take(_atHand).toList();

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
  const _FormPick(this.form, {required this.editor, required this.onTap});

  final FrameForm form;

  /// How the next one looks.
  final CanvasEditor editor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final size = form.size;
    return _Pick(
      label: formLabel(form),
      onTap: onTap,
      child: CustomPaint(
        size: size * (40 / size.longestSide),
        painter: _FormPainter(
          form,
          editor.frameColor,
          editor.frameBlend,
          editor.frameEdge,
          editor.frameWide * 40 / size.longestSide,
        ),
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
          listenable: editor.smalls,
          builder: (_, _) => RawImage(image: editor.small(id), filterQuality: FilterQuality.medium),
        ),
      ),
    ),
  );
}

double _ratioOf(CanvasEditor editor, String sticker) =>
    editor.shelf.stickers.where((one) => one.id == sticker).firstOrNull?.ratio ?? 1;

/// Of [all] the ones with [typed] in them, those that begin with it first; [always] stay.
List<String> _tagsLike(String typed, List<String> all, {Set<String> always = const {}}) {
  final word = Shelf.cleanTag(typed);
  if (word.isEmpty) return all;
  return [
    ...all.where(always.contains),
    ...all.where((tag) => !always.contains(tag) && tag.startsWith(word)),
    ...all.where((tag) => !always.contains(tag) && !tag.startsWith(word) && tag.contains(word)),
  ];
}

Widget _moreTags(BuildContext context, int count) => Text(
  tr('{count} more: type a few letters to find them.', {'count': count}),
  style: Theme.of(context).textTheme.bodyMedium,
);

/// One hashtag out of many, found by typing.
class _FindTag extends StatefulWidget {
  const _FindTag(this.tags);

  /// With how many things have it.
  final Map<String, int> tags;

  static Future<String?> of(BuildContext context, Map<String, int> tags) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _FindTag(tags),
      );

  @override
  State<_FindTag> createState() => _FindTagState();
}

class _FindTagState extends State<_FindTag> {
  String _typed = '';

  @override
  Widget build(BuildContext context) {
    final found = _tagsLike(_typed, [...widget.tags.keys]);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                onChanged: (text) => setState(() => _typed = text),
                decoration: InputDecoration(prefixText: '#', hintText: tr('Search hashtags')),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: found.length,
                itemBuilder: (context, index) => ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text('#${found[index]}'),
                  trailing: Text('${widget.tags[found[index]]}'),
                  onTap: () => Navigator.pop(context, found[index]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything of one kind, group by group, with a row on top to see one group only: those
/// that come with the app, and the hashtags someone gave.
class _AllSheet<T extends Object> extends StatefulWidget {
  const _AllSheet({
    required this.title,
    required this.groups,
    required this.pick,
    this.kinds = const [],
    this.width = 74,
    this.height = 84,
    this.kind,
    this.onKind,
    this.tip,
  });

  final String title;
  final List<(String, List<T>)> groups;

  /// How one of them is shown: only asked for those that are seen, as there can be hundreds.
  final Widget Function(T one) pick;

  /// To see only a part of it: one's own, by hashtag, by pack.
  final List<(String, List<T>)> kinds;
  final double width;
  final double height;

  /// The group looked through the last time.
  final String? kind;
  final ValueChanged<String?>? onKind;
  final String? tip;

  @override
  State<_AllSheet<T>> createState() => _AllSheetState<T>();
}

class _AllSheetState<T extends Object> extends State<_AllSheet<T>> {
  static const _mostTags = 12;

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

    // The most used hashtags are in the row; the others are found by typing.
    final tags = [...kinds.where((one) => one.$1.startsWith('#'))];
    final far = {...tags.skip(_mostTags).map((one) => one.$1)};

    // There the buttons on top say it already.
    final named = context.findAncestorWidgetOfExactType<CollectionThingsPage>() != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!named && widget.title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(widget.title, style: _heading(context)),
          ),
        // With one kind there's still what isn't of it.
        if (kinds.length > 1 || (kinds.length == 1 && kinds.single.$1.startsWith('#')))
          _row([
            _Pill(label: tr('All'), on: kind == null, field: true, onTap: () => show(null)),
            if (far.isNotEmpty)
              _Pill(
                icon: Icons.search_rounded,
                spoken: tr('Search hashtags'),
                field: true,
                onTap: () async {
                  final tag = await _FindTag.of(context, {
                    for (final (label, all) in tags) label.substring(1): all.length,
                  });
                  if (tag != null && mounted) show('#$tag');
                },
              ),
            for (final (label, _) in kinds)
              if (!far.contains(label) || label == kind)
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
                    itemBuilder: (_, index) => Center(child: widget.pick(all[index])),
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
    final own = [for (final one in editor.shelf.washi) one.id];
    return _AllSheet<String>(
      title: tr('All washi'),
      pick: pick,
      tip: tr('Hold one to give it a hashtag.'),
      kind: editor.lastKind[Tool.washi],
      onKind: (kind) => _keepKind(editor, Tool.washi, kind),
      kinds: [
        (tr('Your own'), own),
        ..._byTag(editor, names.keys, _rollTag),
        for (final (label, rolls) in rollsByPack) (label, [for (final roll in rolls) roll.id]),
      ],
      groups: [
        (tr('Your own'), own),
        (tr('From snailog'), [for (final roll in allRolls) roll.id]),
      ],
    );
  },
);

/// [on] is the one that's chosen, if one is.
Widget _allStickers(
  CanvasEditor editor, {
  required ValueChanged<String> onSticker,
  String? title,
  String? on,
}) => ListenableBuilder(
  listenable: editor,
  builder: (context, _) {
    Widget pick(String id) => Container(
      width: 68,
      height: 68,
      decoration: id == on
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2.4),
            )
          : null,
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
    return _AllSheet<String>(
      title: title ?? tr('All stickers'),
      pick: pick,
      tip: tr('Hold one to give it a hashtag.'),
      height: 72,
      kind: editor.lastKind[Tool.stickers],
      onKind: (kind) => _keepKind(editor, Tool.stickers, kind),
      kinds: [
        (tr('From your photos'), cut),
        (tr('Postage stamps'), postage),
        ..._byTag(editor, [...cut, ...postage, ...allStickers]),
        ...stickersByPack,
      ],
      groups: [
        (tr('From your photos'), cut),
        (tr('Postage stamps'), postage),
        (tr('From snailog'), allStickers),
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
        return _AllSheet<String>(
          title: tr('Postage stamps'),
          pick: pick,
          tip: all.isEmpty
              ? tr('Put a frame on a photo, and what’s in it becomes a stamp.')
              : tr('Hold one to give it a hashtag.'),
          width: 130,
          height: 140,
          kinds: _byTag(editor, all),
          groups: [('', all)],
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
        return _AllSheet<String>(
          title: tr('All stamps'),
          pick: pick,
          tip: tr('Hold one to give it a hashtag.'),
          height: 72,
          kind: editor.lastKind[Tool.pens],
          onKind: (kind) => _keepKind(editor, Tool.pens, kind),
          kinds: [
            (tr('From your photos'), own),
            ..._byTag(editor, [...own, ..._dateStamps, ...allStickers], _stampTag),
            (tr('Date stamp'), _dateStamps),
            ...stickersByPack,
          ],
          groups: [
            (tr('From your photos'), own),
            (tr('From snailog'), [..._dateStamps, ...allStickers]),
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
      pictures: editor.small,
      age: drawnAgain,
      news: editor.smalls,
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
    painter: _RollPainter(id, 1, pictures: editor.small, age: drawnAgain, news: editor.smalls),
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
      child: ListenableBuilder(
        listenable: editor.smalls,
        builder: (_, _) => RawImage(image: editor.small(id), filterQuality: FilterQuality.medium),
      ),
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
      for (final tag in widget.editor.shelf.knownTags)
        if (!here.contains(tag)) tag,
    ];
  }();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  /// Those it has, and of the others the ones used most, or like what's being typed.
  static const _most = 12;

  void _tag(String word) {
    unawaited(widget.editor.shelf.tag(widget.id, word));
    if (!_all.contains(word)) _all.insert(0, word);
    // The sheet under this one shows them too.
    widget.editor.use(() {}, keepChoice: true);
    setState(() {});
  }

  void _add() {
    final word = Shelf.cleanTag(_typed.text);
    setState(_typed.clear);
    final has = widget.editor.shelf.tags[widget.id] ?? const <String>{};
    if (word.isNotEmpty && !has.contains(word)) _tag(word);
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.editor.shelf.tags[widget.id] ?? const <String>{};
    final like = _tagsLike(_typed.text, _all, always: has);
    final seen = [...like.take(math.max(_most, has.length))];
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
                  onPressed: () => unawaited(() async {
                    final sure = await surely(
                      context,
                      grave: true,
                      title: widget.id.startsWith('stamp:')
                          ? tr('Delete this stamp?')
                          : tr('Delete this sticker?'),
                      action: tr('Delete'),
                      points: [
                        (Icons.auto_stories_outlined, tr('Pages it’s on stay as they are.')),
                        forGood,
                      ],
                    );
                    if (!sure || !context.mounted) return;
                    Navigator.pop(context);
                    delete();
                  }()),
                ),
            ],
          ),
          if (isTaken(widget.id)) _MadeBy(widget.id.split(':').last),
          if (seen.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final tag in seen)
                  FilterChip(
                    label: Text('#$tag'),
                    selected: has.contains(tag),
                    onSelected: (_) => _tag(tag),
                  ),
              ],
            ),
          if (like.length > seen.length) _moreTags(context, like.length - seen.length),
          TextField(
            controller: _typed,
            maxLength: 24,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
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

class _FontRow extends StatelessWidget {
  const _FontRow(this.font, {required this.sample, required this.busy, required this.onTap});

  final String font;
  final String sample;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: fontLabel(font),
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 40,
              child: Align(alignment: Alignment.centerLeft, child: _FontSample(font, sample)),
            ),
            Text(
              busy ? tr('Fetching…') : fontLabel(font),
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Words in a font; it's fetched if it isn't on the phone yet.
class _FontSample extends StatefulWidget {
  const _FontSample(this.font, this.text, {this.scaled = true});

  final String font;
  final String text;

  /// Along with the size of the letters on the phone.
  final bool scaled;

  @override
  State<_FontSample> createState() => _FontSampleState();
}

class _FontSampleState extends State<_FontSample> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
  }

  @override
  void didUpdateWidget(_FontSample old) {
    super.didUpdateWidget(old);
    if (old.font == widget.font) return;
    _failed = false;
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    final font = widget.font;
    final here = await fetchFont(font);
    if (mounted && font == widget.font && _failed == here) setState(() => _failed = !here);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: fontsCome,
    builder: (context, _) => fontIsHere(widget.font)
        ? Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: widget.scaled ? null : TextScaler.noScaling,
            style: fontStyle(
              widget.font,
            ).copyWith(fontSize: 24, height: 1.3, color: Theme.of(context).colorScheme.onSurface),
          )
        : _failed
        ? const Icon(Icons.cloud_off_rounded, size: 22)
        : const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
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

enum _WordPart { letters, room, edge, shadow, back }

/// All about how words look, part by part.
class _WordSettings extends StatefulWidget {
  const _WordSettings(this.editor, {required this.onDone});

  final VoidCallback onDone;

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
          key: ValueKey(_part),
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
          key: ValueKey(_part),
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
          key: ValueKey(_part),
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
          key: ValueKey(_part),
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
      children: _besideDone([
        _whole(height: 44, [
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
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Center(
                    widthFactor: 1,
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
            ),
        ]),
        ...rows,
      ], widget.onDone),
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
  Framing? _framing;
  bool _fresh = false;
  bool _moved = false;
  bool _busy = false;

  /// Its picture can't be had now; how strong it is can be changed all the same.
  bool _missing = false;

  Size get _page => widget.editor.book.page;
  double get _shape => _page.width / _page.height;
  static Framing _onAll(ui.Image photo) =>
      Framing(Size(photo.width.toDouble(), photo.height.toDouble()), most: 4);

  @override
  void initState() {
    super.initState();
    if (widget.photo case final photo?) unawaited(_use(photo));
    if (widget.old case final old?) {
      _average = old.average;
      unawaited(_open(old));
    }
  }

  /// The paper there is; another photo can be chosen before that's here.
  Future<void> _open(PhotoPaper old) async {
    final paper = await widget.editor.sharp(old.picture);
    if (!mounted || _image != null) return paper?.dispose();
    setState(() {
      _missing = paper == null;
      _image = paper;
      _framing = paper == null ? null : _onAll(paper);
    });
  }

  Future<void> _use(ui.Image photo) async {
    final ({ui.Image image, Color average}) made;
    try {
      made = await paperOf(photo);
    } on Object catch (error) {
      debugPrint('journal: no paper of this photo: $error');
      if (!mounted) return;
      setState(() => _busy = false);
      say(context, tr('This photo can’t be opened.'));
      if (_image == null && widget.old == null) Navigator.pop(context);
      return;
    } finally {
      photo.dispose();
    }
    if (!mounted) return made.image.dispose();
    final before = _image;
    setState(() {
      _image = made.image;
      _average = made.average;
      _framing = _onAll(made.image);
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

  Future<void> _keep() async {
    if (_busy) return;
    setState(() => _busy = true);
    await tagsTyped(context);
    if (!mounted) return;
    final id = await _stored(context, _put);
    if (!mounted) return;
    if (id == null) return setState(() => _busy = false);
    widget.editor.looksChanged();
    Navigator.pop(context, id);
  }

  Future<String> _put() async {
    final old = widget.old;
    final fresh = 'paper_${freshId()}';
    List<int>? png;
    // One there was, only stronger or fainter, keeps its picture.
    if (_fresh || _moved) {
      final frame = _framing!.frame(_shape);
      final wide = math.min(1080, frame.box.width).round();
      final high = (wide * _page.height / _page.width).round();
      final recorder = ui.PictureRecorder();
      paintTurned(
        Canvas(recorder),
        _image!,
        frame,
        Rect.fromLTWH(0, 0, wide.toDouble(), high.toDouble()),
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(wide, high);
      picture.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      png = bytes?.buffer.asUint8List();
    }
    final paper = PhotoPaper(
      id: old?.id ?? fresh,
      picture: png == null ? old?.picture : fresh,
      average: _average,
      strength: _strength,
    );
    final shelf = widget.editor.shelf;
    await shelf.keepPaper(paper, png: png);
    await shelf.retag(_paperTag(paper.id), _tags);
    return paper.id;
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
                        ? ColoredBox(
                            color: _missing
                                ? Color.lerp(PhotoPaper.under, _average, _strength)!
                                : PhotoPaper.under,
                            child: _missing
                                ? null
                                : const Center(child: CircularProgressIndicator()),
                          )
                        : LayoutBuilder(
                            builder: (context, box) => GestureDetector(
                              onScaleStart: (at) => _framing!.start(at, _shape),
                              onScaleUpdate: (at) => setState(() {
                                _moved = true;
                                _framing!.update(at, _shape, box.maxWidth);
                              }),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _PhotoPaperPainter(
                                  image,
                                  _framing!.frame(_shape),
                                  _strength,
                                ),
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
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        tr('Drag or pinch to choose the part, and turn it if it’s crooked.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (_framing case final framing? when !_busy)
                      framing.row(() => setState(() => _moved = true)),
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
                              onPressed: _busy || (image == null && !_missing) ? null : _keep,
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
  const _PhotoPaperPainter(this.image, this.frame, this.strength);

  final ui.Image image;
  final TurnedFrame frame;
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
      ..drawPaint(Paint()..color = PhotoPaper.under);
    paintTurned(canvas, image, frame, Offset.zero & size, strength: strength);
  }

  @override
  bool shouldRepaint(_PhotoPaperPainter old) =>
      old.image != image ||
      old.frame.box != frame.box ||
      old.frame.turn != frame.turn ||
      old.strength != strength;
}

// ---- the corners of a box

/// How round they are, and which of them: four buttons that lie as the corners do.
List<Widget> _cornerSettings(CanvasEditor editor, VoidCallback onDone) => [
  ..._besideDone([
    _whole([
      for (final (kind, label) in [
        tr('Sharp corners'),
        tr('A little round'),
        tr('Rounder'),
        tr('All round'),
      ].indexed)
        _RoundPick(
          kind,
          label: label,
          on: editor.roundNow == kind,
          onTap: () => editor.round(kind),
        ),
    ]),
  ], onDone),
  Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        for (final row in [
          [(0, tr('Top left')), (1, tr('Top right'))],
          [(3, tr('Bottom left')), (2, tr('Bottom right'))],
        ])
          Row(
            spacing: 4,
            children: [
              for (final (at, label) in row)
                Expanded(
                  child: _CornerPick(
                    at,
                    label: label,
                    on: editor.boxes.firstOrNull?.rounded(at) ?? false,
                    onTap: () => editor.turnCorner(at),
                  ),
                ),
            ],
          ),
      ],
    ),
  ),
];

class _RoundPick extends StatelessWidget {
  const _RoundPick(this.kind, {required this.label, required this.on, required this.onTap});

  final int kind;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? colors.primary : colors.surfaceContainerHighest,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 58,
            height: 44,
            child: Center(
              child: CustomPaint(
                size: const Size(24, 17),
                painter: _CornerPainter(kind, on ? colors.onPrimary : colors.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CornerPick extends StatelessWidget {
  const _CornerPick(this.at, {required this.label, required this.on, required this.onTap});

  /// Clockwise from the upper left.
  final int at;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Radius outer(int index) => Radius.circular(on && index == at ? 20 : 4);
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? colors.primary : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.only(
          topLeft: outer(0),
          topRight: outer(1),
          bottomRight: outer(2),
          bottomLeft: outer(3),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: at == 0 || at == 3 ? Alignment.centerLeft : Alignment.centerRight,
            child: RotatedBox(
              quarterTurns: at,
              child: CustomPaint(
                size: const Size.square(18),
                painter: _CornerPainter(on ? 2 : 0, on ? colors.onPrimary : colors.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The upper left corner of a box, as round as [kind] says; the last one is the whole box.
class _CornerPainter extends CustomPainter {
  const _CornerPainter(this.kind, this.color);

  final int kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final round = [0.0, 5.0, 11.0][math.min(kind, 2)];
    canvas.drawPath(
      kind == 3
          ? (Path()
              ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(height / 2))))
          : (Path()
              ..moveTo(0, height)
              ..lineTo(0, round)
              ..arcToPoint(Offset(round, 0), radius: Radius.circular(round))
              ..lineTo(width, 0)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(_CornerPainter old) => old.kind != kind || old.color != color;
}
