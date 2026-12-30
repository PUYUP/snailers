import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../ui/brand.dart';
import '../../ui/responsive.dart';
import '../../ui/say.dart';
import '../live/presentation/live_tab.dart' show duration;
import 'cloud/cloud.dart';
import 'cloud/where_it_is.dart';
import 'course.dart';
import 'replay.dart';
import 'share/excerpts_page.dart';
import 'share/my_shares.dart';
import 'share/sharing.dart';
import 'share/who_hears.dart';
import 'sound_piece.dart';
import 'sound_source.dart';
import 'sounds.dart';
import 'sound_widgets.dart';
import 'two/arrivals.dart';

/// A recording by itself, and who can hear it: after a session with sound, and whenever that's
/// to be changed.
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

  /// What it belongs to can be seen by others; what was recorded for another phone belongs to
  /// something over there.
  late final _shareable = widget.sounds.every(
    (sound) => sound.about.kind == SoundKind.live || sound.about.kind == SoundKind.page,
  );

  /// What was picked here; null as long as it's what it was.
  Hears? _picked;

  @override
  void initState() {
    super.initState();
    _seen;
  }

  Future<void> _choose() async {
    final (tell, navigator) = (voiceOf(context), Navigator.of(context));
    _replay.pause();
    if (!await ExcerptsPage.open(context, widget.sounds)) return;
    if (mounted) navigator.pop();
    tell(tr('Shared. It’s sent by itself, also when there’s no internet now.'));
  }

  Future<void> _all(List<SoundOf> sounds) async {
    final (tell, navigator) = (voiceOf(context), Navigator.of(context));
    _replay.pause();
    final sharing = ref.read(sharingProvider.notifier);
    for (final sound in sounds) {
      await sharing.shareFull(sound);
    }
    if (mounted) navigator.pop();
    tell(tr('Shared. It’s sent by itself, also when there’s no internet now.'));
  }

  Future<void> _keep({required bool shared}) async {
    final (tell, navigator) = (voiceOf(context), Navigator.of(context));
    if (shared) {
      final sharing = ref.read(sharingProvider.notifier);
      for (final sound in widget.sounds) {
        await sharing.takeBack(sound.about);
      }
      tell(tr('Only you can hear it now.'));
    }
    if (navigator.mounted && mounted) navigator.pop();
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
    final heard = [for (final sound in widget.sounds) ref.watch(heardByProvider(sound.about))];
    final shared = heard.any((by) => by.others);
    final fullNow = heard.any((by) => by.others && by.full);
    final chosen =
        _picked ??
        (fullNow
            ? Hears.all
            : shared
            ? Hears.excerpts
            : Hears.nothing);
    final (may, isThere) = (ref.watch(keepsSoundProvider), ref.watch(soundPlanIsThereProvider));
    // As they are now: they may be on their way to the cloud.
    final sounds = [
      for (final sound in widget.sounds) ref.watch(soundOfProvider(sound.about)) ?? sound,
    ];
    final mine = _shareable ? ref.watch(mySharesProvider).value : null;
    final usedUp = mine != null && !widget.sounds.any((sound) => mine.allows(sound.about));
    return Scaffold(
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (!_shareable)
                FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('Done')))
              else if (chosen == Hears.nothing)
                FilledButton(
                  onPressed: () => unawaited(_keep(shared: shared)),
                  child: Text(tr('Keep it for me')),
                )
              else if (chosen == Hears.all)
                FilledButton(
                  onPressed: may
                      ? () => unawaited(_all(sounds))
                      : () {
                          _replay.pause();
                          seeSoundPlan(context);
                        },
                  child: Text(may ? tr('Share the full session') : tr('See PRO + Recording')),
                )
              else if (usedUp && !shared)
                FilledButton(
                  onPressed: () {
                    _replay.pause();
                    unawaited(context.push(Routes.pro));
                  },
                  child: Text(tr('See PRO')),
                )
              else
                FilledButton(
                  onPressed: () => unawaited(_choose()),
                  child: Text(tr('Choose excerpts')),
                ),
              if (_shareable)
                Text(
                  tr('You can change this at any time.'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                ),
            ],
          ),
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
            WhereItIs(sounds, onLeave: _replay.pause),
            if (_shareable) ...[
              const SizedBox(height: 26),
              WhoHears(
                chosen: chosen,
                long: long,
                full: isThere || fullNow,
                now: heard.where((by) => by.others).firstOrNull,
                mine: mine,
                usedUp: usedUp,
                onChanged: (hears) => setState(() => _picked = hears),
              ),
            ],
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
