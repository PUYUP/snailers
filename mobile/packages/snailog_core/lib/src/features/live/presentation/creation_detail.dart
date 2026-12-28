import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/responsive.dart';
import '../../../ui/snail_trail.dart';
import '../../../ui/washi.dart';
import '../../stats/stats_words.dart' show spentTime;
import '../../collection/application/collection_providers.dart' show itemProvider;
import '../../collection/presentation/collection_widgets.dart' show ItemThumb;
import '../../collection/presentation/edit_creation_materials.dart' show StickerCard, StickerGrid;
import '../../collection/presentation/item_photos.dart' show PhotoPrints;
import '../../collection/presentation/item_steps.dart';
import '../../collection/presentation/paper_fields.dart' show PaperLabel;
import '../../feed/application/feed_providers.dart' show feedItemProvider;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, FeedItemMenu, ReactionBar;
import '../../feed/presentation/used_item.dart';
import '../../share/creation_share_page.dart';
import '../../../ui/packs/pack.dart';
import '../../../i18n/tr.dart';

/// A creation that wasn't made live, for everyone, its maker included: its photos, what
/// went into it and what the maker wrote, in the steps items are shown in. One made live
/// has its own page, where the making comes first (`CreationViewer`).
class CreationDetail extends ConsumerStatefulWidget {
  const CreationDetail({required this.item, this.usageId, super.key});

  final FeedItem item;

  /// Opens at the material or tool of this use.
  final String? usageId;

  @override
  ConsumerState<CreationDetail> createState() => _CreationDetailState();
}

class _CreationDetailState extends ConsumerState<CreationDetail> {
  static const _steps = [ItemStep.photos, ItemStep.materials, ItemStep.about];

  final _scroll = ScrollController();
  late bool _pointing =
      widget.usageId != null && _item.materials.any((one) => one.usageId == widget.usageId);
  late int _at = _pointing ? _steps.indexOf(ItemStep.materials) : 0;
  bool _forward = true;
  bool _revealed = false;

  FeedItem get _item => widget.item;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _goTo(int step) {
    if (step == _at) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _forward = step > _at;
      _pointing = false;
      _at = step;
    });
  }

  Future<void> _edit() async {
    await context.push(Routes.manageItem(_item.id));
    if (mounted) _reload();
  }

  Future<void> _share() => CreationSharePage.open(
    context,
    name: _item.name,
    pack: WashiPack.of(_item.pack),
    made: _item.publishedAt,
    photos: [
      for (final photo in _item.photos)
        (image: photo.image, thumbnail: photo.thumbnail, aspectRatio: photo.aspectRatio.toDouble()),
    ],
  );

  void _reload() => ref
    ..invalidate(feedItemProvider(_item.id))
    ..invalidate(itemProvider(_item.id));

  Future<void> _refresh() async {
    _reload();
    await ref.read(feedItemProvider(_item.id).future);
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final blurred = item.sensitive && !item.mine && !_revealed;
    final used = UsedItem.group(item.materials);
    final tools = used.where((one) => one.kind == KindEnum.durable).length;
    final madeOf = [
      for (final (count, one) in [
        (used.length - tools, 'material'),
        (tools, 'tool'),
        (item.hiddenMaterials, 'private'),
      ])
        if (count > 0) counted(count, one, one == 'private' ? one : '${one}s'),
    ].join(', ');
    return Dressed(
      pack: WashiPack.of(item.pack),
      child: Builder(
        builder: (context) => _page(context, used: used, madeOf: madeOf, blurred: blurred),
      ),
    );
  }

  Widget _page(
    BuildContext context, {
    required List<UsedItem> used,
    required String madeOf,
    required bool blurred,
  }) {
    final item = _item;
    return Scaffold(
      appBar: itemBar(
        context,
        title: tr('Paper journal'),
        actions: [
          if (item.mine) ...[
            if (item.photos.isNotEmpty)
              (tip: tr('Share'), icon: Icons.ios_share_rounded, onTap: _share),
            (tip: tr('Edit'), icon: Icons.edit_outlined, onTap: _edit),
          ],
        ],
        trailing: item.mine ? null : FeedItemMenu(item: item),
      ),
      bottomNavigationBar: _reactions(context),
      body: DottedPage(
        child: SizedBox.expand(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: StepBody(
              steps: _steps,
              current: _at,
              forward: _forward,
              anyOrder: true,
              onGoTo: _goTo,
              onNext: _at == _steps.length - 1 ? null : () => _goTo(_at + 1),
              controller: _scroll,
              label: HangingLabel(
                kind: KindEnum.creation,
                string: _steps.length.isEven ? SnailTrail.underLine : 0,
                name: item.name,
                photo: switch (item.photos.firstOrNull) {
                  null => const ItemThumb(photoUrl: null, kind: KindEnum.creation, radius: 0),
                  final photo => ImageFiltered(
                    enabled: blurred,
                    imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: ItemThumb(photoUrl: photo.thumbnail, kind: KindEnum.creation, radius: 0),
                  ),
                },
                tags: item.tags,
                note: item.mine ? madeOf : tr('by {name}', {'name': item.author.name}),
                stamp: item.mine ? ref.watch(itemProvider(item.id)).value?.visibility : null,
                kick: _at,
                photoLabel: tr('Photos'),
                onPhoto: () => _goTo(0),
              ),
              children: switch (_steps[_at]) {
                ItemStep.photos => [
                  PhotoPrints(
                    photos: [
                      for (final photo in item.photos)
                        (
                          image: photo.image,
                          thumbnail: photo.thumbnail,
                          aspectRatio: photo.aspectRatio.toDouble(),
                          caption: photo.caption,
                        ),
                    ],
                    kind: KindEnum.creation,
                    blurred: blurred,
                    onReveal: () => setState(() => _revealed = true),
                  ),
                ],
                ItemStep.materials => _materials(context, used),
                _ => _about(context),
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Always at hand, whichever step is open.
  Widget _reactions(BuildContext context) => SafeArea(
    child: Padding(
      padding: readable(context, const EdgeInsets.fromLTRB(16, 6, 16, 12), max: 560),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
          boxShadow: paperShadow,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
          child: ReactionBar(item: _item),
        ),
      ),
    ),
  );

  List<Widget> _materials(BuildContext context, List<UsedItem> used) {
    final theme = Theme.of(context);
    final hidden = _item.hiddenMaterials;
    return [
      if (used.isEmpty && hidden == 0)
        Text(
          tr('No materials listed.'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      if (used.isNotEmpty)
        StickerGrid(
          cards: [
            for (final (index, one) in used.indexed)
              StickerCard(
                name: one.name,
                summary: one.summary,
                count: one.count,
                thumbnail: one.thumbnail,
                kind: one.kind,
                index: index,
                pointedAt: _pointing && one.has(widget.usageId!),
                onTap: switch (one.itemId) {
                  null => null,
                  final id => () => context.push(
                    _item.mine ? Routes.item(id) : Routes.drawerItem(id),
                  ),
                },
              ),
          ],
        ),
      if (hidden > 0) ...[
        const SizedBox(height: 24),
        Row(
          children: [
            Icon(Icons.lock_outline, size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hidden == 1
                    ? tr('One more is kept private by the maker.')
                    : tr('{hidden} more are kept private by the maker.', {'hidden': hidden}),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _about(BuildContext context) {
    final theme = Theme.of(context);
    final author = _item.author;
    // Only the maker knows, and sees it.
    final taken = _item.mine ? ref.watch(itemProvider(_item.id)).value?.minutesSpent ?? 0 : 0;
    final shared = [
      if (author.handle case final handle?) '@$handle',
      if (_item.publishedAt case final at?)
        MaterialLocalizations.of(context).formatShortDate(at.toLocal()),
    ].join(' · ');
    return [
      TapedSheet(
        tape: const Color(0xFFA08BE0),
        pattern: WashiPattern.dots,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaperLabel(tr('Notes')),
            const SizedBox(height: 4),
            if (_item.description.isEmpty)
              Text(tr('Nothing written down.'), style: theme.textTheme.bodySmall)
            else
              Text(_item.description, style: theme.textTheme.bodyLarge),
            if (taken > 0) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Took {spentTime}', {'spentTime': spentTime(taken)}),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
            ],
            if (_item.tags.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (index, tag) in _item.tags.indexed)
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: const [
                          AppTheme.sage,
                          AppTheme.lilac,
                          AppTheme.butter,
                          AppTheme.rose,
                        ][index % 4].of(context),
                        shape: const StadiumBorder(),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        child: Text(
                          '#$tag',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: AppTheme.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 40),
      TapedSheet(
        tape: const Color(0xFF6FAFB8),
        pattern: WashiPattern.stripes,
        tapeAt: Alignment.topRight,
        child: InkWell(
          onTap: switch (author.handle) {
            null => null,
            final handle => () => context.push(Routes.author(handle)),
          },
          child: Row(
            children: [
              AuthorAvatar(name: author.name, url: author.avatar, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(author.name, style: theme.textTheme.titleMedium),
                    if (shared.isNotEmpty) Text(shared, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (author.handle != null) const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    ];
  }
}
