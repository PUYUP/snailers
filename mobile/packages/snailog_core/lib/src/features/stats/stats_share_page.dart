import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../theme/app_theme.dart';
import '../../ui/washi.dart';
import '../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/hobbies.dart';
import '../share/share_look.dart';
import '../share/share_studio.dart';
import 'stats_charts.dart' show SpentClock;
import 'stats_page.dart' show Podium;
import 'stats_providers.dart';
import 'stats_words.dart';
import '../../i18n/tr.dart';

enum _Fact {
  time('Time'),
  creations('Creations'),
  favourites('Favourites'),
  streak('Streak'),
  rhythm('Rhythm'),
  likes('Likes'),
  money('Money');

  const _Fact(this._label);

  final String _label;
  String get label => tr(_label);
}

/// The picture to share, as it will be: they choose its paper, its shape and what's on it.
/// Money is off until they ask for it.
class StatsSharePage extends ConsumerStatefulWidget {
  const StatsSharePage({required this.range, required this.stats, super.key});

  final StatsRange range;
  final Stats stats;

  @override
  ConsumerState<StatsSharePage> createState() => _StatsSharePageState();
}

class _StatsSharePageState extends ConsumerState<StatsSharePage> {
  int _paper = 0;
  ShareShape _shape = ShareShape.story;

  late final List<_Fact> _known = [
    for (final fact in _Fact.values)
      if (switch (fact) {
        _Fact.time => widget.stats.minutes > 0,
        _Fact.creations => widget.stats.creations > 0,
        _Fact.favourites => widget.stats.materials.isNotEmpty,
        _Fact.streak => widget.stats.bestStreak > 1,
        _Fact.rhythm => rhythmOf(widget.stats) != null,
        _Fact.likes => widget.stats.likes > 0,
        _Fact.money => widget.stats.purchases > 0,
      })
        fact,
  ];
  late final Set<_Fact> _on = {
    for (final fact in _known)
      if (fact != _Fact.money) fact,
  };

  @override
  Widget build(BuildContext context) => ShareStudio(
    roomy: 760,
    photos: [
      if (_on.contains(_Fact.favourites))
        for (final favourite in widget.stats.materials.take(3)) ?favourite.item.thumbnail,
    ],
    sample: const SnailSample(),
    picture: _Picture(
      look: ref.watch(shareLookProvider),
      shape: _shape,
      paper: sharePapers[_paper],
      range: widget.range,
      stats: widget.stats,
      facts: _on,
      app: ref.watch(hobbyProvider).appName,
      handle: ref.watch(myProfileProvider).value?.handle,
    ),
    options: [
      PaperAndShape(
        paper: _paper,
        shape: _shape,
        onPaper: (paper) => setState(() => _paper = paper),
        onShape: (shape) => setState(() => _shape = shape),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final fact in _known)
            FilterChip(
              label: Text(fact.label),
              selected: _on.contains(fact),
              onSelected: (on) => setState(() {
                // At least one thing to tell.
                if (on) {
                  _on.add(fact);
                } else if (_on.length > 1) {
                  _on.remove(fact);
                }
              }),
            ),
        ],
      ),
    ],
  );
}

/// A page of the scrapbook with the numbers on it. Always light, always the same size.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.look,
    required this.shape,
    required this.paper,
    required this.range,
    required this.stats,
    required this.facts,
    required this.app,
    required this.handle,
  });

  final ShareLook look;
  final ShareShape shape;
  final SharePaper paper;
  final StatsRange range;
  final Stats stats;
  final Set<_Fact> facts;
  final String app;
  final String? handle;

  @override
  Widget build(BuildContext context) => LookPage(
    look: look,
    size: shape.size,
    paper: paper,
    child: Builder(
      builder: (context) => Column(
        children: [
          Text(
            tr('My {hobby}', {'hobby': _hobby(app)}),
            style: AppTheme.handwriting.copyWith(fontSize: 38, color: AppTheme.ink, height: 1),
          ),
          Text(
            periodOf(context, range, stats),
            style: AppTheme.handwriting.copyWith(fontSize: 22, color: AppTheme.ink, height: 1.2),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(width: 308, child: _facts(context)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          LookSignature([app, if (handle case final handle?) '@$handle'].join(' · ')),
        ],
      ),
    ),
  );

  /// "snailog journal": what they do is in the app's name.
  static String _hobby(String app) => tr(app.split(' ').last);

  Widget _facts(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // A post is shorter: everything closer together, no podium.
    final post = shape == ShareShape.post;
    final row = post ? 3 : 2;
    final rhythm = rhythmOf(stats);
    final small = [
      if (facts.contains(_Fact.creations))
        ('${stats.creations}', stats.creations == 1 ? tr('creation') : tr('creations')),
      if (facts.contains(_Fact.streak)) ('${stats.bestStreak}', tr('weeks in a row')),
      if (facts.contains(_Fact.rhythm) && rhythm != null) (rhythm.name, rhythm.when),
      if (facts.contains(_Fact.likes))
        ('${stats.likes}', stats.likes == 1 ? tr('like received') : tr('likes received')),
      if (facts.contains(_Fact.money)) (money(stats, stats.spent), tr('on materials and tools')),
    ];
    Widget sticker(int index, (String, String) fact) => Transform.rotate(
      angle: const [-1.6, 1.4, 1, -1.2, 0.8][index % 5] * math.pi / 180,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.print,
          borderRadius: BorderRadius.circular(16),
          boxShadow: paperShadow,
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                fact.$1,
                style: text.titleLarge?.copyWith(
                  color: AppTheme.ink,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                fact.$2,
                style: text.titleSmall?.copyWith(color: AppTheme.ink, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      spacing: 14,
      children: [
        if (facts.contains(_Fact.time))
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SpentClock(minutes: stats.minutes, size: post ? 76 : 92),
              const SizedBox(width: 14),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        spentTime(stats.minutes),
                        style: text.displaySmall?.copyWith(
                          color: AppTheme.ink,
                          fontSize: 40,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(tr('of making'), style: text.titleMedium?.copyWith(color: AppTheme.ink)),
                  ],
                ),
              ),
            ],
          ),
        for (var i = 0; i < small.length; i += row)
          Row(
            spacing: post ? 8 : 12,
            children: [
              for (var j = i; j < math.min(i + row, small.length); j++)
                Expanded(child: sticker(j, small[j])),
            ],
          ),
        if (facts.contains(_Fact.favourites) && post)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              for (final (index, favourite) in stats.materials.take(3).indexed)
                SizedBox(
                  width: 92,
                  child: Column(
                    children: [
                      Transform.rotate(
                        angle: const [-3, 2, -2][index] * math.pi / 180,
                        child: Container(
                          width: 74,
                          height: 84,
                          padding: const EdgeInsets.fromLTRB(5, 5, 5, 13),
                          decoration: const BoxDecoration(
                            color: AppTheme.print,
                            boxShadow: paperShadow,
                          ),
                          child: ItemThumb(
                            photoUrl: favourite.item.thumbnail,
                            kind: favourite.item.kind,
                            radius: 2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${favourite.creations}× ${favourite.item.name}',
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(
                          color: AppTheme.ink,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        if (facts.contains(_Fact.favourites) && !post) ...[
          Text(
            tr('my favourites'),
            style: AppTheme.handwriting.copyWith(color: AppTheme.ink, height: 1),
          ),
          Podium(top: stats.materials),
        ],
      ],
    );
  }
}
