import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/net_picture.dart';
import '../../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../../collection/presentation/labels.dart';
import '../../collection/presentation/paper_fields.dart' show VisibilityPicker;
import 'live_tab.dart' show duration;
import '../../../i18n/tr.dart';

/// Dark glass behind controls floating on the stage, readable on any photo.
const stageGlass = Color(0xB3241D18);

/// A round control floating on the stage.
class StageButton extends StatelessWidget {
  const StageButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.size = 44,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected ? Colors.white : stageGlass,
      shape: const CircleBorder(),
      elevation: selected ? 2 : 0,
      child: SizedBox.square(
        dimension: size,
        child: IconButton(
          tooltip: tooltip,
          isSelected: selected,
          onPressed: onPressed,
          icon: Icon(icon, size: size * 0.48, color: selected ? colors.primary : Colors.white),
        ),
      ),
    );
  }
}

/// A rounded label floating on the stage.
class StagePill extends StatelessWidget {
  const StagePill({required this.child, this.color = stageGlass, this.height = 32, super.key});

  final Widget child;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height / 2)),
    // One line; shortened with "…" where a narrow box has less room.
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Flexible(child: child)],
      ),
    ),
  );
}

/// The top of the stage: Home, then what's needed ([leading]), LIVE with how long, how
/// many are watching or that nobody can, and [trailing] (the maker's Finish).
class StageTopBar extends StatelessWidget {
  const StageTopBar({
    required this.session,
    required this.watching,
    this.leading,
    this.trailing,
    this.onPeople,
    this.below = false,
    super.key,
  });

  final LiveSessionDetail session;

  /// For its maker, when it's for chosen people: who they are, and who asks to come in.
  final VoidCallback? onPeople;
  final int watching;
  final Widget? leading;
  final Widget? trailing;

  /// LIVE and how many watch on a line of their own, leaving [leading] the room.
  final bool below;

  @override
  Widget build(BuildContext context) {
    final elapsed = (session.endedAt ?? DateTime.now()).difference(session.startedAt);
    final live = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Only while it runs: without the LIVE badge it's over.
        if (session.isLive) ...[
          StagePill(
            color: const Color(0xFFC62828),
            child: Text(tr('LIVE · {duration}', {'duration': duration(elapsed)})),
          ),
          const SizedBox(width: 6),
          if (session.visibility == VisibilityEnum.private)
            StagePill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline_rounded, size: 16, color: Colors.white),
                  const SizedBox(width: 5),
                  Text(tr('Private')),
                ],
              ),
            )
          else
            _Watching(
              sight: session.visibility,
              watching: watching,
              asking: session.asking,
              onTap: session.visibility == VisibilityEnum.selected ? onPeople : null,
            ),
        ],
      ],
    );
    final status = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!below) live,
        if (trailing case final trailing?) ...[
          if (session.isLive && !below) const SizedBox(width: 8),
          trailing,
        ],
      ],
    );
    final bar = Row(
      children: [
        StageButton(
          icon: Icons.apps_rounded,
          tooltip: tr('Home'),
          onPressed: () => context.canPop() ? context.pop() : context.go(Routes.home),
        ),
        const SizedBox(width: 8),
        // The title takes what's left and shortens with "…"; without one, the status
        // group shrinks to fit a narrow phone.
        if (leading case final leading?) ...[
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: leading),
          ),
          const SizedBox(width: 8),
          status,
        ] else
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(fit: BoxFit.scaleDown, child: status),
            ),
          ),
      ],
    );
    if (!below || !session.isLive) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        const SizedBox(height: 8),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: live),
      ],
    );
  }
}

/// How many watch, and whom it's for when that isn't everyone. Who asks to come in is counted
/// beside it, in the bar: nothing comes over the stage for that.
class _Watching extends StatelessWidget {
  const _Watching({
    required this.sight,
    required this.watching,
    required this.asking,
    required this.onTap,
  });

  final VisibilityEnum sight;
  final int watching;
  final int asking;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final closed = sight == VisibilityEnum.selected || sight == VisibilityEnum.followers;
    final asked = onTap != null && asking > 0;
    return Semantics(
      button: onTap != null,
      label: [
        if (closed) sight.label,
        tr('{watching} watching', {'watching': watching}),
        if (asked) tr('Would like to come in: {count}', {'count': asking}),
      ].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('who-watches'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          // Small to see, large enough for a finger.
          padding: EdgeInsets.symmetric(vertical: onTap == null ? 0 : 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              StagePill(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (closed) ...[
                      Icon(VisibilityPicker.iconOf(sight), size: 16, color: Colors.white),
                      const SizedBox(width: 7),
                    ],
                    const Icon(Icons.visibility_outlined, size: 16, color: Colors.white),
                    const SizedBox(width: 5),
                    Text('$watching'),
                  ],
                ),
              ),
              if (asked) ...[
                const SizedBox(width: 6),
                StagePill(
                  color: Theme.of(context).colorScheme.primary,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.waving_hand_rounded,
                        size: 15,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        asking > 99 ? '99+' : '$asking',
                        style: TextStyle(color: Theme.of(context).colorScheme.onPrimary),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Room around a moment's text for what floats on the stage: the top bar, the arrows at
/// the sides (10 from the edge, 44 wide) and the caption.
const _clearOfControls = EdgeInsets.fromLTRB(66, 96, 66, 120);

/// One moment on the stage, filling it: a photo (a wide one whole, on dark), a note in large
/// type, or the material that was used.
class LiveMoment extends StatelessWidget {
  const LiveMoment({required this.entry, this.blurred = false, this.onReveal, super.key});

  final TimelineEntry entry;
  final bool blurred;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (entry.image case final url?) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        // The clock and signal in white, on the shade below: readable on any photo.
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
        child: ColoredBox(
          color: const Color(0xFF2A231E),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ImageFiltered(
                enabled: blurred,
                imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Image(
                  image: netPicture(context, url),
                  // An upright photo fills the stage, as the viewfinder showed it (cameras
                  // save a taller one); a wide one would lose too much.
                  fit: (entry.aspectRatio ?? 1) <= 0.85 ? BoxFit.cover : BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48),
                ),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: IgnorePointer(
                  child: Container(
                    height: MediaQuery.paddingOf(context).top + 32,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xB3241D18), Color(0x00241D18)],
                      ),
                    ),
                  ),
                ),
              ),
              if (blurred)
                Center(
                  child: FilledButton.tonal(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: onReveal,
                    child: Text(tr('Sensitive · Tap to view')),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    final light = ColoredBox(color: theme.colorScheme.surfaceContainerLow);
    if (entry.kind == TimelineKindEnum.material) {
      final kind = KindEnum.fromJson(entry.materialKind ?? 'consumable');
      final what = switch (entry.materialName) {
        null => tr('A private {toLowerCase}', {'toLowerCase': small(kind.label)}),
        final name => [
          if (entry.quantity case final quantity?) '$quantity ×',
          if (entry.partName case final part?) tr('{part} from', {'part': part}),
          name,
        ].join(' '),
      };
      return Stack(
        fit: StackFit.expand,
        children: [
          light,
          Padding(
            padding: _clearOfControls,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: 140,
                  child: ItemThumb(photoUrl: entry.thumbnail, kind: kind, iconSize: 56, radius: 24),
                ),
                const SizedBox(height: 16),
                Text(
                  tr('Used in this {x}', {
                    'x': entry.materialKind == 'durable' ? tr('piece') : tr('page'),
                  }),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(what, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
              ],
            ),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        light,
        Padding(
          padding: _clearOfControls,
          child: Center(
            // A long note scrolls rather than running under the caption.
            child: SingleChildScrollView(
              child: Text(
                entry.note,
                style: theme.textTheme.headlineMedium?.copyWith(height: 1.3, fontSize: 26),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the maker says they're doing now; the maker can change it. A long one is cut off after
/// two lines: the maker sees all of it when changing it, others when they tap it.
class NowCard extends StatefulWidget {
  const NowCard({required this.status, this.onEdit, this.heading, super.key});

  /// As high as it gets with a [heading].
  static double height(BuildContext context) =>
      16 + MediaQuery.textScalerOf(context).scale(_headingLine + 2 * _line);

  static const _headingLine = 19.0;
  static const _line = 25.0;

  final String status;
  final VoidCallback? onEdit;
  final String? heading;

  @override
  State<NowCard> createState() => _NowCardState();
}

class _NowCardState extends State<NowCard> {
  bool _whole = false;

  @override
  Widget build(BuildContext context) {
    final NowCard(:status, :onEdit, :heading) = widget;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final card = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: EdgeInsets.fromLTRB(16, 8, onEdit == null ? 16 : 8, 8),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          if (onEdit == null) ...[
            Icon(Icons.auto_awesome_outlined, color: colors.primary, size: 22),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (heading != null)
                  Text(
                    heading,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      height: NowCard._headingLine / theme.textTheme.bodySmall!.fontSize!,
                    ),
                  ),
                Text(
                  status.isEmpty
                      ? tr('Tap ✎ to say what you’re doing')
                      : heading != null
                      ? status
                      : tr('Now: {status}', {'status': status}),
                  maxLines: _whole ? null : 2,
                  overflow: _whole ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    height: NowCard._line / theme.textTheme.titleMedium!.fontSize!,
                    color: status.isEmpty ? colors.onSurfaceVariant : colors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          if (onEdit case final edit?)
            IconButton.filledTonal(
              tooltip: tr('Change what you’re doing now'),
              onPressed: edit,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
    );
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: onEdit ?? () => setState(() => _whole = !_whole),
      child: card,
    );
  }
}
