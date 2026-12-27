import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show StatsSummary;

import '../../config/app_config.dart';
import '../../routing/router.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/brand.dart';
import '../../ui/snail.dart';
import '../../ui/washi.dart';
import '../book/book_page.dart' show TinyBook;
import '../canvas/canvas_words.dart';
import '../collection/presentation/labels.dart' show formatPrice;
import '../feed/application/feed_providers.dart' show myProfileProvider;
import '../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../modules/hobbies.dart';
import '../notifications/application/notifications_providers.dart';
import '../stats/year_page.dart';
import '../stats/stats_words.dart' show spentTime;
import '../store_talk/new_version.dart';
import '../store_talk/rating.dart';
import 'first_steps.dart';
import 'home_providers.dart';
import 'live_paper.dart';
import '../../i18n/tr.dart';

/// Home: a page of a scrapbook, each part of the app a piece of paper held by washi tape,
/// with a peek at what's in it. No tab bar; each part opens full screen and its Home
/// button comes back here.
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
      if (old == null || read == null || now.isLoading) return;
      ref.read(ratingAskerProvider).creations(old.creations.count, read.creations.count);
    });

    // Things may have changed by the time they're back.
    Future<void> open(String route) async {
      await context.push(route);
      if (context.mounted) ref.invalidate(homeProvider);
    }

    final live = peek?.live ?? 0;
    final firstSteps =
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
      holdsButton: true,
      child: _StatsPaper(stats: peek?.stats, onBook: () => open(Routes.book)),
    );
    final season = yearToRecap(ref.watch(todayProvider)) != null;
    final papers = [
      TapedPaper(
        color: AppTheme.sage,
        print: PaperPrint.grid,
        tape: const Color(0xFF8DB36B),
        pattern: WashiPattern.gingham,
        tilt: -1.2,
        label: _spoken(hobby.materialsLabel, peek?.materials.count),
        onTap: () => open(Routes.materials),
        child: _CountPaper(
          label: hobby.materialsLabel,
          icon: Icons.inventory_2_outlined,
          count: peek?.materials.count,
          photos: waiting ? _blanks : peek?.materials.photos ?? const [],
        ),
      ),
      TapedPaper(
        color: AppTheme.lilac,
        print: PaperPrint.lines,
        tape: const Color(0xFFA08BE0),
        pattern: WashiPattern.dots,
        tapeAt: const Alignment(0.7, 0),
        tilt: 1,
        label: _spoken(hobby.toolsLabel, peek?.tools.count),
        onTap: () => open(Routes.tools),
        child: _CountPaper(
          label: hobby.toolsLabel,
          icon: Icons.handyman_outlined,
          count: peek?.tools.count,
          photos: waiting ? _blanks : peek?.tools.photos ?? const [],
        ),
      ),
      TapedPaper(
        color: AppTheme.rose,
        tape: const Color(0xFFE5766F),
        pattern: WashiPattern.hearts,
        tapeAt: const Alignment(-0.6, 0),
        tilt: 0.9,
        label: live > 0 ? tr('Live, {live} now', {'live': live}) : tr('Live'),
        onTap: () => open(Routes.live),
        child: _NotePaper(
          icon: Icons.radio_button_checked,
          iconColor: live > 0 ? const Color(0xFFC62828) : AppTheme.ink,
          label: tr('Live'),
          note: live > 0 ? tr('{live} live now', {'live': live}) : tr('Nobody yet. You?'),
        ),
      ),
      TapedPaper(
        color: Colors.white,
        tape: const Color(0xFFF5B63F),
        pattern: WashiPattern.zigzag,
        tilt: -1.4,
        label: _spoken(tr('Creations'), peek?.creations.count),
        onTap: () => open(Routes.me),
        child: _CreationsPaper(
          count: peek?.creations.count,
          photo: peek?.creations.photos.firstOrNull,
        ),
      ),
      TapedPaper(
        color: AppTheme.peach,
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

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(84),
        child: SafeArea(bottom: false, child: _Masthead(name: hobby.appName)),
      ),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([
          ref.refresh(unreadCountProvider.future),
          ref.refresh(homeProvider.future),
        ]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 48),
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                // The feed across the top; the others in columns of their own, each paper as
                // tall as what's on it: two on a phone, three on a small tablet, six on a
                // wide one.
                const gap = 22.0;
                final room = math.min(constraints.maxWidth, 1080.0);
                final columns = room >= 840 ? 6 : (room >= 552 ? 3 : 2);
                return Center(
                  child: SizedBox(
                    width: room,
                    child: Column(
                      spacing: 22,
                      children: [
                        if (peek != null && peek.liveNow.isNotEmpty)
                          LiveNowPaper(sessions: peek.liveNow, onOpen: open)
                        else if (peek?.replay.firstOrNull case final replay?
                            when replay.photos.isNotEmpty)
                          ReplayPaper(replay: replay, onOpen: open),
                        if (newVersion) const NewVersionPaper(),
                        if (firstSteps)
                          FirstSteps(home: peek, materials: hobby.materialsLabel, onOpen: open),
                        if (AppConfig.journalCanvas)
                          TapedPaper(
                            color: AppTheme.sage,
                            print: PaperPrint.dots,
                            tape: const Color(0xFFF5B63F),
                            pattern: WashiPattern.hearts,
                            tapeAt: const Alignment(0.7, 0),
                            tilt: 0.7,
                            label: say('Jurnalku', 'My journals'),
                            onTap: () => open(Routes.canvas),
                            child: _NotePaper(
                              icon: Icons.auto_stories_outlined,
                              label: say('Jurnalku', 'My journals'),
                              note: say('Hias halamannya dengan jari', 'Decorate a page by hand'),
                            ),
                          ),
                        feed,
                        // All zeros say nothing: from the first creation on.
                        if (!firstSteps || peek.creations.count > 0) stats,
                        if (season && (peek == null || peek.creations.count > 0))
                          const YearBanner(),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: gap,
                          children: [
                            for (var column = 0; column < columns; column++)
                              Expanded(
                                child: Column(
                                  spacing: 22,
                                  children: [
                                    for (var i = column; i < papers.length; i += columns) papers[i],
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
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
  const _StatsPaper({required this.stats, required this.onBook});

  final StatsSummary? stats;
  final VoidCallback onBook;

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
          // Nothing made yet is nothing to print.
          if (stats == null || stats.creations > 0) ...[
            const SizedBox(height: 10),
            _BookShortcut(onTap: onBook),
          ],
        ],
      ),
    );
  }
}

/// The way to the journal book, on the paper of the stats.
class _BookShortcut extends StatelessWidget {
  const _BookShortcut({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    child: Material(
      color: AppTheme.peach.of(context),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          child: Row(
            children: [
              const SizedBox(width: 27, height: 36, child: FittedBox(child: TinyBook())),
              const SizedBox(width: 14),
              Expanded(
                child: Text(tr('Journal book'), style: _name(context)?.copyWith(fontSize: 16.5)),
              ),
              const Icon(Icons.arrow_forward_rounded, size: 20, color: AppTheme.ink),
            ],
          ),
        ),
      ),
    ),
  );
}

/// How many, and the newest few as stickers.
class _CountPaper extends StatelessWidget {
  const _CountPaper({
    required this.label,
    required this.icon,
    required this.count,
    required this.photos,
  });

  final String label;
  final IconData icon;
  final int? count;
  final List<String?> photos;

  @override
  Widget build(BuildContext context) => Padding(
    padding: _paperPadding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _Count(count, size: 42),
              ),
            ),
            Icon(icon, size: 26, color: AppTheme.ink),
          ],
        ),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _name(context)),
        if (photos.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: Stack(
              children: [
                for (final (index, photo) in photos.indexed)
                  Positioned(
                    left: index * 32,
                    child: Transform.rotate(
                      angle: index.isEven ? -0.08 : 0.08,
                      child: _Sticker(photo: photo),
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

class _CreationsPaper extends StatelessWidget {
  const _CreationsPaper({required this.count, required this.photo});

  final int? count;
  final String? photo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 20, 10, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A big polaroid: the paper itself is its white edge.
        AspectRatio(
          aspectRatio: 4 / 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: photo == null
                ? ColoredBox(
                    color: AppTheme.peach.of(context),
                    child: const Icon(Icons.auto_stories_outlined, size: 36, color: AppTheme.ink),
                  )
                : _Photo(photo),
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(tr('Creations'), style: _name(context)),
                ),
              ),
              const SizedBox(width: 6),
              _Count(count, size: 22),
            ],
          ),
        ),
      ],
    ),
  );
}

class _NotePaper extends StatelessWidget {
  const _NotePaper({
    required this.icon,
    required this.label,
    required this.note,
    this.iconColor = AppTheme.ink,
    this.avatar,
    this.badge = 0,
  });

  final IconData icon;
  final Color iconColor;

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
              avatar ?? Icon(icon, size: 28, color: iconColor),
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

/// A number, counting up to it when it's first known. Its room is kept until then.
class _Count extends StatelessWidget {
  const _Count(this.count, {required this.size});

  final int? count;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.headlineMedium?.copyWith(
      fontSize: size,
      height: 1.15,
      fontWeight: FontWeight.w800,
      color: AppTheme.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final count = this.count;
    if (count == null) return Text(' ', style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: count.toDouble()),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (_, value, _) => Text('${value.round()}', style: style),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo(this.url);

  final String? url;

  @override
  Widget build(BuildContext context) => url == null
      ? ColoredBox(color: AppTheme.sand.of(context))
      : Image.network(
          url!,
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
