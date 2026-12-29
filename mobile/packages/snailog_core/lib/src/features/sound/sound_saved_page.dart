import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/brand.dart';
import '../../ui/responsive.dart';
import '../live/presentation/live_tab.dart' show duration;
import 'course.dart';
import 'replay.dart';
import 'sound_piece.dart';
import 'sound_source.dart';
import 'sounds.dart';
import 'sound_widgets.dart';
import 'two/arrivals.dart';

/// After a session with sound: it's in the shell now, to be heard right away.
class SoundSavedPage extends ConsumerStatefulWidget {
  const SoundSavedPage(this.sounds, {super.key});

  /// Of one session; in a journal there can be a few pages in it.
  final List<SoundOf> sounds;

  static Route<void> route(List<SoundOf> sounds) =>
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => SoundSavedPage(sounds));

  static Future<void> open(BuildContext context, SoundOf sound) =>
      Navigator.of(context, rootNavigator: true).push<void>(route([sound]));

  @override
  ConsumerState<SoundSavedPage> createState() => _SoundSavedPageState();
}

class _SoundSavedPageState extends ConsumerState<SoundSavedPage>
    with SingleTickerProviderStateMixin {
  late final List<SoundPiece> _pieces = [for (final sound in widget.sounds) ...sound.pieces];
  late final Replay _replay = replayOf(ref, this, Course.excerpts(_pieces));
  late final AppLifecycleListener _seen = AppLifecycleListener(onHide: _replay.pause);

  @override
  void initState() {
    super.initState();
    _seen;
  }

  @override
  void dispose() {
    _seen.dispose();
    _replay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final long = duration(Duration(milliseconds: _pieces.fold(0, (sum, piece) => sum + piece.ms)));
    return Scaffold(
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('Done'))),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: readable(context, const EdgeInsets.fromLTRB(24, 32, 24, 16)),
          children: [
            const Center(child: Shell(size: 76)),
            const SizedBox(height: 14),
            Text(
              tr('Your sound is in the shell'),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              [
                for (final title in {for (final sound in widget.sounds) sound.title}.take(3))
                  if (title.isNotEmpty) title,
                long,
              ].join(' · '),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            SoundCard(_replay),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Icon(Icons.phone_android_rounded, color: colors.primary, size: 22),
                Expanded(
                  child: Text(
                    tr('This recording is only on this phone. Nobody else can hear it.'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// After a session another phone listened to: what it heard is on its way here.
class SoundComingPage extends ConsumerWidget {
  const SoundComingPage(this.about, {super.key});

  final SoundAbout about;

  static Route<void> route(SoundAbout about) =>
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => SoundComingPage(about));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coming = ref.watch(arrivalsProvider).any((log) => log.isOf(about));
    final sound = ref.watch(soundOfProvider(about));
    if (!coming && sound != null) return SoundSavedPage([sound]);
    final theme = Theme.of(context);
    return Scaffold(
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('Done'))),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: readable(context, const EdgeInsets.all(32)),
            child: Column(
              children: [
                const Shell(size: 76),
                const SizedBox(height: 18),
                Text(
                  coming
                      ? tr('Your sound is on its way from the second phone')
                      : tr('Nothing was heard'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                if (coming) ...[
                  const SizedBox(height: 10),
                  Text(
                    tr('You don’t have to wait: it comes by itself, also later.'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 26),
                  LinearProgressIndicator(minHeight: 8, borderRadius: BorderRadius.circular(6)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
