import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show KindEnum;

import '../../../routing/router.dart';
import '../../../ui/snail.dart';
import '../../../ui/tab_header.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';
import '../../modules/presentation/module_scope.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;

/// One slice of a tab ("In stock", "Wishlist", …): its query and its empty state.
class TabSegment {
  const TabSegment(this.label, this.query, {required this.emptyTitle, this.emptyBody});

  final String label;
  final ItemQuery query;

  final String emptyTitle;
  final String? emptyBody;
}

/// A tab of the user's own items: title, an optional kind filter ("All · Materials ·
/// Tools"), segments, search ("#tag" filters by hashtag), a grid, and an add button that
/// knows which segment and kind it's on.
class ItemsTab extends ConsumerStatefulWidget {
  const ItemsTab({
    required this.title,
    required this.segments,
    required this.onAdd,
    this.kinds = const [],
    this.addTooltip = 'Add',
    this.header,
    this.actions = const [],
    super.key,
  });

  final String title;
  final List<TabSegment> segments;

  /// Kinds to filter by, after "All"; none: no kind filter.
  final List<KindEnum> kinds;

  /// [kind]: the kind filtered by, or null for "All" (or no kind filter).
  final void Function(BuildContext context, TabSegment segment, KindEnum? kind) onAdd;
  final String addTooltip;

  /// Shown between the title and the segments (e.g. the profile on Me).
  final Widget? header;
  final List<Widget> actions;

  @override
  ConsumerState<ItemsTab> createState() => _ItemsTabState();
}

class _ItemsTabState extends ConsumerState<ItemsTab> {
  int _segment = 0;
  KindEnum? _kind;
  bool _searching = false;
  String? _search;
  final _searchField = TextEditingController();

  @override
  void dispose() {
    _searchField.dispose();
    super.dispose();
  }

  TabSegment get _current => widget.segments[_segment];

  /// The segment's items, within the hobby whose page this is.
  ItemQuery get _base => _current.query.inModule(ModuleScope.moduleOf(context)).ofKind(_kind);
  ItemQuery get _query => _base.searching(_search);

  void _toggleSearch() => setState(() {
    _searching = !_searching;
    if (!_searching) {
      _searchField.clear();
      _search = null;
    }
  });

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final items = ref.watch(itemsProvider(query));

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: widget.addTooltip,
        onPressed: () => widget.onAdd(context, _current, _kind),
        child: const Icon(Icons.add),
      ),
      // The header reaches under the status bar itself.
      body: SafeArea(
        top: false,
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () {
            ref.invalidate(itemCountProvider);
            return ref.refresh(itemsProvider(query).future);
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _header()),
              if (widget.header case final header?) SliverToBoxAdapter(child: header),
              SliverToBoxAdapter(child: _filter()),
              ...switch (items) {
                AsyncData(:final value) when value.items.isEmpty => [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: QuietMessage(
                      title: query.isSearching ? 'Nothing matches' : _current.emptyTitle,
                      body: query.isSearching ? 'Try other words.' : _current.emptyBody,
                    ),
                  ),
                ],
                AsyncData(:final value) => [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    sliver: SliverMasonryGrid(
                      gridDelegate: const SliverSimpleGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                      ),
                      mainAxisSpacing: 26,
                      crossAxisSpacing: 18,
                      delegate: SliverChildBuilderDelegate(childCount: value.items.length, (
                        context,
                        index,
                      ) {
                        if (index == value.items.length - 1 && value.hasMore) {
                          // Not during build: loading more changes the provider's state.
                          final controller = ref.read(itemsProvider(query).notifier);
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => controller.loadMore(),
                          );
                        }
                        final item = value.items[index];
                        return ItemCard(
                          item: item,
                          onTap: () => context.push(Routes.item(item.id)),
                        );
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
                  const SliverToBoxAdapter(child: SizedBox(height: 88)), // clear of the FAB
                ],
                _ => [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: AsyncSection(
                      value: items,
                      onRetry: () => ref.invalidate(itemsProvider(query)),
                      builder: (_) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              },
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() => TabHeader(
    leading: const HomeButton(),
    title: widget.title,
    searchField: !_searching
        ? null
        : TextField(
            key: const Key('tab-search'),
            controller: _searchField,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Search, or #hashtag'),
            onSubmitted: (text) => setState(() => _search = text),
          ),
    actions: [
      const NotificationsBell(),
      IconButton(
        tooltip: _searching ? 'Close search' : 'Search',
        icon: Icon(_searching ? Icons.close : Icons.search),
        onPressed: _toggleSearch,
      ),
      ...widget.actions,
    ],
  );

  /// How many items [query] matches in this hobby (null until known).
  int? _count(ItemQuery query) =>
      ref.watch(itemCountProvider(query.inModule(ModuleScope.moduleOf(context)))).value;

  /// Tabs pick the kind, each with how many it holds, and the segments sit in a menu
  /// beside them; without kinds the tabs pick the segment.
  Widget _filter() {
    if (widget.kinds.isEmpty) {
      return FilterTabs(
        labels: [for (final segment in widget.segments) segment.label],
        counts: [for (final segment in widget.segments) _count(segment.query)],
        selected: _segment,
        onSelected: (index) => setState(() => _segment = index),
      );
    }
    final kinds = [null, ...widget.kinds];
    return FilterTabs(
      labels: [for (final kind in kinds) kind?.plural ?? 'All'],
      counts: [for (final kind in kinds) _count(_current.query.ofKind(kind))],
      selected: kinds.indexOf(_kind),
      onSelected: (index) => setState(() => _kind = kinds[index]),
      trailing: _segmentMenu(),
    );
  }

  Widget _segmentMenu() {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return PopupMenuButton<int>(
      key: const Key('segment-menu'),
      tooltip: 'Show',
      initialValue: _segment,
      onSelected: (index) => setState(() => _segment = index),
      itemBuilder: (_) => [
        for (final (index, segment) in widget.segments.indexed)
          PopupMenuItem(value: index, child: Text(segment.label)),
      ],
      child: SizedBox(
        height: 48,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_current.label, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
            const SizedBox(width: 2),
            Icon(Icons.expand_more, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}
