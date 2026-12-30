part of 'canvas_page.dart';

/// A book of hundreds of pages is looked through some at a time: which of them are seen, on
/// to the next ones, and by the name in the middle to any others.
class _PageGroups extends StatelessWidget {
  const _PageGroups({
    required this.count,
    required this.group,
    required this.onGroup,
    this.newestFirst = false,
    this.about,
  });

  /// Pages seen at a time.
  static const each = 30;

  static int groups(int count) => math.max(1, (count / each).ceil());

  /// [group], or the last one there is when pages are gone.
  static int within(int group, int count) => math.min(group, groups(count) - 1);

  final int count;
  final int group;
  final ValueChanged<int> onGroup;

  /// The first group has the pages at the end of the book.
  final bool newestFirst;

  /// What's said about the pages from one number to another: the months they're of.
  final String Function(int from, int to)? about;

  /// The numbers of the first and the last page in [group].
  (int, int) _pages(int group) {
    final (from, to) = (group * each, math.min(count, (group + 1) * each));
    return newestFirst ? (count - to + 1, count - from) : (from + 1, to);
  }

  String _name(int group) {
    final (from, to) = _pages(group);
    return from == to ? '$from' : '$from–$to';
  }

  Future<void> _choose(BuildContext context) async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Which pages?'), style: _heading(context)),
              const SizedBox(height: 14),
              for (var one = 0; one < groups(count); one++)
                _GroupRow(
                  name: _name(one),
                  about: switch (_pages(one)) {
                    (final from, final to) => about?.call(from, to) ?? '',
                  },
                  on: one == group,
                  onTap: () => Navigator.pop(context, one),
                ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null) onGroup(chosen);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        tooltip: tr('Previous pages'),
        icon: const Icon(Icons.chevron_left_rounded, size: 30),
        onPressed: group > 0 ? () => onGroup(group - 1) : null,
      ),
      Flexible(
        child: TextButton(
          onPressed: () => _choose(context),
          child: Text(
            tr('{pages} of {all}', {'pages': _name(group), 'all': count}),
            textAlign: TextAlign.center,
          ),
        ),
      ),
      IconButton(
        tooltip: tr('Next pages'),
        icon: const Icon(Icons.chevron_right_rounded, size: 30),
        onPressed: group < groups(count) - 1 ? () => onGroup(group + 1) : null,
      ),
    ],
  );
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.name, required this.about, required this.on, required this.onTap});

  final String name;
  final String about;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = on ? colors.onPrimary : colors.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? colors.primary : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      about,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodyLarge?.copyWith(color: ink),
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
}

/// The months of [pages] from one number to another: "Nov – Dec 2026".
String Function(int from, int to) _monthsOf(
  BuildContext context,
  Shelf shelf,
  List<String> pages,
) => (from, to) {
  final days = [for (final page in pages.skip(from - 1).take(to - from + 1)) ?shelf.dayOf(page)]
    ..sort();
  if (days.isEmpty) return '';
  final (first, last) = (days.first, days.last);
  if ((first.year, first.month) == (last.year, last.month)) {
    return monthOfYear(first.year, first.month);
  }
  return '${shortMonthOfYear(first)} – ${shortMonthOfYear(last)}';
};
