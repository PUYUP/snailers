import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../application/live_providers.dart';
import '../../../i18n/tr.dart';

/// "7 PM", "7:30 PM", or "19:00" on a phone set to 24 hours.
String clock(BuildContext context, TimeOfDay time) {
  final whole = MediaQuery.alwaysUse24HourFormatOf(context);
  final words = MaterialLocalizations.of(context)
      .formatTimeOfDay(time, alwaysUse24HourFormat: whole);
  return whole ? words : words.replaceFirst(':00', '');
}

/// "Sat"
String shortDay(BuildContext context, DateTime day) =>
    MaterialLocalizations.of(context).formatMediumDate(day).split(',').first;

/// "today", "tomorrow", "Saturday", and from a week on "Saturday, January 16".
String dayWords(BuildContext context, DateTime day, DateTime now) {
  // Counted in UTC: a day of 23 hours is a day as well.
  final away = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final parts = MaterialLocalizations.of(context).formatFullDate(day).split(',');
  return switch (away) {
    0 => tr('today'),
    1 => tr('tomorrow'),
    < 7 => parts.first,
    _ => parts.take(2).join(','),
  };
}

/// Which day, and what time: a row of days to slide through, and the evening hours most
/// people choose. Times that went by can't be picked.
class WhenPicker extends StatelessWidget {
  const WhenPicker({required this.now, required this.value, required this.onChanged, super.key});

  final DateTime now;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  static const _days = 14;
  static const _hours = [16, 19, 21];

  /// This evening at seven, or tomorrow once that's too close.
  static DateTime suggested(DateTime now) {
    final today = DateTime(now.year, now.month, now.day, 19);
    return today.difference(now) >= const Duration(minutes: 30)
        ? today
        : DateTime(now.year, now.month, now.day + 1, 19);
  }

  DateTime _at(DateTime day, int hour, [int minute = 0]) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  Future<void> _other(BuildContext context) async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(value));
    if (time != null) onChanged(_at(value, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    final other = value.minute != 0 || !_hours.contains(value.hour);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            spacing: 8,
            children: [
              for (var i = 0; i < _days; i++)
                if (DateTime(now.year, now.month, now.day + i) case final day)
                  _Chip(
                    key: Key('day-$i'),
                    selected: day == DateTime(value.year, value.month, value.day),
                    spoken: MaterialLocalizations.of(context).formatFullDate(day),
                    onTap: () => onChanged(_at(day, value.hour, value.minute)),
                    child: SizedBox(
                      width: 62,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              i == 0 ? tr('Today') : shortDay(context, day),
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                            ),
                          ),
                          Text(
                            '${day.day}',
                            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
        Row(
          spacing: 8,
          children: [
            for (final hour in _hours)
              Expanded(
                child: _Chip(
                  key: Key('hour-$hour'),
                  selected: !other && value.hour == hour,
                  onTap: _at(value, hour).isAfter(now) ? () => onChanged(_at(value, hour)) : null,
                  child: _hour(clock(context, TimeOfDay(hour: hour, minute: 0))),
                ),
              ),
            Expanded(
              child: _Chip(
                key: const Key('hour-other'),
                selected: other,
                spoken: other ? null : tr('Another time'),
                onTap: () => _other(context),
                child: _hour(other ? clock(context, TimeOfDay.fromDateTime(value)) : tr('Other')),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static Widget _hour(String words) => Center(
    heightFactor: 1,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(words, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.selected,
    required this.onTap,
    required this.child,
    this.spoken,
    super.key,
  });

  final bool selected;

  /// Null: can't be picked.
  final VoidCallback? onTap;
  final String? spoken;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = selected ? colors.onTertiary : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: spoken,
      excludeSemantics: spoken != null,
      onTap: spoken == null ? null : onTap,
      child: Material(
        color: selected ? colors.tertiary : colors.surfaceContainerLow,
        // The sheet is as white as they are.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: selected ? colors.tertiary : colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: onTap == null ? ink.withValues(alpha: 0.35) : ink),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What followers will see, on a slip of paper.
class WhenSlip extends StatelessWidget {
  const WhenSlip({required this.now, required this.value, super.key});

  final DateTime now;
  final DateTime value;

  @override
  Widget build(BuildContext context) => TapedSheet(
    color: AppTheme.lilac,
    tape: const Color(0xFFA08BE0),
    pattern: WashiPattern.dots,
    tapeAt: Alignment.topCenter,
    padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
    child: Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            tr('Live {dayWords}, {clock}', {
              'dayWords': dayWords(context, value, now),
              'clock': clock(context, TimeOfDay.fromDateTime(value)),
            }),
            style: AppTheme.handwriting.copyWith(fontSize: 32, color: AppTheme.ink),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          tr('Your followers see this, and can ask for a reminder.'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppTheme.ink.withValues(alpha: 0.76)),
        ),
      ],
    ),
  );
}

/// One that's still to come: when, what and by whom, and a reminder to ask for. Mine can
/// be started or called off.
class PlannedCard extends ConsumerStatefulWidget {
  const PlannedCard({required this.planned, required this.onStart, this.index = 0, super.key});

  final PlannedLive planned;
  final VoidCallback onStart;
  final int index;

  @override
  ConsumerState<PlannedCard> createState() => _PlannedCardState();
}

class _PlannedCardState extends ConsumerState<PlannedCard> {
  static const _papers = [
    (AppTheme.lilac, Color(0xFFF2937E), WashiPattern.hearts),
    (AppTheme.butter, Color(0xFFB98A5E), WashiPattern.gingham),
    (Color(0xFFD6DCF5), Color(0xFFF5B63F), WashiPattern.zigzag),
    (AppTheme.sage, Color(0xFF6FAFB8), WashiPattern.stripes),
  ];

  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    await runAction(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _callOff() async {
    final waiting = widget.planned.waiting;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Call it off?')),
        content: Text(switch (waiting) {
          0 => tr('It’s taken off Coming up.'),
          1 => tr('It’s taken off Coming up, and the one person waiting is told.'),
          _ => tr('It’s taken off Coming up, and the {waiting} people waiting are told.', {
            'waiting': waiting,
          }),
        }),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Keep it'))),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Call off'))),
        ],
      ),
    );
    if (sure == true && mounted) {
      await _run(() => ref.read(liveActionsProvider).callOff(widget.planned.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final planned = widget.planned;
    final (paper, tape, pattern) = _papers[widget.index % _papers.length];
    final even = widget.index.isEven;
    return Transform.rotate(
      angle: even ? -0.008 : 0.008,
      child: TapedSheet(
        color: paper,
        tape: tape,
        pattern: pattern,
        tapeAt: Alignment(even ? -0.9 : 0.8, 0),
        padding: const EdgeInsets.fromLTRB(14, 24, 14, 16),
        child: Theme(
          data: AppTheme.onPaper(context),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              _DateBlock(at: planned.startsAt.toLocal()),
              // Its context is on the paper: dark words, also in the dark.
              Expanded(child: Builder(builder: _words)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context) {
    final planned = widget.planned;
    final text = Theme.of(context).textTheme;
    final actions = ref.read(liveActionsProvider);
    final small = FilledButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 18),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          planned.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.2),
        ),
        const SizedBox(height: 6),
        Row(
          spacing: 8,
          children: [
            AuthorAvatar(name: planned.author.name, url: planned.author.avatar, size: 24),
            Expanded(
              child: Text(
                [
                  planned.mine ? tr('You') : planned.author.name,
                  if (planned.waiting > 0) tr('{waiting} waiting', {'waiting': planned.waiting}),
                ].join(', '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: planned.mine
              ? [
                  FilledButton(
                    style: small,
                    onPressed: _busy ? null : widget.onStart,
                    child: Text(tr('Start now')),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: _busy ? null : _callOff,
                    child: Text(tr('Call off')),
                  ),
                ]
              : [
                  if (planned.reminded)
                    FilledButton.icon(
                      style: small.copyWith(
                        backgroundColor: const WidgetStatePropertyAll(Color(0x1F2B211B)),
                        foregroundColor: const WidgetStatePropertyAll(AppTheme.ink),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _run(() => actions.remind(planned, on: false)),
                      icon: const Icon(Icons.check_rounded, size: 20),
                      label: Text(tr('We’ll remind you')),
                    )
                  else
                    FilledButton(
                      style: small,
                      onPressed: _busy ? null : () => _run(() => actions.remind(planned, on: true)),
                      child: Text(tr('Remind me')),
                    ),
                ],
        ),
      ],
    );
  }
}

/// A leaf of a calendar.
class _DateBlock extends StatelessWidget {
  const _DateBlock({required this.at});

  final DateTime at;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '${MaterialLocalizations.of(context).formatFullDate(at)}, '
        '${clock(context, TimeOfDay.fromDateTime(at))}',
    excludeSemantics: true,
    child: Container(
      width: 72,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      decoration: BoxDecoration(color: AppTheme.print, borderRadius: BorderRadius.circular(14)),
      child: Column(
        children: [
          Text(
            shortDay(context, at),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFFC93A2B),
            ),
          ),
          Text(
            '${at.day}',
            style: const TextStyle(
              fontSize: 28,
              height: 1.15,
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              clock(context, TimeOfDay.fromDateTime(at)),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
