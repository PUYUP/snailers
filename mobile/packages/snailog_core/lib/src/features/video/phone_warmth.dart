import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../core/phone.dart';
import '../../i18n/tr.dart';
import '../../ui/nudge.dart';
import '../live/presentation/live_stage.dart';
import '../live/presentation/live_tab.dart' show duration;
import 'video_list.dart' show sizeText;
import 'video_recorder.dart';
import 'video_trial.dart';

/// The phone is getting hot from the video: a small button that shakes now and then, so what the
/// camera sees stays free, with how many degrees it is. A tap says more. Nothing as long as all is well.
class WarmButton extends ConsumerWidget {
  const WarmButton({super.key});

  static const size = 44.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final warm = ref.watch(videoRecorderProvider.select((now) => now.on && now.warm));
    // While it's tried out all is told, also when nothing is the matter.
    if (AppConfig.videoTrial) ref.watch(videoTrialProvider);
    if (!warm && !AppConfig.videoTrial) return const SizedBox.shrink();
    final (ink, red) = warm
        ? (const Color(0xFF2B211B), const Color(0xFFB3261E))
        : (Colors.white, Colors.white);
    return Semantics(
      liveRegion: warm,
      child: Nudge(
        on: warm,
        every: const Duration(seconds: 6),
        lasts: const Duration(milliseconds: 700),
        builder: (_, moved, child) => Transform.rotate(
          angle: 0.32 * math.sin(moved * 6 * math.pi) * (1 - moved),
          child: child,
        ),
        child: Tooltip(
          message: warm ? tr('This phone is getting hot') : tr('How the phone is doing'),
          child: Material(
            color: warm ? const Color(0xFFFFE5A6) : stageGlass,
            shape: const CircleBorder(),
            elevation: warm ? 2 : 0,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => unawaited(
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const PhoneSheet(),
                ),
              ),
              child: SizedBox.square(
                dimension: size,
                child: ValueListenableBuilder(
                  valueListenable: ref.watch(videoRecorderProvider.notifier).phone,
                  builder: (_, phone, _) => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.device_thermostat_rounded,
                        size: phone?.celsius == null ? 22 : 18,
                        color: red,
                      ),
                      if (phone?.celsius case final celsius?)
                        MediaQuery.withNoTextScaling(
                          child: Text(
                            '${celsius.round()}°',
                            style: TextStyle(
                              color: ink,
                              fontSize: 12,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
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
      ),
    );
  }
}

/// How warm it is, how much room it has left, and what to do about it.
class PhoneSheet extends ConsumerStatefulWidget {
  const PhoneSheet({super.key});

  @override
  ConsumerState<PhoneSheet> createState() => _PhoneSheetState();
}

class _PhoneSheetState extends ConsumerState<PhoneSheet> {
  /// It's looked at every ten seconds while it records; until then, and before that, this.
  PhoneState? _now;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(phoneProvider).state().then((now) {
        if (mounted) setState(() => _now = now);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recorder = ref.watch(videoRecorderProvider.notifier);
    final warm = ref.watch(videoRecorderProvider.select((now) => now.on && now.warm));
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget row(IconData icon, String what, String value, [String? more]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        spacing: 14,
        children: [
          Icon(icon, size: 24, color: theme.colorScheme.primary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(what, style: theme.textTheme.bodyLarge),
                if (more != null) Text(more, style: quiet),
              ],
            ),
          ),
          Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: ValueListenableBuilder(
          valueListenable: recorder.phone,
          builder: (_, seen, _) {
            final phone = seen ?? _now ?? const PhoneState();
            final charging = phone.charging ?? false;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  warm ? tr('This phone is getting hot') : tr('How the phone is doing'),
                  style: theme.textTheme.titleLarge,
                ),
                if (warm) ...[
                  const SizedBox(height: 6),
                  Text(
                    charging
                        ? tr('Unplug the charger, and keep it out of the sun.')
                        : tr('Keep it out of the sun, or pause the video for a while.'),
                    style: theme.textTheme.bodyLarge,
                  ),
                ],
                const SizedBox(height: 10),
                if (phone.celsius case final celsius?)
                  row(
                    Icons.device_thermostat_rounded,
                    tr('Battery temperature'),
                    '${celsius.toStringAsFixed(1)} °C',
                    tr('The video pauses by itself at {degrees} °C', {
                      'degrees': VideoRecorder.battery.$2.round(),
                    }),
                  ),
                if (phone.battery case final battery?)
                  row(
                    charging ? Icons.battery_charging_full_rounded : Icons.battery_full_rounded,
                    tr('Battery'),
                    '$battery%',
                    charging ? tr('Charging') : null,
                  ),
                if (phone.free case final free?)
                  row(
                    Icons.sd_storage_outlined,
                    tr('Room left'),
                    sizeText(free),
                    tr('About {time} of video', {'time': duration(VideoRecorder.fits(free))}),
                  ),
                if (AppConfig.videoTrial)
                  row(Icons.science_outlined, 'Android', 'panas ${phone.heat ?? '–'}/6'),
              ],
            );
          },
        ),
      ),
    );
  }
}
