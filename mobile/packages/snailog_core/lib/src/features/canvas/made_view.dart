part of 'canvas_page.dart';

final journalApiProvider = Provider<JournalClient>((ref) => ref.watch(snailogApiProvider).journal);

/// What someone made themselves and shows on their profile; mine for null.
final madeProvider = FutureProvider.autoDispose.family<List<Made>, String?>(
  (ref, handle) async =>
      (await ref.watch(journalApiProvider).journalMadeRetrieve(handle: handle)).things,
);

/// Who made what I took, by what it's called on my shelf.
final takenProvider = FutureProvider.autoDispose<Map<String, String>>((ref) async {
  final taken = await ref.watch(journalApiProvider).journalMadeTakenRetrieve();
  return {for (final one in taken.things) one.key: one.handle};
});

/// Gets a picture from where it's kept: the address itself is the key.
final madePictureProvider = Provider<Future<Uint8List> Function(String url)>((ref) {
  final storage = Dio(
    BaseOptions(
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: const Duration(minutes: 1),
      responseType: ResponseType.bytes,
    ),
  );
  ref.onDispose(storage.close);
  return (url) async => Uint8List.fromList((await storage.get<List<int>>(url)).data!);
});

const _madeKinds = [
  MadeKindEnum.washi,
  MadeKindEnum.postage,
  MadeKindEnum.sticker,
  MadeKindEnum.stamp,
];

String _madeLabel(MadeKindEnum kind) => switch (kind) {
  MadeKindEnum.washi => 'Washi',
  MadeKindEnum.postage => tr('Postage stamps'),
  MadeKindEnum.stamp => tr('Stamps'),
  _ => tr('Stickers'),
};

String _madeOne(MadeKindEnum kind) => switch (kind) {
  MadeKindEnum.washi => 'Washi',
  MadeKindEnum.postage => tr('Postage'),
  MadeKindEnum.stamp => tr('Ink stamp'),
  _ => tr('Sticker'),
};

/// The pictures of what's shown, each fetched once it's painted.
class _MadePictures extends ChangeNotifier {
  _MadePictures(this._fetch);

  final Future<Uint8List> Function(String url) _fetch;
  final Map<String, String> _urls = {};
  final Map<String, ui.Image> _here = {};
  final Set<String> _asked = {};
  bool _closed = false;

  // Sharp enough for the large one in the sheet, small enough for hundreds of them.
  static const _longest = 480;

  void know(Iterable<Made> things) {
    for (final one in things) {
      for (final picture in one.pictures) {
        _urls[picture.name] = picture.url;
      }
    }
  }

  ui.Image? call(String id) {
    if (_here[id] case final image?) return image;
    if (motifPicture(id) case final image?) return _here[id] = image;
    if (_urls[id] case final url? when _asked.add(id)) unawaited(_get(id, url));
    return null;
  }

  Future<void> _get(String id, String url) async {
    try {
      final bytes = await _fetch(url);
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (width, height) {
          final scale = _longest / math.max(width, height);
          return scale >= 1
              ? const ui.TargetImageSize()
              : ui.TargetImageSize(width: math.max(1, (width * scale).round()));
        },
      );
      final image = (await codec.getNextFrame()).image;
      if (_closed) return image.dispose();
      _here[id] = image;
      drawnAgain++;
      notifyListeners();
    } on Object catch (error) {
      debugPrint('A picture of something made didn’t come: $error');
    }
  }

  @override
  void dispose() {
    _closed = true;
    for (final image in _here.values) {
      image.dispose();
    }
    super.dispose();
  }
}

/// How something of one's own looks: a strip of the washi, the print of a stamp.
class _MadeFace extends StatelessWidget {
  const _MadeFace(this.kind, this.id, {required this.pictures, required this.news});

  final MadeKindEnum kind;
  final String id;
  final Pictures pictures;

  /// Rings when a picture has come.
  final Listenable news;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.infinite, painter: _MadePainter(kind, id, pictures, news)),
  );
}

class _MadePainter extends CustomPainter {
  _MadePainter(this.kind, this.id, this.pictures, Listenable news) : super(repaint: news);

  final MadeKindEnum kind;
  final String id;
  final Pictures pictures;

  static const _ink = Color(0xFF2B211B);

  @override
  void paint(Canvas canvas, Size size) {
    if (kind == MadeKindEnum.washi) {
      const wide = 15.0;
      final scale = math.min(size.height / (wide * 1.3), size.width / 60);
      canvas
        ..translate(0, size.height / 2)
        ..scale(scale);
      final long = size.width / scale;
      return paintTape(
        canvas,
        Tape(
          id: 'made',
          roll: id,
          width: wide,
          seed: 7,
          line: [const Offset(3, 0), Offset(long - 3, 0)],
        ),
        pictures,
      );
    }
    if (kind == MadeKindEnum.stamp) {
      final side = size.shortestSide;
      canvas.translate((size.width - side) / 2, (size.height - side) / 2);
      return paintNib(canvas, Size.square(side), Nib.stamp, _ink, print: id, pictures: pictures);
    }
    final picture = pictures(id);
    if (picture == null) return;
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: picture,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_MadePainter old) => true;
}

/// One of them on a bit of paper, as ink is for paper in the dark theme too.
class _MadeTile extends StatelessWidget {
  const _MadeTile({
    required this.face,
    required this.label,
    required this.onTap,
    this.mark,
    this.dim = false,
  });

  final Widget face;
  final String label;
  final VoidCallback onTap;
  final IconData? mark;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: const Color(0xFFFBF5E9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Opacity(opacity: dim ? 0.55 : 1, child: face),
              ),
              if (mark case final mark?)
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: CircleAvatar(
                    radius: 12,
                    backgroundColor: colors.primary,
                    child: Icon(mark, size: 15, color: colors.onPrimary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kind by kind, each on its own shelf.
List<Widget> _madeSlivers<T>(
  BuildContext context,
  Iterable<T> all, {
  required MadeKindEnum Function(T one) kindOf,
  required Widget Function(T one) tile,
}) {
  final beside = math.max(20.0, (MediaQuery.sizeOf(context).width - readableRow) / 2 + 20);
  return [
    for (final kind in _madeKinds)
      if ([...all.where((one) => kindOf(one) == kind)] case final some when some.isNotEmpty) ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(beside + 4, 18, beside, 10),
          sliver: SliverToBoxAdapter(child: Text(_madeLabel(kind), style: _heading(context))),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: beside),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: kind == MadeKindEnum.washi ? 240 : 124,
              mainAxisExtent: kind == MadeKindEnum.washi ? 76 : 112,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
            ),
            itemCount: some.length,
            itemBuilder: (_, index) => tile(some[index]),
          ),
        ),
      ],
  ];
}

/// The stickers, stamps and washi someone made, under the head of their page.
class MadeView extends ConsumerStatefulWidget {
  const MadeView({required this.handle, required this.header, required this.mine, super.key});

  final String handle;
  final List<Widget> header;
  final bool mine;

  @override
  ConsumerState<MadeView> createState() => _MadeViewState();
}

class _MadeViewState extends ConsumerState<MadeView> {
  late final _pictures = _MadePictures(ref.read(madePictureProvider));

  String? get _whose => widget.mine ? null : widget.handle;

  @override
  void dispose() {
    _pictures.dispose();
    super.dispose();
  }

  Widget _face(Made one) => _MadeFace(one.kind, one.key, pictures: _pictures.call, news: _pictures);

  Future<void> _open(Made one) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => widget.mine
        ? _ShowSheet(one.kind, one.key, face: _face(one), made: one)
        : _TakeSheet(one, handle: widget.handle, face: _face(one)),
  );

  Future<void> _choose() async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const ShowMadePage()));
    if (mounted) ref.invalidate(authorProvider(widget.handle));
  }

  @override
  Widget build(BuildContext context) {
    final things = ref.watch(madeProvider(_whose));
    if (things.value case final things?) {
      _pictures.know(things);
      for (final one in things) {
        if (one.kind != MadeKindEnum.washi) continue;
        othersWashi[one.key] = OwnWashi.fromJson({...one.look, 'id': one.key});
      }
    }
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(madeProvider(_whose).future),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverList.list(
            children: [
              ...widget.header,
              if (widget.mine)
                ReadableWidth(
                  max: readableRow,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Text(
                          tr(
                            'Only what you choose is seen here. You decide for each one whether others may use it.',
                          ),
                          style: theme.textTheme.bodyLarge,
                        ),
                        FilledButton.icon(
                          onPressed: _choose,
                          icon: const Icon(Icons.auto_awesome_rounded),
                          label: Text(tr('Choose what to show')),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (things.value case final things?)
            if (things.isEmpty && !widget.mine)
              SliverToBoxAdapter(child: QuietMessage(title: tr('Nothing shared yet')))
            else
              ..._madeSlivers(
                context,
                things,
                kindOf: (one) => one.kind,
                tile: (one) => _MadeTile(
                  face: _face(one),
                  label: _madeOne(one.kind),
                  mark: !one.usable
                      ? null
                      : widget.mine
                      ? Icons.group_outlined
                      : Icons.add_rounded,
                  onTap: () => _open(one),
                ),
              )
          else
            SliverToBoxAdapter(
              child: AsyncSection(
                value: things,
                onRetry: () => ref.invalidate(madeProvider(_whose)),
                builder: (_) => const SizedBox.shrink(),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }
}

/// The top of the sheets: how it looks, large.
class _MadeLarge extends StatelessWidget {
  const _MadeLarge(this.kind, this.face);

  final MadeKindEnum kind;
  final Widget face;

  @override
  Widget build(BuildContext context) => Container(
    height: kind == MadeKindEnum.washi ? 110 : 200,
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFFBF5E9),
      borderRadius: BorderRadius.circular(22),
    ),
    child: face,
  );
}

/// Something of someone else: to look at, or to take along.
class _TakeSheet extends ConsumerStatefulWidget {
  const _TakeSheet(this.one, {required this.handle, required this.face});

  final Made one;
  final String handle;
  final Widget face;

  @override
  ConsumerState<_TakeSheet> createState() => _TakeSheetState();
}

class _TakeSheetState extends ConsumerState<_TakeSheet> {
  bool _busy = false;

  Future<void> _take() async {
    final one = widget.one;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final ok = await runAction(context, () async {
      final fetch = ref.read(madePictureProvider);
      final api = ref.read(journalApiProvider);
      final pictures = {for (final picture in one.pictures) picture.name: await fetch(picture.url)};
      final shelf = await Shelf.open();
      final key = takenId(one.key);
      await api.journalMadeTakeCreate(
        id: one.id,
        body: TakeRequest(key: key),
      );
      await shelf.addTaken(
        one.kind == MadeKindEnum.washi
            ? 'washi'
            : one.kind == MadeKindEnum.stamp
            ? 'stamp'
            : 'sticker',
        key,
        one.look,
        pictures,
      );
    });
    if (!mounted) return;
    if (!ok) return setState(() => _busy = false);
    ref
      ..invalidate(madeProvider)
      ..invalidate(takenProvider);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(tr('It’s in your collection.'))));
  }

  Future<void> _report() async {
    final one = widget.one;
    final sent = await ReportSheet.open(
      context,
      send: (reason, note) => ref
          .read(journalApiProvider)
          .journalMadeReportCreate(
            id: one.id,
            body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
          ),
    );
    if (!sent || !mounted) return;
    ref
      ..invalidate(madeProvider)
      ..invalidate(authorProvider(widget.handle));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final one = widget.one;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          _MadeLarge(one.kind, widget.face),
          Text(
            tr('Made by @{handle}', {'handle': widget.handle}),
            style: theme.textTheme.titleMedium,
          ),
          if (!one.usable)
            Text(tr('This one is only to look at.'), style: theme.textTheme.bodyLarge)
          else ...[
            Text(
              one.taken
                  ? tr('You took this one before.')
                  : tr(
                      'Take it along for your own pages. It’s free, and who made it stays with it.',
                    ),
              style: theme.textTheme.bodyLarge,
            ),
            FilledButton.icon(
              onPressed: _busy ? null : _take,
              icon: const Icon(Icons.add_rounded),
              label: Text(one.taken ? tr('Take it again') : tr('Take it')),
            ),
          ],
          TextButton(onPressed: _busy ? null : _report, child: Text(tr('Report'))),
        ],
      ),
    );
  }
}

/// Something of my own: for nobody, to look at, or for others to use as well.
class _ShowSheet extends ConsumerStatefulWidget {
  const _ShowSheet(this.kind, this.id, {required this.face, this.made});

  final MadeKindEnum kind;
  final String id;
  final Widget face;

  /// As it's shown now; null when it isn't.
  final Made? made;

  @override
  ConsumerState<_ShowSheet> createState() => _ShowSheetState();
}

class _ShowSheetState extends ConsumerState<_ShowSheet> {
  bool _busy = false;

  /// [usable] null: not shown.
  Future<void> _set(bool? usable) async {
    final made = widget.made;
    if (_busy) return;
    if (usable == made?.usable) return Navigator.pop(context);
    setState(() => _busy = true);
    final ok = await runAction(context, () async {
      final api = ref.read(journalApiProvider);
      if (usable == null) return api.journalMadeDestroy(id: made!.id);
      // Made a moment ago: it has to be there first.
      await ref.read(journalSyncProvider.notifier).now();
      await api.journalMadeUpdate(
        body: ShowMadeRequest(kind: widget.kind, key: widget.id, usable: usable),
      );
    });
    if (!mounted) return;
    if (!ok) return setState(() => _busy = false);
    ref
      ..invalidate(madeProvider)
      ..invalidate(authorProvider);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final made = widget.made;
    final theme = Theme.of(context);
    Widget choice(IconData icon, String title, String text, {required bool? usable}) {
      final on = usable == made?.usable;
      return Semantics(
        selected: on,
        child: ListTile(
          enabled: !_busy,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          tileColor: on ? theme.colorScheme.surfaceContainerHighest : null,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(text),
          trailing: on ? Icon(Icons.check_rounded, color: theme.colorScheme.primary) : null,
          onTap: () => _set(usable),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          _MadeLarge(widget.kind, widget.face),
          if (made?.times case final times?)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Text(switch (times) {
                0 => tr('Nobody took it yet.'),
                1 => tr('1 person took it.'),
                _ => tr('{count} people took it.', {'count': times}),
              }, style: theme.textTheme.titleMedium),
            ),
          const SizedBox(height: 2),
          choice(
            Icons.lock_outline_rounded,
            tr('Only for me'),
            tr('It isn’t on your profile.'),
            usable: null,
          ),
          choice(
            Icons.visibility_outlined,
            tr('Only to look at'),
            tr('Others see it on your profile.'),
            usable: false,
          ),
          choice(
            Icons.group_outlined,
            tr('Others may use it'),
            tr('They take it along for their own pages, with your name.'),
            usable: true,
          ),
        ],
      ),
    );
  }
}

/// All I made myself, to choose what's on my profile.
class ShowMadePage extends ConsumerStatefulWidget {
  const ShowMadePage({super.key});

  @override
  ConsumerState<ShowMadePage> createState() => _ShowMadePageState();
}

class _ShowMadePageState extends ConsumerState<ShowMadePage> with _Makers, _OnShelf {
  @override
  Widget build(BuildContext context) {
    final things = ref.watch(madeProvider(null));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Choose what to show'))),
      body: _whenOpen((editor) {
        final shown = {for (final one in things.value ?? const <Made>[]) one.key: one};
        final shelf = editor.shelf;
        final all = [
          for (final one in shelf.washi) (MadeKindEnum.washi, one.id),
          for (final one in shelf.stickers.reversed)
            (one.isPostage ? MadeKindEnum.postage : MadeKindEnum.sticker, one.id),
          for (final id in shelf.stamps) (MadeKindEnum.stamp, id),
        ].where((one) => !isTaken(one.$2)).toList();
        if (things.value == null) {
          return AsyncSection(
            value: things,
            onRetry: () => ref.invalidate(madeProvider(null)),
            builder: (_) => const SizedBox.shrink(),
          );
        }
        if (all.isEmpty) {
          return QuietMessage(
            title: tr('Nothing made yet'),
            body: tr('Make a sticker, a stamp or washi in your digital journal, and show it here.'),
          );
        }
        Widget face((MadeKindEnum, String) one) =>
            _MadeFace(one.$1, one.$2, pictures: editor.picture, news: editor);
        return CustomScrollView(
          slivers: [
            ..._madeSlivers(
              context,
              all,
              kindOf: (one) => one.$1,
              tile: (one) => _MadeTile(
                face: face(one),
                label: _madeOne(one.$1),
                dim: !shown.containsKey(one.$2),
                mark: switch (shown[one.$2]?.usable) {
                  null => null,
                  true => Icons.group_outlined,
                  false => Icons.visibility_outlined,
                },
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  showDragHandle: true,
                  builder: (_) => _ShowSheet(one.$1, one.$2, face: face(one), made: shown[one.$2]),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        );
      }),
    );
  }
}

/// Who made what I took, to go to them.
class _MadeBy extends ConsumerWidget {
  const _MadeBy(this.id);

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handle = ref.watch(takenProvider).value?[id];
    if (handle == null) return const SizedBox.shrink();
    return ActionChip(
      avatar: const Icon(Icons.person_outline_rounded, size: 18),
      label: Text(tr('Made by @{handle}', {'handle': handle})),
      onPressed: () {
        Navigator.pop(context);
        unawaited(context.push(Routes.author(handle)));
      },
    );
  }
}
