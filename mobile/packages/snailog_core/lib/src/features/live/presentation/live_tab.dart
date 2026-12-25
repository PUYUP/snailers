import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/snail.dart';
import '../../../ui/tab_header.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import '../application/live_providers.dart';
import '../../modules/presentation/module_scope.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;
import '../../../ui/responsive.dart';

/// "4 min", "1 h 12 min".
String duration(Duration elapsed) {
  final minutes = elapsed.inMinutes;
  if (minutes < 60) return '${minutes < 1 ? '<1' : minutes} min';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}

/// People making something right now (or recently), and the way to go live.
class LiveTab extends ConsumerStatefulWidget {
  const LiveTab({super.key});

  @override
  ConsumerState<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends ConsumerState<LiveTab> {
  LiveListState _state = LiveListState.now;

  LiveQuery get _query => (state: _state, module: ModuleScope.moduleOf(context));

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(liveListProvider(_query));
    final mine = ref.watch(myLiveSessionProvider).value;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'live',
        onPressed: () => mine == null
            ? showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const StartLiveSheet(),
              )
            : context.push(Routes.liveSession(mine.id)),
        icon: const Icon(Icons.radio_button_checked, size: 18),
        label: Text(mine == null ? 'Start' : 'Your session'),
      ),
      // The header reaches under the status bar itself.
      body: SafeArea(
        top: false,
        bottom: false,
        child: HeaderLayout(
          header: const TabHeader(
            leading: HomeButton(),
            title: 'Live',
            actions: [NotificationsBell()],
          ),
          child: RefreshIndicator(
            onRefresh: () async {
              ref
                ..invalidate(myLiveSessionProvider)
                ..invalidate(liveListProvider(_query));
              await ref.read(liveListProvider(_query).future);
            },
            child: CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: HeaderLayout.room),
                SliverToBoxAdapter(
                  child: FilterTabs(
                    labels: const ['Now', 'Recent'],
                    selected: _state == LiveListState.now ? 0 : 1,
                    onSelected: (index) => setState(
                      () => _state = index == 0 ? LiveListState.now : LiveListState.recent,
                    ),
                  ),
                ),
                ...switch (sessions) {
                  AsyncData(:final value) when value.isEmpty => [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: QuietMessage(
                        title: _state == LiveListState.now ? 'Nobody is live' : 'Nothing recent',
                        body:
                            'Start a session and others can follow your page as it comes '
                            'together: what you use, and photos if you like.',
                      ),
                    ),
                  ],
                  AsyncData(:final value) => [
                    SliverPadding(
                      padding: readable(context, const EdgeInsets.fromLTRB(24, 8, 24, 96)),
                      sliver: SliverList.separated(
                        itemCount: value.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (context, index) => LiveTile(session: value[index]),
                      ),
                    ),
                  ],
                  _ => [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: AsyncSection(
                        value: sessions,
                        onRetry: () => ref.invalidate(liveListProvider(_query)),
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
}

/// Red dot + "LIVE", for sessions still going.
class LiveDot extends StatelessWidget {
  const LiveDot({super.key});

  @override
  Widget build(BuildContext context) {
    final red = Theme.of(context).colorScheme.error;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: red, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          'LIVE',
          style: TextStyle(color: red, fontSize: 13, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class LiveTile extends StatelessWidget {
  const LiveTile({required this.session, super.key});

  final LiveSession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final when = session.isLive
        ? duration(DateTime.now().difference(session.startedAt))
        : 'ended ${timeAgo(context, session.endedAt ?? session.startedAt)} ago';
    return InkWell(
      onTap: () => context.push(Routes.liveSession(session.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 64,
              child: session.cover == null || session.sensitive
                  ? ItemThumb(photoUrl: null, kind: KindEnum.creation, iconSize: 22)
                  : ItemThumb(photoUrl: session.cover, kind: KindEnum.creation),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (session.isLive) ...[const LiveDot(), const SizedBox(height: 4)],
                  Text(session.name, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      AuthorAvatar(name: session.author.name, url: session.author.avatar, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          [
                            session.author.handle == null
                                ? session.author.name
                                : '@${session.author.handle}',
                            when,
                            if (session.materialsUsed > 0) '${session.materialsUsed} used',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: muted,
                        ),
                      ),
                    ],
                  ),
                  if (session.status.isNotEmpty && session.isLive) ...[
                    const SizedBox(height: 4),
                    Text(
                      '“${session.status}”',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(fontSize: 20),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 20),
          ],
        ),
      ),
    );
  }
}

/// "What are you making?" Starts a draft creation and goes live.
class StartLiveSheet extends ConsumerStatefulWidget {
  const StartLiveSheet({super.key});

  @override
  ConsumerState<StartLiveSheet> createState() => _StartLiveSheetState();
}

class _StartLiveSheetState extends ConsumerState<StartLiveSheet> {
  final _name = TextEditingController();
  VisibilityEnum _visibility = VisibilityEnum.public;
  bool _sensitive = false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() => _busy = true);
    LiveSessionDetail? session;
    await runAction(context, () async {
      session = await ref
          .read(liveActionsProvider)
          .start(
            StartRequest(
              module: ModuleScope.moduleOf(context) ?? ModuleEnum.journaling,
              name: name,
              visibility: _visibility,
              sensitive: _sensitive,
            ),
          );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (session case final started?) {
      final router = GoRouter.of(context);
      Navigator.pop(context);
      unawaited(router.push(Routes.liveSession(started.id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Go live', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text('A draft creation is made for this session. Finish to publish it.', style: muted),
            const SizedBox(height: 24),
            TextField(
              key: const Key('live-name'),
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'What are you making?',
                hintText: 'Tuesday night journal',
              ),
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 24),
            SegmentedButton<VisibilityEnum>(
              segments: [
                for (final visibility in [
                  VisibilityEnum.public,
                  VisibilityEnum.unlisted,
                  VisibilityEnum.private,
                ])
                  ButtonSegment(value: visibility, label: Text(visibility.label)),
              ],
              selected: {_visibility},
              onSelectionChanged: (selection) => setState(() => _visibility = selection.first),
            ),
            const SizedBox(height: 8),
            Text(switch (_visibility) {
              VisibilityEnum.public => 'Listed under Live; published to the feed when you finish.',
              VisibilityEnum.unlisted => 'Only people with the link can follow along.',
              _ => 'Only you. Nobody can follow along.',
            }, style: muted),
            SwitchListTile(
              value: _sensitive,
              onChanged: (value) => setState(() => _sensitive = value),
              title: const Text('Sensitive content'),
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              label: 'Start',
              busy: _busy,
              onPressed: _name.text.trim().isEmpty ? null : _start,
            ),
          ],
        ),
      ),
    );
  }
}
