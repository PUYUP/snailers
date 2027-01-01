import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../application/lasted.dart';
import 'live_timeline.dart';
import 'summary.dart';
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';

/// A photo's width / height: the camera's viewfinder and the stage.
const photoRatio = 3 / 4;

/// The stage on top, then [below] (the now card, the timeline…) in a column.
class StageLayout extends StatelessWidget {
  const StageLayout({
    required this.stage,
    required this.below,
    this.stageHeight,
    this.lastAtLeast,
    super.key,
  });

  final Widget stage;
  final List<Widget> below;

  /// The stage's height from the screen's width and height; [photoRatio] without it. With it, what's below fills
  /// the rest of the screen (its last child, the timeline, takes what's left).
  final double Function(double width, double height)? stageHeight;

  /// Without [stageHeight]: the last child takes the rest of the screen, at least this
  /// much. Null leaves it its own height.
  final double? lastAtLeast;

  @override
  Widget build(BuildContext context) {
    final height = stageHeight;
    if (height == null) return _flowing(context);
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

  Widget _flowing(BuildContext context) => CustomMultiChildLayout(
    delegate: _StageDelegate(
      lastAtLeast: lastAtLeast,
      bottom: 12 + MediaQuery.paddingOf(context).bottom,
    ),
    children: [
      LayoutId(
        id: _Slot.stage,
        child: ClipRect(child: stage),
      ),
      LayoutId(
        id: _Slot.between,
        child: Column(mainAxisSize: MainAxisSize.min, children: below.sublist(0, below.length - 1)),
      ),
      LayoutId(id: _Slot.last, child: below.last),
    ],
  );
}

enum _Slot { stage, between, last }

/// The stage is [photoRatio] like the photos, so they fill it; lower only where the
/// screen has no room for that (a small phone, or one on its side).
class _StageDelegate extends MultiChildLayoutDelegate {
  _StageDelegate({required this.lastAtLeast, required this.bottom});

  final double? lastAtLeast;
  final double bottom;

  static const _side = 12.0;
  static const _gap = 10.0;

  @override
  void performLayout(Size size) {
    final width = math.max(0.0, size.width - _side * 2);
    final loose = BoxConstraints(minWidth: width, maxWidth: width);
    final between = layoutChild(_Slot.between, loose).height;
    final own = lastAtLeast == null ? layoutChild(_Slot.last, loose).height : null;
    final room = math.max(0.0, size.height - _gap - between - (own ?? lastAtLeast!) - bottom);
    final stage = math.min(size.width / photoRatio, room);
    layoutChild(_Slot.stage, BoxConstraints.tight(Size(size.width, stage)));
    final lastTop = stage + _gap + between;
    if (own == null) {
      final rest = math.max(lastAtLeast!, size.height - lastTop - bottom);
      layoutChild(_Slot.last, BoxConstraints.tight(Size(width, rest)));
    }
    positionChild(_Slot.stage, Offset.zero);
    positionChild(_Slot.between, Offset(_side, stage + _gap));
    positionChild(_Slot.last, Offset(_side, lastTop));
  }

  @override
  bool shouldRelayout(_StageDelegate old) => old.lastAtLeast != lastAtLeast || old.bottom != bottom;
}

class TimelineCard extends StatelessWidget {
  const TimelineCard({
    required this.session,
    required this.selected,
    this.onSelect,
    this.fill = false,
    this.summary,
    this.at,
    this.lasted = const Lasted(),
    this.onTime,
    this.running = false,
    super.key,
  });

  /// It goes along with the clock: see [LiveTimeline.running].
  final bool running;

  /// What went on for a while, and a point in that: see [LiveTimeline].
  final Lasted lasted;
  final void Function(String? video, int time)? onTime;

  /// Where it's played, second by second.
  final ValueListenable<DateTime>? at;

  final LiveSessionDetail session;
  final int? selected;
  final ValueChanged<int>? onSelect;

  /// Taking all the height it's given (the rest of the screen), its ruler longer.
  final bool fill;

  /// The least height it needs with [fill] and a [summary]: title, ruler, summary.
  static double atLeast(
    BuildContext context, {
    double summary = SummaryGrid.height,
    Lasted lasted = const Lasted(),
  }) => _rulerAtLeast(lasted) + summary + 26 + MediaQuery.textScalerOf(context).scale(20);

  /// The least height it needs without one, also when something is recorded: its title, the
  /// moments, the row of the recordings, and the clock under it.
  static double bareAtLeast(BuildContext context) =>
      22 + MediaQuery.textScalerOf(context).scale(20) + 46 + LiveTimeline.bandRow + 34;

  static double _rulerAtLeast(Lasted lasted) => lasted.isEmpty ? 84 : 84 + LiveTimeline.bandRow;

  /// How many of each kind, under the ruler.
  final Widget? summary;

  Widget _ruler() => switch (at) {
    null => _rulerAt(null),
    final at => ValueListenableBuilder(valueListenable: at, builder: (_, at, _) => _rulerAt(at)),
  };

  Widget _rulerAt(DateTime? at) => LiveTimeline(
    start: session.startedAt,
    entries: session.timeline,
    selected: selected,
    onSelect: onSelect,
    at: at,
    lasted: lasted,
    onTime: onTime,
    running: running,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = session.timeline.length;
    final card = Card(
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Text(tr('Timeline'), style: theme.textTheme.titleSmall),
                  const Spacer(),
                  Text(
                    count == 1 ? tr('1 moment') : tr('{count} moments', {'count': count}),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (fill)
              Expanded(child: _ruler())
            else
              SizedBox(height: _rulerAtLeast(lasted), child: _ruler()),
            if (summary case final summary?)
              Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 6), child: summary),
          ],
        ),
      ),
    );
    final pack = PackScope.paperAt(context);
    if (pack == null) return card;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        card,
        Positioned(
          left: 0,
          right: 0,
          top: -7,
          child: IgnorePointer(
            child: Center(
              child: Transform.rotate(
                angle: -0.04,
                child: PackStrip(pack.tapes.first, width: 96, height: 22),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
