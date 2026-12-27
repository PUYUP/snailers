import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../../stats/stats_charts.dart' show SpentClock;
import '../../stats/stats_words.dart' show spentTime;
import '../../../i18n/tr.dart';

/// How long a creation took: typed, or added up with the stickers, on a clock that follows.
class TimeTaken extends StatefulWidget {
  const TimeTaken({required this.minutes, required this.onChanged, this.measured = 0, super.key});

  /// 0: not written down.
  final int minutes;
  final ValueChanged<int> onChanged;

  /// What its live session measured, which counts while nothing is written down.
  final int measured;

  static const most = 60000;

  @override
  State<TimeTaken> createState() => _TimeTakenState();
}

class _TimeTakenState extends State<TimeTaken> {
  late final _hours = TextEditingController();
  late final _minutes = TextEditingController();

  int get _typed => ((int.tryParse(_hours.text) ?? 0) * 60 + (int.tryParse(_minutes.text) ?? 0))
      .clamp(0, TimeTaken.most);

  @override
  void initState() {
    super.initState();
    _write(widget.minutes);
  }

  @override
  void didUpdateWidget(TimeTaken old) {
    super.didUpdateWidget(old);
    // Not while it's what they're typing: "90" minutes stays 90 until they're done.
    if (widget.minutes != _typed) _write(widget.minutes);
  }

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  void _write(int minutes) {
    _hours.text = minutes == 0 ? '' : '${minutes ~/ 60}';
    _minutes.text = minutes == 0 ? '' : '${minutes % 60}';
  }

  void _set(int minutes) {
    final kept = minutes.clamp(0, TimeTaken.most);
    _write(kept);
    widget.onChanged(kept);
  }

  Widget _number(ThemeData theme, String unit, String label, TextEditingController controller) {
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Semantics(
              label: label,
              child: TextField(
                key: Key('time-$unit'),
                controller: controller,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                textAlign: TextAlign.center,
                onChanged: (_) => widget.onChanged(_typed),
                style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                decoration: InputDecoration(
                  hintText: '0',
                  hintStyle: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink.withValues(alpha: 0.35),
                  ),
                  filled: true,
                  fillColor: const Color(0x99FFFFFF),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(unit, style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TapedSheet(
    color: AppTheme.butter,
    tape: const Color(0xFFF2937E),
    pattern: WashiPattern.stripes,
    tapeAt: Alignment.topRight,
    // The paper stays light in the dark theme too.
    child: Theme(
      data: AppTheme.onPaper(context),
      child: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          final minutes = widget.minutes;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('How long did it take?'),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: AppTheme.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  SpentClock(
                    minutes: minutes == 0 ? widget.measured : minutes,
                    size: 78,
                    duration: const Duration(milliseconds: 600),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Row(
                      children: [
                        _number(theme, 'h', tr('Hours'), _hours),
                        const SizedBox(width: 12),
                        _number(theme, 'm', tr('Minutes'), _minutes),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (more, name) in const [(15, '+15 m'), (30, '+30 m'), (60, '+1 h')])
                    _Sticker(name, onTap: () => _set(_typed + more)),
                  if (minutes > 0) _Sticker(tr('Clear'), quiet: true, onTap: () => _set(0)),
                ],
              ),
              if (widget.measured > 0) ...[
                const SizedBox(height: 12),
                Text(
                  minutes == 0
                      ? tr(
                          '{spentTime} measured while you were live. Write your own to count that instead.',
                          {'spentTime': spentTime(widget.measured)},
                        )
                      : tr('Counts instead of the {spentTime} measured live.', {
                          'spentTime': spentTime(widget.measured),
                        }),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _Sticker extends StatelessWidget {
  const _Sticker(this.name, {required this.onTap, this.quiet = false});

  final String name;
  final VoidCallback onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 40),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      shape: const StadiumBorder(),
      backgroundColor: quiet ? Colors.transparent : AppTheme.print,
      foregroundColor: AppTheme.ink,
    ),
    child: Text(name),
  );
}
