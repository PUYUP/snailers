import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/labels.dart';
import '../../collection/presentation/paper_fields.dart' show VisibilityPicker;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import 'live_tab.dart' show duration;
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';
import '../../../ui/net_picture.dart';

const _red = Color(0xFFC93A2B);

/// A session as a print taped to the page. Its photos follow each other, so the page is
/// seen coming together; what was used last is stuck to the corner.
class LiveCard extends StatefulWidget {
  const LiveCard({required this.session, this.index = 0, super.key});

  final LiveSession session;

  /// In the list: no two neighbours look, or move, the same.
  final int index;

  @override
  State<LiveCard> createState() => _LiveCardState();
}

class _LiveCardState extends State<LiveCard> {
  static const _papers = [AppTheme.butter, AppTheme.lilac, AppTheme.sage, AppTheme.peach];
  static const _tapes = [
    (Color(0xFFF2937E), WashiPattern.hearts),
    (Color(0xFFF5B63F), WashiPattern.zigzag),
    (Color(0xFFA08BE0), WashiPattern.dots),
    (Color(0xFF6FAFB8), WashiPattern.stripes),
  ];

  late final Timer _clock;

  /// Counts on; the latest photo stays for two of them.
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(Duration(milliseconds: 2600 + widget.index % 3 * 450), (_) {
      // Not behind another page. The time that went by is told anew as well.
      if (TickerMode.valuesOf(context).enabled) setState(() => _tick++);
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final live = session.isLive;
    // Only its maker has it here then.
    final sight = session.visibility;
    final private = sight == VisibilityEnum.private;
    final closed = private || sight == VisibilityEnum.selected || sight == VisibilityEnum.followers;
    final watched = !private && live && session.watching > 0;
    final photos = session.photos;
    // Its maker knows what's on it.
    final blurred = session.sensitive && !session.mine;
    final still = MediaQuery.disableAnimationsOf(context);
    final last = photos.length - 1;
    final turn = (_tick + last) % (photos.length + 1);
    final current = still || photos.length < 2 ? last : math.min(turn, last);
    final author = switch (session.author.handle) {
      null => session.author.name,
      final handle => '@$handle',
    };
    final ended = session.endedAt ?? session.startedAt;
    final took = duration((live ? DateTime.now() : ended).difference(session.startedAt));
    final ago = timeAgo(context, ended);
    final when = ago == 'now' ? tr('just ended') : tr('ended {ago} ago', {'ago': ago});
    final (tape, pattern) = _tapes[widget.index % _tapes.length];
    final pack = WashiPack.of(session.pack);
    return PackScope(
      pack: pack,
      child: TapedPaper(
        // Colour is for what's going on now; what's over is a print among prints.
        color: live ? _papers[widget.index % _papers.length] : AppTheme.print,
        print: live ? PaperPrint.dots : PaperPrint.plain,
        pack: live && !pack.isEveryday ? pack : null,
        tape: tape,
        pattern: pattern,
        tapeAt: Alignment(widget.index.isEven ? -0.7 : 0.7, -1),
        tilt: widget.index.isEven ? -0.8 : 0.8,
        label: [
          tr('{name} by {author}', {'name': session.name, 'author': author}),
          if (live)
            tr('live for {took}', {'took': took})
          else
            tr('{when}, took {took}', {'when': when, 'took': took}),
          if (closed) private ? tr('private') : sight.label,
          if (watched) tr('{watching} watching', {'watching': session.watching}),
          if (live && session.status.isNotEmpty) session.status,
        ].join(', '),
        onTap: () => context.push(Routes.liveSession(session.id)),
        // The paper stays light in the dark, and so does what's on it.
        child: Theme(
          data: AppTheme.onPaper(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AspectRatio(
                      aspectRatio: 4 / 3,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: photos.isEmpty
                            ? _NoPhoto(session: session)
                            : ImageFiltered(
                                enabled: blurred,
                                imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                                child: LiveSlides(photos: photos, current: current),
                              ),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: live
                          ? LivePill(took: took, tick: _tick)
                          : _Pill(children: [const Icon(Icons.schedule), Text(took)]),
                    ),
                    if (closed || watched)
                      Positioned(
                        right: 10,
                        top: 10,
                        child: _Pill(
                          children: [
                            if (closed) Icon(VisibilityPicker.iconOf(sight)),
                            if (closed && !watched) Text(sight.label),
                            if (watched) ...[
                              const Icon(Icons.visibility_outlined),
                              Text('${session.watching}'),
                            ],
                          ],
                        ),
                      ),
                    if (blurred && photos.isNotEmpty)
                      Positioned.fill(
                        child: Center(
                          child: _Pill(
                            children: [Icon(Icons.visibility_off_outlined), Text(tr('Sensitive'))],
                          ),
                        ),
                      ),
                    if (photos.length > 1)
                      Positioned(
                        left: 14,
                        bottom: 12,
                        child: _Dots(count: photos.length, current: current),
                      ),
                    if (session.materialPhotos.isNotEmpty)
                      Positioned(
                        right: 6,
                        bottom: -14,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final (i, url) in session.materialPhotos.take(4).indexed)
                              _Used(url: url, index: i),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    AuthorAvatar(name: session.author.name, url: session.author.avatar, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      // Its context is on the paper: dark words, also in the dark.
                      child: Builder(builder: (paper) => _words(paper, [author, if (!live) when])),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, List<String> details) {
    final session = widget.session;
    final theme = Theme.of(context);
    // Without a photo they're written large in its place already.
    final status = session.isLive && session.photos.isNotEmpty ? session.status : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          session.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.2),
        ),
        const SizedBox(height: 2),
        Text(
          [
            ...details,
            if (session.materialsUsed > 0)
              tr('{materialsUsed} used', {'materialsUsed': session.materialsUsed}),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        if (status.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '“$status”',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.handwritten(fontSize: 23, color: theme.colorScheme.onSurface),
          ),
        ],
      ],
    );
  }
}

/// The photos on top of each other, up to the [current] one: each fades in over the one
/// before, which is there already.
class LiveSlides extends StatelessWidget {
  const LiveSlides({
    required this.photos,
    required this.current,
    this.fade = const Duration(milliseconds: 700),
    super.key,
  });

  final List<String> photos;
  final int current;
  final Duration fade;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.sand,
    child: Stack(
      fit: StackFit.expand,
      children: [
        for (final (i, url) in photos.indexed)
          AnimatedOpacity(
            opacity: i <= current ? 1 : 0,
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : fade,
            curve: Curves.easeInOut,
            child: Image(
              image: pictureAt(context, url),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
      ],
    ),
  );
}

/// In place of the photos: what the maker is doing, written on a page still empty.
class _NoPhoto extends StatelessWidget {
  const _NoPhoto({required this.session});

  final LiveSession session;

  @override
  Widget build(BuildContext context) {
    final words = session.isLive && session.status.isNotEmpty ? '“${session.status}”' : null;
    return ColoredBox(
      color: const Color(0xFFFFFDF8),
      child: CustomPaint(
        painter: const PaperPrintPainter(PaperPrint.grid),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 44, 24, 30),
            child: words == null
                ? Icon(
                    session.sensitive ? Icons.visibility_off_outlined : Icons.auto_stories_outlined,
                    size: 40,
                    color: AppTheme.ink.withValues(alpha: 0.45),
                  )
                : Text(
                    words,
                    maxLines: 3,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.handwritten(fontSize: 32, color: AppTheme.ink),
                  ),
          ),
        ),
      ),
    );
  }
}

/// LIVE, and for how long; its dot sends out a ring with every [tick].
class LivePill extends StatelessWidget {
  const LivePill({required this.took, this.tick = 0, super.key});

  final String took;
  final int tick;

  @override
  Widget build(BuildContext context) => _Pill(
    color: _red,
    children: [
      _Pulse(tick: tick),
      Text(tr('LIVE')),
      Text(took),
    ],
  );
}

/// A few words on a photo, readable on any.
class _Pill extends StatelessWidget {
  const _Pill({required this.children, this.color = const Color(0xB3241D18)});

  final Color color;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      child: IconTheme(
        data: const IconThemeData(size: 15, color: Colors.white),
        child: DefaultTextStyle.merge(
          style: const TextStyle(
            fontSize: 13,
            height: 1.2,
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: children),
        ),
      ),
    ),
  );
}

/// A white dot that sends out a ring with every [tick].
class _Pulse extends StatelessWidget {
  const _Pulse({required this.tick});

  final int tick;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 10,
    child: TweenAnimationBuilder<double>(
      key: ValueKey(tick),
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 1300),
      curve: Curves.easeOut,
      builder: (_, time, dot) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.white.withValues(alpha: 0.6 * (1 - time)),
              spreadRadius: 7 * time,
            ),
          ],
        ),
        child: dot,
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      ),
    ),
  );
}

/// Which of the photos is showing.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      for (var i = 0; i < count; i++)
        AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          width: i == current ? 18 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: i == current ? 1 : 0.7),
            borderRadius: BorderRadius.circular(3),
            boxShadow: const [BoxShadow(color: Color(0x59241D18), blurRadius: 3)],
          ),
        ),
    ],
  );
}

/// A material or tool, cut out like a sticker.
class _Used extends StatelessWidget {
  const _Used({required this.url, required this.index});

  final String url;
  final int index;

  @override
  Widget build(BuildContext context) => Align(
    widthFactor: 0.82,
    child: Transform.rotate(
      angle: (index.isEven ? -6 : 5) * math.pi / 180,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: AppTheme.sand,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.print, width: 3),
          boxShadow: paperShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Image(
            image: pictureAt(context, url),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
}
