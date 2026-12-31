part of 'canvas_page.dart';

final journalApiProvider = Provider<JournalClient>((ref) => ref.watch(snailogApiProvider).journal);

/// Of whom (null: me), and only this kind of thing (null: all).
typedef MadeQuery = ({String? handle, MadeKindEnum? kind});

/// What someone made themselves and shows on their profile, the newest there first.
class MadeController extends PagedController<Made> {
  MadeController(this.query);

  final MadeQuery query;

  /// How many there are of each kind.
  Map<MadeKindEnum, int> counts = const {};

  @override
  int get pageSize => 30;

  @override
  Future<(List<Made>, String?)> fetchPage(String? cursor, int size) async {
    final page = await ref
        .read(journalApiProvider)
        .journalMadeRetrieve(
          handle: query.handle,
          kind: switch (query.kind) {
            null => null,
            final kind => JournalMadeRetrieveKind.fromJson(kind.toJson()),
          },
          cursor: cursor,
          pageSize: size,
        );
    counts = {for (final one in page.counts) one.kind: one.count};
    return (page.things, page.next);
  }
}

final madeProvider = AsyncNotifierProvider.autoDispose
    .family<MadeController, Paged<Made>, MadeQuery>(MadeController.new);

/// All of mine that's shown, by its key.
final shownMadeProvider = FutureProvider.autoDispose<Map<String, ShownMade>>((ref) async {
  final shown = await ref.watch(journalApiProvider).journalMadeShownRetrieve();
  return {for (final one in shown.things) one.key: one};
});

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
  )..httpClientAdapter = sharedLine;
  return (url) async => Uint8List.fromList((await storage.get<List<int>>(url)).data!);
});

const _madeKinds = <MadeKindEnum>[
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
    super.key,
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

/// To see one kind only: those that are there, with how many.
class _MadeKinds extends StatelessWidget {
  const _MadeKinds({
    required this.counts,
    required this.kind,
    required this.onKind,
    this.shown,
    this.onlyShown = false,
    this.onShown,
  });

  final Map<MadeKindEnum, int> counts;
  final MadeKindEnum? kind;
  final ValueChanged<MadeKindEnum?> onKind;

  /// How many are on the profile, as a choice of its own.
  final int? shown;
  final bool onlyShown;
  final VoidCallback? onShown;

  @override
  Widget build(BuildContext context) {
    final kinds = [..._madeKinds.where((one) => (counts[one] ?? 0) > 0 || one == kind)];
    final before = shown == null ? 1 : 2;
    return FilterTabs(
      labels: [
        tr('All'),
        if (shown != null) tr('On my profile'),
        for (final one in kinds) _madeLabel(one),
      ],
      counts: [
        counts.values.fold<int>(0, (sum, one) => sum + one),
        ?shown,
        for (final one in kinds) counts[one] ?? 0,
      ],
      selected: onlyShown
          ? 1
          : kind == null
          ? 0
          : before + kinds.indexOf(kind!),
      onSelected: (index) => index == 0
          ? onKind(null)
          : index < before
          ? onShown!()
          : onKind(kinds[index - before]),
    );
  }
}

/// Washi by itself lies in long strips; among other things each has a square.
Widget _madeGrid(
  BuildContext context, {
  required MadeKindEnum? kind,
  required int count,
  required Widget Function(int index) tile,
}) {
  final beside = math.max(20.0, (MediaQuery.sizeOf(context).width - readableRow) / 2 + 20);
  final long = kind == MadeKindEnum.washi;
  return SliverPadding(
    padding: EdgeInsets.fromLTRB(beside, 6, beside, 0),
    sliver: SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: long ? 240 : 124,
        mainAxisExtent: long ? 76 : 112,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: count,
      itemBuilder: (_, index) => tile(index),
    ),
  );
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
  final Map<String, String> _urls = {};
  late final _pictures = SmallPictures(
    (id) async {
      if (id.contains('/')) return _fromTheApp(id);
      final url = _urls[id];
      return url == null ? null : ref.read(madePictureProvider)(url);
    },
    longest: 360,
    most: 120,
  );

  static Future<Uint8List?> _fromTheApp(String id) async {
    final picture = motifPicture(id);
    final png = await picture?.toByteData(format: ui.ImageByteFormat.png);
    picture?.dispose();
    return png?.buffer.asUint8List();
  }

  MadeKindEnum? _kind;

  /// As last told: they stay while another kind is on its way.
  Map<MadeKindEnum, int> _counts = const {};

  MadeQuery get _query => (handle: widget.mine ? null : widget.handle, kind: _kind);

  @override
  void dispose() {
    _pictures.dispose();
    super.dispose();
  }

  void _more() {
    if (mounted) unawaited(ref.read(madeProvider(_query).notifier).loadMore());
  }

  Widget _face(Made one) => _MadeFace(one.kind, one.key, pictures: _pictures.call, news: _pictures);

  Future<void> _open(Made one) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => widget.mine
        ? _ShowSheet(
            one.kind,
            one.key,
            face: _face(one),
            shown: ShownMade(id: one.id, key: one.key, usable: one.usable, times: one.times ?? 0),
          )
        : _TakeSheet(one, handle: widget.handle, face: _face(one)),
  );

  Future<void> _choose() async {
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const ShowMadePage()));
    if (mounted) ref.invalidate(authorProvider(widget.handle));
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(madeProvider(_query));
    final things = page.value?.items;
    if (things != null) {
      // Not known to a list that's being read again.
      if (!page.isLoading) _counts = ref.read(madeProvider(_query).notifier).counts;
      for (final one in things) {
        for (final picture in one.pictures) {
          _urls[picture.name] = picture.url;
        }
        if (one.kind != MadeKindEnum.washi) continue;
        othersWashi[one.key] = OwnWashi.fromJson({...one.look, 'id': one.key});
      }
    }
    return RefreshIndicator(
      onRefresh: () =>
          runAction(context, () => ref.read(madeProvider(_query).notifier).startOver()),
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
                          style: Theme.of(context).textTheme.bodyLarge,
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
              if (_counts.length > 1 || _kind != null)
                ReadableWidth(
                  max: readableRow,
                  child: _MadeKinds(
                    counts: _counts,
                    kind: _kind,
                    onKind: (kind) => setState(() => _kind = kind),
                  ),
                )
              else
                const SizedBox(height: 10),
            ],
          ),
          if (things == null)
            SliverToBoxAdapter(
              child: AsyncSection(
                value: page,
                onRetry: () => ref.invalidate(madeProvider(_query)),
                builder: (_) => const SizedBox.shrink(),
              ),
            )
          else if (things.isEmpty && !widget.mine)
            SliverToBoxAdapter(child: QuietMessage(title: tr('Nothing shared yet')))
          else ...[
            _madeGrid(
              context,
              kind: _kind,
              count: things.length,
              tile: (index) {
                nearEnd(page.value!, index, _more);
                final one = things[index];
                return _MadeTile(
                  key: ValueKey(one.id),
                  face: _face(one),
                  label: _madeOne(one.kind),
                  mark: !one.usable
                      ? null
                      : widget.mine
                      ? Icons.group_outlined
                      : Icons.add_rounded,
                  onTap: () => _open(one),
                );
              },
            ),
            SliverToBoxAdapter(
              child: ListEnd(page: page.value!, onMore: _more),
            ),
          ],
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
          .read(keptProvider.notifier)
          .errand(
            Errand(ErrandKind.report, about: '@${widget.handle}'),
            () => ref
                .read(journalApiProvider)
                .journalMadeReportCreate(
                  id: one.id,
                  body: ReportRequest(reason: reason, note: note.isEmpty ? null : note),
                ),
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
  const _ShowSheet(this.kind, this.id, {required this.face, this.shown});

  final MadeKindEnum kind;
  final String id;
  final Widget face;

  /// As it's shown now; null when it isn't.
  final ShownMade? shown;

  @override
  ConsumerState<_ShowSheet> createState() => _ShowSheetState();
}

class _ShowSheetState extends ConsumerState<_ShowSheet> {
  bool _busy = false;

  /// [usable] null: not shown.
  Future<void> _set(bool? usable) async {
    final shown = widget.shown;
    if (_busy) return;
    if (usable == shown?.usable) return Navigator.pop(context);
    setState(() => _busy = true);
    final ok = await runAction(context, () async {
      final (api, kept) = (ref.read(journalApiProvider), ref.read(keptProvider.notifier));
      // Made a moment ago: it has to be there first.
      final sync = ref.read(journalSyncProvider.notifier);
      if (usable != null && !ref.read(keptProvider).offline) await sync.now();
      await kept.errand(
        Errand(ErrandKind.show, on: usable != null, about: _madeOne(widget.kind)),
        () => api.journalMadeUpdate(
          body: ShowMadeRequest(kind: widget.kind, key: widget.id, usable: usable),
        ),
        waits:
            usable != null &&
            await kept.keeps() &&
            ref.read(journalSyncProvider) != JournalKept.saved,
      );
    });
    if (!mounted) return;
    if (!ok) return setState(() => _busy = false);
    ref
      ..invalidate(madeProvider)
      ..invalidate(shownMadeProvider)
      ..invalidate(authorProvider);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.shown;
    final theme = Theme.of(context);
    Widget choice(IconData icon, String title, String text, {required bool? usable}) {
      final on = usable == shown?.usable;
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
          if (shown?.times case final times?)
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
  MadeKindEnum? _kind;
  bool _onlyShown = false;

  void _see(MadeKindEnum? kind, {bool onlyShown = false}) => setState(() {
    _kind = kind;
    _onlyShown = onlyShown;
  });

  @override
  Widget build(BuildContext context) {
    final known = ref.watch(shownMadeProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Choose what to show'))),
      body: _whenOpen((editor) {
        final shown = known.value;
        if (shown == null) {
          return AsyncSection(
            value: known,
            onRetry: () => ref.invalidate(shownMadeProvider),
            builder: (_) => const SizedBox.shrink(),
          );
        }
        final shelf = editor.shelf;
        final all = [
          for (final one in shelf.washi) (MadeKindEnum.washi, one.id),
          for (final one in shelf.stickers.reversed)
            if (one.isPostage) (MadeKindEnum.postage, one.id),
          for (final one in shelf.stickers.reversed)
            if (!one.isPostage) (MadeKindEnum.sticker, one.id),
          for (final id in shelf.stamps) (MadeKindEnum.stamp, id),
        ].where((one) => !isTaken(one.$2)).toList();
        if (all.isEmpty) {
          return QuietMessage(
            title: tr('Nothing made yet'),
            body: tr('Make a sticker, a stamp or washi in your digital journal, and show it here.'),
          );
        }
        final counts = <MadeKindEnum, int>{};
        for (final (kind, _) in all) {
          counts[kind] = (counts[kind] ?? 0) + 1;
        }
        final seen = [
          for (final one in all)
            if (_onlyShown ? shown.containsKey(one.$2) : _kind == null || one.$1 == _kind) one,
        ];
        return Column(
          children: [
            _MadeKinds(
              counts: counts,
              kind: _kind,
              onKind: _see,
              shown: all.where((one) => shown.containsKey(one.$2)).length,
              onlyShown: _onlyShown,
              onShown: () => _see(null, onlyShown: true),
            ),
            Expanded(
              child: seen.isEmpty
                  ? QuietMessage(title: tr('Nothing shared yet'))
                  : CustomScrollView(
                      // Another kind starts at its top.
                      key: ValueKey((_kind, _onlyShown)),
                      slivers: [
                        _madeGrid(
                          context,
                          kind: _kind,
                          count: seen.length,
                          tile: (index) => _tile(editor, seen[index], shown[seen[index].$2]),
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 40)),
                      ],
                    ),
            ),
          ],
        );
      }),
    );
  }

  Widget _tile(CanvasEditor editor, (MadeKindEnum, String) one, ShownMade? shown) {
    Widget face(Pictures pictures, Listenable news) =>
        _MadeFace(one.$1, one.$2, pictures: pictures, news: news);
    return _MadeTile(
      key: ValueKey(one.$2),
      face: face(editor.small, editor.smalls),
      label: _madeOne(one.$1),
      dim: shown == null,
      mark: switch (shown?.usable) {
        null => null,
        true => Icons.group_outlined,
        false => Icons.visibility_outlined,
      },
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) =>
            _ShowSheet(one.$1, one.$2, face: face(editor.picture, editor), shown: shown),
      ),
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
