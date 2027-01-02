part of 'canvas_page.dart';

/// Who can see a page, chosen as it's begun. Null when it isn't begun after all.
Future<bool?> _askSight(BuildContext context) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Who is this page for?'), style: _heading(context)),
        const SizedBox(height: 14),
        _SightCard(
          icon: Icons.lock_outline_rounded,
          title: tr('Private'),
          text: '${tr('Only you see it.')}\n${tr('Everything in snailog starts private.')}',
          onTap: () => Navigator.pop(context, false),
        ),
        const SizedBox(height: 12),
        _SightCard(
          icon: Icons.public_rounded,
          title: tr('Public'),
          text: tr('For everyone in the feed, once you show it.'),
          onTap: () => Navigator.pop(context, true),
        ),
        const SizedBox(height: 14),
        Text(
          tr('You can change it later.'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ],
    ),
  ),
);

class _SightCard extends StatelessWidget {
  const _SightCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: theme.colorScheme.outlineVariant, width: 1.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Icon(icon, size: 30, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    Text(text, style: theme.textTheme.bodyLarge),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Below a page in the list: a lock, or the globe; and whether it's still to be shown.
class _SightMark extends StatelessWidget {
  const _SightMark(this.post);

  final Post? post;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final public = post?.public ?? false;
    final shown = post?.isShown ?? false;
    final ink = shown ? colors.onPrimary : colors.onSurface;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: shown ? colors.primary : colors.surfaceContainerLow,
        shape: StadiumBorder(
          side: public && !shown ? BorderSide(color: colors.primary, width: 1.6) : BorderSide.none,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(public ? Icons.public_rounded : Icons.lock_rounded, size: 14, color: ink),
            const SizedBox(width: 4),
            Flexible(
              // Smaller beside the number of page 312, never cut off.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  !public
                      ? tr('Private')
                      : shown
                      ? tr('Public')
                      : tr('Draft'),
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
  final ValueChanged<bool> onSight;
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
            _SightSwitch(
              everyone: post.public,
              onChanged: (everyone) => done(() => onSight(everyone)),
            ),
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
                      label: tr('See it in the feed'),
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
          else if (post.public)
            OutlinedButton.icon(
              onPressed: () => done(onSay),
              icon: const Icon(Icons.dynamic_feed_rounded),
              label: Text(tr('Show it in the feed')),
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

/// Private or public, with the one it is standing out.
class _SightSwitch extends StatelessWidget {
  const _SightSwitch({required this.everyone, required this.onChanged});

  final bool everyone;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget side(IconData icon, String label, {required bool value}) {
      final on = value == everyone;
      final ink = on ? colors.onPrimary : colors.onSurfaceVariant;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: on ? colors.primary : Colors.transparent,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: on ? null : () => onChanged(value),
              child: SizedBox(
                height: 48,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 20, color: ink),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: ShapeDecoration(color: colors.surface, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            side(Icons.lock_rounded, tr('Private'), value: false),
            side(Icons.public_rounded, tr('Public'), value: true),
          ],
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
                        shown ? tr('About this page') : tr('Show this page in the feed?'),
                        style: _heading(context),
                      ),
                      const SizedBox(height: 4),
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
