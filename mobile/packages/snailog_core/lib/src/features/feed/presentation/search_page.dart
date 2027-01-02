import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/controls.dart';
import '../../../ui/list_end.dart';
import '../../../ui/responsive.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../people/people_providers.dart';
import '../../people/person_tile.dart';
import '../application/feed_providers.dart';
import 'makers_to_follow.dart';
import 'tags.dart';

/// Finding people by their name or @username, and hashtags. What's typed stays when going from
/// one to the other.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({this.tags = false, super.key});

  /// Opens at the hashtags.
  final bool tags;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late bool _tags = widget.tags;
  String _typed = '';
  Timer? _soon;

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  void _type(String text) {
    _soon?.cancel();
    // Not for every letter.
    _soon = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _typed = text.trim());
    });
  }

  void _enter(String text) {
    if (!_tags) {
      _soon?.cancel();
      return setState(() => _typed = text.trim());
    }
    final tag = plainTag(text);
    if (tag.isNotEmpty) unawaited(context.push(Routes.tag(tag)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            key: const Key('search'),
            textInputAction: TextInputAction.search,
            autocorrect: false,
            onChanged: _type,
            onSubmitted: _enter,
            decoration: InputDecoration(
              isDense: true,
              hintText: _tags ? tr('Search hashtags') : tr('Name or @username'),
              prefixIcon: Icon(
                _tags ? Icons.tag_rounded : Icons.person_search_outlined,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              filled: true,
              fillColor: colors.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          ReadableWidth(
            max: readableRow,
            child: FilterTabs(
              labels: [tr('People'), tr('Hashtags')],
              selected: _tags ? 1 : 0,
              onSelected: (index) => setState(() => _tags = index == 1),
            ),
          ),
          Expanded(child: _tags ? FindTags(plainTag(_typed)) : _FindPeople(_typed)),
        ],
      ),
    );
  }
}

class _FindPeople extends ConsumerStatefulWidget {
  const _FindPeople(this.words);

  final String words;

  @override
  ConsumerState<_FindPeople> createState() => _FindPeopleState();
}

class _FindPeopleState extends ConsumerState<_FindPeople> {
  /// Followed or not here: they stay where they are in the list.
  final _follows = <String, bool>{};
  final _busy = <String>{};

  Future<void> _follow(String handle, {required bool on}) async {
    setState(() => _busy.add(handle));
    final done = await runAction(
      context,
      () => ref.read(feedActionsProvider).follow(handle, on: on),
    );
    if (!mounted) return;
    setState(() {
      _busy.remove(handle);
      if (done) _follows[handle] = on;
    });
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    final provider = peopleProvider(words);
    void more() => ref.read(provider.notifier).loadMore();
    final sides = readable(context, EdgeInsets.zero, max: readableRow);
    return AsyncSection(
      value: ref.watch(provider),
      onRetry: () => ref.invalidate(provider),
      builder: (page) => CustomScrollView(
        key: ValueKey('people $words'),
        slivers: [
          if (words.isEmpty) const SliverToBoxAdapter(child: MakersToFollow()),
          if (page.items.isEmpty)
            SliverToBoxAdapter(
              child: words.isEmpty
                  ? QuietMessage(title: tr('Find people'), body: tr('By their name or @username.'))
                  : QuietMessage(
                      title: tr('Nothing matches'),
                      body: tr(
                        'Who never shared anything with everyone is only found by their whole @username.',
                      ),
                    ),
            )
          else ...[
            if (words.isEmpty)
              SliverPadding(
                padding: sides,
                sliver: SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: Text(
                      tr('People you know'),
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            SliverPadding(
              padding: sides.copyWith(bottom: 32),
              sliver: SliverList.builder(
                itemCount: page.items.length + 1,
                itemBuilder: (_, index) {
                  if (index == page.items.length) return ListEnd(page: page, onMore: more);
                  nearEnd(page, index, more);
                  return _row(page.items[index]);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(Person person) {
    final handle = person.handle;
    if (handle == null) return const SizedBox.shrink();
    final follows = _follows[handle] ?? person.isFollowing;
    final onPressed = _busy.contains(handle)
        ? null
        : () => unawaited(_follow(handle, on: !follows));
    const size = Size(96, 44);
    return PersonTile(
      person.author,
      key: ValueKey('person $handle'),
      // Whether I follow them is on the button.
      note: person.followsMe ? tr('Follows you') : null,
      onTap: () => unawaited(context.push(Routes.author(handle))),
      button: follows
          ? OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: size),
              onPressed: onPressed,
              child: Text(tr('Following')),
            )
          : FilledButton(
              style: FilledButton.styleFrom(minimumSize: size),
              onPressed: onPressed,
              child: Text(tr('Follow')),
            ),
    );
  }
}
