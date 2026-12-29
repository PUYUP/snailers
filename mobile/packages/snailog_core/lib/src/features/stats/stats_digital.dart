part of 'stats_page.dart';

/// The digital journals: how many pages, how much washi, and what was used the most.
class _Digital extends ConsumerStatefulWidget {
  const _Digital(this.sum, {super.key});

  final JournalSum sum;

  @override
  ConsumerState<_Digital> createState() => _DigitalState();
}

class _DigitalState extends ConsumerState<_Digital> {
  static const _kinds = [UsedKind.washi, UsedKind.sticker, UsedKind.stamp, UsedKind.pen];

  /// The first five of each kind, one kind after another, as they are in the picture.
  List<Used> _top = const [];
  Map<String, Set<String>> _tags = const {};
  DrawnImage? _looks;
  UsedKind? _kind;

  @override
  void initState() {
    super.initState();
    unawaited(_draw());
  }

  @override
  void didUpdateWidget(_Digital old) {
    super.didUpdateWidget(old);
    if (!identical(old.sum, widget.sum)) unawaited(_draw());
  }

  Future<void> _draw() async {
    final sum = widget.sum;
    final top = [for (final kind in _kinds) ...sum.used.where((one) => one.kind == kind).take(5)];
    try {
      final shelf = await Shelf.open();
      final (image, whole: _) = await shelf.thumbs.swatches(top);
      if (!mounted || !identical(sum, widget.sum)) return image.dispose();
      final before = _looks;
      setState(() {
        _top = top;
        _tags = shelf.tags;
        _looks = DrawnImage(image);
      });
      before?.dispose();
    } on Object catch (error) {
      debugPrint('journal: the favourites can’t be drawn: $error');
    }
  }

  @override
  void dispose() {
    _looks?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sum = widget.sum;
    final washi = sum.washi;
    // A snail goes a millimetre a second.
    final minutes = (washi / 60).round();
    final all = ref.watch(hasEverythingProvider);
    return TapedSheet(
      color: AppTheme.rose,
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.hearts,
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 18),
      child: _Pastel(
        builder: (context) {
          final text = Theme.of(context).textTheme;
          Widget number(String value, String label) => Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: text.displaySmall?.copyWith(fontSize: 38, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(label, style: text.titleSmall),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Digital journal'), style: _titleStyle(context)),
              const SizedBox(height: 6),
              Row(
                children: [
                  number('${sum.pages}', tr('Pages')),
                  const SizedBox(width: 14),
                  number(lengthText(washi), tr('Washi')),
                ],
              ),
              if (minutes > 1) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Snail(width: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr('A snail needs {time} to crawl along all that washi.', {
                          'time': minutes < 60
                              ? tr('{x} minutes', {'x': minutes})
                              : duration(Duration(minutes: minutes)),
                        }),
                        style: text.bodyLarge,
                      ),
                    ),
                  ],
                ),
              ],
              if (all)
                ..._more(context)
              else ...[
                const SizedBox(height: 16),
                Text(
                  tr('With PRO you see the washi, stickers, stamps and colours you use the most.'),
                  style: text.bodyLarge,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => unawaited(context.push(Routes.pro)),
                    icon: const ProBadge(small: true),
                    label: Text(tr('See snailog PRO')),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  List<Widget> _more(BuildContext context) {
    final sum = widget.sum;
    final kinds = [
      for (final kind in _kinds)
        if (_top.any((one) => one.kind == kind)) kind,
    ];
    final kind = _kind ?? kinds.firstOrNull;
    return [
      if (sum.months.length > 1) ...[
        const SizedBox(height: 20),
        ColumnChart(
          height: 120,
          values: [for (final one in sum.months) one.pages.toDouble()],
          names: [for (final one in sum.months) monthOfYear(one.year, one.month)],
          ticks: [for (final one in sum.months) shortMonth(one.month)],
          color: const Color(0xFF4F7FA8),
          tell: (index) => tr('Pages: {count}', {'count': sum.months[index].pages}),
        ),
      ],
      if (kind != null) ...[
        const SizedBox(height: 22),
        Text(tr('Used the most'), style: _titleStyle(context)),
        const SizedBox(height: 8),
        _Switch<UsedKind>(
          options: [for (final one in kinds) (one, one.label)],
          chosen: kind,
          onChosen: (kind) => setState(() => _kind = kind),
        ),
        const SizedBox(height: 8),
        for (final (index, one) in _top.indexed)
          if (one.kind == kind)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Swatch(_looks, index, side: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          usedName(one.kind, one.id, tags: _tags),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (one.amount != null)
                          Text(tr('Pages: {count}', {'count': one.pages}), style: _quiet(context)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    one.amount == null
                        ? tr('Pages: {count}', {'count': one.pages})
                        : amountText(one.kind, one.amount),
                    style: _titleStyle(context),
                  ),
                ],
              ),
            ),
      ],
      if (sum.colours.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(tr('Your colours'), style: _titleStyle(context)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final color in sum.colours.take(8))
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.print, width: 3),
                ),
              ),
          ],
        ),
      ],
    ];
  }
}
