import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show StickerEnum, StickerEnumKnown, StickerEnumValue;

import '../theme/app_theme.dart';
import 'washi.dart' show paperShadow;
import '../i18n/tr.dart';

/// How each sticker looks. A set of words, so nobody can say anything unkind with them.
extension StickerLook on StickerEnumValue {
  String get words => switch (this) {
    StickerEnumValue.soCozy => tr('So cozy!'),
    StickerEnumValue.loveColors => tr('Love the colors'),
    StickerEnumValue.soNeat => tr('So neat!'),
    StickerEnumValue.teachMe => tr('Teach me!'),
    StickerEnumValue.tryingThis => tr('Trying this!'),
    StickerEnumValue.madeMyDay => tr('Made my day'),
  };

  IconData get icon => switch (this) {
    StickerEnumValue.soCozy => Icons.local_cafe_rounded,
    StickerEnumValue.loveColors => Icons.palette_rounded,
    StickerEnumValue.soNeat => Icons.auto_awesome_rounded,
    StickerEnumValue.teachMe => Icons.lightbulb_rounded,
    StickerEnumValue.tryingThis => Icons.content_cut_rounded,
    StickerEnumValue.madeMyDay => Icons.wb_sunny_rounded,
  };

  Color get paper => switch (this) {
    StickerEnumValue.soCozy => AppTheme.peach,
    StickerEnumValue.loveColors => AppTheme.lilac,
    StickerEnumValue.soNeat => AppTheme.sage,
    StickerEnumValue.teachMe => const Color(0xFFCFE6EA),
    StickerEnumValue.tryingThis => AppTheme.rose,
    StickerEnumValue.madeMyDay => AppTheme.butter,
  };

  Color get ink => switch (this) {
    StickerEnumValue.soCozy => const Color(0xFF9A3A22),
    StickerEnumValue.loveColors => const Color(0xFF5B43A8),
    StickerEnumValue.soNeat => const Color(0xFF2F6B3A),
    StickerEnumValue.teachMe => const Color(0xFF1F5B66),
    StickerEnumValue.tryingThis => const Color(0xFFA33A2C),
    StickerEnumValue.madeMyDay => const Color(0xFF7A4A08),
  };

  double get tilt => (index.isEven ? -1 : 1) * (0.04 + index * 0.008);
}

/// Null for one this version of the app doesn't have yet.
StickerEnumValue? knownSticker(StickerEnum sticker) => switch (sticker) {
  StickerEnumKnown(:final value) => value,
  _ => null,
};

/// The sticker itself, cut out with a white edge, its words in handwriting.
class WordSticker extends StatelessWidget {
  const WordSticker(this.sticker, {this.count, this.mine = false, super.key});

  final StickerEnumValue sticker;

  /// How many are stuck on already; nothing for none.
  final int? count;
  final bool mine;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: sticker.tilt,
    child: Container(
      padding: const EdgeInsets.fromLTRB(11, 6, 13, 6),
      decoration: BoxDecoration(
        color: sticker.paper,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: mine ? sticker.ink : AppTheme.print, width: 3),
        boxShadow: paperShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(sticker.icon, size: 20, color: sticker.ink),
          const SizedBox(width: 7),
          Text(
            sticker.words,
            style: AppTheme.handwriting.copyWith(fontSize: 23, height: 1.1, color: sticker.ink),
          ),
          if (count case final count? when count > 0) ...[
            const SizedBox(width: 8),
            Text(
              '$count',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: sticker.ink),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Only its picture: how the ones stuck on show where there's little room.
class MiniSticker extends StatelessWidget {
  const MiniSticker(this.sticker, {super.key});

  final StickerEnumValue sticker;

  static const size = 28.0;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: sticker.tilt * 2,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: sticker.paper,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppTheme.print, width: 2),
        boxShadow: const [
          BoxShadow(color: Color(0x264A3420), blurRadius: 4, offset: Offset(0, 1.5)),
        ],
      ),
      child: Icon(sticker.icon, size: 15, color: sticker.ink),
    ),
  );
}

/// All of them side by side, to choose from.
class StickerSheetPaper extends StatelessWidget {
  const StickerSheetPaper({
    required this.onPick,
    this.counts = const {},
    this.mine = const {},
    super.key,
  });

  final ValueChanged<StickerEnumValue> onPick;
  final Map<StickerEnumValue, int> counts;
  final Set<StickerEnumValue> mine;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 12,
    runSpacing: 14,
    children: [
      for (final sticker in StickerEnumValue.values)
        Semantics(
          button: true,
          selected: mine.contains(sticker),
          label: [sticker.words, if (counts[sticker] case final count?) '$count'].join(', '),
          excludeSemantics: true,
          onTap: () => onPick(sticker),
          child: _Springy(
            onTap: () => onPick(sticker),
            // Big letters make the sticker smaller, not cut off.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: WordSticker(sticker, count: counts[sticker], mine: mine.contains(sticker)),
            ),
          ),
        ),
    ],
  );
}

/// Gives a little under the finger.
class _Springy extends StatefulWidget {
  const _Springy({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Springy> createState() => _SpringyState();
}

class _SpringyState extends State<_Springy> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.onTap,
    onTapDown: (_) => setState(() => _down = true),
    onTapUp: (_) => setState(() => _down = false),
    onTapCancel: () => setState(() => _down = false),
    child: AnimatedScale(
      scale: _down ? 0.88 : 1,
      duration: const Duration(milliseconds: 130),
      curve: Curves.easeOutBack,
      child: widget.child,
    ),
  );
}

/// Stickers from [flying] float up over whatever is under this, swaying, and are gone.
class FlyingStickers extends StatefulWidget {
  const FlyingStickers({required this.flying, super.key});

  final Stream<StickerEnumValue> flying;

  @override
  State<FlyingStickers> createState() => _FlyingStickersState();
}

class _FlyingStickersState extends State<FlyingStickers> {
  static const _most = 14;

  StreamSubscription<StickerEnumValue>? _listening;
  final _up = <({int id, StickerEnumValue sticker, double from})>[];
  final _waiting = <StickerEnumValue>[];
  Timer? _next;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(FlyingStickers old) {
    super.didUpdateWidget(old);
    if (old.flying != widget.flying) _listen();
  }

  void _listen() {
    unawaited(_listening?.cancel());
    _listening = widget.flying.listen((sticker) {
      if (_waiting.length + _up.length >= _most) return;
      _waiting.add(sticker);
      if (_next == null) _letGo();
    });
  }

  /// One at a time, so those sent together don't cover each other.
  void _letGo() {
    _next = null;
    if (!mounted || _waiting.isEmpty) return;
    final id = _count++;
    final sticker = _waiting.removeAt(0);
    // Spread out, never two in a row in the same place.
    setState(() => _up.add((id: id, sticker: sticker, from: (id * 0.37 + 0.1) % 1)));
    _next = Timer(const Duration(milliseconds: 380), _letGo);
  }

  @override
  void dispose() {
    _next?.cancel();
    unawaited(_listening?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            for (final (:id, :sticker, :from) in _up)
              Positioned(
                key: ValueKey(id),
                left: 0,
                right: 0,
                bottom: 0,
                height: box.maxHeight,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 3200),
                  onEnd: () {
                    if (mounted) setState(() => _up.removeWhere((one) => one.id == id));
                  },
                  builder: (_, t, child) {
                    final rise = still ? 0.45 : Curves.easeOut.transform(t);
                    final sway = still ? 0.0 : math.sin(t * math.pi * 3 + id) * 0.09;
                    return Align(
                      alignment: Alignment(
                        (from * 1.7 - 0.85 + sway).clamp(-1, 1),
                        0.72 - rise * 1.45,
                      ),
                      child: Opacity(
                        opacity: (t < 0.08 ? t / 0.08 : (1 - t) / 0.3).clamp(0, 1),
                        child: Transform.scale(
                          scale: still
                              ? 1
                              : 0.6 + 0.4 * Curves.elasticOut.transform(math.min(1, t * 3)),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: Semantics(liveRegion: true, child: WordSticker(sticker)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
