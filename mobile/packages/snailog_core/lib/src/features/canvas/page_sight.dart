part of 'canvas_page.dart';

typedef _Sight = ({VisibilityEnum who, List<Author> people});

/// Who a page is for, chosen as it's begun, or later for the page of [of]. Null when it isn't
/// begun, or stays as it was.
Future<_Sight?> _askSight(BuildContext context, {Post? of}) => showModalBottomSheet<_Sight>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _SightSheet(of),
);

/// The same choice as for what's made on paper.
class _SightSheet extends ConsumerStatefulWidget {
  const _SightSheet(this.post);

  /// Of a page that's there; null for a new one.
  final Post? post;

  @override
  ConsumerState<_SightSheet> createState() => _SightSheetState();
}

class _SightSheetState extends ConsumerState<_SightSheet> {
  late final Post _post = widget.post ?? const Post();
  late VisibilityEnum _who = _post.sight;
  late List<Author> _people = _post.people;

  /// Not private any more: the server has it, or will as soon as it can.
  late final String? _shown = _post.isShown ? _post.creation : null;

  /// Who was let in is with the server once it was shown. Where it isn't there yet, or can't be
  /// reached, whom I chose is what there is to go by.
  Widget _chosen() {
    final url = _url;
    if (_post.creation case final creation?) {
      final guests = ref.watch(guestsProvider(creation));
      if (!guests.hasError || guests.hasValue) {
        return ChosenPeople.of(creation, name: _post.words.split('\n').first, url: url);
      }
    }
    return ChosenPeople(people: _people, onChanged: (people) => setState(() => _people = people));
  }

  /// Its link, while it's for who it was.
  String? get _url => switch (_shown) {
    final shown? when _who == _post.sight => ref.watch(feedItemProvider(shown)).value?.shareUrl,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Who is this page for?'), style: _heading(context)),
        const SizedBox(height: 14),
        VisibilityPicker(
          value: _who,
          onChanged: (who) => setState(() => _who = who),
          people: _chosen(),
          explain: (who) => switch (who) {
            VisibilityEnum.unlisted => tr('Anyone with the link can see it.'),
            VisibilityEnum.public =>
              _post.creation == null
                  ? tr('For everyone in the feed, once you show it.')
                  : tr('For everyone in the feed.'),
            _ => who.explanation,
          },
          action: switch (_url) {
            final url? => CopyLink(url),
            _ => null,
          },
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.pop<_Sight>(context, (
            who: _who,
            // Chosen, and then something else for the new page after all: nobody is named.
            people: widget.post == null && _who != VisibilityEnum.selected ? const [] : _people,
          )),
          child: Text(widget.post == null ? tr('Begin') : tr('Save')),
        ),
        if (widget.post == null) ...[
          const SizedBox(height: 12),
          Text(
            tr('You can change it later.'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
      ],
    ),
  );
}

/// Below a page in the list: who it's for, or that they don't see it yet.
class _SightMark extends StatelessWidget {
  const _SightMark(this.post);

  final Post? post;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final sight = post?.sight ?? VisibilityEnum.private;
    final others = post?.isForOthers ?? false;
    final shown = post?.isShown ?? false;
    final ink = shown ? colors.onPrimary : colors.onSurface;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: shown ? colors.primary : colors.surfaceContainerLow,
        shape: StadiumBorder(
          side: others && !shown ? BorderSide(color: colors.primary, width: 1.6) : BorderSide.none,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(VisibilityPicker.iconOf(sight), size: 14, color: ink),
            const SizedBox(width: 4),
            Flexible(
              // Smaller beside the number of page 312, never cut off.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  others && !shown ? tr('Draft') : sight.label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A page held by a strip of washi, a little askew.
class _TapedPage extends StatelessWidget {
  const _TapedPage(this.shelf, this.page, {this.size, this.width = 92});

  final Shelf shelf;
  final String page;
  final BookSize? size;
  final double width;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
    child: Transform.rotate(
      angle: -0.045,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          SizedBox(
            width: width,
            child: Material(
              elevation: 4,
              shadowColor: const Color(0x884A3420),
              clipBehavior: Clip.antiAlias,
              borderRadius: BorderRadius.circular(5),
              child: _Likeness(
                shelf,
                page,
                size: size,
                frame: (ratio, picture) => AspectRatio(aspectRatio: ratio, child: picture),
              ),
            ),
          ),
          Positioned(
            top: -10,
            child: WashiTape(
              color: const Color(0xFFF5B63F),
              pattern: WashiPattern.hearts,
              width: width * 0.62,
              height: 20,
            ),
          ),
        ],
      ),
    ),
  );
}

/// What can be done with a page, from the list. Each choice closes it first.
class _PageSheet extends ConsumerWidget {
  const _PageSheet({
    required this.shelf,
    required this.page,
    required this.number,
    required this.size,
    required this.onSee,
    required this.onSay,
    required this.onSight,
    required this.onTakeOut,
    required this.onWatch,
    required this.onSound,
    required this.onUsed,
    required this.onShare,
    required this.onLabel,
    required this.onMark,
    required this.onRecall,
    required this.onChain,
    required this.onMove,
    required this.onCopy,
    required this.onTear,
  });

  final Shelf shelf;
  final String page;
  final int number;
  final BookSize size;
  final VoidCallback onSee;
  final VoidCallback onSay;
  final VoidCallback onSight;
  final VoidCallback onTakeOut;
  final VoidCallback onWatch;
  final VoidCallback onSound;
  final VoidCallback onUsed;
  final VoidCallback onShare;
  final VoidCallback onLabel;
  final VoidCallback onMark;
  final VoidCallback onRecall;

  /// Beside what it was written in answer to, or what was to it.
  final VoidCallback onChain;
  final VoidCallback onMove;
  final VoidCallback onCopy;
  final VoidCallback onTear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final sound = ref.watch(soundOfProvider(aboutPage(page)));
    final host = shelf.hostOf(page);
    final post = shelf.postWith(page) ?? const Post();
    void done(VoidCallback then) => Navigator.pop(context, then);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _TapedPage(shelf, page, size: size),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _PageName(shelf, page, number: number, onTap: () => done(onLabel)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _SightMark(post),
                        if (shelf.tabOf(page) case final tab?) _TabMark(tab),
                      ],
                    ),
                    if (shelf.secondsOn(page) case final seconds when seconds > 0) ...[
                      const SizedBox(height: 6),
                      _TimeTaken(seconds),
                    ],
                    if (post.words.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        post.words,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (host == null) ...[
            _SightRow(post, onTap: () => done(onSight)),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            onPressed: () => done(onShare),
            icon: const Icon(Icons.ios_share_rounded),
            label: Text(tr('Share')),
          ),
          const SizedBox(height: 12),
          _Doings([
            // It has a tab already: that one is changed or taken off.
            if (shelf.tabOf(page) == null)
              (Icons.bookmark_border_rounded, tr('Mark'), () => done(onMark))
            else
              (Icons.bookmark_rounded, tr('Edit tab'), () => done(onMark)),
            // One of a planner belongs to its day.
            if (planIn(page) == null)
              (Icons.drive_file_move_outline, tr('Move'), () => done(onMove)),
            (Icons.copy_rounded, tr('Copy'), () => done(onCopy)),
            if (planIn(page) == null) (Icons.delete_outline_rounded, tr('Bin'), () => done(onTear)),
          ]),
          const SizedBox(height: 12),
          // One of a planner has its own bells.
          if (planIn(page) == null) ...[
            _RecallRow(_toCome(shelf, page), onTap: () => done(onRecall)),
            const SizedBox(height: 12),
            if (shelf.chainOf(page).length > 1) ...[
              OutlinedButton.icon(
                onPressed: () => done(onChain),
                icon: const Icon(Icons.compare_rounded),
                label: Text(tr('Then and now')),
              ),
              const SizedBox(height: 12),
            ],
          ],
          if (post.isShown)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _PaperButton(
                      icon: Icons.dynamic_feed_rounded,
                      label: post.sight == VisibilityEnum.public
                          ? tr('See it in the feed')
                          : tr('See it as others do'),
                      color: AppTheme.sage,
                      onTap: () => done(onSee),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _PaperButton(
                      icon: Icons.edit_note_rounded,
                      label: tr('Edit the post'),
                      color: AppTheme.lilac,
                      onTap: () => done(onSay),
                    ),
                  ),
                ],
              ),
            )
          else if (post.isForOthers)
            OutlinedButton.icon(
              onPressed: () => done(onSay),
              icon: const Icon(Icons.dynamic_feed_rounded),
              label: Text(
                post.sight == VisibilityEnum.public ? tr('Show it in the feed') : tr('Show it now'),
              ),
            ),
          if (host != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => done(onTakeOut),
              child: Text(tr('Take it out of this post')),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => done(onWatch),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(tr('Watch how I made it')),
          ),
          const SizedBox(height: 10),
          if (sound != null) ...[
            OutlinedButton.icon(
              onPressed: () => done(onSound),
              icon: const Shell(size: 22),
              label: Text('${tr('Recording')} · ${clockText(sound.ms)}'),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            onPressed: () => done(onUsed),
            icon: const Icon(Icons.checklist_rounded),
            label: Text(tr('What was used')),
          ),
        ],
      ),
    );
  }
}

/// What a page is called and its day, to change with a tap.
class _PageName extends StatelessWidget {
  const _PageName(this.shelf, this.page, {required this.number, this.onTap});

  final Shelf shelf;
  final String page;
  final int number;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plainName = tr('Page {number}', {'number': number});
    final name = shelf.nameOf(page);
    final about = [if (name.isNotEmpty) plainName, ?pageDay(context, shelf, page)].join(' · ');
    return Semantics(
      button: onTap != null,
      hint: onTap == null ? null : tr('Name and date'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? plainName : name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.handwritten(
                      fontSize: name.length > 16 ? 27 : 34,
                      height: 1.05,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  if (about.isNotEmpty) Text(about, style: theme.textTheme.bodyLarge),
                ],
              ),
            ),
            if (onTap != null)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Icon(Icons.edit_outlined, size: 22, color: theme.colorScheme.primary),
              ),
          ],
        ),
      ),
    );
  }
}

/// The page something is about, at the top of a sheet.
class _PageTitle extends StatelessWidget {
  const _PageTitle(this.shelf, this.page, {required this.number, required this.size});

  final Shelf shelf;
  final String page;
  final int number;
  final BookSize size;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _TapedPage(shelf, page, size: size, width: 66),
      const SizedBox(width: 16),
      Expanded(child: _PageName(shelf, page, number: number)),
    ],
  );
}

/// What to call a page, and the day it's about.
class _LabelSheet extends StatefulWidget {
  const _LabelSheet(this.shelf, this.page, {required this.number, required this.size});

  final Shelf shelf;
  final String page;
  final int number;
  final BookSize size;

  @override
  State<_LabelSheet> createState() => _LabelSheetState();
}

class _LabelSheetState extends State<_LabelSheet> {
  late final _name = TextEditingController(text: widget.shelf.nameOf(widget.page));
  late DateTime? _day = widget.shelf.dayOf(widget.page);

  /// The day it was begun.
  late final DateTime? _begun = switch (madeAt(widget.page)) {
    final at? => DateTime(at.year, at.month, at.day),
    null => null,
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    // A page can be about a day that's still to come: a plan, a trip.
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 20, 12, 31),
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  void _keep() =>
      Navigator.pop<({String name, DateTime? day})>(context, (name: _name.text.trim(), day: _day));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final day = _day;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Name and date'), style: _heading(context)),
          Text(tr('That’s how you find this page again.'), style: theme.textTheme.bodyLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _keep(),
            decoration: InputDecoration(
              labelText: tr('Name'),
              hintText: tr('Page {number}', {'number': widget.number}),
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.calendar_today_rounded, size: 20),
            label: Text(day == null ? tr('Date') : dayAndYear(context, day)),
          ),
          if (_begun case final begun? when day != begun)
            TextButton(
              onPressed: () => setState(() => _day = begun),
              child: Text(
                tr('The day it was begun: {date}', {'date': dayAndYear(context, begun)}),
                textAlign: TextAlign.center,
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _keep, child: Text(tr('Save'))),
        ],
      ),
    );
  }
}

/// Who a page is for, to change with a tap; and how many ask to see it.
class _SightRow extends ConsumerWidget {
  const _SightRow(this.post, {required this.onTap});

  final Post post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final asking = switch (post) {
      Post(isShown: true, :final creation?, sight: VisibilityEnum.selected) =>
        ref.watch(guestsProvider(creation)).value?.askingCount ?? 0,
      _ => 0,
    };
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('page-sight'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Row(
              children: [
                Icon(VisibilityPicker.iconOf(post.sight), color: theme.colorScheme.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.sight.label,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        asking > 0
                            ? tr('Would like to come in: {count}', {'count': asking})
                            : tr('Who can see it'),
                        style: asking > 0
                            ? theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              )
                            : theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaperButton extends StatelessWidget {
  const _PaperButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: color.of(context),
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 28),
            const SizedBox(height: 10),
            Text(label, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    ),
  );
}

/// What's said about a page in the feed, and which others go with it.
class _PostSheet extends StatefulWidget {
  const _PostSheet({
    required this.shelf,
    required this.page,
    required this.size,
    required this.known,
    required this.others,
    required this.making,
    required this.unlisted,
  });

  final Shelf shelf;

  /// The first one of the post.
  final String page;
  final BookSize size;
  final List<String> known;

  /// Pages of the book that can go with it, with their numbers.
  final List<(int, String)> others;

  /// To begin with.
  final bool making;
  final bool unlisted;

  @override
  State<_PostSheet> createState() => _PostSheetState();
}

typedef _Said = ({
  String words,
  List<String> tags,
  List<String> more,
  bool making,
  bool unlisted,
  bool now,
});

class _PostSheetState extends State<_PostSheet> {
  late final Post _post = widget.shelf.posts[widget.page] ?? const Post();

  /// One that's private goes to everyone, unless somebody else was chosen.
  bool get _everyones => !_post.isForOthers || _post.sight == VisibilityEnum.public;
  late final _words = TextEditingController(text: _post.words);
  late List<String> _tags = _post.tags;
  late final Set<String> _more = {for (final one in _post.more) one.page};
  late bool _making = widget.making;

  /// Among hundreds of pages it begins at those around this one.
  late final _pages = ScrollController(
    initialScrollOffset: () {
      final book = widget.shelf.books.where((one) => one.pages.contains(widget.page)).firstOrNull;
      final number = (book?.pages.indexOf(widget.page) ?? -1) + 1;
      final before = widget.others.where((one) => one.$1 < number).length;
      return math.max(0, before - 2) * 72.0;
    }(),
  );
  late bool _unlisted = widget.unlisted;

  @override
  void dispose() {
    _words.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _done({required bool now}) async {
    await tagsTyped(context);
    if (!mounted) return;
    Navigator.pop<_Said>(context, (
      words: _words.text.trim(),
      tags: _tags,
      more: [
        for (final (_, page) in widget.others)
          if (_more.contains(page)) page,
      ],
      making: _making,
      unlisted: _unlisted,
      now: now,
    ));
  }

  void _pick(String page) => setState(() {
    if (!_more.remove(page) && _more.length < Post.mostMore) _more.add(page);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = _post.creation != null;
    final about = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _TapedPage(widget.shelf, widget.page, size: widget.size, width: 78),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shown
                            ? tr('About this page')
                            : _everyones
                            ? tr('Show this page in the feed?')
                            : tr('Show this page?'),
                        style: _heading(context),
                      ),
                      const SizedBox(height: 4),
                      if (!_everyones)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Icon(VisibilityPicker.iconOf(_post.sight), size: 18),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(_post.sight.label, style: theme.textTheme.titleSmall),
                              ),
                            ],
                          ),
                        ),
                      Text(
                        [
                          tr('What you change on the page later is shown by itself.'),
                          if (planIn(widget.page) case (final planner, _)?
                              when widget.shelf.plans.sourcesOf(planner).isNotEmpty)
                            tr('What’s from other planners stays out of it.'),
                        ].join(' '),
                        style: theme.textTheme.bodyLarge,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: TextField(
              controller: _words,
              minLines: 2,
              maxLines: 4,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: tr('A few words about it, if you like')),
            ),
          ),
          TagSpot(
            tags: _tags,
            known: widget.known,
            onChanged: (tags) => setState(() => _tags = tags),
          ),
          // Everyone sees what takes part.
          if (_everyones)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: JoinChallenge(tags: _tags, onChanged: (tags) => setState(() => _tags = tags)),
            ),
          if (widget.others.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Text(
                _more.isEmpty
                    ? tr('More pages in this post?')
                    : tr('Pages in this post: {count}', {'count': _more.length + 1}),
                style: theme.textTheme.titleMedium,
              ),
            ),
            SizedBox(
              height: 62 * widget.size.height / widget.size.width + 6,
              child: ListView.separated(
                controller: _pages,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
                itemCount: widget.others.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, index) {
                  final (number, page) = widget.others[index];
                  return _PagePick(
                    number: number,
                    on: _more.contains(page),
                    onTap: () => _pick(page),
                    child: _PageThumb(widget.shelf, page, widget.size),
                  );
                },
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
            child: SwitchListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              contentPadding: EdgeInsets.zero,
              value: _making,
              onChanged: (making) => setState(() => _making = making),
              title: Text(tr('Show how it was made'), style: theme.textTheme.titleMedium),
              subtitle: Text(
                tr(
                  'Everything you did on it can be seen, also what you undid, threw away or covered.',
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: TextButton.icon(
                onPressed: () => unawaited(
                  _MakingPage.open(
                    context,
                    widget.shelf,
                    widget.page,
                    widget.size,
                    title: tr('How it was made'),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(tr('Watch it first')),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
            child: SwitchListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              contentPadding: EdgeInsets.zero,
              value: !_unlisted,
              onChanged: (listed) => setState(() => _unlisted = !listed),
              title: Text(tr('Show what was used'), style: theme.textTheme.titleMedium),
              subtitle: Text(tr('Which washi, stickers, stamps and pens, and how much.')),
            ),
          ),
        ],
      ),
    );
    // What it's all for stays in sight.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: about),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: () => _done(now: true),
                  child: Text(shown ? tr('Save') : tr('Show it now')),
                ),
                if (!shown)
                  TextButton(
                    onPressed: () => _done(now: false),
                    child: Text(tr('Not yet, it isn’t finished')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A page to go with a post, or not.
class _PagePick extends StatelessWidget {
  const _PagePick({
    required this.number,
    required this.on,
    required this.onTap,
    required this.child,
  });

  final int number;
  final bool on;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: tr('Page {number}', {'number': number}),
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 62,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: on ? colors.primary : colors.outlineVariant,
              width: on ? 3 : 1.4,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: CircleAvatar(
                    radius: 11,
                    backgroundColor: on ? colors.primary : colors.surfaceContainerLow,
                    child: on
                        ? Icon(Icons.check_rounded, size: 15, color: colors.onPrimary)
                        : Text('$number', style: TextStyle(fontSize: 11, color: colors.onSurface)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
