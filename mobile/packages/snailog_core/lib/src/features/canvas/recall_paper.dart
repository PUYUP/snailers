part of 'canvas_page.dart';

/// A page in small, in its own shape: one made here as it looks now, one on paper as its first
/// photo.
class _Likeness extends ConsumerWidget {
  const _Likeness(this.shelf, this.page, {required this.frame, this.size});

  final Shelf shelf;
  final String page;

  /// Of the book it's in, where that's known already.
  final BookSize? size;
  final Widget Function(double ratio, Widget picture) frame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (OnPaper.item(page) case final item?) {
      final made = ref.watch(itemProvider(item)).value;
      return frame(
        printRatio(made?.coverAspectRatio?.toDouble() ?? 3 / 4),
        ItemThumb(photoUrl: made?.coverPhoto, kind: KindEnum.creation, radius: 0),
      );
    }
    final size = this.size ?? shelf.bookOf(page)?.size ?? BookSize.a5;
    return frame(size.width / size.height, _PageThumb(shelf, page, size));
  }
}

/// A journal on paper that's back: its photos, as large as they fit.
class _PaperPhotos extends ConsumerWidget {
  const _PaperPhotos(this.item, {required this.gone});

  final String item;

  /// What's there when the server doesn't know it (any more).
  final Widget gone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final made = ref.watch(itemProvider(item));
    if (made.value == null) {
      if (made.error case DioException(response: Response(statusCode: 404))) return gone;
      return AsyncSection(
        value: made,
        onRetry: () => ref.invalidate(itemProvider(item)),
        builder: (_) => const SizedBox.shrink(),
      );
    }
    final photos = made.value!.photos;
    return SingleChildScrollView(
      padding: readable(context, const EdgeInsets.fromLTRB(24, 10, 24, 24), max: 520),
      child: Column(
        spacing: 14,
        children: [
          PhotoPrints(
            photos: [
              for (final photo in photos)
                (
                  image: photo.image,
                  thumbnail: photo.thumbnail,
                  aspectRatio: photo.aspectRatio.toDouble(),
                  caption: photo.caption,
                ),
            ],
            kind: KindEnum.creation,
          ),
          Text(made.value!.name, textAlign: TextAlign.center, style: _heading(context)),
        ],
      ),
    );
  }
}

/// When the journal on paper that's [item] comes back: a new day, or another for one there is.
Future<void> remindOfPaper(
  BuildContext context,
  WidgetRef ref, {
  required String item,
  required String name,
  required DateTime day,
}) async {
  final Shelf shelf;
  try {
    shelf = await Shelf.open();
  } on Object catch (error) {
    debugPrint('journal: can’t be opened: $error');
    if (context.mounted) say(context, notKept);
    return;
  }
  if (!context.mounted) return;
  final page = OnPaper.page(item);
  final all = _toCome(shelf, page);
  Recall? now;
  if (all.isNotEmpty) {
    final chosen = await showModalBottomSheet<({Recall? one})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _RecallsHere(
        all,
        onOne: (one) => Navigator.pop(context, (one: one)),
        onNew: () => Navigator.pop(context, (one: null)),
      ),
    );
    if (chosen == null || !context.mounted) return;
    now = chosen.one;
  }
  final asked = await _askWhen(context, shelf, page, now: now);
  if (asked == null || !context.mounted) return;
  final one = asked.one;
  final tell = _undoneFrom(context, shelf);
  final undo = await _stored(context, () {
    if (one == null) return shelf.forgetRecall(now!.id);
    shelf.callPaper(item, name: name, day: day.toLocal());
    return shelf.recall(one);
  });
  if (undo == null) return;
  tell(_nowSaid(one), undo);
  if (one != null && context.mounted) await askToRing(ref);
}

/// The way to that in the bar above a journal on paper; a dot says that it comes back.
class RemindButton extends ConsumerWidget {
  const RemindButton({
    required this.item,
    required this.name,
    required this.day,
    this.stage = false,
    super.key,
  });

  final String item;
  final String name;

  /// When it was made.
  final DateTime day;

  /// Above the stage, where the buttons are of glass.
  final bool stage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(hasDigitalProvider)) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final back = ref.watch(comingBackProvider.select((all) => all?.on(OnPaper.page(item))));
    final tip = back == null
        ? tr('Take me back here')
        : RecallSign.spoken(back.day, waits: back.waits);
    void remind() => unawaited(remindOfPaper(context, ref, item: item, name: name, day: day));
    return Stack(
      alignment: Alignment.center,
      children: [
        if (stage)
          StageButton(icon: Icons.history_rounded, tooltip: tip, onPressed: remind)
        else
          IconButton(
            tooltip: tip,
            style: IconButton.styleFrom(
              backgroundColor: colors.surfaceContainerLow,
              fixedSize: const Size.square(44),
            ),
            icon: const Icon(Icons.history_rounded),
            onPressed: remind,
          ),
        if (back != null)
          PositionedDirectional(
            end: stage ? 1 : 3,
            top: stage ? 1 : 3,
            child: IgnorePointer(
              child: Container(
                width: 13,
                height: 13,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.surface, width: 2),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The same in full, among what's known of a journal on paper.
class RemindRow extends ConsumerWidget {
  const RemindRow({required this.item, required this.name, required this.day, super.key});

  final String item;
  final String name;
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(hasDigitalProvider)) return const SizedBox.shrink();
    final back = ref.watch(comingBackProvider);
    return _RecallRow(
      back == null ? const [] : _toCome(back.shelf, OnPaper.page(item)),
      onTap: () => unawaited(remindOfPaper(context, ref, item: item, name: name, day: day)),
    );
  }
}

/// What's back and what will be, above the journals on paper.
class PaperComingBack extends ConsumerWidget {
  const PaperComingBack({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final back = ref.watch(comingBackProvider);
    if (back == null) return const SizedBox.shrink();
    return _ComingCard(
      back.shelf,
      onWaiting: (one) => unawaited(context.push(Routes.comesBack(one.id))),
      onAll: () => unawaited(context.push(Routes.comingBack)),
    );
  }
}

/// [made] was made in answer to the journal on paper that's [before]: from here on they belong
/// together.
Future<void> tieToPaper(
  String before,
  String made, {
  required String name,
  required DateTime day,
}) async {
  try {
    await (await Shelf.open()).answerOnPaper(before, made, name: name, day: day);
  } on Object catch (error) {
    debugPrint('journal: the answer isn’t tied to what it answers: $error');
  }
}

/// A journal on paper got another [name]: it's called so when it comes back, too.
Future<void> paperRenamed(String item, String name) async {
  try {
    await (await Shelf.open()).renamePaper(item, name);
  } on Object catch (error) {
    debugPrint('journal: it comes back under its old name: $error');
  }
}

/// A page and its answers beside each other, from elsewhere in the app.
class ThenAndNowPage extends StatelessWidget {
  const ThenAndNowPage(this.page, {super.key});

  final String page;

  @override
  Widget build(BuildContext context) => _ChainPage(page);
}
