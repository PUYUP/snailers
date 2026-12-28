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
          text: tr('Only you see it.'),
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
              child: Text(
                !public
                    ? tr('Private')
                    : shown
                    ? tr('Public')
                    : tr('Draft'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What's said about a page in the feed: the only thing there is to fill in.
class _PostSheet extends StatefulWidget {
  const _PostSheet({required this.post, required this.known, required this.face});

  final Post post;
  final List<String> known;

  /// The page.
  final Widget face;

  @override
  State<_PostSheet> createState() => _PostSheetState();
}

typedef _Said = ({String words, List<String> tags, bool now});

class _PostSheetState extends State<_PostSheet> {
  late final _words = TextEditingController(text: widget.post.words);
  late List<String> _tags = widget.post.tags;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _done({required bool now}) async {
    await tagsTyped(context);
    if (!mounted) return;
    Navigator.pop<_Said>(context, (words: _words.text.trim(), tags: _tags, now: now));
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.post.creation != null;
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 84, child: widget.face),
                const SizedBox(width: 16),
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
                        tr('What you change on the page later is shown by itself.'),
                        style: Theme.of(context).textTheme.bodyLarge,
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
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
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
