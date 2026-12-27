import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/preferences.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/snail.dart';
import '../pro/pro_status.dart';
import '../../ui/washi.dart';
import '../../ui/packs/pack.dart';
import '../../i18n/tr.dart';

/// How a shared picture is dressed.
enum ShareLook {
  washi('Washi'),
  polaroid('Polaroid'),
  vintage('Vintage'),
  night('Night');

  const ShareLook(this._label);

  final String _label;
  String get label => tr(_label);

  /// On a sheet of paper in a colour they choose; the others bring their own.
  bool get onPaper => this == washi || this == polaroid;

  /// Comes with snailog PRO.
  bool get pro => this != washi;
}

/// The look used last; kept on this device.
class ShareLookController extends Notifier<ShareLook> {
  static const _key = 'share_look';

  @override
  ShareLook build() {
    final kept = ShareLook.values.asNameMap()[ref.watch(preferencesProvider)?.getString(_key)];
    // Once chosen it stays when they become a member: only to begin with it's one they have.
    return kept == null || (kept.pro && !ref.read(hasEverythingProvider)) ? ShareLook.washi : kept;
  }

  void choose(ShareLook look) {
    state = look;
    ref.read(preferencesProvider)?.setString(_key, look.name);
  }
}

final shareLookProvider = NotifierProvider<ShareLookController, ShareLook>(ShareLookController.new);

/// The picture's size on the page; it's three times that when shared.
enum ShareShape {
  story('Story', Size(360, 640)),
  post('Post', Size(360, 450));

  const ShareShape(this._label, this.size);

  final String _label;
  String get label => tr(_label);
  final Size size;
}

/// The papers to choose from, each with the tape that goes with it.
typedef SharePaper = (Color paper, Color tape);

const List<SharePaper> sharePapers = [
  (AppTheme.butter, Color(0xFFF2937E)),
  (AppTheme.lilac, Color(0xFFF5B63F)),
  (AppTheme.sage, Color(0xFFE5766F)),
  (AppTheme.rose, Color(0xFF8E7BD8)),
  (AppTheme.peach, Color(0xFF6FAFB8)),
];

const _kraft = Color(0xFFC49C73);
const _aged = Color(0xFFF3E7CD);
const _sepia = Color(0xFF5A3D22);
const _midnight = Color(0xFF1E2549);
const _gold = Color(0xFFE9BC58);

/// What a picture lies on, edge to edge, at [size]. Always light but for the night, and the
/// same on every phone whatever its text size.
class LookBackdrop extends StatelessWidget {
  const LookBackdrop({
    required this.look,
    required this.size,
    required this.paper,
    required this.child,
    super.key,
  });

  final ShareLook look;
  final Size size;
  final SharePaper paper;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pack = PackScope.paperAt(context);
    final color = pack?.paper ?? paper.$1.of(context);
    return MediaQuery.withNoTextScaling(
      child: Theme(
        data: switch (look) {
          ShareLook.washi || ShareLook.polaroid => AppTheme.onPaper(context),
          // Their colours are fixed: honey's go with them.
          ShareLook.vintage => AppTheme.light(),
          ShareLook.night => AppTheme.dark(),
        },
        child: Builder(
          builder: (context) => DefaultTextStyle(
            style: Theme.of(context).textTheme.titleMedium!.copyWith(color: inkOf(look)),
            textAlign: TextAlign.center,
            child: SizedBox.fromSize(
              size: size,
              child: CustomPaint(
                painter: switch (look) {
                  ShareLook.washi || ShareLook.polaroid when pack != null => _PackPainter(pack),
                  ShareLook.washi || ShareLook.polaroid => _DotsPainter(color),
                  ShareLook.vintage => const _KraftPainter(),
                  ShareLook.night => const _NightPainter(),
                },
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// For words straight on the backdrop.
  static Color inkOf(ShareLook look) => switch (look) {
    ShareLook.washi || ShareLook.polaroid => AppTheme.ink,
    ShareLook.vintage => const Color(0xFF3E2814),
    ShareLook.night => const Color(0xFFFFF3D6),
  };
}

/// A page of words and numbers in a [look]: written on the paper itself, or on a card
/// lying on it. What's on it always finds light paper under it.
class LookPage extends StatelessWidget {
  const LookPage({
    required this.look,
    required this.size,
    required this.paper,
    required this.child,
    super.key,
  });

  final ShareLook look;
  final Size size;
  final SharePaper paper;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tall = size.height > 500;
    final (_, tape) = paper;
    final inside = Theme(
      data: look.onPaper ? AppTheme.onPaper(context) : AppTheme.light(),
      child: Builder(
        builder: (context) => DefaultTextStyle(
          style: Theme.of(context).textTheme.titleMedium!.copyWith(color: AppTheme.ink),
          textAlign: TextAlign.center,
          child: child,
        ),
      ),
    );
    final around = EdgeInsets.fromLTRB(20, tall ? 34 : 22, 20, tall ? 28 : 18);
    Widget card(BoxDecoration paper, {double turn = 0}) => Padding(
      padding: around,
      child: Transform.rotate(
        angle: turn * math.pi / 180,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(18, tall ? 28 : 18, 18, 16),
          decoration: paper,
          child: inside,
        ),
      ),
    );
    return LookBackdrop(
      look: look,
      size: size,
      paper: paper,
      child: switch (look) {
        ShareLook.washi => Stack(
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
            Padding(padding: EdgeInsets.fromLTRB(26, tall ? 42 : 22, 26, 20), child: inside),
          ],
        ),
        ShareLook.polaroid => Stack(
          children: [
            Positioned.fill(
              child: card(
                const BoxDecoration(color: AppTheme.print, boxShadow: _liftedShadow),
                turn: -1.2,
              ),
            ),
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.only(top: tall ? 20 : 8),
                child: Transform.rotate(
                  angle: -0.06,
                  child: WashiTape(
                    color: tape,
                    pattern: WashiPattern.stripes,
                    width: 112,
                    height: 28,
                  ),
                ),
              ),
            ),
          ],
        ),
        ShareLook.vintage => Padding(
          padding: around,
          child: AgedSheet(
            padding: EdgeInsets.fromLTRB(12, tall ? 20 : 10, 12, 10),
            child: SizedBox.expand(child: inside),
          ),
        ),
        ShareLook.night => card(
          BoxDecoration(
            color: const Color(0xFFFFFAEE),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _gold, width: 4),
          ),
        ),
      },
    );
  }
}

/// A photo as the [look] frames it, [size] without the frame. A polaroid has its [caption]
/// on it.
class FramedPhoto extends StatelessWidget {
  const FramedPhoto({
    required this.look,
    required this.size,
    required this.tape,
    required this.child,
    this.caption,
    this.ages = true,
    super.key,
  });

  final ShareLook look;
  final Size size;
  final Color tape;
  final Widget child;
  final Widget? caption;

  /// Whether it browns in an old album; the snail never does.
  final bool ages;

  /// What the frame adds around the photo.
  static EdgeInsets edge(ShareLook look) => switch (look) {
    ShareLook.washi => const EdgeInsets.all(9),
    ShareLook.polaroid => const EdgeInsets.fromLTRB(13, 13, 13, 66),
    ShareLook.vintage => const EdgeInsets.all(8),
    ShareLook.night => const EdgeInsets.all(12),
  };

  @override
  Widget build(BuildContext context) {
    final photo = SizedBox.fromSize(size: size, child: child);
    Widget strip(WashiPattern pattern, double turn) => Transform.rotate(
      angle: turn,
      child: WashiTape(color: tape, pattern: pattern, width: 104, height: 28),
    );
    return switch (look) {
      ShareLook.washi => Transform.rotate(
        angle: -0.035,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Container(
              padding: edge(look),
              decoration: const BoxDecoration(color: AppTheme.print, boxShadow: _liftedShadow),
              child: photo,
            ),
            Positioned(top: -15, child: strip(WashiPattern.stripes, -0.04)),
            Positioned(right: -30, bottom: 0, child: strip(WashiPattern.hearts, -0.72)),
          ],
        ),
      ),
      ShareLook.polaroid => Transform.rotate(
        angle: 0.04,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Container(
              padding: edge(look).copyWith(bottom: 0),
              decoration: const BoxDecoration(color: AppTheme.print, boxShadow: _liftedShadow),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  photo,
                  SizedBox(
                    width: size.width,
                    height: edge(look).bottom,
                    child: Center(child: caption),
                  ),
                ],
              ),
            ),
            Positioned(top: -15, child: strip(WashiPattern.stripes, -0.1)),
          ],
        ),
      ),
      ShareLook.vintage => CustomPaint(
        foregroundPainter: const _CornersPainter(),
        child: Padding(
          padding: edge(look),
          child: ages ? ColorFiltered(colorFilter: _agedPhoto, child: photo) : photo,
        ),
      ),
      ShareLook.night => Transform.rotate(
        angle: -0.025,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFAEE),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _gold, width: 4),
            boxShadow: const [
              BoxShadow(color: Color(0x40E9BC58), blurRadius: 34),
              BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8)),
            ],
          ),
          child: photo,
        ),
      ),
    };
  }
}

/// The app and who shared it, with the snail. [ink] is the colour of the words.
class LookSignature extends StatelessWidget {
  const LookSignature(this.text, {this.ink = AppTheme.ink, super.key});

  final String text;
  final Color ink;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      const Snail(width: 34),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(color: ink, fontWeight: FontWeight.w800),
        ),
      ),
    ],
  );
}

const _liftedShadow = [BoxShadow(color: Color(0x334A3420), blurRadius: 20, offset: Offset(0, 8))];

/// Browned by the years, some of its own colours left.
const _agedPhoto = ColorFilter.matrix([
  0.5, 0.41, 0.08, 0, 0, //
  0.23, 0.6, 0.1, 0, 0, //
  0.17, 0.38, 0.27, 0, 0, //
  0, 0, 0, 1, 0,
]);

/// An old album's sheet: aged paper with a double line around it.
class AgedSheet extends StatelessWidget {
  const AgedSheet({required this.child, this.padding = const EdgeInsets.all(18), super.key});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: _aged, boxShadow: _liftedShadow),
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: const Color(0xFF9A7A54), width: 1.6)),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF9A7A54), width: 0.7),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    ),
  );
}

class _DotsPainter extends CustomPainter {
  const _DotsPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    const PaperPrintPainter(PaperPrint.dots, ink: AppTheme.ink).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_DotsPainter old) => old.color != color;
}

/// The paper of a pack, edge to edge.
class _PackPainter extends CustomPainter {
  const _PackPainter(this.pack);

  final WashiPack pack;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = pack.paper);
    FaintMotif(pack, step: 60, strength: 0.14).paint(canvas, size);
  }

  @override
  bool shouldRepaint(_PackPainter old) => old.pack != pack;
}

/// Brown wrapping paper with its fibres.
class _KraftPainter extends CustomPainter {
  const _KraftPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _kraft);
    final random = math.Random(7);
    for (var i = 0; i < 260; i++) {
      final from = Offset(random.nextDouble() * size.width, random.nextDouble() * size.height);
      final turn = random.nextDouble() * math.pi;
      canvas.drawLine(
        from,
        from + Offset(math.cos(turn), math.sin(turn)) * (3 + random.nextDouble() * 7),
        Paint()
          ..strokeWidth = 0.8
          ..color = (i.isEven ? Colors.white : _sepia).withValues(alpha: 0.16),
      );
    }
  }

  @override
  bool shouldRepaint(_KraftPainter old) => false;
}

/// A clear night: stars, large and small, and a slice of moon.
class _NightPainter extends CustomPainter {
  const _NightPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sky = Offset.zero & size;
    canvas.drawRect(
      sky,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_midnight, Color(0xFF38407A)],
        ).createShader(sky),
    );
    final random = math.Random(21);
    for (var i = 0; i < 90; i++) {
      final at = Offset(random.nextDouble() * size.width, random.nextDouble() * size.height);
      if (i % 5 == 0) {
        // Not through what's written under the photo.
        final inWords = at.dy > size.height * 0.45 && (at.dx / size.width - 0.5).abs() < 0.4;
        if (inWords) continue;
        canvas.drawPath(_star(at, 3 + random.nextDouble() * 3.5), Paint()..color = _gold);
      } else {
        canvas.drawCircle(
          at,
          0.6 + random.nextDouble() * 0.9,
          Paint()..color = Colors.white.withValues(alpha: 0.35 + random.nextDouble() * 0.45),
        );
      }
    }
  }

  /// Four points, as stars are drawn.
  static Path _star(Offset c, double r) => Path()
    ..moveTo(c.dx, c.dy - r)
    ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
    ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
    ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
    ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r);

  @override
  bool shouldRepaint(_NightPainter old) => false;
}

/// The paper corners a photo is held by in an old album.
class _CornersPainter extends CustomPainter {
  const _CornersPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const leg = 34.0;
    final paper = Paint()..color = const Color(0xFF7A5734);
    final edge = Paint()
      ..color = const Color(0x66F3E7CD)
      ..strokeWidth = 1;
    for (final (corner, dx, dy) in [
      (Offset.zero, 1.0, 1.0),
      (Offset(size.width, 0), -1.0, 1.0),
      (Offset(0, size.height), 1.0, -1.0),
      (Offset(size.width, size.height), -1.0, -1.0),
    ]) {
      canvas
        ..drawPath(
          Path()
            ..moveTo(corner.dx, corner.dy)
            ..relativeLineTo(leg * dx, 0)
            ..lineTo(corner.dx, corner.dy + leg * dy)
            ..close(),
          paper,
        )
        ..drawLine(
          corner + Offset((leg - 6) * dx, 2 * dy),
          corner + Offset(2 * dx, (leg - 6) * dy),
          edge,
        );
    }
  }

  @override
  bool shouldRepaint(_CornersPainter old) => false;
}
