import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/responsive.dart';
import '../../../ui/snail_trail.dart';
import '../../../ui/washi.dart';
import 'collection_widgets.dart';
import 'edit_creation_materials.dart' show UsedMaterial;
import 'labels.dart';

double _turn(double degrees) => degrees * math.pi / 180;

/// The pages of an item: adding it, looking at it or changing it.
enum ItemStep {
  overview('Overview', Icons.sell_outlined),
  basics('Basics', Icons.edit_outlined),
  usedIn('Used in', Icons.auto_stories_outlined),
  purchase('Purchase', Icons.shopping_bag_outlined),
  materials('Materials', Icons.interests_outlined),
  photos('Photos', Icons.photo_camera_outlined),
  sharing('Sharing', Icons.visibility_outlined),
  about('About', Icons.notes_rounded);

  const ItemStep(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The bar over an item: round buttons on the paper.
PreferredSizeWidget itemBar(
  BuildContext context, {
  required String title,
  List<({String tip, IconData icon, VoidCallback onTap})> actions = const [],
  Widget? trailing,
}) {
  final round = IconButton.styleFrom(
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
    fixedSize: const Size.square(44),
  );
  final canPop = ModalRoute.canPopOf(context) ?? false;
  return AppBar(
    toolbarHeight: 64,
    leadingWidth: 72,
    titleSpacing: canPop ? 4 : 20,
    leading: canPop
        ? Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Center(child: BackButton(style: round)),
          )
        : null,
    title: Text(title),
    actions: [
      for (final action in actions) ...[
        IconButton(
          tooltip: action.tip,
          style: round,
          icon: Icon(action.icon),
          onPressed: action.onTap,
        ),
        const SizedBox(width: 8),
      ],
      ?trailing,
      const SizedBox(width: 8),
    ],
  );
}

/// What the label of a material or tool says: how it's doing when that's news, or else how
/// much there is of it.
String stockNote(ItemDetail item, StatusEnum status) {
  if (status == StatusEnum.wanted) return 'On the wishlist';
  if (status != StatusEnum.active) return status.label;
  if (item.kind == KindEnum.durable) {
    return item.timesUsed == 0 ? '' : UsedMaterial.times(item.timesUsed);
  }
  return '${item.parts.fold(0, (sum, part) => sum + part.quantity)} left';
}

/// The cover, for on the label.
Widget? coverOf(ItemDetail item) => switch (item.photos.firstOrNull) {
  null => null,
  final photo => ItemThumb(photoUrl: photo.thumbnail, kind: item.kind, radius: 0),
};

/// The trail, the hanging [label] and the page of the [current] step, which slides in from
/// the side it lies on.
class StepBody extends StatelessWidget {
  const StepBody({
    required this.steps,
    required this.current,
    required this.forward,
    required this.onGoTo,
    required this.onNext,
    required this.label,
    required this.children,
    this.title,
    this.body = '',
    this.anyOrder = false,
    this.controller,
    this.bottom = 32,
    super.key,
  });

  final List<ItemStep> steps;
  final int current;

  /// Which way the last step went.
  final bool forward;
  final ValueChanged<int>? onGoTo;

  /// Null on the last step.
  final VoidCallback? onNext;
  final Widget label;

  /// Null when what's shown speaks for itself.
  final String? title;
  final String body;
  final List<Widget> children;

  /// Any step can be opened at any time.
  final bool anyOrder;
  final ScrollController? controller;
  final double bottom;

  VoidCallback? get _back => current > 0 && onGoTo != null ? () => onGoTo!(current - 1) : null;

  @override
  Widget build(BuildContext context) =>
      _Swipes(onBack: _back, onNext: onNext, child: _page(context));

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: readable(context, EdgeInsets.fromLTRB(20, 0, 20, bottom), max: 560),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: SnailTrail(
              steps: [for (final step in steps) (name: step.label, icon: step.icon)],
              current: current,
              onGoTo: onGoTo,
              anyOrder: anyOrder,
              onBack: _back,
              onNext: onNext,
            ),
          ),
          label,
          const SizedBox(height: 26),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 320),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              clipBehavior: Clip.none,
              children: [...previous, ?current],
            ),
            transitionBuilder: (child, animation) {
              final incoming = child.key == ValueKey(current);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(incoming == forward ? 0.2 : -0.2, 0),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
                  child: child,
                ),
              );
            },
            child: Column(
              key: ValueKey(current),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title case final title?) ...[
                  Text(title, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
                ...children,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A flick to the side, or a slow drag far enough, opens what lies there.
class _Swipes extends StatefulWidget {
  const _Swipes({required this.onBack, required this.onNext, required this.child});

  final VoidCallback? onBack;
  final VoidCallback? onNext;
  final Widget child;

  @override
  State<_Swipes> createState() => _SwipesState();
}

class _SwipesState extends State<_Swipes> {
  double _moved = 0;

  void _end(DragEndDetails drag) {
    final speed = drag.primaryVelocity ?? 0;
    // Flicked back at the end: changed their mind.
    final way = speed.abs() > 200 ? speed : (_moved.abs() > 80 ? _moved : 0);
    if (way != 0) (way < 0 ? widget.onNext : widget.onBack)?.call();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragStart: (_) => _moved = 0,
    onHorizontalDragUpdate: (drag) => _moved += drag.primaryDelta ?? 0,
    onHorizontalDragEnd: _end,
    child: widget.child,
  );
}

/// The label of an item: hanging from a string, it shows what's known so far
/// and swings when something is added to it.
class HangingLabel extends StatefulWidget {
  const HangingLabel({
    required this.kind,
    required this.name,
    required this.photo,
    required this.tags,
    required this.note,
    required this.stamp,
    required this.kick,
    required this.onPhoto,
    required this.string,
    this.photoLabel = 'Add a photo',
    super.key,
  });

  final KindEnum kind;

  /// How far the string goes on above it.
  final double string;
  final String name;
  final Widget? photo;
  final List<String> tags;

  /// Written by hand: the price, the shop.
  final String note;

  /// Null when it's someone else's: who can see it is the maker's business.
  final VisibilityEnum? stamp;

  /// Another value: another swing.
  final Object kick;
  final VoidCallback onPhoto;
  final String photoLabel;

  @override
  State<HangingLabel> createState() => _HangingLabelState();
}

class _HangingLabelState extends State<HangingLabel> with SingleTickerProviderStateMixin {
  late final _swing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  bool _greeted = false;

  void _push() {
    if (!MediaQuery.disableAnimationsOf(context)) unawaited(_swing.forward(from: 0));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_greeted) {
      _greeted = true;
      _push();
    }
  }

  @override
  void didUpdateWidget(HangingLabel old) {
    super.didUpdateWidget(old);
    if (old.kick != widget.kick || old.stamp != widget.stamp) _push();
  }

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = AppTheme.ink.withValues(alpha: 0.62);
    final photo = widget.photo;
    final label = DecoratedBox(
      decoration: const BoxDecoration(boxShadow: paperShadow),
      child: ClipPath(
        clipper: const _LabelClipper(),
        child: CustomPaint(
          foregroundPainter: const _LabelEdge(),
          child: ColoredBox(
            color: widget.kind.tint,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 42, 16, 16),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: widget.photoLabel,
                    child: GestureDetector(
                      onTap: widget.onPhoto,
                      child: Transform.rotate(
                        angle: _turn(-3),
                        child: Container(
                          width: 86,
                          height: 86,
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: paperShadow,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: photo == null
                                ? const ColoredBox(
                                    color: AppTheme.butter,
                                    child: Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 28,
                                      color: AppTheme.ink,
                                    ),
                                  )
                                : SizedBox.expand(child: photo),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.name.isEmpty
                                ? 'Your ${widget.kind.label.toLowerCase()}'
                                : widget.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: widget.name.isEmpty ? faint : AppTheme.ink,
                            ),
                          ),
                          if (widget.note.isNotEmpty)
                            Text(
                              widget.note,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.handwriting.copyWith(
                                fontSize: 23,
                                height: 1.05,
                                color: AppTheme.ink,
                              ),
                            ),
                          if (widget.tags.isNotEmpty)
                            Text(
                              widget.tags.map((tag) => '#$tag').join(' '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: AppTheme.ink.withValues(alpha: 0.75),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: AnimatedBuilder(
        animation: _swing,
        builder: (_, hanging) {
          final t = _swing.value;
          final fade = math.pow(1 - t, 2).toDouble();
          return Transform.rotate(
            angle: _swing.isAnimating ? _turn(3.4 * fade * math.sin(t * math.pi * 6)) : 0,
            alignment: Alignment.topCenter,
            child: hanging,
          );
        },
        child: CustomPaint(
          painter: _StringPainter(theme.colorScheme.primary, widget.string),
          child: Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                label,
                if (widget.stamp case final stamp?)
                  Positioned(
                    right: 14,
                    top: 4,
                    child: IgnorePointer(child: _Stamp(visibility: stamp)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "PUBLIC", pressed on the label.
class _Stamp extends StatelessWidget {
  const _Stamp({required this.visibility});

  final VisibilityEnum visibility;

  @override
  Widget build(BuildContext context) {
    final ink = switch (visibility) {
      VisibilityEnum.public => const Color(0xFF2F6B3A),
      VisibilityEnum.unlisted => const Color(0xFF5B43A8),
      _ => const Color(0xFFA33A2C),
    };
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      reverseDuration: Duration.zero,
      switchInCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween(begin: 2.4, end: 1.0).animate(animation), child: child),
      ),
      child: Transform.rotate(
        key: ValueKey(visibility.label),
        angle: _turn(-5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.55),
            border: Border.all(color: ink, width: 2.4),
            borderRadius: BorderRadius.circular(7),
          ),
          child: ExcludeSemantics(
            child: Text(
              visibility.label.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: ink,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The two halves of the string, from the top to the hole.
class _StringPainter extends CustomPainter {
  const _StringPainter(this.color, this.reach);

  final Color color;
  final double reach;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawPath(
      Path()
        ..moveTo(x - 9, -reach)
        ..quadraticBezierTo(x - 8, 20, x, 38)
        ..quadraticBezierTo(x + 8, 20, x + 9, -reach),
      line,
    );
  }

  @override
  bool shouldRepaint(_StringPainter old) => old.color != color || old.reach != reach;
}

const _hole = 7.0;
const _holeAt = 17.0;

/// A label with its top corners cut off and a hole for the string.
class _LabelClipper extends CustomClipper<Path> {
  const _LabelClipper();

  @override
  Path getClip(Size size) {
    const cut = 20.0;
    final shape = Path()
      ..addPolygon([
        const Offset(cut, 0),
        Offset(size.width - cut, 0),
        Offset(size.width, cut),
        Offset(size.width, size.height),
        Offset(0, size.height),
        const Offset(0, cut),
      ], true);
    return Path.combine(
      PathOperation.difference,
      shape,
      Path()..addOval(Rect.fromCircle(center: Offset(size.width / 2, _holeAt), radius: _hole)),
    );
  }

  @override
  bool shouldReclip(_LabelClipper old) => false;
}

/// The ring around the hole, and a stitched edge.
class _LabelEdge extends CustomPainter {
  const _LabelEdge();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(
      Offset(size.width / 2, _holeAt),
      _hole + 2.5,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    final stitch = Paint()
      ..color = AppTheme.ink.withValues(alpha: 0.22)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var x = 10.0; x < size.width - 10; x += 9) {
      canvas.drawLine(Offset(x, size.height - 7), Offset(x + 4.5, size.height - 7), stitch);
    }
  }

  @override
  bool shouldRepaint(_LabelEdge old) => false;
}
