import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:snailog_api/api_v1.dart';

import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../collection/presentation/item_steps.dart' show itemBar;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/hobbies.dart';
import 'stats_charts.dart' show SpentClock;
import 'stats_page.dart' show Podium;
import 'stats_providers.dart';
import 'stats_words.dart';

typedef SharePicture = Future<void> Function(Uint8List png, Rect? from);

/// Hands a picture to the phone's own share sheet: Instagram, WhatsApp, or saving it. A
/// browser that can't share downloads it.
final sharePictureProvider = Provider<SharePicture>(
  (_) =>
      (png, from) => SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: 'snailog-stats.png')],
          fileNameOverrides: const ['snailog-stats.png'],
          sharePositionOrigin: from,
        ),
      ),
);

enum _Shape {
  story('Story', Size(360, 640)),
  post('Post', Size(360, 450));

  const _Shape(this.label, this.size);

  final String label;
  final Size size;
}

enum _Fact {
  time('Time'),
  creations('Creations'),
  favourites('Favourites'),
  streak('Streak'),
  rhythm('Rhythm'),
  likes('Likes'),
  money('Money');

  const _Fact(this.label);

  final String label;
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
  static const _papers = [
    (AppTheme.butter, Color(0xFFF2937E)),
    (AppTheme.lilac, Color(0xFFF5B63F)),
    (AppTheme.sage, Color(0xFFE5766F)),
    (AppTheme.rose, Color(0xFF8E7BD8)),
    (AppTheme.peach, Color(0xFF6FAFB8)),
  ];

  final _picture = GlobalKey();
  final _button = GlobalKey();
  int _paper = 0;
  _Shape _shape = _Shape.story;
  bool _busy = false;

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

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      // The photos are part of the picture: not before they're all there.
      await Future.wait([
        if (_on.contains(_Fact.favourites))
          for (final favourite in widget.stats.materials.take(3))
            if (favourite.item.thumbnail case final url?)
              precacheImage(NetworkImage(url), context, onError: (_, _) {}),
      ]);
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _picture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final box = _button.currentContext?.findRenderObject() as RenderBox?;
      await ref.read(sharePictureProvider)(
        data!.buffer.asUint8List(),
        box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    } on Object catch (error, trace) {
      debugPrint('Sharing failed: $error\n$trace');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text("Couldn't share the picture. Try again.")));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (paper, tape) = _papers[_paper];
    return Scaffold(
      appBar: itemBar(context, title: 'Share'),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: readable(context, const EdgeInsets.fromLTRB(20, 4, 20, 14), max: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Center(
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(boxShadow: paperShadow),
                        child: RepaintBoundary(
                          key: _picture,
                          child: _Picture(
                            size: _shape.size,
                            paper: paper,
                            tape: tape,
                            range: widget.range,
                            stats: widget.stats,
                            facts: _on,
                            app: ref.watch(hobbyProvider).appName,
                            handle: ref.watch(myProfileProvider).value?.handle,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (index, (color, _)) in _papers.indexed)
                        Semantics(
                          button: true,
                          selected: index == _paper,
                          label: 'Paper ${index + 1}',
                          child: InkResponse(
                            onTap: () => setState(() => _paper = index),
                            radius: 24,
                            child: Container(
                              width: 30,
                              height: 30,
                              margin: const EdgeInsets.only(right: 6, top: 4, bottom: 4),
                              decoration: BoxDecoration(
                                color: color.of(context),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: index == _paper ? colors.onSurface : colors.outline,
                                  width: index == _paper ? 2.5 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final shape in _Shape.values)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            label: Text(shape.label),
                            showCheckmark: false,
                            selected: shape == _shape,
                            onSelected: (_) => setState(() => _shape = shape),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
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
              const SizedBox(height: 10),
              FilledButton.icon(
                key: _button,
                onPressed: _busy ? null : _share,
                icon: const Icon(Icons.ios_share_rounded),
                label: Text(_busy ? 'Making the picture…' : 'Share'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A page of the scrapbook with the numbers on it. Always light, always the same size.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.size,
    required this.paper,
    required this.tape,
    required this.range,
    required this.stats,
    required this.facts,
    required this.app,
    required this.handle,
  });

  final Size size;
  final Color paper;
  final Color tape;
  final StatsRange range;
  final Stats stats;
  final Set<_Fact> facts;
  final String app;
  final String? handle;

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: Theme(
      data: AppTheme.onPaper(context),
      child: Builder(
        builder: (context) => DefaultTextStyle(
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: AppTheme.ink),
          child: SizedBox.fromSize(
            size: size,
            child: ColoredBox(
              color: paper.of(context),
              child: DottedPage(
                child: Stack(
                  children: [
                    Positioned(
                      left: -18,
                      top: 14,
                      child: Transform.rotate(
                        angle: -0.5,
                        child: WashiTape(color: tape, pattern: WashiPattern.stripes),
                      ),
                    ),
                    Positioned(
                      right: -18,
                      bottom: 16,
                      child: Transform.rotate(
                        angle: -0.5,
                        child: WashiTape(color: tape, pattern: WashiPattern.hearts),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(26, size.height > 500 ? 44 : 22, 26, 20),
                      child: Column(
                        children: [
                          Text(
                            'My ${_hobby(app)}',
                            style: AppTheme.handwriting.copyWith(
                              fontSize: 38,
                              color: AppTheme.ink,
                              height: 1,
                            ),
                          ),
                          Text(
                            periodOf(context, range, stats),
                            style: AppTheme.handwriting.copyWith(
                              fontSize: 22,
                              color: AppTheme.ink,
                              height: 1.2,
                            ),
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
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Snail(width: 34),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  [app, if (handle case final handle?) '@$handle'].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ],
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

  /// "snailog journal": what they do is in the app's name.
  static String _hobby(String app) => app.split(' ').last;

  Widget _facts(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // A post is shorter: everything closer together, no podium.
    final post = size == _Shape.post.size;
    final row = post ? 3 : 2;
    final rhythm = rhythmOf(stats);
    final small = [
      if (facts.contains(_Fact.creations))
        ('${stats.creations}', stats.creations == 1 ? 'creation' : 'creations'),
      if (facts.contains(_Fact.streak)) ('${stats.bestStreak}', 'weeks in a row'),
      if (facts.contains(_Fact.rhythm) && rhythm != null) (rhythm.name, rhythm.when),
      if (facts.contains(_Fact.likes))
        ('${stats.likes}', stats.likes == 1 ? 'like received' : 'likes received'),
      if (facts.contains(_Fact.money)) (money(stats, stats.spent), 'on materials and tools'),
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
                    Text('of making', style: text.titleMedium?.copyWith(color: AppTheme.ink)),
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
            'my favourites',
            style: AppTheme.handwriting.copyWith(color: AppTheme.ink, height: 1),
          ),
          Podium(top: stats.materials),
        ],
      ],
    );
  }
}
