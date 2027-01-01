import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../ui/controls.dart';
import '../../../ui/responsive.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../kept/kept_bar.dart';
import '../../canvas/canvas_page.dart' show MadeView;
import '../../drawer/drawer_view.dart';
import '../../home/home_order.dart' show hasDigitalProvider;
import '../../safety/report_sheet.dart';
import '../application/feed_providers.dart';
import 'feed_card.dart';
import 'feed_tab.dart';
import 'share_page_sheet.dart';
import '../../../i18n/tr.dart';

enum _Tab { creations, pages, made, drawer }

/// A maker's public profile: their creations, the pages of their digital journals, and the drawer with the materials and tools
/// they show.
class AuthorPage extends ConsumerStatefulWidget {
  const AuthorPage({required this.handle, this.drawer = false, super.key});

  final String handle;

  /// Opens at the drawer.
  final bool drawer;

  @override
  ConsumerState<AuthorPage> createState() => _AuthorPageState();
}

class _AuthorPageState extends ConsumerState<AuthorPage> {
  late _Tab? _tab = widget.drawer ? _Tab.drawer : null;

  String get handle => widget.handle;

  @override
  Widget build(BuildContext context) {
    final author = ref.watch(authorProvider(handle));
    final myHandle = ref.watch(myProfileProvider).value?.handle;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(
        title: Text('@$handle'),
        actions: [
          if (handle == myHandle)
            const SharePageButton()
          else if (author.value?.webUrl case final url?)
            SharePageButton(url: url),
          if (handle != myHandle && author.value != null)
            SafetyMenu(
              handle: handle,
              person: true,
              report: (reason, note) =>
                  ref.read(feedActionsProvider).reportAuthor(handle, reason, note),
              onGone: () => Navigator.of(context).pop(),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: AsyncSection(
        value: author,
        onRetry: () => ref.invalidate(authorProvider(handle)),
        builder: (author) {
          final mine = handle == myHandle;
          // An empty drawer is only of interest to its maker.
          final tabs = [
            _Tab.creations,
            if (author.pages > 0) _Tab.pages,
            if (ref.watch(hasDigitalProvider) && (mine || author.made > 0)) _Tab.made,
            if (mine || author.drawer > 0) _Tab.drawer,
          ];
          int count(_Tab tab) => switch (tab) {
            _Tab.creations => author.creations,
            _Tab.pages => author.pages,
            _Tab.made => author.made,
            _Tab.drawer => author.drawer,
          };
          final tab = tabs.contains(_tab)
              ? _tab!
              : tabs.firstWhere((one) => count(one) > 0, orElse: () => tabs.first);
          // It stays here when the last thing on it is taken off.
          _tab ??= tab;
          final header = [
            const KeptBar(),
            ReadableWidth(
              max: readableRow,
              child: _head(author, muted: muted, mine: mine),
            ),
            if (tabs.length > 1)
              ReadableWidth(
                max: readableRow,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FilterTabs(
                    labels: [
                      for (final one in tabs)
                        switch (one) {
                          _Tab.creations => tr('Paper journal'),
                          _Tab.pages => tr('Digital journal'),
                          _Tab.made => mine ? tr('Made by me') : tr('Handmade'),
                          _Tab.drawer => tr('Drawer'),
                        },
                    ],
                    counts: [...tabs.map(count)],
                    selected: tabs.indexOf(tab),
                    onSelected: (index) => setState(() => _tab = tabs[index]),
                  ),
                ),
              )
            else
              const Divider(indent: 20, endIndent: 20),
          ];
          if (tab == _Tab.made) return MadeView(handle: handle, header: header, mine: mine);
          return tab == _Tab.drawer
              ? DrawerView(author: author, header: header, mine: mine)
              : FeedList(
                  query: (
                    segment: FeedSegment.shared,
                    author: handle,
                    tag: null,
                    module: null,
                    show: tab == _Tab.pages ? FeedShow.page : FeedShow.made,
                  ),
                  myHandle: myHandle,
                  emptyTitle: tr('Nothing shared yet'),
                  header: header,
                );
        },
      ),
    );
  }

  Widget _head(AuthorProfile author, {required TextStyle? muted, required bool mine}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
        child: Row(
          children: [
            AuthorAvatar(name: author.name, url: author.avatar, size: 64),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    author.name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${author.followerCount} ${author.followerCount == 1 ? tr('follower') : tr('followers')}',
                    style: muted,
                  ),
                ],
              ),
            ),
            if (!mine) _FollowButton(handle: handle, following: author.isFollowing),
          ],
        ),
      ),
      if (author.bio.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(author.bio, style: Theme.of(context).textTheme.bodyLarge),
        ),
      // Who follows them hears of it anyway.
      if (!mine && !author.isFollowing)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _LiveBell(handle: handle, on: author.liveBell),
        ),
    ],
  );
}

/// For who only wants to be there when they're live.
class _LiveBell extends ConsumerStatefulWidget {
  const _LiveBell({required this.handle, required this.on});

  final String handle;
  final bool on;

  @override
  ConsumerState<_LiveBell> createState() => _LiveBellState();
}

class _LiveBellState extends ConsumerState<_LiveBell> {
  bool _busy = false;

  Future<void> _toggle() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ref.read(feedActionsProvider).remindOfLives(widget.handle, on: !widget.on),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: widget.on,
    child: TextButton.icon(
      onPressed: _busy ? null : _toggle,
      icon: Icon(
        widget.on ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
        size: 22,
      ),
      label: Text(
        widget.on ? tr('You’ll hear when they go live') : tr('Remind me when they go live'),
      ),
    ),
  );
}

class _FollowButton extends ConsumerStatefulWidget {
  const _FollowButton({required this.handle, required this.following});

  final String handle;
  final bool following;

  @override
  ConsumerState<_FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<_FollowButton> {
  bool _busy = false;

  Future<void> _toggle() async {
    setState(() => _busy = true);
    await runAction(
      context,
      () => ref.read(feedActionsProvider).follow(widget.handle, on: !widget.following),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy ? null : _toggle;
    // The theme's buttons are full width; this one sits beside the name.
    const size = Size(96, 44);
    return widget.following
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
