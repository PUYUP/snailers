import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;

import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../../ui/brand.dart';
import '../../ui/responsive.dart';
import '../../ui/say.dart';
import '../../ui/search_box.dart';
import '../canvas/canvas_page.dart' show openMakingOf;
import '../live/presentation/live_tab.dart' show duration;
import 'aac.dart';
import 'course.dart';
import 'replay.dart';
import 'sound_piece.dart';
import 'sound_source.dart';
import 'sound_widgets.dart';
import 'sounds.dart';
import 'two/arrivals.dart';
import 'two/room_log.dart';

/// Everything that was recorded, to find again and to hear.
class SoundsPage extends ConsumerStatefulWidget {
  const SoundsPage({super.key});

  @override
  ConsumerState<SoundsPage> createState() => _SoundsPageState();
}

class _SoundsPageState extends ConsumerState<SoundsPage> with TickerProviderStateMixin {
  String _wanted = '';
  SoundKind? _kind;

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
  bool _fits(SoundOf sound) {
    if (_kind != null && sound.about.kind != _kind) return false;
    if (_wanted.isEmpty) return true;
    final words = MaterialLocalizations.of(context);
    final all = '${sound.title} ${_day(sound.at)} ${words.formatFullDate(sound.at)}'.toLowerCase();
    return _wanted.toLowerCase().split(' ').every(all.contains);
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

  Future<void> _share(BuildContext button, SoundOf sound) async {
    final tell = voiceOf(context);
    final box = button.findRenderObject() as RenderBox?;
    final from = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      final store = await ref.read(soundStoreProvider.future);
      final files = [for (final piece in sound.pieces) ?await store.file(piece.id)];
      final folder = await getTemporaryDirectory();
      final day = sound.at.toIso8601String().substring(0, 10);
      final out = File('${folder.path}/snailog-$day.m4a');
      if (await joined(files, out) == null) throw StateError('nothing to share');
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(out.path, mimeType: 'audio/mp4')],
          sharePositionOrigin: from,
        ),
      );
    } on Object catch (error) {
      debugPrint('Sounds: $error');
      tell(tr('Couldn\'t save the recording. Try again.'));
    }
  }

  Future<void> _remove(SoundOf sound) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete this recording?')),
        content: Text(
          tr('It’s only on this phone, so it’s gone for good. What you made stays as it is.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (!(sure ?? false) || !mounted) return;
    if (_open?.about == sound.about) {
      final before = _replay;
      setState(() => _open = _replay = null);
      WidgetsBinding.instance.addPostFrameCallback((_) => before?.dispose());
    }
    await ref.read(soundsProvider.notifier).remove(sound);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = SoundOf.all(ref.watch(soundsProvider).value ?? const []);
    final shown = all.where(_fits).toList();
    final coming = ref.watch(arrivalsProvider);
    final loading = ref.watch(soundsProvider).isLoading && all.isEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Sound recordings'))),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty && coming.isEmpty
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
                if (all.isNotEmpty)
                  SliverPadding(
                    padding: readable(context, const EdgeInsets.fromLTRB(20, 8, 20, 4)),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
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
                                for (final (kind, label) in [
                                  (null, tr('All')),
                                  (SoundKind.live, tr('Live')),
                                  (SoundKind.page, tr('Digital journal')),
                                ])
                                  ChoiceChip(
                                    label: Text(label),
                                    selected: _kind == kind,
                                    onSelected: (_) => setState(() => _kind = kind),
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
                if (shown.isEmpty && all.isNotEmpty)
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
                  padding: readable(context, const EdgeInsets.fromLTRB(12, 4, 12, 32)),
                  sliver: SliverList.separated(
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
                    itemBuilder: (context, index) {
                      final sound = shown[index];
                      final open = _open?.about == sound.about;
                      return _Row(
                        key: ValueKey(sound.about),
                        sound: sound,
                        day: _day(sound.at),
                        replay: open ? _replay : null,
                        onPlay: () => _hear(sound),
                        onOpen: () => _show(sound),
                        onShare: (button) => unawaited(_share(button, sound)),
                        onRemove: () => unawaited(_remove(sound)),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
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

class _Row extends StatelessWidget {
  const _Row({
    required this.sound,
    required this.day,
    required this.replay,
    required this.onPlay,
    required this.onOpen,
    required this.onShare,
    required this.onRemove,
    super.key,
  });

  final SoundOf sound;
  final String day;

  /// While it's open to be heard.
  final Replay? replay;
  final VoidCallback onPlay;
  final VoidCallback onOpen;
  final ValueChanged<BuildContext> onShare;
  final VoidCallback onRemove;

  /// What was made with it is on another phone.
  bool get _elsewhere => switch (sound.about.kind) {
    SoundKind.passing || SoundKind.left => true,
    _ => false,
  };

  String get _where => sound.about.kind != SoundKind.passing
      ? tr('Only on this phone')
      : sound.pieces.every((piece) => piece.sent)
      ? tr('Ready for the main phone')
      : tr('Goes to the main phone once there’s internet');

  @override
  Widget build(BuildContext context) {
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
                        sound.title.isEmpty ? tr('Recording') : sound.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text('$day · ${duration(Duration(milliseconds: sound.ms))}', style: muted),
                      const SizedBox(height: 2),
                      Row(
                        spacing: 6,
                        children: [
                          Icon(Icons.phone_android_rounded, size: 16, color: colors.primary),
                          Flexible(
                            child: Text(
                              _where,
                              maxLines: 1,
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
                Builder(
                  builder: (button) => PopupMenuButton<VoidCallback>(
                    tooltip: tr('More'),
                    onSelected: (what) => what(),
                    itemBuilder: (_) => [
                      if (!_elsewhere)
                        PopupMenuItem(value: onOpen, child: Text(tr('Watch it with the sound'))),
                      PopupMenuItem(
                        value: () => onShare(button),
                        child: Text(tr('Save the sound file')),
                      ),
                      PopupMenuItem(value: onRemove, child: Text(tr('Delete'))),
                    ],
                  ),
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
