import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/controls.dart';
import '../../ui/list_end.dart';
import '../../ui/responsive.dart';
import '../../ui/say.dart';
import '../../ui/search_box.dart';
import '../../ui/washi.dart';
import '../collection/application/collection_providers.dart';
import '../collection/presentation/collection_widgets.dart';
import '../collection/presentation/item_steps.dart' show itemBar;
import '../collection/presentation/savable_page.dart';
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../modules/presentation/module_scope.dart';
import 'drawer_providers.dart';
import '../../i18n/tr.dart';

/// How many fit in the pocket of favorites.
const mostFavorites = 4;

enum _Of { all, materials, tools, shown }

/// Which of my materials and tools are in my drawer, for everyone to see: tapped in or out,
/// and up to four of them starred.
class DrawerPickPage extends ConsumerStatefulWidget {
  const DrawerPickPage({super.key});

  @override
  ConsumerState<DrawerPickPage> createState() => _DrawerPickPageState();
}

class _DrawerPickPageState extends ConsumerState<DrawerPickPage> {
  /// Only what's different from how it was.
  final _changed = <String, bool>{};

  /// In their order; null: as they were.
  List<String>? _favorites;
  final _edits = ValueNotifier(0);
  bool _busy = false;
  _Of _of = _Of.all;
  String _search = '';

  ItemQuery get _everything => const ItemQuery(
    inventory: true,
    status: StatusEnum.active,
  ).inModule(ModuleScope.moduleOf(context));

  ItemQuery get _query => ItemQuery(
    module: _everything.module,
    inventory: true,
    status: StatusEnum.active,
    kind: switch (_of) {
      _Of.materials => KindEnum.consumable,
      _Of.tools => KindEnum.durable,
      _ => null,
    },
    shown: _of == _Of.shown ? true : null,
  ).searching(_search);

  @override
  void dispose() {
    _edits.dispose();
    super.dispose();
  }

  List<String> get _wereFavorites => [
    for (final item in ref.read(myPageProvider).value?.favorites ?? const <DrawerItem>[]) item.id,
  ];

  bool _was(Item item) => item.visibility == VisibilityEnum.public;
  bool _isIn(Item item) => _changed[item.id] ?? _was(item);
  List<String> get _starred => _favorites ?? _wereFavorites;

  void _put(Item item, {required bool shown}) {
    shown == _was(item) ? _changed.remove(item.id) : _changed[item.id] = shown;
    if (!shown && _starred.contains(item.id)) {
      _setFavorites([..._starred]..remove(item.id));
    }
  }

  void _setFavorites(List<String> favorites) {
    final were = _wereFavorites;
    final same =
        favorites.length == were.length && favorites.indexed.every((f) => were[f.$1] == f.$2);
    _favorites = same ? null : favorites;
  }

  void _edit(VoidCallback change) {
    setState(change);
    _edits.value++;
  }

  void _star(Item item) {
    final starred = [..._starred];
    if (!starred.remove(item.id)) {
      if (starred.length == mostFavorites) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(tr('Four favorites fit in the pocket. Take one out first.'))),
          );
        return;
      }
      starred.add(item.id);
    }
    _edit(() => _setFavorites(starred));
  }

  Future<void> _all({required bool shown}) async {
    setState(() => _busy = true);
    final items = itemsProvider(_query);
    // The ones further down count too.
    final complete = await ref.read(items.notifier).loadAll();
    if (!mounted) return;
    if (!complete) {
      setState(() => _busy = false);
      return say(context, tr('Couldn\'t load this'));
    }
    _edit(() {
      _busy = false;
      for (final item in ref.read(items).value?.items ?? const <Item>[]) {
        _put(item, shown: shown);
      }
    });
  }

  void _discard() => _edit(() {
    _changed.clear();
    _favorites = null;
  });

  Future<void> _save() async {
    setState(() => _busy = true);
    final saved = await runAction(
      context,
      () => ref
          .read(drawerActionsProvider)
          .arrange(
            add: [
              for (final MapEntry(:key, :value) in _changed.entries)
                if (value) key,
            ],
            remove: [
              for (final MapEntry(:key, :value) in _changed.entries)
                if (!value) key,
            ],
            favorites: _favorites,
          ),
    );
    if (!mounted) return;
    _busy = false;
    if (!saved) return setState(() {});
    _discard();
    final handle = ref.read(myProfileProvider).value?.handle;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    if (handle == null) {
      // Without one there's no page for others to open.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Now pick a @handle, so people can find your drawer.'))),
      );
      context.pushReplacement(Routes.editProfile);
    } else {
      context.canPop() ? context.pop() : context.go(Routes.author(handle, drawer: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(myPageProvider)
      ..watch(myProfileProvider);
    final query = _query;
    final items = ref.watch(itemsProvider(query));
    final page = items.value;
    final loaded = page?.items ?? const <Item>[];
    void more() => ref.read(itemsProvider(query).notifier).loadMore();
    // Nothing to choose from while there's nothing at all.
    final some = ref.watch(itemsProvider(_everything)).value?.items.isNotEmpty ?? false;
    final all = loaded.isNotEmpty && loaded.every(_isIn);
    return SavablePage(
      appBar: itemBar(
        context,
        title: tr('Your drawer'),
        trailing: loaded.isEmpty
            ? null
            : TextButton(
                onPressed: _busy ? null : () => _all(shown: !all),
                child: Text(all ? tr('Pick none') : tr('Pick all')),
              ),
      ),
      edits: _edits,
      changes: () => _changed.length + (_favorites == null ? 0 : 1),
      busy: _busy,
      onSave: _save,
      onDiscard: _discard,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: readable(context, const EdgeInsets.fromLTRB(22, 20, 22, 0)),
            sliver: SliverToBoxAdapter(child: _intro(context)),
          ),
          if (some)
            SliverToBoxAdapter(
              child: ReadableWidth(
                max: readableRow,
                child: Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: SearchBox(
                          fieldKey: const Key('drawer-search'),
                          hint: tr('Search, or #hashtag'),
                          onChanged: (text) => setState(() => _search = text),
                        ),
                      ),
                      const SizedBox(height: 4),
                      FilterTabs(
                        labels: [tr('All'), tr('Materials'), tr('Tools'), tr('On my profile')],
                        selected: _of.index,
                        onSelected: (index) => setState(() => _of = _Of.values[index]),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (items.hasValue && loaded.isEmpty)
            SliverToBoxAdapter(
              child: query != _everything && some
                  ? QuietMessage(title: tr('Nothing matches'))
                  : QuietMessage(
                      title: tr('Nothing to show yet'),
                      body: tr('Add your materials and tools first.'),
                    ),
            )
          else if (loaded.isEmpty)
            SliverToBoxAdapter(
              child: AsyncSection(
                value: items,
                onRetry: () => ref.invalidate(itemsProvider(query)),
                builder: (_) => const SizedBox.shrink(),
              ),
            )
          else ...[
            SliverPadding(
              padding: readable(context, const EdgeInsets.fromLTRB(22, 16, 22, 0)),
              sliver: SliverMasonryGrid(
                gridDelegate: const SliverSimpleGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                ),
                mainAxisSpacing: 22,
                crossAxisSpacing: 18,
                delegate: SliverChildBuilderDelegate(childCount: loaded.length, (context, index) {
                  nearEnd(page!, index, more);
                  final item = loaded[index];
                  return _Pick(
                    key: ValueKey(item.id),
                    item: item,
                    shown: _isIn(item),
                    favorite: _starred.contains(item.id),
                    onTap: () => _edit(() => _put(item, shown: !_isIn(item))),
                    onStar: () => _star(item),
                  );
                }),
              ),
            ),
            SliverToBoxAdapter(
              child: ListEnd(page: page!, onMore: more),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: saveBarRoom)),
          ],
        ],
      ),
    );
  }

  Widget _intro(BuildContext context) => TapedSheet(
    color: AppTheme.lilac,
    tape: const Color(0xFFF5B63F),
    pattern: WashiPattern.zigzag,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('What would you show off?'),
          style: AppTheme.handwritten(fontSize: 28, height: 1.1, color: AppTheme.ink),
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'Everyone sees the photos, name, your words and how often you used it. Never the price, the shop or how many you have left. Star up to four favorites.',
          ),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.ink),
        ),
      ],
    ),
  );
}

class _Pick extends StatelessWidget {
  const _Pick({
    required this.item,
    required this.shown,
    required this.favorite,
    required this.onTap,
    required this.onStar,
    super.key,
  });

  final Item item;
  final bool shown;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback onStar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Semantics(
          button: true,
          selected: shown,
          label: item.name,
          excludeSemantics: true,
          onTap: onTap,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AnimatedOpacity(
                  opacity: shown ? 1 : 0.5,
                  duration: duration,
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ItemThumb(photoUrl: item.coverPhoto, kind: item.kind),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 7, 2, 0),
                  child: Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(height: 1.25),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: -6,
          top: -8,
          child: IgnorePointer(
            child: AnimatedScale(
              scale: shown ? 1 : 0,
              duration: duration,
              curve: Curves.easeOutBack,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: colors.tertiary,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.surface, width: 3),
                ),
                child: Icon(Icons.check_rounded, size: 18, color: colors.onTertiary),
              ),
            ),
          ),
        ),
        if (shown)
          Positioned(
            left: -4,
            top: -4,
            child: IconButton(
              tooltip: favorite ? tr('Not a favorite') : tr('Favorite'),
              isSelected: favorite,
              onPressed: onStar,
              icon: const _Star(Icons.star_outline_rounded, Color(0xFF6A5F56)),
              selectedIcon: const _Star(Icons.star_rounded, Color(0xFFE08A00)),
            ),
          ),
      ],
    );
  }
}

/// Readable on any photo.
class _Star extends StatelessWidget {
  const _Star(this.icon, this.color);

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: Color(0xF2FFFFFF), shape: BoxShape.circle),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Icon(icon, size: 22, color: color.of(context)),
    ),
  );
}
