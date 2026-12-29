import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../../../ui/list_end.dart';
import '../../../ui/responsive.dart';
import '../../../ui/search_box.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../application/feed_providers.dart';
import 'challenge.dart';
import 'feed_tab.dart' show FeedList;

/// The colours hashtags get in turn.
Color tagColor(BuildContext context, int index) =>
    const [AppTheme.sage, AppTheme.lilac, AppTheme.butter, AppTheme.rose][index % 4].of(context);

/// The hashtags of something shared, in its words; each opens all that has it.
class TagWords extends StatelessWidget {
  const TagWords(this.tags, {this.style, super.key});

  final List<String> tags;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 10,
      children: [
        for (final tag in tags)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => context.push(Routes.tag(tag)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '#$tag',
                style: (style ?? theme.textTheme.bodyMedium)?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A hashtag on a piece of colour, to tap.
class TagChip extends StatelessWidget {
  const TagChip(this.tag, {required this.index, super.key});

  final String tag;
  final int index;

  @override
  Widget build(BuildContext context) => Material(
    color: tagColor(context, index),
    shape: const StadiumBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => context.push(Routes.tag(tag)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Text(
          '#$tag',
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );
}

String _used(FeedTag tag) => [
  tag.people == 1 ? tr('1 person') : tr('{count} people', {'count': tag.people}),
  tag.posts == 1 ? tr('1 post') : tr('{count} posts', {'count': tag.posts}),
].join('  ·  ');

/// On its own page it's about who follows it: that goes up at once when someone does.
String _followed(FeedTag tag) => [
  '${tag.followers} ${tag.followers == 1 ? tr('follower') : tr('followers')}',
  tag.posts == 1 ? tr('1 post') : tr('{count} posts', {'count': tag.posts}),
].join('  ·  ');

/// Everything shared with one hashtag, and following it.
class TagPage extends ConsumerWidget {
  const TagPage(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tag = ref.watch(tagProvider(name)).value;
    return Scaffold(
      appBar: AppBar(),
      body: FeedList(
        query: (
          segment: FeedSegment.latest,
          author: null,
          tag: name,
          module: null,
          show: FeedShow.all,
        ),
        myHandle: ref.watch(myProfileProvider).value?.handle,
        emptyTitle: tr('Nothing with #{tag}', {'tag': name}),
        header: [
          ReadableWidth(
            max: readableRow,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '#$name',
                              style: AppTheme.handwritten(
                                fontSize: 38,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            Text(
                              tag == null ? '' : _followed(tag),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (tag != null) _FollowTag(tag),
                    ],
                  ),
                  ChallengeLine(name),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FollowTag extends ConsumerStatefulWidget {
  const _FollowTag(this.tag);

  final FeedTag tag;

  @override
  ConsumerState<_FollowTag> createState() => _FollowTagState();
}

class _FollowTagState extends ConsumerState<_FollowTag> {
  bool _busy = false;

  Future<void> _toggle() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ref.read(feedActionsProvider).followTag(widget.tag.name, on: !widget.tag.following),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy ? null : _toggle;
    const size = Size(96, 44);
    return widget.tag.following
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            child: Text(tr('Following')),
          )
        : FilledButton(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            child: Text(tr('Follow')),
          );
  }
}

/// Finding hashtags: those I follow, the busy ones of these days, and any other by its name.
class TagsPage extends ConsumerStatefulWidget {
  const TagsPage({super.key});

  @override
  ConsumerState<TagsPage> createState() => _TagsPageState();
}

class _TagsPageState extends ConsumerState<TagsPage> {
  String _typed = '';
  Timer? _soon;

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  /// Of those that are followed; the others are on a page of their own.
  static const _few = 15;

  static String _plain(String text) => text.trim().replaceAll('#', '').trim().toLowerCase();

  void _type(String text) {
    _soon?.cancel();
    // Not for every letter.
    _soon = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _typed = _plain(text));
    });
  }

  void _open(String text) {
    final tag = _plain(text);
    if (tag.isNotEmpty) unawaited(context.push(Routes.tag(tag)));
  }

  Widget _title(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 22, 0, 10),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            key: const Key('tag-search'),
            textInputAction: TextInputAction.search,
            onChanged: _type,
            onSubmitted: _open,
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('Search hashtags'),
              prefixIcon: Icon(Icons.tag_rounded, size: 20, color: colors.onSurfaceVariant),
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
      body: ListView(
        padding: readable(context, const EdgeInsets.fromLTRB(20, 0, 20, 32), max: 560),
        children: _typed.isEmpty ? _toStart() : _found(),
      ),
    );
  }

  List<Widget> _toStart() {
    final mine = ref.watch(followedTagsProvider('')).value;
    final followed = mine?.items ?? const <FeedTag>[];
    final busy = ref.watch(tagsFoundProvider(''));
    final challenge = ref.watch(challengeProvider).value;
    return [
      if (challenge != null) ...[const SizedBox(height: 12), ChallengeCard(challenge)],
      if (followed.isNotEmpty) ...[
        _title(tr('Hashtags you follow')),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, tag) in followed.indexed.take(_few)) TagChip(tag.name, index: index),
            if (followed.length > _few)
              ActionChip(
                label: Text(mine!.hasMore ? tr('See more') : '+${followed.length - _few}'),
                tooltip: tr('See more'),
                onPressed: () => unawaited(
                  Navigator.of(context)
                      .push<void>(MaterialPageRoute(builder: (_) => const FollowedTagsPage())),
                ),
              ),
          ],
        ),
      ],
      _title(tr('Busy this week')),
      AsyncSection(
        value: busy,
        onRetry: () => ref.invalidate(tagsFoundProvider('')),
        builder: (tags) => tags.isEmpty
            ? Text(
                tr('Quiet for now. Put a hashtag on what you share, and it can be here.'),
                style: Theme.of(context).textTheme.bodyLarge,
              )
            : Column(
                children: [for (final (index, tag) in tags.indexed) _TagRow(tag, index: index)],
              ),
      ),
    ];
  }

  List<Widget> _found() {
    final found = ref.watch(tagsFoundProvider(_typed)).value ?? const <FeedTag>[];
    return [
      const SizedBox(height: 12),
      // What was typed itself can be opened too, and followed before anyone uses it.
      if (!found.any((tag) => tag.name == _typed))
        _TagRow(
          FeedTag(name: _typed, people: 0, posts: 0, followers: 0, following: false),
          index: 3,
        ),
      for (final (index, tag) in found.indexed) _TagRow(tag, index: index),
    ];
  }
}

/// All the hashtags I follow, with a field to find one of them.
class FollowedTagsPage extends ConsumerStatefulWidget {
  const FollowedTagsPage({super.key});

  @override
  ConsumerState<FollowedTagsPage> createState() => _FollowedTagsPageState();
}

class _FollowedTagsPageState extends ConsumerState<FollowedTagsPage> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final provider = followedTagsProvider(_search);
    void more() => ref.read(provider.notifier).loadMore();
    final sides = readable(context, const EdgeInsets.symmetric(horizontal: 20), max: 560);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Hashtags you follow'))),
      body: Column(
        children: [
          Padding(
            padding: sides.copyWith(top: 4, bottom: 8),
            child: SearchBox(
              hint: tr('Search hashtags'),
              onChanged: (text) => setState(() => _search = _TagsPageState._plain(text)),
            ),
          ),
          Expanded(
            child: AsyncSection(
              value: ref.watch(provider),
              onRetry: () => ref.invalidate(provider),
              builder: (page) => page.items.isEmpty
                  ? QuietMessage(title: tr('Nothing matches'))
                  : ListView.builder(
                      padding: sides.copyWith(bottom: 32),
                      itemCount: page.items.length + 1,
                      itemBuilder: (_, index) {
                        if (index == page.items.length) return ListEnd(page: page, onMore: more);
                        nearEnd(page, index, more);
                        return _TagRow(page.items[index], index: index);
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TagRow extends StatelessWidget {
  const _TagRow(this.tag, {required this.index});

  final FeedTag tag;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => context.push(Routes.tag(tag.name)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tagColor(context, index),
                borderRadius: BorderRadius.circular(15),
              ),
              child: ExcludeSemantics(
                child: Text('#', style: AppTheme.handwritten(fontSize: 28, color: AppTheme.ink)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '#${tag.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (tag.posts > 0)
                    Text(
                      _used(tag),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
