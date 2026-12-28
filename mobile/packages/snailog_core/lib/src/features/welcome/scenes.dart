import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show StickerEnumValue;

import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import '../../ui/brand.dart';
import '../../ui/packs/motif.dart';
import '../../ui/packs/motifs.dart';
import '../../ui/packs/pack.dart';
import '../../ui/snail.dart';
import '../../ui/stickers.dart';
import '../../ui/washi.dart';
import '../packs/pack_views.dart' show PackPreview;
import '../pro/journal_drawing.dart';

/// How far a part of a scene is, 0 to 1, when the whole is at [t].
double part(double t, double from, double to, [Curve curve = Curves.easeOutCubic]) =>
    curve.transform(((t - from) / (to - from)).clamp(0, 1));

/// Plays once, from when it's first shown; stands finished where motion is turned off.
class _Played extends StatefulWidget {
  const _Played({required this.length, required this.builder, this.onDone});

  final Duration length;
  final Widget Function(BuildContext context, double t) builder;
  final VoidCallback? onDone;

  @override
  State<_Played> createState() => _PlayedState();
}

class _PlayedState extends State<_Played> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: widget.length)
    ..addStatusListener((status) {
      if (status.isCompleted) widget.onDone?.call();
    });
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    MediaQuery.disableAnimationsOf(context) ? _controller.value = 1 : _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) => widget.builder(context, _controller.value),
  );
}

/// The app opens for the first time: the snail crosses the page, washi tape behind it, and
/// the name hops up as it passes.
class OpeningScene extends StatelessWidget {
  const OpeningScene({required this.appName, required this.onDone, super.key});

  final String appName;
  final VoidCallback onDone;

  static const length = Duration(milliseconds: 3400);
  static const _snail = 116.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _Played(
      length: length,
      onDone: onDone,
      builder: (context, t) {
        // In, a look around, and on.
        final middle = (box.maxWidth - _snail) / 2;
        final x =
            -_snail +
            (middle + _snail) * part(t, 0, 0.42, Curves.easeOutSine) +
            (box.maxWidth - middle + 20) * part(t, 0.74, 1, Curves.easeInSine);
        final walking = t < 0.42 || t > 0.74;
        final bob = walking ? math.sin(t * math.pi * 26).abs() * 4 : 0.0;
        final ground = box.maxHeight * 0.56;
        final name = part(t, 0.38, 0.6, Curves.easeOutBack);
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: -10,
              top: ground,
              child: WashiTape(
                color: const Color(0xFFF5B63F),
                pattern: WashiPattern.stripes,
                width: math.max(0, x + 10 + _snail * 0.3),
                height: 22,
              ),
            ),
            Positioned(
              left: x,
              top: ground - _snail * 44 / 58 - bob + 3,
              child: const ExcludeSemantics(child: Snail(width: _snail)),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: box.maxHeight - ground + _snail * 44 / 58 + 34,
              child: Opacity(
                opacity: name.clamp(0, 1),
                child: Transform.translate(
                  offset: Offset(0, 30 * (1 - name)),
                  child: Center(child: Brand(appName, size: 38)),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// The size every scene is drawn at.
const sceneSize = Size(320, 300);

/// Draws at [sceneSize], as large as there's room for. Plays once.
class Scene extends StatelessWidget {
  const Scene({required this.length, required this.builder, super.key});

  final Duration length;
  final Widget Function(BuildContext context, double t) builder;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: MediaQuery.withNoTextScaling(
      child: FittedBox(
        child: SizedBox.fromSize(
          size: sceneSize,
          child: _Played(length: length, builder: builder),
        ),
      ),
    ),
  );
}

/// Stickers rain into a drawer that's full already, and someone keeps count.
class DrawerScene extends StatelessWidget {
  const DrawerScene({super.key});

  static const _stickers = [
    (flowerMotif, Color(0xFFE58AA5), 40.0, 172.0, -14.0),
    (heartMotif, Color(0xFFD8493A), 88.0, 176.0, 10.0),
    (leafMotif, Color(0xFF5E9470), 138.0, 170.0, -8.0),
    (cupMotif, Color(0xFF9A5B32), 186.0, 176.0, 12.0),
    (starMotif, Color(0xFFE2A21E), 234.0, 172.0, -10.0),
    (bunnyMotif, Color(0xFF8D6F5A), 64.0, 134.0, 8.0),
    (sakuraMotif, Color(0xFFE58AA5), 114.0, 130.0, -12.0),
    (cactusMotif, Color(0xFF4E8A5D), 162.0, 134.0, 6.0),
    (moonMotif, Color(0xFF5B62A8), 210.0, 130.0, 14.0),
    (cherryMotif, Color(0xFFC93A2B), 90.0, 92.0, -6.0),
    (ghostMotif, Color(0xFF8A7BC8), 138.0, 88.0, 10.0),
    (balloonMotif, Color(0xFFE0683C), 186.0, 94.0, -12.0),
    (cakeMotif, Color(0xFFD9779A), 138.0, 48.0, -5.0),
  ];

  static const _papers = [
    AppTheme.butter,
    AppTheme.lilac,
    AppTheme.sage,
    AppTheme.rose,
    AppTheme.peach,
  ];

  @override
  Widget build(BuildContext context) => Scene(
    length: const Duration(milliseconds: 2600),
    builder: (context, t) => Stack(
      clipBehavior: Clip.none,
      children: [
        for (final (index, (motif, ink, x, y, turn)) in _stickers.indexed)
          () {
            final fall = part(t, index * 0.05, index * 0.05 + 0.36, Curves.bounceOut);
            return Positioned(
              left: x,
              top: y - 330 * (1 - fall),
              child: Opacity(
                opacity: t <= index * 0.05 ? 0 : 1,
                child: Transform.rotate(
                  angle: (turn + 50 * (1 - fall)) * math.pi / 180,
                  child: _Sticker(motif: motif, ink: ink, paper: _papers[index % 5]),
                ),
              ),
            );
          }(),
        const Positioned(left: 14, right: 14, bottom: 6, height: 92, child: _DrawerFront()),
        // How many that makes.
        Positioned(
          right: 6,
          top: 8,
          child: Transform.scale(
            scale: part(t, 0.08, 0.24, Curves.easeOutBack),
            child: Transform.rotate(
              angle: 0.1,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.print,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: paperShadow,
                ),
                child: Text(
                  '× ${(214 * part(t, 0.1, 0.96, Curves.easeInOut)).round()}',
                  style: AppTheme.handwritten(fontSize: 30, color: AppTheme.ink),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Sticker extends StatelessWidget {
  const _Sticker({required this.motif, required this.ink, required this.paper});

  final Motif motif;
  final Color ink;
  final Color paper;

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 52,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: paper,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.print, width: 3),
      boxShadow: const [BoxShadow(color: Color(0x264A3420), blurRadius: 5, offset: Offset(0, 2))],
    ),
    child: CustomPaint(painter: _MotifPainter(motif, ink)),
  );
}

class _MotifPainter extends CustomPainter {
  const _MotifPainter(this.motif, this.ink);

  final Motif motif;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / Motif.size);
    motif.paint(canvas, ink);
  }

  @override
  bool shouldRepaint(_MotifPainter old) => old.motif != motif || old.ink != ink;
}

class _DrawerFront extends StatelessWidget {
  const _DrawerFront();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFCDA67C),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFF8A5A34), width: 2.4),
      boxShadow: paperShadow,
    ),
    child: Center(
      child: Container(
        width: 96,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFAEC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF8A5A34), width: 2.4),
        ),
        child: Text(
          tr('stickers'),
          style: AppTheme.handwritten(fontSize: 22, height: 1, color: AppTheme.ink),
        ),
      ),
    ),
  );
}

/// A page grows bit by bit, live, and stickers from whoever watches land around it.
class PageScene extends StatelessWidget {
  const PageScene({super.key});

  static const _said = [
    (StickerEnumValue.soCozy, 0.52, Alignment(-1, -0.42)),
    (StickerEnumValue.loveColors, 0.66, Alignment(1, 0.12)),
    (StickerEnumValue.teachMe, 0.8, Alignment(-0.96, 0.74)),
  ];

  @override
  Widget build(BuildContext context) => Scene(
    length: const Duration(milliseconds: 3600),
    builder: (context, t) {
      final step = 1 + (t * 5).floor().clamp(0, 3);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Align(
            child: Transform.rotate(
              angle: 0.03,
              child: Container(
                width: 208,
                height: 284,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.print,
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: paperShadow,
                ),
                // Each piece gets a little press as it's stuck on.
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(step),
                  tween: Tween(begin: t == 1 ? 1 : 1.03, end: 1),
                  duration: const Duration(milliseconds: 260),
                  builder: (context, scale, child) => ClipRect(
                    child: Transform.scale(scale: scale, child: child),
                  ),
                  child: JournalDrawing(step: step),
                ),
              ),
            ),
          ),
          Align(
            alignment: const Alignment(-0.56, -0.95),
            child: Transform.scale(
              scale: part(t, 0.04, 0.14, Curves.easeOutBack),
              child: const _Live(),
            ),
          ),
          for (final (sticker, at, place) in _said)
            Align(
              alignment: place,
              child: Transform.scale(
                scale: part(t, at, at + 0.12, Curves.easeOutBack),
                child: FittedBox(fit: BoxFit.scaleDown, child: WordSticker(sticker)),
              ),
            ),
        ],
      );
    },
  );
}

class _Live extends StatelessWidget {
  const _Live();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xFFC93A2B),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.circle, size: 10, color: Colors.white),
        const SizedBox(width: 6),
        Text(
          tr('LIVE'),
          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

/// A year of pages, dealt out one over the other, each in its own washi.
class YearScene extends StatelessWidget {
  const YearScene({super.key});

  static const _pages = [
    ('sakura', 4, Offset(-54, -78), -9.0),
    ('travel', 8, Offset(52, -8), 7.0),
    ('christmas', 12, Offset(-26, 66), -4.0),
  ];

  @override
  Widget build(BuildContext context) => Scene(
    length: const Duration(milliseconds: 2200),
    builder: (context, t) => Stack(
      clipBehavior: Clip.none,
      children: [
        for (final (index, (pack, month, place, turn)) in _pages.indexed)
          () {
            final dealt = part(t, index * 0.24, index * 0.24 + 0.46, Curves.easeOutBack);
            return Align(
              child: Transform.translate(
                offset: Offset(place.dx + 320 * (1 - dealt), place.dy + 40 * (1 - dealt)),
                child: Transform.rotate(
                  angle: (turn + 24 * (1 - dealt)) * math.pi / 180,
                  child: SizedBox(
                    width: 206,
                    child: PackPreview(
                      pack: WashiPack.all.firstWhere((each) => each.id == pack),
                      caption: monthNames[month - 1],
                    ),
                  ),
                ),
              ),
            );
          }(),
      ],
    ),
  );
}

/// The snail says hello, in the language that's chosen.
class HelloScene extends StatelessWidget {
  const HelloScene({required this.hello, super.key});

  final String hello;

  @override
  Widget build(BuildContext context) => Scene(
    length: const Duration(milliseconds: 900),
    builder: (context, t) => Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 30 - 200 * (1 - part(t, 0, 0.7)),
          bottom: 18,
          child: const Snail(width: 172),
        ),
        Positioned(
          left: 158,
          right: -16,
          top: 34,
          child: Transform.scale(
            scale: part(t, 0.6, 1, Curves.easeOutBack),
            alignment: Alignment.bottomLeft,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, alignment: Alignment.bottomLeft, child: child),
              child: FittedBox(
                key: ValueKey(hello),
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: _Bubble(hello),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
    decoration: const BoxDecoration(
      color: AppTheme.print,
      borderRadius: BorderRadius.only(
        topLeft: Radius.circular(28),
        topRight: Radius.circular(28),
        bottomRight: Radius.circular(28),
        bottomLeft: Radius.circular(4),
      ),
      boxShadow: paperShadow,
    ),
    child: Text(words, style: AppTheme.handwritten(fontSize: 44, color: AppTheme.ink)),
  );
}
