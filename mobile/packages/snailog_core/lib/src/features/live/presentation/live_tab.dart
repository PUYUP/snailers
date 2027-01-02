import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../core/paged.dart';
import '../../../core/uuid.dart';
import '../../../ui/list_end.dart';
import '../../../ui/snail.dart';
import '../../../ui/tab_header.dart';
import '../../auth/presentation/auth_ui.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../kept/kept_bar.dart';
import '../../kept/kept_collection.dart' show keptProvider;
import '../application/live_providers.dart';
import 'live_card.dart';
import 'live_settings.dart';
import 'planned.dart';
import '../../modules/presentation/module_scope.dart';
import '../../notifications/presentation/notifications_page.dart' show NotificationsBell;
import '../../people/guests.dart';
import '../../people/people_providers.dart' show handlesOf;
import '../../../ui/responsive.dart';
import '../../../ui/packs/pack.dart';
import '../../packs/pack_choice.dart';
import '../../packs/pack_picker.dart';
import '../../../i18n/tr.dart';

/// "4 m", "2 h", "1 h 12 m".
String duration(Duration elapsed) {
  final minutes = elapsed.inMinutes;
  if (minutes < 60) return tr('{m} m', {'m': minutes < 1 ? '<1' : minutes});
  if (minutes % 60 == 0) return tr('{h} h', {'h': minutes ~/ 60});
  return tr('{h} h {m} m', {'h': minutes ~/ 60, 'm': minutes % 60});
}

/// People making something right now (or recently), and the way to go live.
class LiveTab extends ConsumerStatefulWidget {
  const LiveTab({this.coming = false, super.key});

  /// Opens at the ones planned.
  final bool coming;

  @override
  ConsumerState<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends ConsumerState<LiveTab> {
  static List<String> get _tabs => [tr('Now'), tr('Coming up'), tr('Recent')];
  static const _coming = 1;

  late int _tab = widget.coming ? _coming : 0;

  LiveListState get _state => _tab == 0 ? LiveListState.now : LiveListState.recent;
  LiveQuery get _query => (state: _state, module: ModuleScope.moduleOf(context));

  Future<void> _sheet({PlannedLive? planned}) async {
    final toldOf = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => StartLiveSheet(planned: planned, later: planned == null && _tab == _coming),
    );
    if (toldOf == true && mounted) setState(() => _tab = _coming);
  }

  @override
  Widget build(BuildContext context) {
    final mine = ref.watch(myLiveSessionProvider).value;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'live',
        onPressed: () =>
            mine == null || _tab == _coming ? _sheet() : context.push(Routes.liveSession(mine.id)),
        icon: Icon(
          _tab == _coming ? Icons.event_outlined : Icons.radio_button_checked,
          size: _tab == _coming ? 22 : 18,
        ),
        label: Text(
          _tab == _coming
              ? tr('Plan one')
              : mine == null
              ? tr('Start')
              : tr('Your session'),
        ),
      ),
      // The header reaches under the status bar itself.
      body: SafeArea(
        top: false,
        bottom: false,
        child: HeaderLayout(
          header: TabHeader(
            leading: HomeButton(),
            title: tr('Live'),
            actions: [NotificationsBell()],
          ),
          child: RefreshIndicator(
            onRefresh: () {
              ref.invalidate(myLiveSessionProvider);
              return runAction(
                context,
                () => _tab == _coming
                    ? ref.read(plannedLivesProvider(_query.module).notifier).startOver()
                    : ref.read(liveListProvider(_query).notifier).startOver(),
              );
            },
            child: CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: HeaderLayout.room),
                const SliverToBoxAdapter(child: KeptBar()),
                SliverToBoxAdapter(
                  child: FilterTabs(
                    labels: _tabs,
                    selected: _tab,
                    onSelected: (index) => setState(() => _tab = index),
                  ),
                ),
                if (_tab == _coming)
                  _list(
                    ref.watch(plannedLivesProvider(_query.module)),
                    onRetry: () => ref.invalidate(plannedLivesProvider(_query.module)),
                    onMore: () => ref.read(plannedLivesProvider(_query.module).notifier).loadMore(),
                    emptyTitle: tr('Nothing planned'),
                    emptyBody: tr(
                      'Say when you’ll go live, and the people who follow you can ask for a reminder.',
                    ),
                    card: (index, planned) => PlannedCard(
                      key: ValueKey(planned.id),
                      planned: planned,
                      index: index,
                      onStart: () => _sheet(planned: planned),
                    ),
                  )
                else
                  _list(
                    ref.watch(liveListProvider(_query)),
                    onRetry: () => ref.invalidate(liveListProvider(_query)),
                    onMore: () => ref.read(liveListProvider(_query).notifier).loadMore(),
                    emptyTitle: _state == LiveListState.now
                        ? tr('Nobody is live')
                        : tr('Nothing recent'),
                    emptyBody: tr(
                      'Start a session and others can follow your page as it comes together: what you use, and photos if you like.',
                    ),
                    card: (index, session) =>
                        LiveCard(key: ValueKey(session.id), session: session, index: index),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list<T>(
    AsyncValue<Paged<T>> rows, {
    required VoidCallback onRetry,
    required VoidCallback onMore,
    required String emptyTitle,
    required String emptyBody,
    required Widget Function(int index, T row) card,
  }) => switch (rows) {
    AsyncValue(:final value?) when value.items.isEmpty => SliverFillRemaining(
      hasScrollBody: false,
      child: QuietMessage(title: emptyTitle, body: emptyBody),
    ),
    AsyncValue(:final value?) => SliverPadding(
      padding: readable(context, const EdgeInsets.fromLTRB(24, 16, 24, 110)),
      sliver: SliverList.separated(
        itemCount: value.items.length + (value.hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 28),
        itemBuilder: (_, index) {
          nearEnd(value, index, onMore);
          return index == value.items.length
              ? ListEnd(page: value, onMore: onMore)
              : card(index, value.items[index]);
        },
      ),
    ),
    _ => SliverFillRemaining(
      hasScrollBody: false,
      child: AsyncSection(value: rows, onRetry: onRetry, builder: (_) => const SizedBox.shrink()),
    ),
  };
}

/// "What are you making?" Starts a draft creation and goes live, or tells when that will
/// be; closes with true after telling.
class StartLiveSheet extends ConsumerStatefulWidget {
  const StartLiveSheet({this.later = false, this.planned, super.key});

  final bool later;

  /// The one planned that starts now.
  final PlannedLive? planned;

  @override
  ConsumerState<StartLiveSheet> createState() => _StartLiveSheetState();
}

class _StartLiveSheetState extends ConsumerState<StartLiveSheet> {
  late final _name = TextEditingController(text: widget.planned?.name);
  late bool _later = widget.later;
  final _now = DateTime.now();
  late DateTime _when = WhenPicker.suggested(_now);

  /// Like everything else it's private, unless everyone was told of it already.
  late VisibilityEnum _visibility = widget.planned == null
      ? VisibilityEnum.private
      : VisibilityEnum.public;

  /// When it's for chosen people.
  List<Author> _people = const [];
  bool _sensitive = false;
  late WashiPack _pack = ref.read(packProvider);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _plan() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() => _busy = true);
    final told = await runAction(
      context,
      () => ref
          .read(liveActionsProvider)
          .plan(
            PlannedLiveRequest(
              id: newUuid(),
              module: ModuleScope.moduleOf(context) ?? ModuleEnum.journaling,
              name: name,
              startsAt: _when.toUtc(),
            ),
          ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (told) Navigator.pop(context, true);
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
              guests: _visibility == VisibilityEnum.selected && _people.isNotEmpty
                  ? handlesOf(_people)
                  : null,
              sensitive: _sensitive,
              pack: _pack.id,
              planned: widget.planned?.id,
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
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Go live'), style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            if (widget.planned == null) ...[
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(tr('Now'))),
                  ButtonSegment(value: true, label: Text(tr('Later'))),
                ],
                selected: {_later},
                onSelectionChanged: (selection) => setState(() => _later = selection.first),
              ),
              const SizedBox(height: 20),
            ],
            TextField(
              key: const Key('live-name'),
              controller: _name,
              autofocus: !_later && widget.planned == null,
              decoration: InputDecoration(
                labelText: tr('What are you making?'),
                hintText: tr('Tuesday night journal'),
              ),
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 24),
            if (_later) ..._laterParts() else ..._nowParts(),
          ],
        ),
      ),
    );
  }

  List<Widget> _laterParts() => [
    WhenPicker(now: _now, value: _when, onChanged: (when) => setState(() => _when = when)),
    const SizedBox(height: 36),
    WhenSlip(now: _now, value: _when),
    const SizedBox(height: 24),
    if (_offline) _Offline(tr('Your followers hear of it once you’re online again.')),
    PrimaryButton(
      label: tr('Plan this live'),
      busy: _busy,
      onPressed: _name.text.trim().isEmpty || !_when.isAfter(DateTime.now()) ? null : _plan,
    ),
  ];

  bool get _offline => ref.watch(keptProvider.select((now) => now.offline));

  List<Widget> _nowParts() => [
    if (_offline)
      _Offline(tr('Going live needs a connection. You can already plan one for later.')),
    LiveLook(
      visibility: _visibility,
      people: ChosenPeople(
        people: _people,
        onChanged: (people) => setState(() => _people = people),
      ),
      sensitive: _sensitive,
      pack: _pack,
      onVisibility: (value) => setState(() => _visibility = value),
      onSensitive: (value) => setState(() => _sensitive = value),
      onPack: (pack) => setState(() => _pack = pack),
    ),
    const SizedBox(height: 20),
    PrimaryButton(
      label: ref.watch(packOpenProvider)(_pack)
          ? tr('Start')
          : tr('Use {label} with PRO', {'label': _pack.label}),
      busy: _busy,
      onPressed: _name.text.trim().isEmpty ? null : _start,
    ),
  ];
}

/// What it means here that there's no connection.
class _Offline extends StatelessWidget {
  const _Offline(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Row(
      children: [
        Icon(
          Icons.cloud_off_outlined,
          size: 20,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    ),
  );
}
