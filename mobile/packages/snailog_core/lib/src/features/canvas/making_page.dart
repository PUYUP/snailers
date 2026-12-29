part of 'canvas_page.dart';

/// How a page of one's own was made, to look at before others do.
class _MakingPage extends ConsumerStatefulWidget {
  const _MakingPage(this.shelf, this.page, this.size, {required this.title});

  final Shelf shelf;
  final String page;
  final BookSize size;
  final String title;

  static Future<void> open(
    BuildContext context,
    Shelf shelf,
    String page,
    BookSize size, {
    required String title,
  }) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _MakingPage(shelf, page, size, title: title),
    ),
  );

  @override
  ConsumerState<_MakingPage> createState() => _MakingPageState();
}

class _MakingPageState extends ConsumerState<_MakingPage>
    with SingleTickerProviderStateMixin, PlaysMaking {
  bool _nothing = false;

  /// With what was heard then, it's gone through in the time it took. Known once it's open, so
  /// a recording that comes in later doesn't change the page under someone's hands.
  late final Future<SoundOf?> _sound = () async {
    try {
      await ref.read(soundsProvider.future);
    } on Object catch (error) {
      debugPrint('journal: without its sound: $error');
    }
    return mounted ? ref.read(soundOfProvider(aboutPage(widget.page))) : null;
  }();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _sound,
    builder: (context, sound) => switch (sound) {
      AsyncSnapshot(connectionState: != ConnectionState.done) => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      AsyncSnapshot(data: final sound?) => _HeardMaking(widget, sound),
      _ => _silent(context),
    },
  );

  Widget _silent(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        if (!_nothing)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
              onPressed: () {
                time.stop();
                unawaited(FilmPage.open(context, widget.shelf, widget.page));
              },
              icon: const Icon(Icons.movie_creation_outlined, size: 20),
              label: Text(tr('Video')),
            ),
          ),
      ],
    ),
    bottomNavigationBar: _nothing
        ? null
        : SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: MakingControls(this, onClose: () => Navigator.pop(context)),
            ),
          ),
    body: _nothing
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                tr('Nothing was recorded here yet. Work on this page, and you can watch it after.'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          )
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: AspectRatio(
                aspectRatio: widget.size.width / widget.size.height,
                child: RecordingPlayer(
                  load: () =>
                      Playable.own(widget.shelf, ref.read(snailogApiProvider).journal, widget.page),
                  time: time,
                  over: false,
                  onReady: begins,
                  onNothing: (_) => setState(() => _nothing = true),
                ),
              ),
            ),
          ),
  );
}

/// How a page was made, with the sound of then.
class _HeardMaking extends ConsumerStatefulWidget {
  const _HeardMaking(this.of, this.sound);

  final _MakingPage of;
  final SoundOf sound;

  @override
  ConsumerState<_HeardMaking> createState() => _HeardMakingState();
}

class _HeardMakingState extends ConsumerState<_HeardMaking> with SingleTickerProviderStateMixin {
  Playable? _playable;
  Replay? _replay;
  late final AppLifecycleListener _seen = AppLifecycleListener(onHide: () => _replay?.pause());

  _MakingPage get _of => widget.of;

  @override
  void initState() {
    super.initState();
    _seen;
    unawaited(_load());
  }

  Future<void> _load() async {
    Playable? found;
    try {
      found = await Playable.own(_of.shelf, ref.read(snailogApiProvider).journal, _of.page);
    } on Object catch (error) {
      debugPrint('journal: only the sound: $error');
    }
    if (!mounted) return found?.dispose();
    final recording = found?.recording;
    final course = Course(
      pieces: widget.sound.pieces,
      moments: recording?.moments ?? const [],
      steps: [for (final step in recording?.steps ?? const <MakingStep>[]) step.when],
    );
    setState(() {
      _playable = found;
      _replay = replayOf(ref, this, course)..play();
    });
  }

  @override
  void dispose() {
    _seen.dispose();
    _replay?.dispose();
    _playable?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (playable, replay) = (_playable, _replay);
    final size = _of.size;
    return Scaffold(
      backgroundColor: _table(context),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  _Pill(
                    icon: Icons.close_rounded,
                    spoken: tr('Close'),
                    onTap: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: replay == null || playable == null
                        ? Text(
                            _of.title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium,
                          )
                        : _StepName(replay, playable.recording.steps, title: _of.title),
                  ),
                  _Pill(
                    icon: Icons.movie_creation_outlined,
                    spoken: tr('Video'),
                    onTap: playable == null
                        ? null
                        : () {
                            replay?.pause();
                            unawaited(FilmPage.open(context, _of.shelf, _of.page));
                          },
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Center(
                  child: replay == null
                      ? const CircularProgressIndicator()
                      : playable == null
                      ? const Shell(size: 96)
                      : AspectRatio(
                          aspectRatio: size.width / size.height,
                          child: HeardPage(playable, replay),
                        ),
                ),
              ),
            ),
            Material(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  child: ReadableWidth(
                    child: replay == null
                        ? const SizedBox(width: double.infinity, height: 210)
                        : ReplayControls(replay),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What was being done, and which step of how many that is.
class _StepName extends StatelessWidget {
  const _StepName(this.replay, this.steps, {required this.title});

  final Replay replay;
  final List<MakingStep> steps;
  final String title;

  static String _name(Type kind) => switch (kind) {
    const (Tape) => tr('Washi'),
    const (Sticker) => tr('Stickers'),
    const (Photo) => tr('Photo'),
    const (Frame) => tr('Shapes'),
    const (Words) => tr('Text'),
    _ => tr('Pen'),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: replay.position,
      builder: (context, _, _) {
        final step = replay.course.stepAt(replay.at);
        return _StepText(
          step < 0 || step >= steps.length ? title : _name(steps[step].kind),
          steps.isEmpty
              ? null
              : tr('Step {x} of {count}', {'x': math.max(1, step + 1), 'count': steps.length}),
          theme,
        );
      },
    );
  }
}

class _StepText extends StatelessWidget {
  const _StepText(this.name, this.where, this.theme);

  final String name;
  final String? where;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
      if (where case final where?) Text(where, style: theme.textTheme.bodySmall),
    ],
  );
}

/// How [page] was made, for who comes from its sound.
Future<void> openMakingOf(BuildContext context, String page) async {
  final tell = voiceOf(context);
  final shelf = await Shelf.open();
  final book = shelf.books.where((book) => book.pages.contains(page)).firstOrNull;
  if (book == null) return tell(tr('This page isn’t in a journal here any more.'));
  if (!context.mounted) return;
  await _MakingPage.open(
    context,
    shelf,
    page,
    book.size,
    title: tr('Page {number}', {'number': book.pages.indexOf(page) + 1}),
  );
}
