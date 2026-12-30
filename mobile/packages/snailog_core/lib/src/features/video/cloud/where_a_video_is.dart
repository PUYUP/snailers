import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../../sound/cloud/cloud.dart' show keepsSoundProvider, soundPlanIsThereProvider;
import '../../sound/cloud/where_it_is.dart' show SoundPlanBadge, cloudHours, seeSoundPlan;
import '../video_list.dart' show sizeText;
import '../video_piece.dart';
import 'video_cloud.dart';

/// Where a video is, in a few words.
({IconData icon, String text}) whereAVideoIs(
  VideoTake take, {
  required VideoCloudNow now,
  bool may = true,
}) {
  if (take.goesToCloud && may) {
    return (
      icon: Icons.cloud_upload_outlined,
      text: switch (now.hold) {
        VideoHold.full => tr('Only on this phone: the cloud is full'),
        VideoHold.stuck => tr('Goes to the cloud once there’s internet'),
        VideoHold.wifi => tr('Goes to the cloud once there’s Wi-Fi'),
        VideoHold.recording => tr('Goes to the cloud after recording'),
        _ => switch (now.sending) {
          (take: final id, :final part) when id == take.id => tr(
            'On its way to the cloud: {percent}%',
            {'percent': (part * 100).round()},
          ),
          _ => tr('On its way to the cloud'),
        },
      },
    );
  }
  if (take.isHere) {
    return take.inCloud
        ? (icon: Icons.cloud_done_outlined, text: tr('On this phone and in the cloud'))
        : (icon: Icons.phone_android_rounded, text: tr('Only on this phone'));
  }
  return (icon: Icons.cloud_outlined, text: tr('In the cloud'));
}

/// [whereAVideoIs], as it is now. Nothing for who has no cloud and can't get it.
class WhereAVideoIs extends ConsumerWidget {
  const WhereAVideoIs(this.take, {super.key});

  final VideoTake take;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!take.partInCloud && !ref.watch(soundPlanIsThereProvider)) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.bodySmall;
    final (:icon, :text) = whereAVideoIs(
      take,
      // How far it is changes all the time; that's of interest only while it goes.
      now: take.goesToCloud ? ref.watch(videoCloudProvider) : const VideoCloudNow(),
      may: ref.watch(keepsSoundProvider),
    );
    return Row(
      spacing: 5,
      children: [
        Icon(icon, size: 15, color: style?.color),
        Flexible(
          child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: style),
        ),
      ],
    );
  }
}

/// How much of the cloud the videos take, and what goes there; or what it would be good for.
/// Nothing while nobody can have it.
class VideoCloudCard extends ConsumerWidget {
  const VideoCloudCard(this.takes, {super.key});

  final List<VideoTake> takes;

  /// What's in the cloud goes from this phone.
  Future<void> _free(BuildContext context, WidgetRef ref, List<VideoTake> both, int bytes) async {
    final cloud = ref.read(videoCloudProvider.notifier);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Free up {size} on this phone', {'size': sizeText(bytes)})),
        content: Text(
          tr(
            'These videos are only in the cloud then: {count}. You can still watch them, and get them back whenever you like.',
            {'count': both.length},
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Only from this phone')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    for (final take in both) {
      await cloud.letGo(take);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (now, may) = (ref.watch(videoCloudProvider), ref.watch(keepsSoundProvider));
    final any = takes.any((take) => take.partInCloud);
    if (!any && !ref.watch(soundPlanIsThereProvider)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final both = [
      for (final take in takes)
        if (take.isHere && take.inCloud) take,
    ];
    final bytes = both.fold(0, (sum, take) => sum + take.bytes);
    Widget choice(String text, bool value, ValueChanged<bool> onChanged) => MergeSemantics(
      child: Row(
        spacing: 10,
        children: [
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(alignment: AlignmentDirectional.centerStart, child: SoundPlanBadge()),
            const SizedBox(height: 8),
            Text(
              may || any
                  ? tr('{used} of {most} hours in the cloud', {
                      'used': cloudHours(now.usedMs),
                      'most': cloudHours(now.mostMs),
                    })
                  : tr('Your videos are only on this phone'),
              style: theme.textTheme.titleMedium,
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
            if (may) ...[
              if (now.hold == VideoHold.full)
                Text(tr('It’s full. Take something out to make room.'), style: muted),
              choice(
                tr('Keep every video in the cloud too'),
                now.all,
                (on) => unawaited(ref.read(videoCloudProvider.notifier).keepAll(on: on)),
              ),
              choice(
                tr('Send videos only over Wi-Fi'),
                now.wifiOnly,
                (on) => unawaited(ref.read(videoCloudProvider.notifier).onlyWifi(on: on)),
              ),
            ] else ...[
              Text(
                any
                    ? tr(
                        'PRO + Recording is over. What’s in the cloud stays there: play it and download it whenever you like.',
                      )
                    : tr(
                        'With PRO + Recording they’re still there when the phone is lost or replaced.',
                      ),
                style: muted,
              ),
              if (ref.watch(soundPlanIsThereProvider))
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => seeSoundPlan(context),
                    child: Text(tr('See PRO + Recording')),
                  ),
                ),
            ],
            if (both.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => unawaited(_free(context, ref, both, bytes)),
                  child: Text(tr('Free up {size} on this phone', {'size': sizeText(bytes)})),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
