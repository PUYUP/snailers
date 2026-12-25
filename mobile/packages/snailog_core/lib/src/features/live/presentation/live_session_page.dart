import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../application/live_providers.dart';
import '../application/live_socket.dart';
import 'live_maker.dart';
import 'live_moments.dart';
import 'live_stage.dart';
import 'live_timeline.dart';

/// A live session on one screen, without scrolling: a stage filling the top with
/// controls floating on it, what the maker is doing now, and a timeline that slides
/// sideways. Watchers follow along over a WebSocket; the maker's stage is a canvas
/// (text, an interval camera, materials).
class LiveSessionPage extends ConsumerStatefulWidget {
  const LiveSessionPage({required this.sessionId, this.momentId, super.key});

  final String sessionId;

  /// The moment a watcher starts at; the newest without one.
  final String? momentId;

  @override
  ConsumerState<LiveSessionPage> createState() => _LiveSessionPageState();
}

class _LiveSessionPageState extends ConsumerState<LiveSessionPage> {
  /// The socket brings changes at once; this only catches what a dropped one missed.
  static const _fallbackEvery = Duration(seconds: 30);
  Timer? _poll;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(_fallbackEvery, (_) {
      if (ref.read(liveSessionProvider(widget.sessionId)).value?.isLive ?? false) {
        ref.invalidate(liveSessionProvider(widget.sessionId));
      }
    });
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(liveSessionProvider(widget.sessionId));
    final live = session.value?.isLive ?? false;
    // Open the socket only while it's live; the count comes from it, or the last load.
    final watching = live ? ref.watch(liveSocketProvider(widget.sessionId)) : null;
    return switch (session) {
      AsyncData(:final value) => Scaffold(
        body: value.mine && value.isLive
            ? _MakerView(session: value, watching: watching ?? value.watching)
            : _WatcherView(
                session: value,
                watching: watching ?? value.watching,
                momentId: widget.momentId,
              ),
      ),
      _ => Scaffold(
        appBar: AppBar(),
        body: AsyncSection(
          value: session,
          onRetry: () => ref.invalidate(liveSessionProvider(widget.sessionId)),
          builder: (_) => const SizedBox.shrink(),
        ),
      ),
    };
  }
}

/// The stage on top, then [below] (the now card, the timeline…) in a column.
class _Layout extends StatelessWidget {
  const _Layout({required this.stage, required this.below, this.stageHeight});

  final Widget stage;
  final List<Widget> below;

  /// The stage's height from the screen's width and height. With it, what's below fills
  /// the rest of the screen (its last child, the timeline, takes what's left).
  final double Function(double width, double height)? stageHeight;

  @override
  Widget build(BuildContext context) {
    final height = stageHeight;
    if (height == null) return _flowing();
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          SizedBox(
            height: height(box.maxWidth, box.maxHeight),
            child: ClipRect(child: stage),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(children: below),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _flowing() => Column(
    children: [
      // Loose: a stage shorter than the room (the camera's viewfinder) lets what's below
      // move up to it; the others fill the room.
      Flexible(child: ClipRect(child: stage)),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: below),
        ),
      ),
    ],
  );
}

class _TimelineCard extends StatelessWidget {
  const _TimelineCard({
    required this.session,
    required this.selected,
    this.onSelect,
    this.fill = false,
  });

  final LiveSessionDetail session;
  final int? selected;
  final ValueChanged<int>? onSelect;

  /// Taking all the height it's given (the rest of the screen), its ruler longer.
  final bool fill;

  Widget _ruler() => LiveTimeline(
    start: session.startedAt,
    entries: session.timeline,
    selected: selected,
    onSelect: onSelect,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = session.timeline.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Text('Timeline', style: theme.textTheme.titleSmall),
                  const Spacer(),
                  Text(
                    count == 1 ? '1 moment' : '$count moments',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (fill) Expanded(child: _ruler()) else SizedBox(height: 84, child: _ruler()),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------ watching ----

class _WatcherView extends StatefulWidget {
  const _WatcherView({required this.session, required this.watching, this.momentId});

  final LiveSessionDetail session;
  final int watching;
  final String? momentId;

  @override
  State<_WatcherView> createState() => _WatcherViewState();
}

class _WatcherViewState extends State<_WatcherView> {
  late int _selected = _first();
  late final _pages = PageController(initialPage: _selected);

  /// Following the newest moment: new ones slide in on their own.
  late bool _following = _selected == _last;
  bool _revealed = false;

  List<TimelineEntry> get _moments => widget.session.timeline;
  int get _last => _moments.isEmpty ? 0 : _moments.length - 1;

  /// Where to start: the moment asked for, if it's still there, or the newest.
  int _first() {
    final asked = _moments.indexWhere((entry) => entry.id == widget.momentId);
    return asked < 0 ? _last : asked;
  }

  @override
  void didUpdateWidget(_WatcherView old) {
    super.didUpdateWidget(old);
    if (_moments.isEmpty) return;
    final target = _following ? _last : _selected.clamp(0, _last);
    if (target != _selected || old.session.timeline.length != _moments.length) {
      _selected = target;
      WidgetsBinding.instance.addPostFrameCallback((_) => _show(target));
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Counts the slides to a chosen moment; the pages passed on the way aren't picked.
  int _slide = 0;
  bool _sliding = false;

  void _paged(int index) {
    if (_sliding) return;
    setState(() {
      _selected = index;
      _following = index == _last;
    });
  }

  Future<void> _slideTo(int index) async {
    final slide = ++_slide;
    _sliding = true;
    await _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
    if (!mounted || slide != _slide) return; // a newer one took over
    _sliding = false;
    // Stopped by a finger on the way: that's the moment on stage now.
    final page = _pages.hasClients ? _pages.page?.round() : null;
    if (page != null && page != _selected) _paged(page);
  }

  void _show(int index) {
    if (!_pages.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      unawaited(_slideTo(index));
    }
  }

  void _go(int index) {
    setState(() {
      _selected = index;
      _following = index == _last;
    });
    _show(index);
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final top = MediaQuery.paddingOf(context).top + 8;
    final blurred = session.sensitive && !session.mine && !_revealed;
    final newer = _last - _selected;
    final current = _moments.isEmpty ? null : _moments[_selected.clamp(0, _last)];
    final theme = Theme.of(context);
    return _Layout(
      stage: Stack(
        fit: StackFit.expand,
        children: [
          if (_moments.isEmpty)
            ColoredBox(
              color: theme.colorScheme.surfaceContainerLow,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(48),
                  child: Text(
                    'Nothing yet. The first photo or note shows here.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
            )
          else
            PageView.builder(
              controller: _pages,
              itemCount: _moments.length,
              onPageChanged: _paged,
              itemBuilder: (context, index) => LiveMoment(
                entry: _moments[index],
                blurred: blurred,
                onReveal: () => setState(() => _revealed = true),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            top: top,
            child: StageTopBar(
              session: session,
              watching: widget.watching,
              leading: StagePill(
                height: 44,
                child: Text('${session.name} · ${session.author.name}'),
              ),
            ),
          ),
          if (session.isLive && newer > 0)
            Positioned(
              top: top + 58,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC62828),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => _go(_last),
                  icon: const Icon(Icons.fiber_manual_record, size: 12),
                  label: Text('Back to live · $newer newer'),
                ),
              ),
            ),
          if (_moments.length > 1) ...[
            Positioned(
              left: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: StageButton(
                  icon: Icons.chevron_left,
                  tooltip: 'Earlier moment',
                  onPressed: _selected > 0 ? () => _go(_selected - 1) : null,
                ),
              ),
            ),
            Positioned(
              right: 10,
              top: 0,
              bottom: 0,
              child: Center(
                child: StageButton(
                  icon: Icons.chevron_right,
                  tooltip: 'Later moment',
                  onPressed: _selected < _last ? () => _go(_selected + 1) : null,
                ),
              ),
            ),
          ],
          if (current != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _Caption(entry: current, position: '${_selected + 1} of ${_moments.length}'),
            ),
        ],
      ),
      below: [
        if (session.isLive && session.status.isNotEmpty) ...[
          NowCard(status: session.status),
          const SizedBox(height: 10),
        ],
        if (session.mine && !session.isLive) ...[
          OutlinedButton(
            onPressed: () => context.push(Routes.item(session.creationId)),
            child: Text(session.finished ? 'Open the creation' : 'Open the draft'),
          ),
          const SizedBox(height: 10),
        ],
        _TimelineCard(
          session: session,
          selected: _moments.isEmpty ? null : _selected,
          onSelect: _go,
        ),
      ],
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.entry, required this.position});

  final TimelineEntry entry;
  final String position;

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    final kind = switch (entry) {
      TimelineEntry(kind: TimelineKindEnumKnown(value: TimelineKindEnumValue.material)) =>
        'Material used',
      TimelineEntry(image: _?) => 'Photo',
      _ => 'Note',
    };
    final text = entry.image == null && kind == 'Note' ? null : entry.note;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(color: stageGlass, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$kind · $time · $position',
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          if (text case final note? when note.isNotEmpty)
            Text(
              note,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------------------- making ----

class _MakerView extends ConsumerStatefulWidget {
  const _MakerView({required this.session, required this.watching});

  final LiveSessionDetail session;
  final int watching;

  @override
  ConsumerState<_MakerView> createState() => _MakerViewState();
}

class _MakerViewState extends ConsumerState<_MakerView> {
  /// The least room left under the stage: the last-action bar, the status, a short
  /// timeline, and the gaps between.
  static const _belowAtLeast = 52.0 + 10 + 60 + 10 + 128 + 22;

  MakerMode _mode = MakerMode.camera;
  bool _busy = false;

  LiveSessionDetail get _session => widget.session;

  Future<void> _do(Future<void> Function(LiveActions actions) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await runAction(context, () => action(ref.read(liveActionsProvider)));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _status() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) =>
          _TextDialog(title: 'What are you doing?', initial: _session.status, hint: 'Gluing washi'),
    );
    if (text != null) await _do((a) => a.setStatus(_session.id, text));
  }

  Future<void> _end() async {
    final choice = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Finish the session?', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                'Publishing ends it and shows your creation. Without photos of its own, '
                'the last timeline photo becomes its cover.',
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Finish & publish'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('End without publishing (keep it as a draft)'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice) {
      LiveSessionDetail? finished;
      await _do((a) async => finished = await a.finish(_session.id));
      if (finished case final done? when mounted) {
        context.pushReplacement(Routes.item(done.creationId));
      }
    } else {
      await _do((a) => a.cancel(_session.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final top = MediaQuery.paddingOf(context).top + 8;
    final photos = [
      for (final entry in session.timeline)
        if (entry.image != null) entry,
    ];
    final lastPhoto = photos.lastOrNull;
    final panelTop = top + 52;
    return _Layout(
      // One height for every mode (the camera's), so switching never moves what's below;
      // the timeline under it takes the rest of the screen.
      stageHeight: (width, height) => makerStageHeight(
        width: width,
        maxHeight: height - _belowAtLeast - MediaQuery.paddingOf(context).bottom,
        top: panelTop,
      ),
      stage: Stack(
        fit: StackFit.expand,
        children: [
          switch (_mode) {
            MakerMode.camera => CameraPanel(
              sessionId: session.id,
              top: panelTop,
              lastPhoto: lastPhoto?.thumbnail,
            ),
            MakerMode.text => TextPanel(sessionId: session.id, top: panelTop),
            MakerMode.material => MaterialPanel(
              sessionId: session.id,
              creationId: session.creationId,
              top: panelTop,
            ),
          },
          Positioned(
            left: 12,
            right: 12,
            top: top,
            child: StageTopBar(
              session: session,
              watching: widget.watching,
              trailing: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF1C2230),
                  minimumSize: const Size(0, 44),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                onPressed: _busy ? null : _end,
                child: const Text('Finish'),
              ),
            ),
          ),
          // In line with Home above them.
          Positioned(
            left: 12,
            top: panelTop + 12,
            child: MakerModes(mode: _mode, onChanged: (mode) => setState(() => _mode = mode)),
          ),
        ],
      ),
      below: [
        LastActionBar(
          session: session,
          // The list opens on what the stage is making now.
          tab: switch (_mode) {
            MakerMode.camera => MomentKind.photo,
            MakerMode.text => MomentKind.note,
            MakerMode.material => MomentKind.material,
          },
        ),
        const SizedBox(height: 10),
        NowCard(
          status: session.status,
          heading: 'Your status · shown to everyone watching',
          onEdit: _status,
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _TimelineCard(
            session: session,
            selected: session.timeline.isEmpty ? null : session.timeline.length - 1,
            fill: true,
          ),
        ),
      ],
    );
  }
}

/// Owns its controller, so it lives until the dialog has animated away.
class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.initial, required this.hint});

  final String title;
  final String initial;
  final String hint;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: 140,
        decoration: InputDecoration(hintText: widget.hint),
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (text) => Navigator.pop(context, text.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, _text.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
