import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../application/collection_providers.dart';
import 'collection_widgets.dart';
import 'labels.dart';

/// Home: the whole collection as a grid, filtered by kind, hashtag or search.
class CollectionPage extends ConsumerStatefulWidget {
  const CollectionPage({super.key});

  @override
  ConsumerState<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends ConsumerState<CollectionPage> {
  ItemQuery _query = allItems;
  final _search = TextEditingController();
  bool _searching = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(ItemQuery query) => setState(() => _query = query);

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(itemsProvider(_query));
    final tags = ref.watch(tagsProvider).value ?? const <Tag>[];
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 24,
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Search your collection',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                onSubmitted: (text) => _setQuery((
                  kind: _query.kind,
                  tag: _query.tag,
                  search: text.trim().isEmpty ? null : text.trim(),
                )),
              )
            : const Wordmark(),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _search.clear();
                _query = (kind: _query.kind, tag: _query.tag, search: null);
              }
            }),
          ),
          IconButton(
            tooltip: 'Profile',
            icon: const Icon(Icons.person_outline),
            onPressed: () => context.push(Routes.profile),
          ),
          const SizedBox(width: 12),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add to collection',
        // Filtered to one kind: that's what is being added.
        onPressed: () => switch (_query.kind) {
          final kind? => context.push(Routes.newItem(kind)),
          null => showAddItemSheet(context),
        },
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(itemsProvider(_query).future),
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Text('Collection', style: theme.textTheme.headlineMedium),
              ),
            ),
            SliverToBoxAdapter(child: _filters(tags)),
            ...switch (items) {
              AsyncData(:final value) when value.items.isEmpty => [
                SliverFillRemaining(hasScrollBody: false, child: _empty()),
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
                        final controller = ref.read(itemsProvider(_query).notifier);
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
                    onRetry: () => ref.invalidate(itemsProvider(_query)),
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

  Widget _filters(List<Tag> tags) {
    final kinds = <KindEnum?>[null, KindEnum.consumable, KindEnum.durable, KindEnum.creation];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
      child: Row(
        children: [
          for (final kind in kinds) ...[
            ChoiceChip(
              label: Text(kind?.plural ?? 'All'),
              selected: _query.kind == kind,
              onSelected: (_) => _setQuery((kind: kind, tag: _query.tag, search: _query.search)),
            ),
            const SizedBox(width: 8),
          ],
          if (tags.isNotEmpty) ...[
            const SizedBox(width: 8),
            for (final tag in tags) ...[
              ChoiceChip(
                label: Text('#${tag.name}'),
                selected: _query.tag == tag.name,
                onSelected: (selected) => _setQuery((
                  kind: _query.kind,
                  tag: selected ? tag.name : null,
                  search: _query.search,
                )),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ],
      ),
    );
  }

  Widget _empty() {
    final filtered = _query != allItems;
    return QuietMessage(
      icon: filtered ? Icons.search_off_outlined : Icons.style_outlined,
      title: filtered ? 'Nothing matches' : 'Your collection starts here',
      body: filtered
          ? 'Try another filter or search.'
          : 'Add the stickers, pens and paper you have, then the pages you make with them.',
      action: filtered
          ? OutlinedButton(
              onPressed: () => _setQuery(allItems),
              child: const Text('Show everything'),
            )
          : OutlinedButton(
              onPressed: () => showAddItemSheet(context),
              child: const Text('Add the first one'),
            ),
    );
  }
}

/// "What are you adding?" Material, tool or creation, each to its own page.
Future<void> showAddItemSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  builder: (sheet) {
    final theme = Theme.of(sheet);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text('Add to collection', style: theme.textTheme.titleLarge),
            ),
            for (final kind in [KindEnum.consumable, KindEnum.durable, KindEnum.creation])
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Icon(kind.icon),
                title: Text(kind.label),
                subtitle: Text(
                  kind.explanation,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheet);
                  context.push(Routes.newItem(kind));
                },
              ),
          ],
        ),
      ),
    );
  },
);
