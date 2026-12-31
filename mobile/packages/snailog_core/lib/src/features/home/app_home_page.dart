import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show Home, KindEnum, StatsSummary;

import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/brand.dart';
import '../../ui/net_picture.dart';
import '../../ui/quick_tile.dart';
import '../../ui/snail.dart';
import '../../ui/unfinished.dart';
import '../../ui/washi.dart';
import '../canvas/canvas_page.dart' show PlannerPaper, plannerTodayProvider;
import '../canvas/journal_paper.dart';
import '../collection/presentation/collection_widgets.dart' show runAction;
import '../collection/presentation/labels.dart' show formatPrice;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../kept/kept_bar.dart';
import '../kept/kept_collection.dart';
import '../kept/what_waits.dart';
import '../modules/hobbies.dart';
import '../news/whats_new.dart';
import '../notifications/application/notifications_providers.dart';
import '../stats/year_page.dart';
import '../stats/stats_words.dart' show spentTime;
import '../store_talk/new_version.dart';
import '../store_talk/rating.dart';
import 'first_steps.dart';
import 'home_order.dart';
import 'home_providers.dart';
import 'live_paper.dart';
import 'start_paper.dart';
import '../../i18n/tr.dart';

/// Home: a page of a scrapbook, each part of the app a piece of paper held by washi tape,
/// with a peek at what's in it. Journals on paper and digital ones are as large, each with
/// what goes with it; the papers can be moved up and down. No tab bar; each part opens full
/// screen and its Home button comes back here.
class AppHomePage extends ConsumerWidget {
  const AppHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hobby = ref.watch(hobbyProvider);
    final unread = ref.watch(unreadCountProvider).value?.count ?? 0;
    // Keeps showing what it had while it's read again.
    final read = ref.watch(homeProvider);
    final peek = read.value; // null as well when it can't be read: home works without
    // Not read yet: blanks in the photos' places, so nothing moves when they come.
    final waiting = !read.hasValue && !read.hasError;
    final profile = ref.watch(myProfileProvider).value;
    final newVersion = ref.watch(newVersionProvider).value != null;
    ref.listen(homeProvider, (before, now) {
      final (old, read) = (before?.value, now.value);
      if (old == null || read == null || now.isLoading || ref.read(keptProvider).offline) return;
      ref.read(ratingAskerProvider).creations(old.creations.count, read.creations.count);
    });

    // Things may have changed by the time they're back.
    Future<void> open(String route) async {
      await context.push(route);
      if (context.mounted) ref.invalidate(homeProvider);
    }

    final digitalToo = ref.watch(hasDigitalProvider);
    // Null as long as that isn't known.
    final planners = digitalToo
        ? ref.watch(plannerTodayProvider.select((now) => now.value?.planners.length))
        : 0;
    if (digitalToo) {
      ref.listen(plannerTodayProvider, (_, now) {
        if (now.value?.planners.isNotEmpty ?? false) {
          ref.read(homeOrderProvider.notifier).plannerIsHere();
        }
      });
    }
    // Someone who has nothing yet, neither on paper nor in a digital journal.
    final asks =
        digitalToo &&
        peek != null &&
        peek.creations.count + peek.materials.count + peek.tools.count == 0 &&
        ref.watch(firstStepsProvider) == StepsState.unknown &&
        (planners ?? 0) == 0 &&
        (ref.watch(journalPeekProvider).value ?? const []).isEmpty;
    final firstSteps =
        !asks &&
        peek != null &&
        switch (ref.watch(firstStepsProvider)) {
          StepsState.unknown => peek.creations.count == 0,
          StepsState.started => true,
          StepsState.finished => false,
        };
    final feed = TapedPaper(
      color: AppTheme.butter,
      print: PaperPrint.dots,
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.stripes,
      tapeAt: const Alignment(-0.8, 0),
      tilt: -0.6,
      label: tr('Feed'),
      onTap: () => open(Routes.feed),
      child: _FeedPaper(photos: waiting ? _blanks : peek?.feedPhotos ?? const []),
    );
    final stats = TapedPaper(
      color: Colors.white,
      print: PaperPrint.grid,
      tape: const Color(0xFF8E7BD8),
      pattern: WashiPattern.zigzag,
      tapeAt: const Alignment(0.75, 0),
      tilt: 0.5,
      label: tr('My stats'),
      onTap: () => open(Routes.stats),
      child: _StatsPaper(stats: peek?.stats),
    );
    final season = yearToRecap(ref.watch(todayProvider)) != null;
    final paper = TapedPaper(
      color: AppTheme.peach,
      print: PaperPrint.lines,
      tape: const Color(0xFFF2937E),
      pattern: WashiPattern.gingham,
      tapeAt: const Alignment(-0.7, 0),
      tilt: -0.7,
      label: _spoken(tr('Paper journal'), peek?.creations.count),
      onTap: () => open(Routes.me),
      holdsButton: true,
      child: _PaperJournal(
        home: peek,
        photos: peek?.creations.photos ?? const [],
        hobby: hobby,
        onOpen: open,
      ),
    );
    final digital = TapedPaper(
      color: AppTheme.sage,
      print: PaperPrint.dots,
      tape: const Color(0xFFF5B63F),
      pattern: WashiPattern.hearts,
      tapeAt: const Alignment(0.7, 0),
      tilt: 0.7,
      label: tr('Digital journal'),
      onTap: () async {
        await open(Routes.canvas);
        if (context.mounted) ref.invalidate(journalPeekProvider);
      },
      holdsButton: true,
      child: JournalPaper(onOpen: open),
    );
    final rest = [
      TapedPaper(
        color: AppTheme.lilac,
        print: PaperPrint.lines,
        tape: const Color(0xFF6FAFB8),
        pattern: WashiPattern.stripes,
        tilt: -0.8,
        label: [
          tr('Notifications'),
          if (unread > 0) tr('{unread} unread', {'unread': unread}),
        ].join(', '),
        onTap: () => open(Routes.notifications()),
        child: _NotePaper(
          icon: Icons.notifications_none_rounded,
          label: tr('Notifications'),
          note: unread > 0 ? tr('to read') : tr('All caught up'),
          badge: unread,
        ),
      ),
      TapedPaper(
        color: AppTheme.sand,
        print: PaperPrint.dots,
        tape: const Color(0xFFB98A5E),
        pattern: WashiPattern.gingham,
        tapeAt: const Alignment(0.6, 0),
        tilt: 1.1,
        label: tr('Account'),
        onTap: () => open(Routes.profile),
        child: _NotePaper(
          icon: Icons.person_outline,
          avatar: profile == null ? null : AuthorAvatar(name: profile.name, url: profile.avatar),
          label: tr('Account'),
          note: switch (profile?.handle) {
            final handle? => '@$handle',
            null => tr('Profile and settings'),
          },
        ),
      ),
    ];

    // All zeros say nothing: from the first creation on.
    final counts = !(firstSteps || asks) || peek.creations.count > 0;
    final shown = [
      for (final card in ref.watch(homeOrderProvider))
        if (switch (card) {
          HomeCard.digital => digitalToo,
          // Its place is kept free for it, so nothing moves once it's read.
          HomeCard.planner =>
            digitalToo && (planners != null || ref.read(homeOrderProvider.notifier).hadPlanner),
          HomeCard.stats => counts,
          _ => true,
        })
          card,
    ];
    void move(int from, int to) => ref.read(homeOrderProvider.notifier).move(shown, from, to);

    final (:offline, :refused) = ref.watch(
      whatWaitsProvider.select((now) => (offline: now.offline, refused: now.refused > 0)),
    );
    // What's new now, above what stays.
    final news = [
      // Not for the moment that something is being sent.
      if (offline || refused) const KeptBar(margin: EdgeInsets.zero),
      if (peek != null && peek.liveNow.isNotEmpty)
        LiveNowPaper(sessions: peek.liveNow, onOpen: open)
      else if (peek?.replay.firstOrNull case final replay? when replay.photos.isNotEmpty)
        ReplayPaper(replay: replay, onOpen: open),
      if (newVersion) const NewVersionPaper(),
      if (asks) StartPaper(onOpen: open),
      if (firstSteps) FirstSteps(home: peek, materials: hobby.materialsLabel, onOpen: open),
      if (season && (peek == null || peek.creations.count > 0)) const YearBanner(),
    ];
    // No wider than is good to look at.
    Widget placed(Widget child) => Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    );

    return TellsNews(
      child: GoesOn(
        child: Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(84),
            child: SafeArea(bottom: false, child: _Masthead(name: hobby.appName)),
          ),
          body: RefreshIndicator(
            onRefresh: () {
              ref.invalidate(unreadCountProvider);
              return runAction(context, () => ref.refresh(homeProvider.future));
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.only(top: 28),
                  sliver: SliverList.list(children: [for (final one in news) placed(one)]),
                ),
                SliverReorderableList(
                  itemCount: shown.length,
                  onReorderItem: move,
                  onReorderStart: (_) => HapticFeedback.mediumImpact(),
                  proxyDecorator: (child, _, lift) => ScaleTransition(
                    scale: Tween<double>(begin: 1, end: 1.04).animate(lift),
                    child: Material(type: MaterialType.transparency, child: child),
                  ),
                  itemBuilder: (context, index) => ReorderableDelayedDragStartListener(
                    key: ValueKey(shown[index]),
                    index: index,
                    child: Semantics(
                      container: true,
                      customSemanticsActions: {
                        if (index > 0)
                          CustomSemanticsAction(label: tr('Move up')): () => move(index, index - 1),
                        if (index < shown.length - 1)
                          CustomSemanticsAction(label: tr('Move down')): () =>
                              move(index, index + 1),
                      },
                      child: placed(switch (shown[index]) {
                        HomeCard.paper => paper,
                        HomeCard.digital => digital,
                        HomeCard.planner => PlannerPaper(onOpen: open),
                        HomeCard.feed => feed,
                        HomeCard.stats => stats,
                        HomeCard.rest => Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 22,
                          children: [for (final one in rest) Expanded(child: one)],
                        ),
                      }),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 40),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 8,
                      children: [
                        Icon(
                          Icons.swap_vert_rounded,
                          size: 20,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        Flexible(
                          child: Text(
                            tr('Hold a card and drag it to where you want it.'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _spoken(String label, int? count) => count == null ? label : '$label, $count';
}

/// The app's name over a strip of tape, the snail out for a walk on it: it comes in from
/// the name, and turns around when tapped.
class _Masthead extends StatefulWidget {
  const _Masthead({required this.name});

  final String name;

  @override
  State<_Masthead> createState() => _MastheadState();
}

class _MastheadState extends State<_Masthead> {
  bool _right = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _right = true);
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        LayoutBuilder(
          builder: (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // All the room it needs, but for the snail's.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.max(0, box.maxWidth - 62)),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Semantics(header: true, child: Brand(widget.name, size: 33)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedAlign(
                  alignment: _right ? Alignment.bottomRight : Alignment.bottomLeft,
                  heightFactor: 1,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 2600),
                  curve: Curves.easeInOut,
                  child: GestureDetector(
                    onTap: () => setState(() => _right = !_right),
                    child: Transform.flip(flipX: !_right, child: const Snail(width: 50)),
                  ),
                ),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) => WashiTape(
            color: const Color(0xFFF5B63F),
            pattern: WashiPattern.stripes,
            width: box.maxWidth,
            height: 14,
          ),
        ),
      ],
    ),
  );
}

/// Three photos still to come.
const _blanks = [null, null, null];

const _paperPadding = EdgeInsets.fromLTRB(16, 24, 16, 16);

TextStyle? _name(BuildContext context) =>
    Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w700, color: AppTheme.ink);

TextStyle? _small(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.ink.withValues(alpha: 0.72));

class _FeedPaper extends StatelessWidget {
  const _FeedPaper({required this.photos});

  final List<String?> photos;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 22, 12, 14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.dynamic_feed_outlined, size: 26, color: AppTheme.ink),
              const SizedBox(height: 10),
              Text(tr('Feed'), style: _name(context)?.copyWith(fontSize: 22)),
              Text(tr('Fresh pages from everyone'), style: _small(context)),
            ],
          ),
        ),
        if (photos.isNotEmpty) ...[
          const SizedBox(width: 8),
          SizedBox(
            width: 72 + 40.0 * (photos.length - 1),
            height: 100,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The newest on top, at the left.
                for (final (index, photo) in photos.indexed.toList().reversed)
                  Positioned(
                    left: index * 40,
                    top: const [6.0, 0.0, 10.0][index % 3],
                    child: Transform.rotate(
                      angle: const [-0.09, 0.05, 0.12][index % 3],
                      child: _Polaroid(photo: photo, width: 72, height: 86),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

/// What it all adds up to so far, and the way to the rest of the numbers.
class _StatsPaper extends StatelessWidget {
  const _StatsPaper({required this.stats});

  final StatsSummary? stats;

  @override
  Widget build(BuildContext context) {
    final stats = this.stats;
    Widget number(Color color, IconData icon, String? value, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: color.of(context),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: AppTheme.ink),
            const SizedBox(height: 4),
            SizedBox(
              height: 26,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value ?? ' ',
                  style: _name(context)?.copyWith(fontSize: 19, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: _small(context)),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
      child: Column(
        children: [
          // Read out as the paper's own label.
          ExcludeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(tr('My stats'), style: _name(context)?.copyWith(fontSize: 20)),
                ),
                if (stats != null)
                  for (final item in stats.favourites.reversed)
                    Transform.rotate(
                      angle: item.id.hashCode.isEven ? -0.08 : 0.08,
                      child: SizedBox.square(
                        dimension: 34,
                        child: FittedBox(child: _Sticker(photo: item.thumbnail)),
                      ),
                    ),
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward_rounded, size: 22, color: AppTheme.ink),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: Row(
              spacing: 8,
              children: [
                number(
                  AppTheme.butter,
                  Icons.timer_outlined,
                  stats == null ? null : spentTime(stats.minutes),
                  tr('of making'),
                ),
                number(
                  AppTheme.sage,
                  Icons.payments_outlined,
                  stats == null ? null : formatPrice(stats.spent, stats.currency),
                  tr('spent on it'),
                ),
                number(
                  AppTheme.lilac,
                  Icons.auto_stories_outlined,
                  stats == null ? null : '${stats.creations}',
                  stats?.creations == 1 ? tr('creation') : tr('creations'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The journals on paper: a look at the last ones, and all that goes with them.
class _PaperJournal extends StatelessWidget {
  const _PaperJournal({
    required this.home,
    required this.photos,
    required this.hobby,
    required this.onOpen,
  });

  final Home? home;
  final List<String?> photos;
  final Hobby hobby;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final home = this.home;
    final (made, live) = (home?.creations.count ?? 0, home?.live ?? 0);
    Widget quick(
      IconData icon,
      String label,
      String route, {
      int? count,
      String? spoken,
      Color color = AppTheme.ink,
    }) => Expanded(
      child: QuickTile(
        icon: icon,
        iconColor: color,
        label: label,
        count: count,
        spoken: spoken ?? AppHomePage._spoken(label, count),
        onTap: () => onOpen(route),
      ),
    );
    return Padding(
      padding: _paperPadding,
      child: Column(
        children: [
          // Read out as the paper's own label.
          ExcludeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.edit_note_rounded, size: 26, color: AppTheme.ink),
                      const SizedBox(height: 10),
                      Text(
                        tr('Paper journal'),
                        style: _name(context)?.copyWith(fontSize: 22, height: 1.15),
                      ),
                      const SizedBox(height: 2),
                      // The line keeps its room when the count takes its place, so
                      // that nothing under this paper moves.
                      Stack(
                        children: [
                          Opacity(
                            opacity: made == 0 ? 1 : 0,
                            child: Text(tr('What you make on paper'), style: _small(context)),
                          ),
                          if (made > 0)
                            Text(counted(made, 'creation', 'creations'), style: _small(context)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 152,
                  height: 118,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // The newest on top, at the left.
                      for (var index = 2; index >= 0; index--)
                        Positioned(
                          left: index * 34,
                          top: const [6.0, 0.0, 12.0][index],
                          child: Transform.rotate(
                            angle: const [-0.09, 0.05, 0.12][index],
                            child: _Polaroid(
                              photo: photos.elementAtOrNull(index),
                              width: 84,
                              height: 100,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          StartButton(
            label: tr('Log a creation'),
            onTap: () => onOpen(Routes.newItem(KindEnum.creation, module: hobby.module)),
          ),
          const SizedBox(height: 10),
          Row(
            spacing: 8,
            children: [
              quick(
                Icons.inventory_2_outlined,
                hobby.materialsLabel,
                Routes.materials,
                count: home?.materials.count,
              ),
              quick(
                Icons.handyman_outlined,
                hobby.toolsLabel,
                Routes.tools,
                count: home?.tools.count,
              ),
              quick(
                Icons.radio_button_checked,
                tr('Live'),
                Routes.live,
                count: live > 0 ? live : null,
                color: live > 0 ? const Color(0xFFC62828) : AppTheme.ink,
                spoken: live > 0 ? tr('Live, {live} now', {'live': live}) : null,
              ),
              quick(Icons.menu_book_rounded, tr('Journal'), Routes.book),
            ],
          ),
        ],
      ),
    );
  }
}

class _NotePaper extends StatelessWidget {
  const _NotePaper({
    required this.icon,
    required this.label,
    required this.note,
    this.avatar,
    this.badge = 0,
  });

  final IconData icon;

  /// In place of the icon.
  final Widget? avatar;
  final String label;
  final String note;
  final int badge;

  @override
  Widget build(BuildContext context) => Padding(
    padding: _paperPadding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              avatar ?? Icon(icon, size: 28, color: AppTheme.ink),
              const Spacer(),
              if (badge > 0)
                Badge(
                  label: Text(badge > 99 ? '99+' : '$badge'),
                  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  largeSize: 24,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _name(context)),
        Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: _small(context)),
      ],
    ),
  );
}

class _Photo extends StatelessWidget {
  const _Photo(this.url);

  final String? url;

  @override
  Widget build(BuildContext context) => url == null
      ? ColoredBox(color: AppTheme.sand.of(context))
      : Image(
          image: pictureAt(context, url!),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => ColoredBox(color: AppTheme.sand.of(context)),
          frameBuilder: (_, child, frame, sync) =>
              sync || frame != null ? child : ColoredBox(color: AppTheme.sand.of(context)),
        );
}

const _lifted = [BoxShadow(color: Color(0x264A3420), blurRadius: 5, offset: Offset(0, 2))];

class _Polaroid extends StatelessWidget {
  const _Polaroid({required this.photo, required this.width, required this.height});

  final String? photo;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(4),
      boxShadow: _lifted,
    ),
    child: ClipRRect(borderRadius: BorderRadius.circular(2), child: _Photo(photo)),
  );
}

class _Sticker extends StatelessWidget {
  const _Sticker({required this.photo});

  final String? photo;

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      boxShadow: _lifted,
    ),
    child: ClipRRect(borderRadius: BorderRadius.circular(9), child: _Photo(photo)),
  );
}
