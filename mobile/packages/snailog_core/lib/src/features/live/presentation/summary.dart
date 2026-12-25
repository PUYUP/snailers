import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../../collection/presentation/labels.dart';
import 'live_moments.dart';

/// What a creation is made of, for its summary.
enum SummaryKind {
  tools('Tools', AppTheme.lilac, Icons.handyman_outlined),
  materials('Materials', AppTheme.sage, Icons.inventory_2_outlined),
  photos('Photos', AppTheme.butter, Icons.photo_camera_outlined),
  notes('Notes', AppTheme.peach, Icons.notes);

  const SummaryKind(this.label, this.color, this.icon);

  final String label;
  final Color color;
  final IconData icon;

  static SummaryKind of(TimelineEntry entry) => switch (kindOf(entry)) {
    MomentKind.photo => photos,
    MomentKind.note => notes,
    MomentKind.material => entry.materialKind == 'durable' ? tools : materials,
  };
}

/// How many of each kind, side by side; a tap lists them.
class SummaryGrid extends StatelessWidget {
  const SummaryGrid({required this.moments, required this.onOpen, this.hidden = 0, super.key});

  static const height = 68.0;

  final List<TimelineEntry> moments;
  final ValueChanged<SummaryKind> onOpen;

  /// Private ones that aren't among the [moments]; they open with the materials.
  final int hidden;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        for (final kind in SummaryKind.values) ...[
          if (kind.index > 0) const SizedBox(width: 6),
          Expanded(child: _tile(kind, text)),
        ],
      ],
    );
  }

  Widget _tile(SummaryKind kind, TextTheme text) {
    final count =
        moments.where((entry) => SummaryKind.of(entry) == kind).length +
        (kind == SummaryKind.materials ? hidden : 0);
    return Semantics(
      button: true,
      enabled: count > 0,
      label: '$count ${kind.label.toLowerCase()}',
      excludeSemantics: true,
      onTap: count == 0 ? null : () => onOpen(kind),
      child: Opacity(
        opacity: count == 0 ? 0.45 : 1,
        child: Material(
          color: kind.color,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: count == 0 ? null : () => onOpen(kind),
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(kind.icon, size: 22, color: AppTheme.ink),
                          const SizedBox(width: 6),
                          Text(
                            '$count',
                            style: text.titleLarge?.copyWith(
                              color: AppTheme.ink,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        kind.label,
                        style: text.labelMedium?.copyWith(
                          color: AppTheme.ink,
                          fontWeight: FontWeight.w600,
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

/// Everything of one kind; picking one closes the sheet with its place among the moments.
class SummarySheet extends StatelessWidget {
  const SummarySheet({
    required this.kind,
    required this.moments,
    required this.blurred,
    required this.timed,
    this.hidden = 0,
    super.key,
  });

  final SummaryKind kind;
  final List<TimelineEntry> moments;

  /// A sensitive creation's photos, not yet revealed on the stage.
  final bool blurred;
  final bool timed;
  final int hidden;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final shown = [
      for (final (index, entry) in moments.indexed)
        if (SummaryKind.of(entry) == kind) (index, entry),
    ];
    final private = kind == SummaryKind.materials ? hidden : 0;
    String time(TimelineEntry entry) =>
        MaterialLocalizations.of(context)
            .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    const padding = EdgeInsets.fromLTRB(16, 4, 16, 16);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                '${kind.label} ${shown.length + private}',
                style: theme.textTheme.titleLarge,
              ),
            ),
            if (shown.isNotEmpty)
              Flexible(
                child: kind == SummaryKind.photos
                    ? GridView.builder(
                        shrinkWrap: true,
                        padding: padding,
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 140,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                        ),
                        itemCount: shown.length,
                        itemBuilder: (context, i) => _PhotoTile(
                          entry: shown[i].$2,
                          label: timed ? 'Photo at ${time(shown[i].$2)}' : 'Photo ${i + 1}',
                          blurred: blurred,
                          onTap: () => Navigator.pop(context, shown[i].$1),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: padding,
                        itemCount: shown.length,
                        itemBuilder: (context, i) {
                          final (index, entry) = shown[i];
                          void pick() => Navigator.pop(context, index);
                          return kind == SummaryKind.notes
                              ? _NoteRow(note: entry.note, time: time(entry), onTap: pick)
                              : _MaterialRow(entry: entry, onTap: pick);
                        },
                      ),
              ),
            if (private > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                child: Row(
                  children: [
                    Icon(Icons.lock_outline, size: 18, color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 10),
                    Text('$private private', style: muted),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.entry,
    required this.label,
    required this.blurred,
    required this.onTap,
  });

  final TimelineEntry entry;
  final String label;
  final bool blurred;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ImageFiltered(
          enabled: blurred,
          imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: ItemThumb(photoUrl: entry.thumbnail, kind: KindEnum.creation),
        ),
      ),
    ),
  );
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.note, required this.time, required this.onTap});

  final String note;
  final String time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: theme.colorScheme.surface,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(time, style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(note, style: theme.textTheme.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}

/// A material or tool: a big photo, its name, what it is in the kind's colour with the
/// design used, and how many at the right.
class _MaterialRow extends StatelessWidget {
  const _MaterialRow({required this.entry, required this.onTap});

  final TimelineEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final kind = KindEnum.fromJson(entry.materialKind ?? 'consumable');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: colors.surface,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 76,
                child: ItemThumb(photoUrl: entry.thumbnail, kind: kind, radius: 16),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.materialName ?? 'A private ${kind.label.toLowerCase()}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(height: 1.25),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Pill(kind.label, color: kind.tint),
                        if (entry.partName case final part?)
                          Text(
                            part,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (entry.quantity case final quantity?) ...[
                const SizedBox(width: 12),
                Text(
                  '×$quantity',
                  style: theme.textTheme.titleLarge?.copyWith(color: colors.primary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A small pastel label; its text stays dark in the dark theme, like the pastel.
class _Pill extends StatelessWidget {
  const _Pill(this.label, {required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w600),
      ),
    ),
  );
}
