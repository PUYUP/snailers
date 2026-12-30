import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../../../ui/controls.dart' show FilterTabs;
import '../../../ui/responsive.dart';
import '../../../ui/say.dart';
import '../course.dart';
import '../replay.dart';
import '../sound_piece.dart';
import '../sound_source.dart';
import '../sound_widgets.dart';
import 'excerpts.dart';
import 'sharing.dart';
import 'steps.dart';

/// Which parts of a recording others hear: around every step, each to be heard first and to be
/// left out.
class ExcerptsPage extends ConsumerStatefulWidget {
  const ExcerptsPage(this.sounds, {super.key});

  /// Of one session: in a journal there can be a few pages in it.
  final List<SoundOf> sounds;

  /// True once they're shared.
  static Future<bool> open(BuildContext context, List<SoundOf> sounds) async =>
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => ExcerptsPage(sounds)),
      ) ??
      false;

  @override
  ConsumerState<ExcerptsPage> createState() => _ExcerptsPageState();
}

typedef _Row = ({SoundOf sound, Excerpt excerpt});

class _ExcerptsPageState extends ConsumerState<ExcerptsPage> with TickerProviderStateMixin {
  List<_Row>? _rows;
  final _chosen = <int>{};
  bool _seen = true;
  bool _busy = false;

  /// 0 all of them, 1 those that are chosen, 2 those that aren't.
  int _filter = 0;

  int? _open;
  Replay? _replay;
  late final AppLifecycleListener _life = AppLifecycleListener(onHide: () => _replay?.pause());

  @override
  void initState() {
    super.initState();
    _life;
    unawaited(_find());
  }

  Future<void> _find() async {
    final rows = <_Row>[];
    for (final sound in widget.sounds) {
      var steps = const <SoundStep>[];
      try {
        // Without a connection it isn't always known what was done then.
        final (steps: done, :seen) = await ref.read(stepsOfProvider(sound.about).future);
        steps = done;
        _seen = _seen && seen;
      } on Object catch (error) {
        debugPrint('Shared sounds: without its steps: $error');
      }
      if (!mounted) return;
      final some = excerptsOf(sound, steps);
      _chosen.addAll([for (final n in suggested(some, sound.ms)) rows.length + n]);
      rows.addAll([for (final excerpt in some) (sound: sound, excerpt: excerpt)]);
    }
    setState(() => _rows = rows);
  }

  @override
  void dispose() {
    _life.dispose();
    _replay?.dispose();
    super.dispose();
  }

  void _hear(int index) {
    if (_open == index) {
      final replay = _replay!;
      return replay.playing ? replay.pause() : replay.play();
    }
    final before = _replay;
    setState(() {
      _open = index;
      _replay = replayOf(ref, this, Course.excerpts([_rows![index].excerpt.sound]))..play();
    });
    // Once nothing shows it any more.
    WidgetsBinding.instance.addPostFrameCallback((_) => before?.dispose());
  }

  /// Of each thing that's in it, what's chosen of that.
  List<(SoundAbout, List<SoundPiece>)> get _parts => [
    for (final sound in widget.sounds)
      if ([
            for (final (index, row) in _rows!.indexed)
              if (row.sound == sound && _chosen.contains(index)) row.excerpt,
          ]
          case final own when own.isNotEmpty)
        (sound.about, partsOf(own)),
  ];

  bool get _tooMany =>
      _parts.any((one) => one.$2.length > mostExcerpts || lengthOf(one.$2) > longestExcerpts);

  Future<void> _share() async {
    final (tell, navigator) = (voiceOf(context), Navigator.of(context));
    _replay?.pause();
    setState(() => _busy = true);
    final sharing = ref.read(sharingProvider.notifier);
    try {
      for (final (about, parts) in _parts) {
        await sharing.share(about, parts);
      }
    } on Object catch (error) {
      debugPrint('Shared sounds: $error');
      if (mounted) setState(() => _busy = false);
      return tell(tr('That didn’t work. Try again.'));
    }
    if (navigator.mounted && mounted) navigator.pop(true);
  }

  String _clock(int at) =>
      MaterialLocalizations.of(context)
          .formatTimeOfDay(TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(at)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final rows = _rows;
    if (rows == null) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Choose excerpts'))),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final parts = _parts;
    final long = parts.fold(0, (sum, one) => sum + lengthOf(one.$2));
    final shown = [
      for (var i = 0; i < rows.length; i++)
        if (_filter == 0 || _chosen.contains(i) == (_filter == 1)) i,
    ];
    Widget box(Widget child, {double top = 0}) => SliverPadding(
      padding: readable(context, EdgeInsets.fromLTRB(20, top, 20, 0)),
      sliver: SliverToBoxAdapter(child: child),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Choose excerpts'))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: readable(context, const EdgeInsets.fromLTRB(24, 10, 24, 14)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              FilledButton(
                onPressed: _chosen.isEmpty || _busy || _tooMany ? null : () => unawaited(_share()),
                child: Text(
                  _busy
                      ? tr('One moment…')
                      : tr('Share excerpts ({count})', {'count': _chosen.length}),
                ),
              ),
              Text(
                _tooMany
                    ? tr('At most {count} excerpts, {time} together.', {
                        'count': mostExcerpts,
                        'time': clockText(longestExcerpts),
                      })
                    : tr('The rest of the recording stays yours alone.'),
                textAlign: TextAlign.center,
                style: muted,
              ),
            ],
          ),
        ),
      ),
      body: CustomScrollView(
        slivers: [
          box(
            Text(
              tr(
                'Taken from around every step. Listen first, and turn off what you don’t want to share.',
              ),
              style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          if (!_seen)
            box(
              top: 12,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Icon(Icons.schedule_rounded, size: 21, color: theme.colorScheme.primary),
                  Expanded(
                    child: Text(
                      tr('Others hear them once the page is in the feed.'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          box(top: 14, _Wave(widget.sounds, [for (final (_, some) in parts) ...some], _clock)),
          if (rows.length > 8)
            SliverPadding(
              padding: readable(context, const EdgeInsets.only(top: 14)),
              sliver: SliverToBoxAdapter(
                child: FilterTabs(
                  labels: [tr('All'), tr('Turned on'), tr('Turned off')],
                  counts: [rows.length, _chosen.length, rows.length - _chosen.length],
                  selected: _filter,
                  onSelected: (one) => setState(() => _filter = one),
                ),
              ),
            ),
          box(
            top: 14,
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${tr('Excerpts: {count}', {'count': _chosen.length})} · ${clockText(long)}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    if (_chosen.isNotEmpty) return _chosen.clear();
                    var before = 0;
                    for (final sound in widget.sounds) {
                      final own = [
                        for (final row in rows)
                          if (row.sound == sound) row.excerpt,
                      ];
                      _chosen.addAll([for (final n in suggested(own, sound.ms)) before + n]);
                      before += own.length;
                    }
                  }),
                  child: Text(_chosen.isEmpty ? tr('Choose for me') : tr('Turn all off')),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: readable(context, const EdgeInsets.fromLTRB(12, 4, 12, 24)),
            sliver: SliverList.separated(
              itemCount: shown.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
              itemBuilder: (context, place) {
                final index = shown[place];
                final (:sound, :excerpt) = rows[index];
                final step = excerpt.step;
                final clock = _clock(step.at);
                final name = step.name.isNotEmpty
                    ? step.name
                    : step.what.isNotEmpty
                    ? step.what
                    : clock;
                return _ExcerptRow(
                  key: ValueKey(index),
                  name: name,
                  about: [
                    if (widget.sounds.length > 1 && sound.title.isNotEmpty) sound.title,
                    if (name != clock) clock,
                    clockText(excerpt.ms),
                    if (step.what.isNotEmpty && step.what != name) step.what,
                  ].join(' · '),
                  replay: _open == index ? _replay : null,
                  onPlay: () => _hear(index),
                  chosen: _chosen.contains(index),
                  onChosen: (on) => setState(() => on ? _chosen.add(index) : _chosen.remove(index)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// All that was recorded, and where in it the excerpts are.
class _Wave extends StatelessWidget {
  const _Wave(this.sounds, this.parts, this.clock);

  final List<SoundOf> sounds;
  final List<SoundPiece> parts;
  final String Function(int at) clock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final course = Course.excerpts([for (final sound in sounds) ...sound.pieces]);
    final style = theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    double place(int at) => course.ms == 0 ? 0 : course.positionOf(at) / course.ms;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          children: [
            LayoutBuilder(
              builder: (_, box) => CustomPaint(
                size: Size(box.maxWidth, 48),
                painter: WavePainter(
                  course.wave(WavePainter.fitting(box.maxWidth)),
                  color: colors.primary,
                  rest: colors.primary.withValues(alpha: 0.28),
                  parts: parts.isEmpty
                      ? const [(-2, -2)]
                      : [for (final part in parts) (place(part.began), place(part.ended))],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(clock(course.timeAt(0)), style: style),
                Text(clock(course.timeAt(course.ms)), style: style),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExcerptRow extends StatelessWidget {
  const _ExcerptRow({
    required this.name,
    required this.about,
    required this.replay,
    required this.onPlay,
    required this.chosen,
    required this.onChosen,
    super.key,
  });

  final String name;
  final String about;

  /// While it's the one that's heard.
  final Replay? replay;
  final VoidCallback onPlay;
  final bool chosen;
  final ValueChanged<bool> onChosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final replay = this.replay;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
      child: Row(
        spacing: 14,
        children: [
          if (replay == null)
            IconButton(
              tooltip: tr('Play'),
              style: IconButton.styleFrom(
                backgroundColor: colors.secondaryContainer,
                foregroundColor: colors.onSecondaryContainer,
                fixedSize: const Size.square(48),
              ),
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded, size: 26),
            )
          else
            PlayButton(replay, size: 48),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  about,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Semantics(
            label: name,
            child: Switch(value: chosen, onChanged: onChosen),
          ),
        ],
      ),
    );
  }
}
