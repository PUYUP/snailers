import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/in_parts.dart';
import '../../../ui/limits.dart';
import '../../../ui/list_end.dart';
import '../../../ui/spotlight.dart';
import '../../../ui/washi.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';
import '../../../i18n/tr.dart';

/// One material or tool with every time it went into the creation, newest first.
class UsedMaterial {
  UsedMaterial(this.ref) : usages = [];

  final ItemRef ref;
  final List<Usage> usages;

  Iterable<Usage> get _kept => usages.where((usage) => usage.reversedAt == null);

  bool has(String? usage) => usages.any((one) => one.id == usage);

  /// Everything used of it was taken back again.
  bool get takenBack => _kept.isEmpty;

  /// How many units; for a tool, how many times.
  int get count => _kept.fold(0, (sum, usage) => sum + (usage.quantity ?? 1));

  /// "3 sheets", "2 × Cat, 1 × Dog", "Used once".
  String get summary {
    if (takenBack) return tr('Taken back');
    final designs = <String, int>{};
    for (final usage in _kept) {
      if (usage.partName case final name? when name.isNotEmpty) {
        designs[name] = (designs[name] ?? 0) + (usage.quantity ?? 1);
      }
    }
    if (designs.isNotEmpty) {
      return designs.entries.map((e) => '${e.value} × ${e.key}').join(', ');
    }
    if (ref.kind != KindEnum.durable && ref.unit.isNotEmpty) return quantityLabel(count, ref.unit);
    return times(count);
  }

  static String times(int count) => switch (count) {
    1 => tr('Used once'),
    2 => tr('Used twice'),
    _ => tr('Used {count} times', {'count': count}),
  };

  /// The same item used again and again is one entry.
  static List<UsedMaterial> group(Iterable<Usage> usages) {
    final byId = <String, UsedMaterial>{};
    for (final usage in usages) {
      byId.putIfAbsent(usage.material.id, () => UsedMaterial(usage.material)).usages.add(usage);
    }
    return byId.values.toList();
  }
}

const _tints = [
  AppTheme.butter,
  AppTheme.sand,
  AppTheme.rose,
  AppTheme.sage,
  AppTheme.lilac,
  AppTheme.peach,
];

Widget _picture(ItemRef ref, int index, {double iconSize = 36}) =>
    _print(ref.thumbnail, ref.kind, index, iconSize: iconSize);

Widget _print(String? thumbnail, KindEnum kind, int index, {double iconSize = 36}) => ClipRRect(
  borderRadius: BorderRadius.circular(13),
  child: thumbnail == null
      ? Builder(
          builder: (context) => ColoredBox(
            color: _tints[index % _tints.length].of(context),
            child: Center(
              child: Icon(kind.icon, size: iconSize, color: AppTheme.ink),
            ),
          ),
        )
      : ItemThumb(photoUrl: thumbnail, kind: kind, iconSize: iconSize, radius: 0),
);

/// What a creation was made with: materials as sticker cards, tools in a short list, each once however often
/// it was used. Tap one for its uses, to take some back or use more.
class MadeWith extends ConsumerWidget {
  const MadeWith({required this.creationId, this.usageId, super.key});

  final String creationId;

  /// Points at the material or tool of this use.
  final String? usageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final provider = materialsProvider(creationId);
    final page = ref.watch(provider);
    void more() => ref.read(provider.notifier).loadMore();
    // The counts only add up once every use is here.
    if (page.value case final value?) nearEnd(value, value.items.length, more);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AsyncSection(
          value: page,
          onRetry: () => ref.invalidate(provider),
          builder: (page) => _groups(context, theme, UsedMaterial.group(page.items)),
        ),
        if (page.value case final value? when value.failed) ListEnd(page: value, onMore: more),
        const SizedBox(height: 16),
        DashedButton(
          onTap: () => context.push(Routes.useMaterial(creationId)),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_rounded),
                SizedBox(width: 8),
                Flexible(child: Text(tr('Add material or tool'))),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _groups(BuildContext context, ThemeData theme, List<UsedMaterial> all) {
    final kept = all.where((used) => !used.takenBack);
    final tools = kept.where((used) => used.ref.kind == KindEnum.durable).toList();
    final materials = kept.where((used) => used.ref.kind != KindEnum.durable).toList();
    final takenBack = all.where((used) => used.takenBack).toList();
    void open(UsedMaterial used) => unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _MaterialSheet(creationId: creationId, material: used.ref),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kept.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              tr('Nothing yet. Add the stickers, pens and paper you used.'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (materials.isNotEmpty) ...[
          InParts(
            count: materials.length,
            atLeast: _pointed(materials),
            builder: (_, shown) => StickerGrid(
              cards: [
                for (final (index, used) in materials.take(shown).indexed)
                  StickerCard(
                    name: used.ref.name,
                    summary: used.summary,
                    count: used.count,
                    thumbnail: used.ref.thumbnail,
                    kind: used.ref.kind,
                    index: index,
                    pointedAt: used.has(usageId),
                    onTap: () => open(used),
                  ),
              ],
            ),
          ),
        ],
        for (final (title, rows) in [('', tools), (tr('Taken back'), takenBack)])
          if (rows.isNotEmpty) ...[
            SizedBox(height: title.isNotEmpty ? 24 : (materials.isEmpty ? 0 : 20)),
            if (title.isNotEmpty) ...[
              Text(title, style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
            ],
            InParts(
              count: rows.length,
              atLeast: _pointed(rows),
              builder: (_, shown) =>
                  _RowsCard(rows: [...rows.take(shown)], usageId: usageId, onTap: open),
            ),
          ],
      ],
    );
  }

  /// How many it takes to have the one they came for among them.
  int _pointed(List<UsedMaterial> rows) => 1 + rows.indexWhere((used) => used.has(usageId));
}

/// Cards side by side, as wide as each other and as high as their neighbours.
class StickerGrid extends StatelessWidget {
  const StickerGrid({required this.cards, super.key});

  final List<StickerCard> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final columns = math.max(2, box.maxWidth ~/ 175);
      return Column(
        children: [
          for (var start = 0; start < cards.length; start += columns) ...[
            if (start > 0) const SizedBox(height: 20),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = start; i < start + columns; i++) ...[
                    if (i > start) const SizedBox(width: 16),
                    Expanded(child: i < cards.length ? cards[i] : const SizedBox.shrink()),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// A material on its own card, with how many of it went in.
class StickerCard extends StatelessWidget {
  const StickerCard({
    required this.name,
    required this.summary,
    required this.count,
    required this.thumbnail,
    required this.kind,
    required this.index,
    this.pointedAt = false,
    this.onTap,
    super.key,
  });

  final String name;
  final String summary;

  /// Null for a tool: those aren't counted.
  final int? count;
  final String? thumbnail;
  final KindEnum kind;
  final int index;

  /// The one they came for.
  final bool pointedAt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: onTap != null,
      label: [name, summary].where((part) => part.isNotEmpty).join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Transform.rotate(
        angle: const [-0.9, 0.8, 0.7, -0.7][index % 4] * math.pi / 180,
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: [
            Spotlight(
              on: pointedAt,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: paperShadow,
                ),
                child: Material(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 6, 13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: 108, child: _print(thumbnail, kind, index)),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: Text(
                              summary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (count case final count?)
              Positioned(
                top: -9,
                right: -5,
                child: IgnorePointer(
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 36),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.onSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.surfaceContainerLow, width: 2),
                    ),
                    child: Text(
                      '×$count',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.surface,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RowsCard extends StatelessWidget {
  const _RowsCard({required this.rows, required this.usageId, required this.onTap});

  final List<UsedMaterial> rows;
  final String? usageId;
  final void Function(UsedMaterial) onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: paperShadow),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (index, used) in rows.indexed) ...[
              if (index > 0) const Divider(indent: 72, endIndent: 16),
              Spotlight(
                on: used.has(usageId),
                inside: true,
                child: InkWell(
                  onTap: () => onTap(used),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 9, 12, 9),
                    child: Row(
                      children: [
                        SizedBox.square(
                          dimension: 46,
                          child: _picture(used.ref, index + 4, iconSize: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            used.ref.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: used.takenBack ? colors.onSurfaceVariant : null,
                              decoration: used.takenBack ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (!used.takenBack) Text(used.summary, style: theme.textTheme.labelSmall),
                        Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Every use of one material in this creation, each of which can be taken back.
class _MaterialSheet extends ConsumerStatefulWidget {
  const _MaterialSheet({required this.creationId, required this.material});

  final String creationId;
  final ItemRef material;

  @override
  ConsumerState<_MaterialSheet> createState() => _MaterialSheetState();
}

class _MaterialSheetState extends ConsumerState<_MaterialSheet> {
  static List<String> get _reasons => [tr('Peeled off'), tr('Wrong one'), tr('Didn\'t fit')];

  /// The use being taken back: it asks why, in place.
  String? _asking;
  String? _reason;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _ask(String? usage) => setState(() {
    _asking = usage;
    _reason = null;
    _note.clear();
  });

  Future<void> _takeBack(Usage usage) async {
    if (_busy) return;
    setState(() => _busy = true);
    final note = _note.text.trim();
    final ok = await runAction(
      context,
      () => ref
          .read(collectionActionsProvider)
          .reverseUsage(usage, note: note.isEmpty ? _reason : note),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) _ask(null);
  }

  void _go(String route) {
    final router = GoRouter.of(context);
    Navigator.pop(context);
    unawaited(router.push(route));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = widget.material;
    final usages = [
      for (final usage in ref.watch(materialsProvider(widget.creationId)).value?.items ?? <Usage>[])
        if (usage.material.id == material.id) usage,
    ];
    final used = UsedMaterial(material)..usages.addAll(usages);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  children: [
                    Row(
                      children: [
                        Transform.rotate(
                          angle: -3 * math.pi / 180,
                          child: Container(
                            width: 92,
                            height: 84,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(17),
                              boxShadow: paperShadow,
                            ),
                            child: _picture(material, 0),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                material.name,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge,
                              ),
                              const SizedBox(height: 4),
                              Text(used.summary, style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    InParts(
                      count: usages.length,
                      builder: (_, shown) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [for (final usage in usages.take(shown)) _use(theme, usage)],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Row(
                  children: [
                    Expanded(
                      child: _QuietButton(
                        label: tr('See details'),
                        onPressed: () => _go(Routes.item(material.id)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuietButton(
                        label: tr('Use more'),
                        onPressed: () =>
                            _go(Routes.useMaterial(widget.creationId, material: material.id)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _use(ThemeData theme, Usage usage) {
    final colors = theme.colorScheme;
    final undone = usage.reversedAt != null;
    final asking = usage.id == _asking;
    final amount = usageAmount(usage);
    final unit = usage.material.unit;
    final title = switch (usage.quantity) {
      null => tr('Used'),
      final n when usage.partName?.isEmpty ?? true =>
        unit.isEmpty ? tr('{n} used', {'n': n}) : quantityLabel(n, unit),
      _ => amount,
    };
    final date = MaterialLocalizations.of(context).formatMediumDate(usage.occurredAt.toLocal());
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 62),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: undone ? colors.onSurfaceVariant : null,
                    decoration: undone ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  [
                    date,
                    if (usage.note.isNotEmpty) usage.note,
                    if (usage.reversalNote case final why? when why.isNotEmpty) why,
                  ].join(' · '),
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (undone)
            Text(tr('Taken back'), style: theme.textTheme.labelSmall)
          else if (!asking)
            TextButton.icon(
              onPressed: _busy ? null : () => _ask(usage.id),
              style: TextButton.styleFrom(
                backgroundColor: AppTheme.peach.of(context),
                foregroundColor: AppTheme.ink,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 44),
                shape: const StadiumBorder(),
                textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: Text(tr('Take back')),
            ),
        ],
      ),
    );
    if (!asking) return row;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          AppTheme.peach.of(context).withValues(alpha: 0.28),
          colors.surfaceContainerLow,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row,
          if (usage.quantity != null) ...[
            Text(tr('It goes back into stock.'), style: theme.textTheme.labelSmall),
            const SizedBox(height: 10),
          ],
          Text(
            tr('Why take it back?'),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final reason in _reasons)
                ChoiceChip(
                  label: Text(reason),
                  selected: _reason == reason,
                  onSelected: (on) => setState(() => _reason = on ? reason : null),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            inputFormatters: atMost(Limits.text),
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: tr('Or write your own (optional)')),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _QuietButton(label: tr('Keep it'), onPressed: () => _ask(null)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : () => _takeBack(usage),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  child: Text(tr('Take it back')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuietButton extends StatelessWidget {
  const _QuietButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: theme.colorScheme.surface,
        foregroundColor: theme.colorScheme.onSurface,
        minimumSize: const Size(0, 50),
        shape: const StadiumBorder(),
        textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}
