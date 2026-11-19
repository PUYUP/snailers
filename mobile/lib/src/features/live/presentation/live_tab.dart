import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailstamp_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../collection/presentation/labels.dart';
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import '../application/live_providers.dart';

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

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(liveListProvider(_state));
    final mine = ref.watch(myLiveSessionProvider).value;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(toolbarHeight: 64, titleSpacing: 24, title: const Wordmark()),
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
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(myLiveSessionProvider)
            ..invalidate(liveListProvider(_state));
          await ref.read(liveListProvider(_state).future);
        },
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Text('Live', style: theme.textTheme.headlineMedium),
              ),
            ),
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                child: Row(
                  children: [
                    for (final (state, label) in const [
                      (LiveListState.now, 'Now'),
                      (LiveListState.recent, 'Recent'),
                    ]) ...[
                      ChoiceChip(
                        label: Text(label),
                        selected: _state == state,
                        onSelected: (_) => setState(() => _state = state),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
            ...switch (sessions) {
              AsyncData(:final value) when value.isEmpty => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: QuietMessage(
                    icon: Icons.radio_button_unchecked,
                    title: _state == LiveListState.now ? 'Nobody is live' : 'Nothing recent',
                    body:
                        'Start a session and others can follow your page as it comes '
                        'together: what you use, and photos if you like.',
                  ),
                ),
              ],
              AsyncData(:final value) => [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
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
                    onRetry: () => ref.invalidate(liveListProvider(_state)),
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
          style: TextStyle(
            color: red,
            fontSize: 11,
            letterSpacing: 1.6,
            fontWeight: FontWeight.w600,
          ),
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
                      style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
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
          .start(StartRequest(name: name, visibility: _visibility, sensitive: _sensitive));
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
