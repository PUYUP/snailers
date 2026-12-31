import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show Share;

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../ui/brand.dart';
import '../../ui/responsive.dart';
import '../../ui/say.dart';
import '../../ui/search_box.dart';
import '../../ui/surely.dart';
import '../canvas/canvas_page.dart' show openMakingOf;
import '../live/presentation/live_tab.dart' show duration;
import 'cloud/cloud.dart';
import 'cloud/where_it_is.dart';
import 'course.dart';
import 'replay.dart';
import 'share/my_shares.dart';
import 'share/sharing.dart';
import 'share/who_hears.dart';
import 'sound_menu.dart';
import 'sound_saved_page.dart';
import 'sound_source.dart';
import 'sound_piece.dart';
import 'sound_widgets.dart';
import 'sounds.dart';
import 'two/arrivals.dart';
import 'two/room_log.dart';

/// Which of them are shown.
enum _Only { all, here, cloud, shared, live, page }

/// A digital journal: its name, and its pages in their order.
typedef SoundsWithin = ({String name, List<String> pages});

/// Everything that was recorded, to find again and to hear.
class SoundsPage extends ConsumerStatefulWidget {
  const SoundsPage({this.within, super.key});

  /// Only those of this journal, with the way to all of them.
  final SoundsWithin? within;

  @override
  ConsumerState<SoundsPage> createState() => _SoundsPageState();
}

class _SoundsPageState extends ConsumerState<SoundsPage> with TickerProviderStateMixin {
  /// The number of each page, in the journal it's about.
  late final Map<SoundAbout, int>? _numbers = switch (widget.within) {
    final within? => {for (final (index, page) in within.pages.indexed) aboutPage(page): index + 1},
    null => null,
  };

  bool _within(SoundAbout about) => _numbers?.containsKey(about) ?? true;

  /// In its journal the number of the page says enough, and it's what it is now.
  String _titled(SoundOf sound) => switch (_numbers?[sound.about]) {
    final number? => tr('Page {number}', {'number': number}),
    null => sound.title,
  };

  String _wanted = '';
  _Only _only = _Only.all;

  /// The one that's open to be heard.
  SoundOf? _open;
  Replay? _replay;
  late final AppLifecycleListener _seen = AppLifecycleListener(onHide: () => _replay?.pause());

  @override
  void initState() {
    super.initState();
    _seen;
  }

  @override
  void dispose() {
    _seen.dispose();
    _replay?.dispose();
    super.dispose();
  }

  void _hear(SoundOf sound) {
    if (_open?.about == sound.about) {
      final replay = _replay!;
      return replay.playing ? replay.pause() : replay.play();
    }
    final before = _replay;
    setState(() {
      _open = sound;
      _replay = replayOf(ref, this, Course.excerpts(sound.pieces))..play();
    });
    // Once nothing shows it any more.
    WidgetsBinding.instance.addPostFrameCallback((_) => before?.dispose());
  }

  String _day(DateTime at) {
    final words = MaterialLocalizations.of(context);
    return DateUtils.isSameDay(at, DateTime.now()) ? tr('Today') : words.formatMediumDate(at);
  }

  /// By its name, or its day as it's written here.
  bool _fits(SoundAbout about, String title, DateTime at) {
    if (_only == _Only.live && about.kind != SoundKind.live) return false;
    if (_only == _Only.page && about.kind != SoundKind.page) return false;
    if (_wanted.isEmpty) return true;
    final words = MaterialLocalizations.of(context);
    final all = '$title ${_day(at)} ${words.formatFullDate(at)}'.toLowerCase();
    return _wanted.toLowerCase().split(' ').every(all.contains);
  }

  /// Heard by others, or to be heard by them once it's sent.
  Set<SoundAbout> _heardByOthers() {
    final wishes = ref.watch(sharingProvider);
    return {...?ref.watch(mySharesProvider).value?.by.keys, for (final wish in wishes) wish.about}
      ..removeAll([
        for (final wish in wishes)
          if (wish.takesBack) wish.about,
      ]);
  }

  /// Of what isn't on this phone the excerpts can still be taken back.
  Future<void> _takeBack(SoundAbout about) async {
    final sure = await surely(
      context,
      grave: true,
      title: tr('Stop sharing this?'),
      action: tr('Stop sharing'),
      points: [
        (Icons.hearing_disabled_rounded, tr('Others can’t hear it any more.')),
        (
          Icons.phonelink_erase_rounded,
          tr('The recording isn’t on this phone, so you can’t share it again from here.'),
        ),
      ],
    );
    if (!sure || !mounted) return;
    final tell = voiceOf(context);
    await ref.read(sharingProvider.notifier).takeBack(about);
    tell(tr('Only you can hear it now.'));
  }

  void _show(SoundOf sound) {
    _replay?.pause();
    switch (sound.about.kind) {
      case SoundKind.live:
        unawaited(context.push(Routes.liveSession(sound.about.id)));
      case SoundKind.page:
        unawaited(openMakingOf(context, sound.about.id));
      case SoundKind.passing || SoundKind.left:
        _hear(sound); // what was made with it is on the other phone
    }
  }

  void _close(SoundOf sound) {
    if (_open?.about != sound.about) return;
    final before = _replay;
    setState(() => _open = _replay = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => before?.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = [
      for (final sound in SoundOf.all(ref.watch(soundsProvider).value ?? const []))
        if (_within(sound.about)) sound,
    ];
    final heard = _heardByOthers();
    final shown = [
      for (final sound in all)
        if (switch (_only) {
              _Only.here => sound.isHere,
              _Only.cloud => sound.partInCloud,
              _Only.shared => heard.contains(sound.about),
              _ => true,
            } &&
            _fits(sound.about, _titled(sound), sound.at))
          sound,
    ];
    final anyInCloud = all.any((sound) => sound.partInCloud);
    final here = {for (final sound in all) sound.about};
    // Recorded on another phone, or before this one was new.
    final away = [
      for (final share in ref.watch(mySharesProvider).value?.all ?? const <Share>[])
        if (MyShares.aboutOf(share) case final about
            when _within(about) && !here.contains(about) && heard.contains(about))
          share,
    ];
    final others = [
      for (final share in away)
        if (_only != _Only.here &&
            _only != _Only.cloud &&
            _fits(MyShares.aboutOf(share), share.title, share.changedAt))
          share,
    ];
    final coming = [
      for (final log in ref.watch(arrivalsProvider))
        if (_numbers == null || _numbers.keys.any(log.isOf)) log,
    ];
    final loading = ref.watch(soundsProvider).isLoading && all.isEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Sound recordings'))),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty && coming.isEmpty && away.isEmpty
          ? const _Nothing()
          : CustomScrollView(
              slivers: [
                if (coming.isNotEmpty)
                  SliverPadding(
                    padding: readable(context, const EdgeInsets.fromLTRB(20, 4, 20, 8)),
                    sliver: SliverList.builder(
                      itemCount: coming.length,
                      itemBuilder: (_, index) => _Coming(
                        coming[index],
                        onForget: () => ref.read(arrivalsProvider.notifier).forget(coming[index]),
                      ),
                    ),
                  ),
                if (all.isNotEmpty || away.isNotEmpty)
                  SliverPadding(
                    padding: readable(context, const EdgeInsets.fromLTRB(20, 8, 20, 4)),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.within case final within?)
                            _Within(within.name)
                          else
                            CloudCard(any: anyInCloud),
                          SearchBox(
                            hint: tr('Search a title or date'),
                            onChanged: (wanted) => setState(() => _wanted = wanted),
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              spacing: 8,
                              children: [
                                for (final (only, label) in [
                                  (_Only.all, tr('All')),
                                  if (anyInCloud) ...[
                                    (_Only.here, tr('On this phone')),
                                    (_Only.cloud, tr('In the cloud')),
                                  ],
                                  (_Only.shared, tr('Shared')),
                                  if (widget.within == null) ...[
                                    (_Only.live, tr('Live')),
                                    (_Only.page, tr('Digital journal')),
                                  ],
                                ])
                                  ChoiceChip(
                                    label: Text(label),
                                    selected: _only == only,
                                    onSelected: (_) => setState(() => _only = only),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${tr('Recordings: {count}', {'count': shown.length})} · '
                            '${duration(Duration(milliseconds: shown.fold(0, (sum, one) => sum + one.ms)))}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (shown.isEmpty && others.isEmpty && (all.isNotEmpty || away.isNotEmpty))
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(tr('Nothing matches'), style: theme.textTheme.bodyLarge),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: readable(context, const EdgeInsets.fromLTRB(12, 4, 12, 0)),
                  sliver: SliverList.separated(
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
                    itemBuilder: (context, index) {
                      final sound = shown[index];
                      final open = _open?.about == sound.about;
                      return _Row(
                        key: ValueKey(sound.about),
                        sound: sound,
                        title: _titled(sound),
                        day: _day(sound.at),
                        replay: open ? _replay : null,
                        onPlay: () => _hear(sound),
                        onOpen: () => _show(sound),
                        onWho: () {
                          _replay?.pause();
                          unawaited(SoundSavedPage.open(context, sound));
                        },
                        onRemove: () =>
                            unawaited(removeSound(context, sound, onSure: () => _close(sound))),
                      );
                    },
                  ),
                ),
                if (others.isNotEmpty)
                  SliverPadding(
                    padding: readable(context, const EdgeInsets.fromLTRB(20, 24, 20, 4)),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        tr('Shared, and not on this phone'),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: readable(context, const EdgeInsets.fromLTRB(20, 0, 8, 32)),
                  sliver: SliverList.separated(
                    itemCount: others.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final share = others[index];
                      return ListTile(
                        key: ValueKey(MyShares.aboutOf(share)),
                        contentPadding: EdgeInsets.zero,
                        title: Text(share.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${_day(share.changedAt)} · ${clockText(share.ms)}'),
                        onTap: () => unawaited(context.push(Routes.feedItem(share.creation))),
                        trailing: TextButton(
                          onPressed: () => unawaited(_takeBack(MyShares.aboutOf(share))),
                          child: Text(tr('Stop sharing')),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

/// Which journal they're of, and that there are more.
class _Within extends StatelessWidget {
  const _Within(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      spacing: 8,
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            heightFactor: 1,
            child: TextButton(
              onPressed: () => unawaited(context.push(Routes.sounds)),
              child: Text(tr('All recordings'), textAlign: TextAlign.end),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(36),
      child: Column(
        spacing: 16,
        children: [
          const Shell(size: 72),
          Text(
            tr(
              'Tap the shell while you’re live or in a digital journal, and the sound of your pens and paper is kept here.',
            ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
      ),
    ),
  );
}

/// What another phone recorded for this one, and isn't here yet.
class _Coming extends StatelessWidget {
  const _Coming(this.log, {required this.onForget});

  final RoomLog log;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(
          spacing: 14,
          children: [
            const SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 3)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (log.title.isNotEmpty)
                    Text(
                      log.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  Text(
                    tr('Comes from the second phone. Open snailog there if it takes long.'),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('Don’t wait for it'),
              onPressed: onForget,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({
    required this.sound,
    required this.title,
    required this.day,
    required this.replay,
    required this.onPlay,
    required this.onOpen,
    required this.onWho,
    required this.onRemove,
    super.key,
  });

  final SoundOf sound;
  final String title;
  final String day;

  /// While it's open to be heard.
  final Replay? replay;
  final VoidCallback onPlay;
  final VoidCallback onOpen;
  final VoidCallback onWho;
  final VoidCallback onRemove;

  /// What was made with it is on another phone.
  bool get _elsewhere => switch (sound.about.kind) {
    SoundKind.passing || SoundKind.left => true,
    _ => false,
  };

  ({IconData icon, String text}) _where(WidgetRef ref) {
    if (sound.about.kind != SoundKind.passing) {
      return whereItIs(
        sound,
        // How far it is changes all the time; that's of interest only while it goes.
        now: sound.goesToCloud ? ref.watch(cloudProvider) : const CloudNow(),
        may: ref.watch(keepsSoundProvider),
      );
    }
    return (
      icon: Icons.phone_android_rounded,
      text: sound.pieces.every((piece) => piece.sent)
          ? tr('Ready for the main phone')
          : tr('Goes to the main phone once there’s internet'),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final by = ref.watch(heardByProvider(sound.about));
    final where = _where(ref);
    final (may, plan) = (ref.watch(keepsSoundProvider), ref.watch(soundPlanIsThereProvider));
    final offers = !_elsewhere && plan && !sound.inCloud && !(sound.goesToCloud && may);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final replay = this.replay;
    return Column(
      children: [
        InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 0, 10),
            child: Row(
              children: [
                if (replay == null)
                  IconButton(
                    tooltip: tr('Play'),
                    style: IconButton.styleFrom(
                      backgroundColor: colors.secondaryContainer,
                      foregroundColor: colors.onSecondaryContainer,
                      fixedSize: const Size.square(50),
                    ),
                    onPressed: onPlay,
                    icon: const Icon(Icons.play_arrow_rounded, size: 28),
                  )
                else
                  PlayButton(replay, size: 50),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.isEmpty ? tr('Recording') : title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text('$day · ${duration(Duration(milliseconds: sound.ms))}', style: muted),
                      const SizedBox(height: 2),
                      for (final (:icon, :text) in [
                        where,
                        if (by.others) (icon: Icons.group_outlined, text: heardByText(by)),
                      ])
                        Row(
                          spacing: 6,
                          children: [
                            Icon(icon, size: 16, color: colors.primary),
                            Flexible(
                              child: Text(
                                text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                SoundMenu(
                  sound,
                  onWatch: _elsewhere ? null : onOpen,
                  onWho: _elsewhere ? null : onWho,
                  offers: offers,
                  onRemove: onRemove,
                ),
              ],
            ),
          ),
        ),
        if (replay != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 16, 12),
            child: Column(
              children: [WaveSlider(replay, height: 44, steps: false), ReplayTimes(replay)],
            ),
          ),
      ],
    );
  }
}
