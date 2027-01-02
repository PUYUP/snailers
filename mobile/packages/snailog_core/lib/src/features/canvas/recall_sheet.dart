part of 'canvas_page.dart';

/// "Sunday, January 2, 2028".
String _wholeDay(DateTime day) =>
    tr('{weekday}, {date}', {'weekday': weekdayNames[day.weekday - 1], 'date': wholeDate(day)});

/// [day], and the hour [at] as well when that's what matters: today, or tomorrow.
String _nearDay(DateTime day, int at) {
  final now = DateTime.now();
  return switch (DateTime(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime(now.year, now.month, now.day)).inHours) {
    0 => '${tr('Today')}, ${clockTime(at)}',
    > 0 && < 26 => '${tr('Tomorrow')}, ${clockTime(at)}',
    _ => _wholeDay(day),
  };
}

/// What's said once [one] is set: the day it comes next. Above a page there's [little] room.
String _seeYou(Recall one, {bool little = false}) {
  final now = DateTime.now();
  final day = one.nextAfter(now) ?? one.day;
  if (day == DateTime(now.year, now.month, now.day)) {
    return tr('See you here again today at {time}.', {'time': clockTime(one.at)});
  }
  return tr('See you here again on {day}.', {'day': little ? shortDay(day) : _wholeDay(day)});
}

String _nowSaid(Recall? one) => one == null ? tr('This page doesn’t come back.') : _seeYou(one);

/// What [page] still comes back for, or came and nothing was done about it yet.
List<Recall> _toCome(Shelf shelf, String page) {
  final now = DateTime.now();
  return [
    for (final one in shelf.recallsOn(page))
      if (one.nextAfter(now) != null || one.waiting(now) != null) one,
  ];
}

/// The day [page] comes back on, or came on and waits since; null when it doesn't.
({DateTime day, bool waits})? _backOn(Shelf shelf, String page) {
  final one = _toCome(shelf, page).firstOrNull;
  if (one == null) return null;
  final now = DateTime.now();
  final waits = one.waiting(now);
  return (day: waits ?? one.nextAfter(now)!, waits: waits != null);
}

/// When [page] is to come back, or the [things] on it. What was chosen: a new one, [now] as it
/// is from here on, or none any more. Null when it's left as it is.
Future<({Recall? one})?> _askWhen(
  BuildContext context,
  Shelf shelf,
  String page, {
  Recall? now,
  List<String> things = const [],
  bool again = false,
}) => showModalBottomSheet<({Recall? one})>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _WhenSheet(shelf, page, now: now, things: things, again: again),
);

class _WhenSheet extends StatefulWidget {
  const _WhenSheet(
    this.shelf,
    this.page, {
    required this.now,
    required this.things,
    required this.again,
  });

  final Shelf shelf;
  final String page;
  final Recall? now;
  final List<String> things;

  /// [now] came already: it's for another time, as if it was a new one.
  final bool again;

  @override
  State<_WhenSheet> createState() => _WhenSheetState();
}

class _WhenSheetState extends State<_WhenSheet> {
  /// As far ahead as the phone is asked to think of it.
  static const _years = 50;

  late final _today = _dayOf(DateTime.now());
  late final _words = TextEditingController(text: widget.now?.words);
  late int _at = widget.now?.at ?? Recall.evening;
  late bool _yearly = widget.now?.yearly ?? false;

  /// The next time it comes; of one that's over, a year from now.
  late DateTime _day = widget.now?.nextAfter(DateTime.now()) ?? monthsAfter(_today, 12);

  /// How far ahead that is changes while this is open.
  late final Timer _clock;

  static DateTime _dayOf(DateTime at) => DateTime(at.year, at.month, at.day);

  bool get _fresh => widget.now == null || widget.again;

  DateTime get _moment => DateTime(_day.year, _day.month, _day.day, _at ~/ 60, _at % 60);
  bool get _isOver => !_moment.isAfter(DateTime.now());

  /// On [day]. Today, when its hour is over: at the next one there is.
  void _on(DateTime day) => setState(() {
    _day = day;
    if (!_isOver) return;
    final now = DateTime.now();
    _at = now.hour < 23 ? (now.hour + 1) * 60 : math.min(23 * 60 + 59, 23 * 60 + now.minute + 2);
  });

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    _words.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    FocusScope.of(context).unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: _today,
      lastDate: DateTime(_today.year + _years, 12, 31),
    );
    if (picked != null && mounted) _on(picked);
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _at ~/ 60, minute: _at % 60),
      // As it's written here.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && mounted) setState(() => _at = picked.hour * 60 + picked.minute);
  }

  void _keep() {
    // It can have passed while the words were written.
    if (_isOver) return setState(() {});
    final (was, words) = (widget.now, _words.text.trim());
    final one = was == null
        ? Recall(
            id: freshId(),
            page: widget.page,
            things: widget.things,
            day: _day,
            at: _at,
            yearly: _yearly,
            words: words,
            since: _today,
          )
        : was.but(
            day: _day,
            at: _at,
            yearly: _yearly,
            words: words,
            since: words == was.words ? null : _today,
          );
    Navigator.pop(context, (one: one));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shelf = widget.shelf;
    final days = [
      (_today, tr('Today')),
      for (final (months, label) in [
        (1, tr('In a month')),
        (6, tr('In 6 months')),
        (12, tr('In a year')),
      ])
        (monthsAfter(_today, months), label),
    ];
    final other = days.every((one) => one.$1 != _day);
    final over = _isOver;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _TapedPage(shelf, widget.page, width: 54),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Take me back here'), style: _heading(context)),
                    Text(
                      tr('This page comes back to you, right on its day.'),
                      style: theme.textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (day, label) in days)
                _Pill(label: label, field: true, on: day == _day, onTap: () => _on(day)),
              _Pill(
                icon: Icons.calendar_today_rounded,
                label: tr('Pick a date'),
                field: true,
                on: other,
                onTap: _pickDay,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Material(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: _pickDay,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                      child: Row(
                        spacing: 12,
                        children: [
                          Icon(Icons.notifications_none_rounded, color: colors.primary),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _wholeDay(_day),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                // The date of today is in next year as well.
                                if (!over)
                                  Text(
                                    farOff(DateTime.now(), _moment),
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: colors.primary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _Pill(
                    label: clockTime(_at),
                    spoken: '${tr('Time')}, ${clockTime(_at)}',
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
          ),
          if (over)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('That time is over already. Pick a later one.'),
                style: theme.textTheme.bodyLarge?.copyWith(color: colors.error),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            tr('A few words to yourself for then'),
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _words,
            minLines: 2,
            maxLines: 5,
            maxLength: Recall.longest,
            textCapitalization: TextCapitalization.sentences,
            style: AppTheme.handwritten(fontSize: 24, color: colors.onSurface),
            decoration: InputDecoration(
              hintText: tr('You can leave this empty.'),
              hintStyle: theme.textTheme.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
              counterText: '',
            ),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.repeat_rounded),
            title: Text(tr('Every year again')),
            subtitle: Text(tr('For a birthday, say')),
            value: _yearly,
            onChanged: (on) => setState(() => _yearly = on),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: over ? null : _keep,
            child: Text(_fresh ? tr('Remind me') : tr('Save')),
          ),
          if (!_fresh) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.pop(context, (one: null)),
              child: Text(tr('Cancel this reminder')),
            ),
          ],
        ],
      ),
    );
  }
}

/// The reminders that are ready, and the two ways to make one's own.
class _RecallLooks extends StatelessWidget {
  const _RecallLooks({required this.onLook, required this.onSticker, required this.onWords});

  final ValueChanged<RecallLook> onLook;
  final VoidCallback onSticker;
  final VoidCallback onWords;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final day = monthsAfter(DateTime.now(), 12);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Reminders'), style: _heading(context)),
          Text(
            tr('Put one on the page, and the page comes back on its day.'),
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final wide = ((box.maxWidth - 20) / (box.maxWidth > 560 ? 6 : 3)).floorToDouble();
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final look in RecallLook.values)
                    SizedBox(
                      width: box.maxWidth > 560 ? wide - 7 : wide,
                      height: 116,
                      child: Semantics(
                        button: true,
                        child: Material(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(18),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => onLook(look),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                              child: Column(
                                children: [
                                  Expanded(child: RecallPicture(look, day)),
                                  const SizedBox(height: 6),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      look.label,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            tr('Or anything of your own: choose it on the page and tap “{button}”.', {
              'button': tr('Remind'),
            }),
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 10),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onSticker,
                  icon: const Icon(Icons.emoji_emotions_outlined),
                  label: Text(tr('My sticker')),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onWords,
                  icon: const Icon(Icons.title_rounded),
                  label: Text(tr('My words')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One of them, as it lies on a page.
class RecallPicture extends StatefulWidget {
  const RecallPicture(this.look, this.day, {super.key});

  final RecallLook look;
  final DateTime day;

  @override
  State<RecallPicture> createState() => _RecallPictureState();
}

class _RecallPictureState extends State<RecallPicture> {
  late final ui.Image _picture = recallPicture(widget.look, widget.day);

  @override
  void dispose() {
    _picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RawImage(image: _picture, filterQuality: FilterQuality.medium);
}

/// In the strip beside the page: the day it comes back on. A ribbon, as in a book.
class _RecallRibbon extends StatelessWidget {
  const _RecallRibbon(this.one, {required this.onTap, this.short = false});

  final Recall one;
  final VoidCallback onTap;

  /// There's no room for the day.
  final bool short;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final day = one.waiting(now) ?? one.nextAfter(now) ?? one.day;
    return Semantics(
      button: true,
      label: '${tr('Take me back here')}, ${_wholeDay(day)}',
      excludeSemantics: true,
      onTap: onTap,
      child: ClipPath(
        clipper: const Notched(8),
        child: Material(
          color: colors.primary,
          child: InkWell(
            onTap: onTap,
            child: Container(
              height: 30,
              padding: const EdgeInsets.fromLTRB(9, 0, 16, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  Icon(Icons.history_rounded, size: 17, color: colors.onPrimary),
                  if (!short)
                    Text(
                      shortDay(day),
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.1),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: colors.onPrimary,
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

/// The way to it in the menus of a page, with the next day when there's one already.
class _RecallRow extends StatelessWidget {
  const _RecallRow(this.all, {required this.onTap});

  final List<Recall> all;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final next = all.firstOrNull;
    final now = DateTime.now();
    return Semantics(
      button: true,
      child: Material(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              spacing: 14,
              children: [
                Icon(Icons.history_rounded, color: colors.primary),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Take me back here'),
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        next == null
                            ? tr('Your phone rings on the day you pick.')
                            : [
                                _nearDay(
                                  next.waiting(now) ?? next.nextAfter(now) ?? next.day,
                                  next.at,
                                ),
                                if (all.length > 1) tr('{count} in all', {'count': all.length}),
                              ].join(' · '),
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// In the drawer, for what's chosen and brings the page back: when that is.
class _RecallLine extends StatelessWidget {
  const _RecallLine(this.one, {required this.onTap});

  final Recall one;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // Above a row of colours there's only room for one line.
    builder: (context, box) => box.maxHeight < 60 ? _low(context) : _high(context),
  );

  DateTime get _day {
    final now = DateTime.now();
    return one.nextAfter(now) ?? one.waiting(now) ?? one.day;
  }

  String get _about => one.things.length > 1
      ? tr('{count} things, one reminder', {'count': one.things.length})
      : one.words.isEmpty
      ? tr('Brings this page back')
      : one.words;

  Widget _low(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${_wholeDay(_day)}, ${clockTime(one.at)}',
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                tr('Change'),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: colors.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _high(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 14, 0),
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_wholeDay(_day)}, ${clockTime(one.at)}',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Text(
                      _about,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
          FilledButton.tonal(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: onTap,
            child: Text(tr('Change')),
          ),
        ],
      ),
    );
  }
}

/// When each of them comes, of one page that has several.
class _RecallsHere extends StatelessWidget {
  const _RecallsHere(this.all, {required this.onOne, required this.onNew});

  final List<Recall> all;
  final ValueChanged<Recall> onOne;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 22),
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
        child: Text(tr('Take me back here'), style: _heading(context)),
      ),
      for (final one in all)
        ListTile(
          leading: Icon(
            one.things.isEmpty ? Icons.description_outlined : Icons.emoji_emotions_outlined,
          ),
          title: Text(
            _wholeDay(one.nextAfter(DateTime.now()) ?? one.day),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            [
              clockTime(one.at),
              if (one.yearly) tr('each year'),
              if (one.words.isNotEmpty) one.words,
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => onOne(one),
        ),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: OutlinedButton.icon(
          onPressed: onNew,
          icon: const Icon(Icons.add_rounded),
          label: Text(tr('One more day')),
        ),
      ),
    ],
  );
}

/// What brings the open page back, from the editor.
extension _Recalling on _CanvasPageState {
  /// For [things] on the page, or the whole of it; or [now] otherwise.
  Future<void> _remind({Recall? now, List<String> things = const []}) async {
    final editor = _editor!;
    // Its picture in the sheet is of how it is now.
    await editor.save();
    if (!mounted) return;
    final page = editor.shelf.page;
    final asked = await _askWhen(context, editor.shelf, page, now: now, things: things);
    if (asked == null || !mounted || editor.shelf.page != page) return;
    final one = asked.one;
    if (one == null) return editor.noRecall(now!);
    await editor.recall(one, _seeYou(one, little: true));
    if (mounted) await askToRing(ref);
  }

  /// What's chosen gets one, or the one it has is changed.
  Future<void> _remindChosen() {
    final editor = _editor!;
    return _remind(now: editor.recallNow, things: [...editor.chosen]);
  }

  /// The whole page; when it has some already, they're shown first.
  Future<void> _remindPage() async {
    final editor = _editor!;
    final all = editor.recallsHere;
    if (all.isEmpty) return _remind();
    await _sheet(
      (context) => _RecallsHere(
        all,
        onOne: (one) {
          Navigator.pop(context);
          unawaited(_remind(now: one));
        },
        onNew: () {
          Navigator.pop(context);
          unawaited(_remind());
        },
      ),
    );
  }

  /// The ribbon: to the one there is, or to all of them.
  Future<void> _fromRibbon() {
    final all = _editor!.recallsHere;
    return all.length == 1 ? _remind(now: all.single) : _remindPage();
  }

  Future<void> _readyRecalls() => _sheet(
    (context) => _RecallLooks(
      onLook: (look) {
        Navigator.pop(context);
        unawaited(_putRecall(look));
      },
      onSticker: () {
        Navigator.pop(context);
        unawaited(_recallOfSticker());
      },
      onWords: () {
        Navigator.pop(context);
        _editor!
          ..take(Tool.words)
          ..beginWords(null)
          ..tell(tr('Write it, then tap “{button}”.', {'button': tr('Remind')}));
      },
    ),
  );

  /// First the day, as it's on it; then it's put on the page.
  Future<void> _putRecall(RecallLook look) async {
    final editor = _editor!;
    await editor.save();
    if (!mounted) return;
    final page = editor.shelf.page;
    final asked = await _askWhen(context, editor.shelf, page);
    final one = asked?.one;
    if (one == null || !mounted || editor.shelf.page != page) return;
    await editor.recall(one, _seeYou(one, little: true), look: look);
    if (mounted) await askToRing(ref);
  }

  /// Any sticker there is, and then its day.
  Future<void> _recallOfSticker() async {
    final editor = _editor!..take(Tool.stickers);
    final had = editor.things.length;
    await _allOfTool();
    if (!mounted || editor.things.length == had || editor.single is! Sticker) return;
    await _remindChosen();
  }
}
