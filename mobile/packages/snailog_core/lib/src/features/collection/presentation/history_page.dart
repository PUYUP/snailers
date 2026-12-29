import 'dart:math' as math;

import 'package:flutter/rendering.dart' show FlexParentData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/list_end.dart';
import '../../../ui/responsive.dart';
import '../../../ui/snail.dart';
import '../../../ui/washi.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'history_pieces.dart';
import 'item_steps.dart';
import '../../../i18n/tr.dart';

/// Everything that happened to an item: a trail from now back to its first day, with a
/// piece of paper for every moment. The snail walks along while the page scrolls, and
/// scrolls the page when it's dragged.
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({required this.itemId, super.key});

  final String itemId;

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

/// Where the snail is on the trail, in the trail's own coordinates.
class _Walk extends ChangeNotifier {
  double at = _HistoryPageState._start;
  double end = _HistoryPageState._start;

  /// What the window shows of the trail.
  double from = 0;
  double seen = 0;
  bool up = false;

  /// Tells also when nothing moved: there may be new stops on the trail.
  void tell() => notifyListeners();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  static const _start = 20.0;
  static const _line = 40.0;
  static const _node = 34.0;

  final _scroll = ScrollController();
  final _walk = _Walk();
  final _trail = GlobalKey();
  final _last = GlobalKey();

  /// The days on the trail with the key of their tape, kept per first event of the day.
  final _days = <(String, GlobalKey)>[];
  final _tapeKeys = <String, GlobalKey>{};
  HistoryKind? _only;

  /// The day the snail is dragged past.
  final _passing = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _walk.dispose();
    _passing.dispose();
    super.dispose();
  }

  RenderBox? get _trailBox => _trail.currentContext?.findRenderObject() as RenderBox?;

  double? _topOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    final trail = _trailBox;
    if (box == null || trail == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: trail).dy;
  }

  void _follow() {
    final trail = _trailBox;
    if (!mounted || trail == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final window = position.context.storageContext.findRenderObject() as RenderBox?;
    if (window == null) return;
    final end = math.max(_start, (_topOf(_last) ?? 0) + _node / 2);
    final longest = position.maxScrollExtent;
    // All of it on one screen: nothing to walk along with.
    final part = longest < 1 ? 1.0 : (position.pixels / longest).clamp(0.0, 1.0);
    final at = _start + (end - _start) * part;
    if ((at - _walk.at).abs() > 0.5) _walk.up = at < _walk.at;
    if (part == 0 || part == 1) _walk.up = part == 1 && longest >= 1;
    final above = trail.localToGlobal(Offset.zero, ancestor: window).dy;
    _walk
      ..at = at
      ..end = end
      ..from = -above
      ..seen = window.size.height - above
      ..tell();
    if (position.extentAfter < 400) {
      // Not while the page is being laid out, nor again and again when one didn't come.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (ref.read(historyProvider(widget.itemId)).value?.goesOn ?? false)) _more();
      });
    }
  }

  void _more() => ref.read(historyProvider(widget.itemId).notifier).loadMore();

  void _drag(DragUpdateDetails details) {
    final longest = _scroll.position.maxScrollExtent;
    // The snail goes down the window by this much while the page goes by.
    final way = math.max(120.0, _walk.end - _start - longest);
    _scroll.jumpTo(
      (_scroll.offset + details.delta.dy * longest / way).clamp(0.0, longest).toDouble(),
    );
    String? day;
    for (final (name, key) in _days) {
      final top = _topOf(key);
      if (day == null || (top != null && top <= _walk.at)) day = name;
    }
    _passing.value = day;
  }

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(historyProvider(widget.itemId));
    final item = ref.watch(itemProvider(widget.itemId)).value;
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    return Scaffold(
      appBar: itemBar(context, title: tr('History')),
      body: DottedPage(
        child: RefreshIndicator(
          onRefresh: () => runAction(
            context,
            () => ref.read(historyProvider(widget.itemId).notifier).startOver(),
          ),
          child: AsyncSection(
            value: events,
            onRetry: () => ref.invalidate(historyProvider(widget.itemId)),
            builder: (page) => NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                _follow();
                return false;
              },
              child: SingleChildScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: readable(
                  context,
                  EdgeInsets.fromLTRB(0, 20, 0, 40 + MediaQuery.paddingOf(context).bottom),
                  max: 560,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _Head(
                        item: item,
                        events: page.items,
                        more: page.hasMore,
                        only: _only,
                        onOnly: (kind) => setState(() => _only = kind),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildTrail(context, page, item),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTrail(BuildContext context, Paged<ItemEvent> page, ItemDetail? item) {
    final theme = Theme.of(context);
    final moments = Moment.group([
      for (final event in page.items)
        if (HistoryKind.of(event) case final kind? when _only == null || kind == _only) event,
      // Where it began is the end of every trail.
      ...page.items.where((event) => HistoryKind.of(event) == null),
    ]);
    _days.clear();
    final stops = <Widget>[];
    for (final (index, moment) in moments.indexed) {
      final day = _dayName(context, moment.at);
      if (_days.lastOrNull?.$1 != day) {
        final turn = _days.length;
        final key = _tapeKeys.putIfAbsent(moment.events.first.id, GlobalKey.new);
        _days.add((day, key));
        stops.add(
          Padding(
            key: key,
            padding: EdgeInsets.only(left: 18, right: 20, top: turn == 0 ? 0 : 14, bottom: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Transform.rotate(
                angle: (turn.isEven ? -1.6 : 1.2) * math.pi / 180,
                child: Semantics(
                  header: true,
                  child: WashiLabel(
                    day,
                    color: _tapes[turn % _tapes.length],
                    pattern: WashiPattern.values[turn % WashiPattern.values.length],
                  ),
                ),
              ),
            ),
          ),
        );
      }
      stops.add(
        _Stop(
          key: ValueKey(moment.events.first.id),
          walk: _walk,
          nodeKey: index == moments.length - 1 ? _last : null,
          kind: moment.kind,
          about: (item, moment.events.length),
          child: HistoryPiece(moment: moment, item: item),
        ),
      );
    }

    return Stack(
      key: _trail,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _TrailPainter(
              walk: _walk,
              x: _line,
              walked: AppTheme.orange.of(context),
              ahead: theme.colorScheme.outline,
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 50,
              child: Padding(
                padding: const EdgeInsets.only(left: 52),
                child: ExcludeSemantics(
                  child: _DragHint(walk: _walk, scroll: _scroll),
                ),
              ),
            ),
            ...stops,
            if (page.hasMore)
              ListEnd(page: page, onMore: _more, padding: const EdgeInsets.fromLTRB(68, 12, 20, 12))
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(68, 4, 20, 0),
                child: Text(
                  tr('Nothing on this trail can be changed or erased.'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        AnimatedBuilder(
          animation: _walk,
          builder: (context, snail) => Positioned(
            left: 0,
            top: _walk.at - 28,
            child: Row(
              children: [
                snail!,
                ValueListenableBuilder(
                  valueListenable: _passing,
                  builder: (_, day, _) =>
                      day == null ? const SizedBox.shrink() : IgnorePointer(child: _Passing(day)),
                ),
              ],
            ),
          ),
          child: GestureDetector(
            key: const ValueKey('trail-snail'),
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: _drag,
            onVerticalDragEnd: (_) => _passing.value = null,
            onVerticalDragCancel: () => _passing.value = null,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox(
                width: 56,
                height: 56,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: ExcludeSemantics(
                      child: AnimatedBuilder(
                        animation: _walk,
                        // Its foot on the line, its head the way it's going.
                        builder: (context, snail) => RotatedBox(
                          quarterTurns: 3,
                          child: Transform.flip(flipX: !_walk.up, child: snail),
                        ),
                        child: const Snail(width: 42),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  static const _tapes = [
    AppTheme.butter,
    AppTheme.rose,
    AppTheme.sage,
    AppTheme.lilac,
    AppTheme.peach,
  ];

  static String _dayName(BuildContext context, DateTime at) {
    final words = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
    return switch (days) {
      0 => tr('Today'),
      1 => tr('Yesterday'),
      _ when at.year == now.year => words.formatMediumDate(at),
      _ => words.formatShortDate(at),
    };
  }
}

/// What it's about, and how much of everything there is to see: each a way to see only that.
class _Head extends StatelessWidget {
  const _Head({
    required this.item,
    required this.events,
    required this.more,
    required this.only,
    required this.onOnly,
  });

  final ItemDetail? item;
  final List<ItemEvent> events;
  final bool more;
  final HistoryKind? only;
  final ValueChanged<HistoryKind?> onOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counts = <HistoryKind, int>{};
    var all = 0;
    for (final event in events) {
      final size = Moment.sizeOf(event);
      all += size;
      if (HistoryKind.of(event) case final kind?) counts[kind] = (counts[kind] ?? 0) + size;
    }
    final kinds = HistoryKind.values.where((kind) => counts.containsKey(kind) || kind == only);
    return TapedSheet(
      tape: AppTheme.sage,
      pattern: WashiPattern.hearts,
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Transform.rotate(
                angle: -4 * math.pi / 180,
                child: Container(
                  width: 62,
                  height: 70,
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                  decoration: const BoxDecoration(color: AppTheme.print, boxShadow: paperShadow),
                  child: item == null
                      ? ColoredBox(color: AppTheme.sand.of(context))
                      : coverOf(item!) ??
                            ItemThumb(photoUrl: null, kind: item!.kind, iconSize: 22, radius: 0),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  item?.name ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _Only(
                  icon: Icons.auto_awesome_outlined,
                  color: AppTheme.sand,
                  label: tr('All'),
                  count: '$all${more ? '+' : ''}',
                  on: only == null,
                  onTap: () => onOnly(null),
                ),
              ),
              for (final kind in kinds) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _Only(
                    icon: kind.icon,
                    color: kind.color,
                    label: kind == HistoryKind.uses && item?.kind == KindEnum.creation
                        ? tr('Materials')
                        : kind.label,
                    count: '${counts[kind] ?? 0}${more ? '+' : ''}',
                    on: only == kind,
                    onTap: () => onOnly(only == kind ? null : kind),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// A sticker that leaves only its own kind on the trail.
class _Only extends StatelessWidget {
  const _Only({
    required this.icon,
    required this.color,
    required this.label,
    required this.count,
    required this.on,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String count;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final text = Theme.of(context).textTheme;
    final color = this.color.of(context);
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: on,
      label: '$label, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: AnimatedSlide(
        offset: Offset(0, on ? -0.05 : 0),
        duration: still ? Duration.zero : const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: color,
            borderRadius: radius,
            border: Border.all(color: on ? AppTheme.ink : color, width: 2),
            boxShadow: on ? paperShadow : const [],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Icon(icon, size: 20, color: AppTheme.ink),
                      const SizedBox(height: 2),
                      Text(
                        count,
                        style: text.titleMedium?.copyWith(
                          color: AppTheme.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        label,
                        style: text.labelSmall?.copyWith(
                          color: AppTheme.ink,
                          fontWeight: on ? FontWeight.w800 : FontWeight.w600,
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

/// One moment on the trail: its mark on the line, which fills when the snail gets there,
/// and its paper, which slides in the first time it's seen. Far off the window it's only as
/// much empty trail: years of moments stay as light as a few.
class _Stop extends StatefulWidget {
  const _Stop({
    required this.walk,
    required this.nodeKey,
    required this.kind,
    required this.about,
    required this.child,
    super.key,
  });

  final _Walk walk;

  /// Where the trail ends: there's always something there to measure.
  final GlobalKey? nodeKey;
  final HistoryKind? kind;

  /// What its paper is made of: another one may be of another height.
  final Object about;
  final Widget child;

  @override
  State<_Stop> createState() => _StopState();
}

class _StopState extends State<_Stop> {
  static const _far = 1200.0;

  bool _shown = false;
  bool _reached = false;

  /// Its height, while it's far away.
  double? _folded;

  @override
  void initState() {
    super.initState();
    widget.walk.addListener(_look);
  }

  @override
  void didUpdateWidget(_Stop old) {
    super.didUpdateWidget(old);
    if (old.about != widget.about) _folded = null;
  }

  @override
  void dispose() {
    widget.walk.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    // Straight in the column that is the trail.
    final top = (box.parentData! as FlexParentData).offset.dy;
    final walk = widget.walk;
    final reached = walk.at + 1 >= top + _HistoryPageState._node / 2;
    final shown = _shown || top + 30 < walk.seen;
    final far =
        widget.nodeKey == null &&
        (top > walk.seen + _far || top + box.size.height < walk.from - _far);
    if (reached != _reached || shown != _shown || far != (_folded != null)) {
      setState(() {
        _reached = reached;
        _shown = shown;
        _folded = far ? box.size.height : null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_folded case final height?) return SizedBox(height: height);
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final color = (widget.kind?.color ?? AppTheme.peach).of(context);
    const node = _HistoryPageState._node;
    return Padding(
      padding: const EdgeInsets.only(right: 20, bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: _HistoryPageState._line - node / 2),
          AnimatedScale(
            key: widget.nodeKey,
            scale: _reached ? 1 : 0.84,
            duration: still ? Duration.zero : const Duration(milliseconds: 420),
            curve: Curves.elasticOut,
            child: AnimatedContainer(
              duration: still ? Duration.zero : const Duration(milliseconds: 200),
              width: node,
              height: node,
              decoration: BoxDecoration(
                color: _reached ? color : colors.surfaceContainerLow,
                shape: BoxShape.circle,
                border: Border.all(
                  color: _reached ? AppTheme.orange.of(context) : colors.outline,
                  width: 2,
                ),
              ),
              child: Icon(
                widget.kind?.icon ?? Icons.flag_outlined,
                size: 17,
                color: _reached ? AppTheme.ink : colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSlide(
              offset: _shown || still ? Offset.zero : const Offset(0.12, 0),
              duration: still ? Duration.zero : const Duration(milliseconds: 420),
              curve: Curves.easeOutBack,
              child: AnimatedOpacity(
                opacity: _shown || still ? 1 : 0,
                duration: still ? Duration.zero : const Duration(milliseconds: 260),
                alwaysIncludeSemantics: true,
                child: widget.child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "drag me", next to the snail while it's still at the start of a long trail.
class _DragHint extends StatelessWidget {
  const _DragHint({required this.walk, required this.scroll});

  final _Walk walk;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: walk,
      builder: (context, hint) {
        final long =
            scroll.hasClients &&
            scroll.position.hasContentDimensions &&
            scroll.position.maxScrollExtent > 300;
        return Visibility(visible: long && walk.at < _HistoryPageState._start + 40, child: hint!);
      },
      child: Align(
        alignment: const Alignment(-1, -0.4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('drag me'), style: AppTheme.handwritten(fontSize: 21, color: color)),
            Icon(Icons.arrow_downward_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}

/// The day the snail is at, while it's dragged.
class _Passing extends StatelessWidget {
  const _Passing(this.day);

  final String day;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.onSurface,
        shape: const StadiumBorder(),
        shadows: paperShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          day,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(color: colors.surface),
        ),
      ),
    );
  }
}

/// The trail: a full line where the snail has been, dashes ahead of it.
class _TrailPainter extends CustomPainter {
  _TrailPainter({required this.walk, required this.x, required this.walked, required this.ahead})
    : super(repaint: walk);

  final _Walk walk;
  final double x;
  final Color walked;
  final Color ahead;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = ahead;
    const start = _HistoryPageState._start;
    for (var y = start; y < walk.end; y += 11) {
      if (y >= walk.at) canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 5, walk.end)), line);
    }
    canvas.drawLine(Offset(x, start), Offset(x, walk.at), line..color = walked);
  }

  @override
  bool shouldRepaint(_TrailPainter old) =>
      old.walk != walk || old.walked != walked || old.ahead != ahead;
}
