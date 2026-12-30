import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../pro/pro_badge.dart';
import '../sound_piece.dart';
import 'cloud.dart';

/// Where a recording is, in a few words.
({IconData icon, String text}) whereItIs(SoundOf sound, {required CloudNow now, bool may = true}) {
  if (sound.goesToCloud && may) {
    return (
      icon: Icons.cloud_upload_outlined,
      text: switch (now.stop) {
        CloudStop.full => tr('Only on this phone: the cloud is full'),
        CloudStop.stuck => tr('Goes to the cloud once there’s internet'),
        _ => switch (now.sending) {
          final sent? => tr('On its way to the cloud: {percent}%', {
            'percent': (sent * 100).round(),
          }),
          null => tr('On its way to the cloud'),
        },
      },
    );
  }
  if (sound.isHere) {
    return sound.inCloud
        ? (icon: Icons.cloud_done_outlined, text: tr('On this phone and in the cloud'))
        : (icon: Icons.phone_android_rounded, text: tr('Only on this phone'));
  }
  return (icon: Icons.cloud_outlined, text: tr('In the cloud'));
}

/// How many hours that is; a few minutes are a little of one.
String cloudHours(int ms) {
  final hours = ms <= 0 ? 0.0 : math.max(0.1, ms / 3600000);
  return hours >= 10 || hours == hours.roundToDouble()
      ? '${hours.round()}'
      : hours.toStringAsFixed(1);
}

/// To the page of PRO + Sound.
void seeSoundPlan(BuildContext context) => unawaited(context.push(Routes.proSound));

/// Where [sounds] are, with the way to the cloud when they aren't there.
class WhereItIs extends ConsumerWidget {
  const WhereItIs(this.sounds, {this.onLeave, super.key});

  final List<SoundOf> sounds;

  /// Before another page is opened over this one.
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final (now, may) = (ref.watch(cloudProvider), ref.watch(keepsSoundProvider));
    final sound = SoundOf(sounds.first.about, [for (final one in sounds) ...one.pieces]);
    final (:icon, :text) = whereItIs(sound, now: now, may: may);
    final offers =
        sounds.every((one) => Cloud.canBeKept(one.about)) &&
        ref.watch(soundPlanIsThereProvider) &&
        !sound.inCloud &&
        !(sound.goesToCloud && may);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Icon(icon, color: theme.colorScheme.primary, size: 22),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: theme.textTheme.bodyMedium),
              if (offers)
                TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 40),
                  ),
                  onPressed: () {
                    if (!may) {
                      onLeave?.call();
                      return seeSoundPlan(context);
                    }
                    for (final one in sounds) {
                      unawaited(ref.read(cloudProvider.notifier).want(one.about));
                    }
                  },
                  child: Text(tr('Keep it in the cloud too')),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// How much of the cloud is used, and whether everything goes there; or what it would be good
/// for. Nothing while nobody can have it.
class CloudCard extends ConsumerWidget {
  const CloudCard({required this.any, super.key});

  /// Something of theirs is in the cloud.
  final bool any;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (now, may) = (ref.watch(cloudProvider), ref.watch(keepsSoundProvider));
    if (!any && !ref.watch(soundPlanIsThereProvider)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final used = tr('{used} of {most} hours in the cloud', {
      'used': cloudHours(now.usedMs),
      'most': cloudHours(now.mostMs),
    });
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Text(
                    may || any ? used : tr('Your recordings are only on this phone'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SoundPlanBadge(),
              ],
            ),
            if (may || any) ...[
              const SizedBox(height: 10),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: now.mostMs == 0 ? 0 : (now.usedMs / now.mostMs).clamp(0, 1),
                  minHeight: 9,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (may)
              MergeSemantics(
                child: Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: Text(
                        now.stop == CloudStop.full
                            ? tr('It’s full. Take something out to make room.')
                            : tr('Keep every recording in the cloud too'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Switch(
                      value: now.all,
                      onChanged: (on) =>
                          unawaited(ref.read(cloudProvider.notifier).keepAll(on: on)),
                    ),
                  ],
                ),
              )
            else ...[
              Text(
                any
                    ? tr(
                        'PRO + Sound is over. What’s in the cloud stays there: play it and download it whenever you like.',
                      )
                    : tr(
                        'With PRO + Sound they’re still there when the phone is lost or replaced.',
                      ),
                style: muted,
              ),
              if (ref.watch(soundPlanIsThereProvider))
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => seeSoundPlan(context),
                    child: Text(tr('See PRO + Sound')),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Marks what comes with PRO + Sound.
class SoundPlanBadge extends StatelessWidget {
  const SoundPlanBadge({super.key});

  @override
  Widget build(BuildContext context) => const ProBadge(sound: true);
}
