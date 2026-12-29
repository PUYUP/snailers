import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/phone.dart';
import '../../../i18n/dates.dart';
import '../../../i18n/tr.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/collection_widgets.dart' show AsyncSection, runAction;
import '../../kept/errand.dart' show ErrandKind;
import '../../kept/kept_collection.dart';
import '../../live/presentation/planned.dart' show clock, dayWords;
import '../application/notifications_providers.dart';
import '../application/push_line.dart';
import 'ring_switch.dart';

/// "Time to write": whether, at what hour, and on which days.
class WritingReminderChoice extends ConsumerWidget {
  const WritingReminderChoice({super.key});

  /// Over the page someone is on.
  static Future<void> open(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [SilentPhone(), WritingReminderChoice()],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncSection(
    value: ref.watch(writingReminderProvider),
    onRetry: () => ref.invalidate(writingReminderProvider),
    builder: _Choice.new,
  );
}

class _Choice extends ConsumerWidget {
  const _Choice(this.chosen);

  final WritingReminder chosen;

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref, {
    bool? enabled,
    String? time,
    List<int>? days,
    bool? unlessWritten,
  }) => runAction(
    context,
    () => ref
        .read(writingReminderProvider.notifier)
        .choose(enabled: enabled, time: time, days: days, unlessWritten: unlessWritten),
  );

  Future<void> _turn(BuildContext context, WidgetRef ref, bool on) async {
    if (on) unawaited(_askPhone(ref));
    await _choose(context, ref, enabled: on);
  }

  static Future<void> _askPhone(WidgetRef ref) async {
    final line = ref.read(pushLineProvider);
    if (line == null) return;
    try {
      await line.open();
      await line.ask();
    } on Object catch (error) {
      debugPrint('Not asked whether it may ring: $error');
    }
    if (ref.context.mounted) ref.invalidate(mayRingProvider);
  }

  Future<void> _pickTime(BuildContext context, WidgetRef ref) async {
    final picked = await showTimePicker(context: context, initialTime: _timeOf(chosen));
    if (picked == null || !context.mounted) return;
    String two(int number) => '$number'.padLeft(2, '0');
    await _choose(context, ref, time: '${two(picked.hour)}:${two(picked.minute)}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RingSwitch(
          key: const Key('ring-writing'),
          color: AppTheme.butter,
          icon: Icons.edit_note_rounded,
          title: tr('Time to write'),
          body: tr('On the days and at the hour you choose'),
          value: chosen.enabled,
          onChanged: (on) => _turn(context, ref, on),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !chosen.enabled
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 14),
                  child: Column(
                    children: [
                      Semantics(
                        button: true,
                        hint: tr('Change the time'),
                        child: Material(
                          color: colors.surfaceContainerHighest,
                          shape: const StadiumBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const Key('writing-time'),
                            onTap: () => _pickTime(context, ref),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 10),
                              child: Text(
                                clock(context, _timeOf(chosen)),
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _Days(
                        chosen: chosen.days,
                        onChanged: (days) => _choose(context, ref, days: days),
                      ),
                      const SizedBox(height: 4),
                      _Unless(
                        value: chosen.unlessWritten,
                        onChanged: (on) => _choose(context, ref, unlessWritten: on),
                      ),
                      const SizedBox(height: 6),
                      // As much room while the server is asked: nothing jumps.
                      SizedBox(
                        height: MediaQuery.textScalerOf(context).scale(22),
                        child: switch (chosen.nextAt?.toLocal()) {
                          final next? => Text(
                            tr('Next: {day}, {clock}', {
                              'day': dayWords(context, next, DateTime.now()),
                              'clock': clock(context, TimeOfDay.fromDateTime(next)),
                            }),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          // The server rings: it doesn't know of this yet.
                          null when ref.watch(_waitsProvider) => Text(
                            tr('It rings once you’ve been online again.'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          null => null,
                        },
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// Whether what was chosen is still on this phone alone.
final _waitsProvider = Provider.autoDispose<bool>(
  (ref) => ref.watch(
    keptProvider.select(
      (now) => now.acts.any((act) => act.waiting && act.errand?.kind == ErrandKind.writing),
    ),
  ),
);

TimeOfDay _timeOf(WritingReminder chosen) {
  final [hour, minute, ...] = chosen.time.split(':');
  return TimeOfDay(hour: int.parse(hour), minute: int.parse(minute));
}

/// For who doesn't need to hear it once they've written.
class _Unless extends StatelessWidget {
  const _Unless({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      key: const Key('writing-unless'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(value: value, onChanged: (on) => onChanged(on ?? false)),
          Flexible(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 14),
              child: Text(
                tr('Not on a day I already wrote'),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The days of the week, from the one it begins with where they are.
class _Days extends StatelessWidget {
  const _Days({required this.chosen, required this.onChanged});

  /// 1 is Monday.
  final List<int> chosen;
  final ValueChanged<List<int>> onChanged;

  void _turn(int day) {
    final days = {...chosen};
    if (!days.remove(day)) days.add(day);
    // On no day at all is what the switch is for.
    if (days.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    onChanged([...days]..sort());
  }

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            // Of the week as Flutter counts it: 0 is Sunday.
            if ((words.firstDayOfWeekIndex + i) % 7 case final index)
              if (index == 0 ? 7 : index case final day)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: chosen.contains(day),
                    label: weekdayNames[day - 1],
                    excludeSemantics: true,
                    onTap: () => _turn(day),
                    child: InkResponse(
                      key: Key('writing-day-$day'),
                      onTap: () => _turn(day),
                      radius: 26,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: chosen.contains(day)
                                  ? colors.tertiary
                                  : colors.surfaceContainerHighest,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                words.narrowWeekdays[index],
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: chosen.contains(day)
                                      ? colors.onTertiary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ],
      ),
    );
  }
}

/// Said when this phone doesn't let the app ring, whatever is chosen here.
class SilentPhone extends ConsumerStatefulWidget {
  const SilentPhone({super.key});

  @override
  ConsumerState<SilentPhone> createState() => _SilentPhoneState();
}

class _SilentPhoneState extends ConsumerState<SilentPhone> {
  late final AppLifecycleListener _looks;

  @override
  void initState() {
    super.initState();
    // Back from the phone's settings.
    _looks = AppLifecycleListener(onResume: () => ref.invalidate(mayRingProvider));
  }

  @override
  void dispose() {
    _looks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(mayRingProvider).value ?? true) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 28),
      child: TapedSheet(
        color: AppTheme.rose,
        tape: const Color(0xFFE98A9B),
        pattern: WashiPattern.stripes,
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 12),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: AppTheme.ink),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('This phone keeps snailog silent: its notifications are turned off.'),
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: AppTheme.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.ink,
                  padding: EdgeInsets.zero,
                ),
                onPressed: ref.read(phoneProvider).notificationSettings,
                child: Text(tr('Open the phone’s settings')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
