part of 'canvas_page.dart';

/// A book of hundreds of pages is looked through some at a time: which of them are seen, on
/// to the next ones, and by the name in the middle to any others.
class _PageGroups extends StatelessWidget {
  const _PageGroups({
    required this.count,
    required this.group,
    required this.onGroup,
    this.newestFirst = false,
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
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var one = 0; one < groups(count); one++)
                    _Pill(
                      label: _name(one),
                      on: one == group,
                      field: true,
                      onTap: () => Navigator.pop(context, one),
                    ),
                ],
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
