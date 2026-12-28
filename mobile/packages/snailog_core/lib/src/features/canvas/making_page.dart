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

  @override
  Widget build(BuildContext context) => Scaffold(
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
              label: const Text('Video'),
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
