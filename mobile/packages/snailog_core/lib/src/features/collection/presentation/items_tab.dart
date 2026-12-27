import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/router.dart';
import '../../../ui/snail.dart';
import '../../../ui/tab_header.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import '../../modules/presentation/module_scope.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;
import '../../../i18n/tr.dart';

/// One slice of a tab ("In stock", "Wishlist", …): its query and its empty state.
class TabSegment {
  const TabSegment(
    this.label,
    this.query, {
    required this.emptyTitle,
    this.emptyBody,
    this.empty,
    this.above,
  });

  final String label;
  final ItemQuery query;

  final String emptyTitle;
  final String? emptyBody;

  /// In place of the empty title and body.
  final Widget? empty;

  /// Between the segments and the items, unless searching.
  final Widget? above;
}

/// A tab of the user's own items: title, segments, search ("#tag" filters by hashtag), a
/// grid, and an add button that knows which segment it's on.
class ItemsTab extends ConsumerStatefulWidget {
  const ItemsTab({
    required this.title,
    required this.segments,
    required this.onAdd,
    this.addTooltip = 'Add',
    super.key,
  });

  final String title;
  final List<TabSegment> segments;

  final void Function(BuildContext context, TabSegment segment) onAdd;
  final String addTooltip;

  @override
  ConsumerState<ItemsTab> createState() => _ItemsTabState();
}

class _ItemsTabState extends ConsumerState<ItemsTab> {
  int _segment = 0;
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
  ItemQuery get _base => _current.query.inModule(ModuleScope.moduleOf(context));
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
        tooltip: tr(widget.addTooltip),
        onPressed: () => widget.onAdd(context, _current),
        child: const Icon(Icons.add),
      ),
      // The header reaches under the status bar itself.
      body: SafeArea(
        top: false,
        bottom: false,
        child: HeaderLayout(
          header: _header(),
          child: RefreshIndicator(
            onRefresh: () {
              ref.invalidate(itemCountProvider);
              return ref.refresh(itemsProvider(query).future);
            },
            child: CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: HeaderLayout.room),
                SliverToBoxAdapter(child: _filter()),
                ...switch (items) {
                  AsyncData(:final value) when value.items.isEmpty => [
                    if (_current.empty case final empty? when !query.isSearching)
                      SliverToBoxAdapter(child: empty)
                    else
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: QuietMessage(
                          title: query.isSearching ? tr('Nothing matches') : _current.emptyTitle,
                          body: query.isSearching ? tr('Try other words.') : _current.emptyBody,
                        ),
                      ),
                  ],
                  AsyncData(:final value) => [
                    if (_current.above case final above? when !query.isSearching)
                      SliverToBoxAdapter(child: above),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                      sliver: SliverMasonryGrid(
                        gridDelegate: const SliverSimpleGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                        ),
                        mainAxisSpacing: 30,
                        crossAxisSpacing: 20,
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
      ),
    );
  }

  TabHeader _header() => TabHeader(
    leading: const HomeButton(),
    title: widget.title,
    searchField: !_searching
        ? null
        : HeaderSearch(
            key: const Key('tab-search'),
            controller: _searchField,
            hint: tr('Search, or #hashtag'),
            onSubmitted: (text) => setState(() => _search = text),
          ),
    actions: [
      const NotificationsBell(),
      IconButton(
        tooltip: _searching ? tr('Close search') : tr('Search'),
        icon: Icon(_searching ? Icons.close : Icons.search),
        onPressed: _toggleSearch,
      ),
    ],
  );

  /// How many items [query] matches in this hobby (null until known).
  int? _count(ItemQuery query) =>
      ref.watch(itemCountProvider(query.inModule(ModuleScope.moduleOf(context)))).value;

  Widget _filter() => FilterTabs(
    labels: [for (final segment in widget.segments) segment.label],
    counts: [for (final segment in widget.segments) _count(segment.query)],
    selected: _segment,
    onSelected: (index) => setState(() => _segment = index),
  );
}
