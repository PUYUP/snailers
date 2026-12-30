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
      AsyncSnapshot(data: final sound?) => HeardMakingPage(
        title: widget.title,
        pieces: sound.pieces,
        load: () => Playable.own(widget.shelf, ref.read(snailogApiProvider).journal, widget.page),
        onVideo: () => unawaited(FilmPage.open(context, widget.shelf, widget.page)),
      ),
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

/// What was heard at [page], and from there how it was made with it.
Future<void> openSoundOf(BuildContext context, String page) async {
  final watches = await SoundPanel.open(context, aboutPage(page), finished: true);
  if (watches && context.mounted) await openMakingOf(context, page);
}

/// All recordings of the journal [page] is in; of a page that isn't in one any more, everything.
Future<void> openSoundsWith(BuildContext context, String page) async {
  final shelf = await Shelf.open();
  if (!context.mounted) return;
  final book = shelf.books.where((book) => book.pages.contains(page)).firstOrNull;
  if (book == null) return unawaited(context.push(Routes.sounds));
  await _soundsOf(context, book);
}

Future<void> _soundsOf(BuildContext context, Book book) => Navigator.push<void>(
  context,
  MaterialPageRoute(builder: (_) => SoundsPage(within: (name: book.name, pages: [...book.pages]))),
);

/// Those of one's own pages that are together in the feed as a post, in their order. It's only
/// asked where there's something recorded: empty when that's nothing.
final recordedPagesProvider = FutureProvider.autoDispose.family<List<String>, String>((
  ref,
  creation,
) async {
  final any = ref.watch(
    soundsProvider.select(
      (all) => all.value?.any((piece) => piece.about.kind == SoundKind.page) ?? false,
    ),
  );
  if (!any) return const [];
  try {
    for (final MapEntry(key: host, value: post) in (await Shelf.open()).posts.entries) {
      if (post.creation == creation) return [host, for (final other in post.more) other.page];
    }
  } on Object catch (error) {
    debugPrint('journal: whose sound it is: $error');
  }
  return const [];
});
