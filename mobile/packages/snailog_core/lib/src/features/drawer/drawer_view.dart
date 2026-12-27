import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../ui/controls.dart';
import '../../ui/responsive.dart';
import '../../ui/washi.dart';
import '../collection/application/collection_providers.dart' show Paged;
import '../collection/presentation/collection_widgets.dart';
import 'drawer_providers.dart';
import 'drawer_share_page.dart';
import '../../i18n/tr.dart';

/// The photo of something in a drawer, blurred while it's sensitive.
class DrawerPhoto extends StatelessWidget {
  const DrawerPhoto(this.item, {this.radius = 14, super.key});

  final DrawerItem item;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: ImageFiltered(
      enabled: item.sensitive && item.thumbnail != null,
      imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: ItemThumb(photoUrl: item.thumbnail, kind: item.kind, radius: radius),
    ),
  );
}

/// A maker's drawer under the head of their page: their favorites in a cloth pocket, then
/// everything they show, by hashtag.
class DrawerView extends ConsumerStatefulWidget {
  const DrawerView({required this.author, required this.header, required this.mine, super.key});

  final AuthorProfile author;
  final List<Widget> header;
  final bool mine;

  @override
  ConsumerState<DrawerView> createState() => _DrawerViewState();
}

class _DrawerViewState extends ConsumerState<DrawerView> {
  String? _tag;

  DrawerQuery get _query => (handle: widget.author.handle!, tag: _tag);

  @override
  Widget build(BuildContext context) {
    final author = widget.author;
    // A hashtag can be gone after a change.
    final tags = author.drawerTags;
    if (_tag != null && !tags.any((tag) => tag.name == _tag)) _tag = null;
    final query = _query;
    final items = ref.watch(drawerProvider(query));
    final width = MediaQuery.sizeOf(context).width;
    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(myPageProvider);
        return ref.refresh(drawerProvider(query).future);
      },
      child: CustomScrollView(
        slivers: [
          SliverList.list(
            children: [
              ...widget.header,
              if (widget.mine && author.drawer > 0) _MyTools(author: author),
              if (author.favorites.isNotEmpty) ...[
                ReadableWidth(
                  max: readableRow,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 10),
                    child: SizedBox(
                      width: double.infinity,
                      child: Text(
                        tr('Favorites'),
                        style: AppTheme.handwriting.copyWith(
                          fontSize: 28,
                          height: 1.1,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
                ReadableWidth(
                  max: readableRow,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: FavoritesPocket(items: author.favorites),
                  ),
                ),
              ],
              if (author.drawer > 0 && tags.isNotEmpty)
                ReadableWidth(
                  max: readableRow,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: FilterTabs(
                      labels: [tr('All'), for (final tag in tags) '#${tag.name}'],
                      counts: [author.drawer, for (final tag in tags) tag.count],
                      selected: _tag == null ? 0 : 1 + tags.indexWhere((tag) => tag.name == _tag),
                      onSelected: (index) =>
                          setState(() => _tag = index == 0 ? null : tags[index - 1].name),
                    ),
                  ),
                )
              else
                const SizedBox(height: 14),
            ],
          ),
          ...switch (items) {
            AsyncData(:final value) when value.items.isEmpty => [
              SliverToBoxAdapter(
                child: widget.mine
                    ? const Padding(padding: EdgeInsets.fromLTRB(24, 24, 24, 48), child: ShowOff())
                    : QuietMessage(title: tr('Nothing in the drawer yet')),
              ),
            ],
            AsyncData(:final value) => _grid(context, value, query, width),
            _ => [
              SliverToBoxAdapter(
                child: AsyncSection(
                  value: items,
                  onRetry: () => ref.invalidate(drawerProvider(query)),
                  builder: (_) => const SizedBox.shrink(),
                ),
              ),
            ],
          },
        ],
      ),
    );
  }

  List<Widget> _grid(
    BuildContext context,
    Paged<DrawerItem> value,
    DrawerQuery query,
    double width,
  ) => [
    SliverPadding(
      padding: readable(context, const EdgeInsets.fromLTRB(20, 12, 20, 40), width: width),
      sliver: SliverMasonryGrid(
        gridDelegate: const SliverSimpleGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 140),
        mainAxisSpacing: 20,
        crossAxisSpacing: 16,
        delegate: SliverChildBuilderDelegate(childCount: value.items.length, (context, index) {
          if (index == value.items.length - 1 && value.hasMore) {
            final controller = ref.read(drawerProvider(query).notifier);
            WidgetsBinding.instance.addPostFrameCallback((_) => controller.loadMore());
          }
          final item = value.items[index];
          return _Tile(key: ValueKey(item.id), item: item);
        }),
      ),
    ),
    if (value.loadingMore)
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(bottom: 32),
          child: Center(
            child: SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            ),
          ),
        ),
      ),
  ];
}

class _Tile extends StatelessWidget {
  const _Tile({required this.item, super.key});

  final DrawerItem item;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: item.name,
    excludeSemantics: true,
    onTap: () => context.push(Routes.drawerItem(item.id)),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => context.push(Routes.drawerItem(item.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(aspectRatio: 1, child: DrawerPhoto(item)),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 7, 2, 0),
            child: Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(height: 1.25),
            ),
          ),
        ],
      ),
    ),
  );
}

/// For the maker: changing what's in it, and the drawer as a picture.
class _MyTools extends StatelessWidget {
  const _MyTools({required this.author});

  final AuthorProfile author;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(minimumSize: const Size(0, 46));
    return ReadableWidth(
      max: readableRow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
        child: Row(
          spacing: 10,
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: style,
                onPressed: () => context.push(Routes.drawerPick),
                icon: const Icon(Icons.checklist_rounded, size: 20),
                label: Text(tr('Choose')),
              ),
            ),
            Expanded(
              child: OutlinedButton.icon(
                style: style,
                onPressed: () => DrawerSharePage.open(context, author),
                icon: const Icon(Icons.ios_share_rounded, size: 20),
                label: Text(tr('Share')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// While my drawer is empty: what it's for, and the way to fill it.
class ShowOff extends StatelessWidget {
  const ShowOff({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ReadableWidth(
      max: 480,
      child: TapedSheet(
        color: AppTheme.lilac,
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.zigzag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('What would you show off?'),
              style: AppTheme.handwriting.copyWith(fontSize: 28, height: 1.1, color: AppTheme.ink),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Pick the pens, tapes and tools others may see here.'),
              style: text.bodyMedium?.copyWith(color: AppTheme.ink),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => context.push(Routes.drawerPick),
              child: Text(tr('Fill my drawer')),
            ),
          ],
        ),
      ),
    );
  }
}

const _cloth = Color(0xFFC98F5F);
const _pocket = Color(0xFF84492A);
const _thread = Color(0xFFFFF3DC);

/// Photos of up to four favorites, tucked in the pockets of a cloth roll.
class FavoritesPocket extends StatelessWidget {
  const FavoritesPocket({required this.items, super.key});

  final List<DrawerItem> items;

  static const _leans = [-0.05, 0.035, -0.026, 0.05];
  static const _tops = [20.0, 12.0, 24.0, 15.0];

  @override
  Widget build(BuildContext context) {
    // Few of them stay as wide as when there are four.
    final slots = items.length < 3 ? 3 : items.length;
    return Container(
      height: 212,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _cloth,
        borderRadius: BorderRadius.circular(18),
        boxShadow: paperShadow,
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Row(
              children: [
                for (var i = 0; i < slots; i++)
                  Expanded(child: i < items.length ? _tucked(context, i) : const SizedBox()),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 70,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: CustomPaint(
                  painter: _PocketPainter(slots),
                  child: Row(
                    children: [
                      for (var i = 0; i < slots; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(7, 6, 7, 4),
                            child: i >= items.length
                                ? null
                                : Center(child: _PocketLabel(items[i].name)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tucked(BuildContext context, int i) => Semantics(
    button: true,
    label: items[i].name,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push(Routes.drawerItem(items[i].id)),
      child: Padding(
        padding: EdgeInsets.fromLTRB(7, _tops[i % 4], 7, 34),
        child: Transform.rotate(
          angle: _leans[i % 4],
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: AppTheme.print,
              borderRadius: BorderRadius.circular(9),
              boxShadow: const [
                BoxShadow(color: Color(0x402B1A0E), blurRadius: 10, offset: Offset(0, 4)),
              ],
            ),
            child: SizedBox.expand(child: DrawerPhoto(items[i], radius: 5)),
          ),
        ),
      ),
    ),
  );
}

/// The front of the pockets, sewn between one and the next.
/// A name on the pocket: smaller when its longest word wouldn't fit on a line.
class _PocketLabel extends StatelessWidget {
  const _PocketLabel(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    final style = AppTheme.handwriting.copyWith(fontSize: 20, height: 1, color: _thread);
    return LayoutBuilder(
      builder: (context, box) {
        var widest = 0.0;
        for (final word in name.split(RegExp(r'\s+'))) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          widest = math.max(widest, painter.width);
          painter.dispose();
        }
        // A pixel to spare: a line that fits exactly can still break.
        final fit = widest < box.maxWidth ? 1.0 : (box.maxWidth - 1) / widest;
        return Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          textScaler: scaler,
          style: style.copyWith(fontSize: 20 * fit.clamp(0.65, 1)),
        );
      },
    );
  }
}

class _PocketPainter extends CustomPainter {
  const _PocketPainter(this.slots);

  final int slots;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _pocket);
    final seam = Paint()
      ..color = _thread.withValues(alpha: 0.6)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (var x = 4.0; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, 4), Offset(x + 5, 4), seam);
    }
    for (var i = 1; i < slots; i++) {
      final x = size.width / slots * i;
      for (var y = 10.0; y < size.height; y += 10) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 5), seam);
      }
    }
  }

  @override
  bool shouldRepaint(_PocketPainter old) => old.slots != slots;
}

/// On my materials and tools: my drawer, and how much is in it.
class DrawerStrip extends ConsumerWidget {
  const DrawerStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(myPageProvider);
    if (!page.hasValue) return const SizedBox.shrink();
    final author = page.value;
    final shown = author?.drawer ?? 0;
    final handle = author?.handle;
    final photos = [
      ...?author?.favorites.where((item) => item.thumbnail != null && !item.sensitive),
    ].take(3).toList();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 4),
      child: Material(
        color: AppTheme.lit(context, AppTheme.lilac),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(
            shown == 0 || handle == null ? Routes.drawerPick : Routes.author(handle, drawer: true),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
            child: Row(
              children: [
                const Icon(Icons.visibility_outlined, size: 21, color: AppTheme.ink),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    shown == 0
                        ? tr('Show off your favorites')
                        : tr('{shown} in your drawer', {'shown': shown}),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: AppTheme.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final item in photos)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: SizedBox.square(dimension: 30, child: DrawerPhoto(item, radius: 8)),
                  ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right_rounded, color: AppTheme.ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
