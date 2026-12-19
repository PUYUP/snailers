import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart' show KindEnum;

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';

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
  ItemQuery get _query => _current.query.ofKind(_kind).searching(_search);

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
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 24,
        title: _searching
            ? TextField(
                key: const Key('tab-search'),
                controller: _searchField,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Search, or #hashtag',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onSubmitted: (text) => setState(() => _search = text),
              )
            : const Wordmark(),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
          ...widget.actions,
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: widget.addTooltip,
        onPressed: () => widget.onAdd(context, _current, _kind),
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(itemsProvider(query).future),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Text(widget.title, style: theme.textTheme.headlineMedium),
              ),
            ),
            if (widget.header case final header?) SliverToBoxAdapter(child: header),
            if (widget.kinds.isNotEmpty) SliverToBoxAdapter(child: _kindFilter()),
            SliverToBoxAdapter(child: _segments()),
            ...switch (items) {
              AsyncData(:final value) when value.items.isEmpty => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: QuietMessage(
                    icon: query.isSearching ? Icons.search_off_outlined : null,
                    title: query.isSearching ? 'Nothing matches' : _current.emptyTitle,
                    body: query.isSearching ? 'Try other words.' : _current.emptyBody,
                  ),
                ),
              ],
              AsyncData(:final value) => [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  sliver: SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisSpacing: 28,
                      crossAxisSpacing: 20,
                      childAspectRatio: 0.74,
                    ),
                    itemCount: value.items.length,
                    itemBuilder: (context, index) {
                      if (index == value.items.length - 1 && value.hasMore) {
                        // Not during build: loading more changes the provider's state.
                        final controller = ref.read(itemsProvider(query).notifier);
                        WidgetsBinding.instance.addPostFrameCallback((_) => controller.loadMore());
                      }
                      final item = value.items[index];
                      return ItemCard(item: item, onTap: () => context.push(Routes.item(item.id)));
                    },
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
    );
  }

  Widget _kindFilter() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
    child: SegmentedButton<KindEnum?>(
      key: const Key('kind-filter'),
      showSelectedIcon: false,
      segments: [
        const ButtonSegment(value: null, label: Text('All')),
        for (final kind in widget.kinds) ButtonSegment(value: kind, label: Text(kind.plural)),
      ],
      selected: {_kind},
      onSelectionChanged: (selection) => setState(() => _kind = selection.first),
    ),
  );

  Widget _segments() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
    child: Row(
      children: [
        for (final (index, segment) in widget.segments.indexed) ...[
          ChoiceChip(
            label: Text(segment.label),
            selected: index == _segment,
            onSelected: (_) => setState(() => _segment = index),
          ),
          const SizedBox(width: 8),
        ],
      ],
    ),
  );
}
