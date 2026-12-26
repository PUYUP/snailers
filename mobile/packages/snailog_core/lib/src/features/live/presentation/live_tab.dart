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
import '../application/live_providers.dart';
import 'live_card.dart';
import '../../modules/presentation/module_scope.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;
import '../../../ui/responsive.dart';
import '../../../ui/packs/pack.dart';
import '../../packs/pack_choice.dart';
import '../../packs/pack_picker.dart';

/// "4 min", "1 h 12 min".
String duration(Duration elapsed) {
  final minutes = elapsed.inMinutes;
  if (minutes < 60) return '${minutes < 1 ? '<1' : minutes} m';
  return '${minutes ~/ 60} h ${minutes % 60} m';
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
                      padding: readable(context, const EdgeInsets.fromLTRB(24, 12, 24, 110)),
                      sliver: SliverList.separated(
                        itemCount: value.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 26),
                        itemBuilder: (context, index) => LiveCard(
                          key: ValueKey(value[index].id),
                          session: value[index],
                          index: index,
                        ),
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
  late WashiPack _pack = ref.read(packProvider);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    if (!canWear(ref, _pack)) {
      if (!await offerPack(context, ref, _pack) || !mounted) return;
    }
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
              pack: _pack.id,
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
            const SizedBox(height: 12),
            PackPicker(
              title: 'Dress it up',
              value: _pack,
              onChanged: (pack) => setState(() => _pack = pack),
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: ref.watch(packOpenProvider)(_pack) ? 'Start' : 'Use ${_pack.label} with PRO',
              busy: _busy,
              onPressed: _name.text.trim().isEmpty ? null : _start,
            ),
          ],
        ),
      ),
    );
  }
}
