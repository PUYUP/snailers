import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show ItemEvent, KindEnum, StatusEnum;

import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/net_picture.dart';
import '../../ui/responsive.dart';
import '../../ui/washi.dart';
import '../canvas/journal_stock.dart';
import '../canvas/journal_sync.dart';
import '../collection/presentation/collection_widgets.dart' show runAction;
import '../collection/presentation/labels.dart' show KindLabels, StatusLabels, describeEvent;
import '../feed/presentation/feed_card.dart' show timeAgo;
import '../live/application/live_outbox.dart';
import '../live/application/outbox_store.dart' show PendingMoment;
import 'kept_collection.dart';
import 'kept_pictures.dart' show KeptStock;
import 'kept_rules.dart' show KeptRules;
import 'kept_store.dart' show KeptAct;
import '../sound/cloud/cloud.dart';
import '../video/cloud/video_cloud.dart';
import '../sound/share/sharing.dart';
import '../sound/sound_widgets.dart' show clockText;
import '../sound/two/passing.dart';
import 'what_waits.dart';

/// What goes on without a connection: the collection on this phone and the digital journals,
/// everything that was done here and that the server has yet to hear, and what it didn't take.
class KeptPage extends ConsumerStatefulWidget {
  const KeptPage({super.key});

  @override
  ConsumerState<KeptPage> createState() => _KeptPageState();
}

class _KeptPageState extends ConsumerState<KeptPage> {
  bool _trying = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(keptProvider.notifier).count());
    unawaited(ref.read(journalSyncProvider.notifier).count());
  }

  Future<void> _tryNow() async {
    setState(() => _trying = true);
    // A video may take many minutes: nobody waits for that here.
    unawaited(ref.read(videoCloudProvider.notifier).go());
    await Future.wait([
      ref.read(keptProvider.notifier).now(),
      ref.read(journalSyncProvider.notifier).now(),
      ref.read(liveOutboxProvider.notifier).send(),
      ref.read(passingProvider.notifier).go(),
      ref.read(sharingProvider.notifier).go(),
      ref.read(cloudProvider.notifier).go(),
    ]);
    if (mounted) setState(() => _trying = false);
  }

  Future<void> _letGo(_Waiting one) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Let this change go?')),
        content: Text(tr('It’s only on this phone, so it can’t be brought back.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Keep it'))),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Let it go')),
          ),
        ],
      ),
    );
    if (!(sure ?? false)) return;
    switch (one) {
      case _Done(:final act):
        await ref.read(keptProvider.notifier).letGo(act);
      case _Moment(:final moment):
        await ref.read(liveOutboxProvider.notifier).takeBack(moment.id);
    }
  }

  Future<void> _again(_Waiting one) => runAction(
    context,
    () => switch (one) {
      _Done(:final act) => ref.read(keptProvider.notifier).tryAgain(act),
      _Moment(:final moment) => ref.read(liveOutboxProvider.notifier).tryAgain(moment),
    },
  );

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(keptProvider);
    // What's here is counted again once there's a copy, or a newer one.
    ref.listen(keptProvider.select((now) => (now.whole, now.sending, now.acts.length)), (_, now) {
      if (!now.$2) unawaited(ref.read(keptProvider.notifier).count());
    });
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final live = ref.watch(liveOutboxProvider);
    final refused = _inOrder(now.refused, live.refused);
    final waiting = _inOrder(now.acts.where((act) => act.waiting), live.waiting);
    final sides = readable(context, const EdgeInsets.symmetric(horizontal: 24));
    Widget box(Widget child) => SliverPadding(
      padding: sides,
      sliver: SliverToBoxAdapter(child: child),
    );
    Widget heading(String title, String? about) => box(
      Padding(
        padding: const EdgeInsets.only(top: 34, bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(title, style: theme.textTheme.titleLarge),
            if (about != null) Text(about, style: muted),
          ],
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Without internet'))),
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
          box(_Here(now: now, trying: _trying, onTry: _tryNow)),
          box(const _Collection()),
          box(const _Journals()),
          if (refused.isNotEmpty) ...[
            heading(
              tr('Couldn’t be saved'),
              tr('Everything else is saved. Try these again, or let them go.'),
            ),
            SliverPadding(
              padding: sides,
              sliver: SliverList.separated(
                itemCount: refused.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _Row(
                  refused[index],
                  onAgain: () => _again(refused[index]),
                  onLetGo: () => _letGo(refused[index]),
                ),
              ),
            ),
          ],
          if (waiting.isNotEmpty) ...[
            heading(tr('Waiting to be sent'), null),
            SliverPadding(
              padding: sides,
              sliver: SliverList.separated(
                itemCount: waiting.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _Row(waiting[index]),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }
}

/// One thing that was done here, whichever way it goes to the server.
sealed class _Waiting {
  const _Waiting();

  DateTime get at;
  String? get refused;
}

class _Done extends _Waiting {
  const _Done(this.act);

  final KeptAct act;

  @override
  DateTime get at => act.at;

  @override
  String? get refused => act.refused;
}

/// A photo or note of a live session.
class _Moment extends _Waiting {
  const _Moment(this.moment);

  final PendingMoment moment;

  @override
  DateTime get at => moment.at;

  @override
  String? get refused => moment.refused;
}

List<_Waiting> _inOrder(Iterable<KeptAct> acts, Iterable<PendingMoment> moments) =>
    [...acts.map(_Done.new), ...moments.map(_Moment.new)]..sort((a, b) => a.at.compareTo(b.at));

/// What it's for, and how much is here.
class _Here extends ConsumerWidget {
  const _Here({required this.now, required this.trying, required this.onTry});

  final KeptNow now;
  final bool trying;
  final VoidCallback onTry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (:offline, :waiting, :refused, isQuiet: _) = ref.watch(whatWaitsProvider);
    final (icon, title) = switch (now) {
      _ when offline => (Icons.cloud_off_outlined, tr('No connection right now')),
      KeptNow(whole: false) => (
        Icons.cloud_download_outlined,
        tr('Your collection is on its way to this phone'),
      ),
      _ when waiting > 0 => (Icons.cloud_upload_outlined, tr('Sending…')),
      _ when refused > 0 => (Icons.error_outline_rounded, tr('Couldn’t be saved')),
      _ => (Icons.cloud_done_outlined, tr('Everything has been sent')),
    };
    return TapedSheet(
      tape: const Color(0xFF8DB36B),
      pattern: WashiPattern.gingham,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 28),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Whatever you do or make is kept on this phone, and sent by itself once you’re online again.',
            ),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Only with a connection: going live, making a video, taking what others share, PRO, and downloading or deleting your data.',
            ),
            style: muted,
          ),
          if (ref.watch(passingUnsentProvider) case final sounds when sounds > 0) ...[
            const SizedBox(height: 10),
            Text(
              tr('Recordings for the main phone: {count}', {'count': sounds}),
              style: theme.textTheme.titleSmall,
            ),
          ],
          if (ref.watch(sharesUnsentProvider) case final sounds when sounds > 0) ...[
            const SizedBox(height: 10),
            Text(
              tr('Sound for others to hear: {count}', {'count': sounds}),
              style: theme.textTheme.titleSmall,
            ),
          ],
          if (ref.watch(cloudUnsentProvider) case final sounds when sounds > 0) ...[
            const SizedBox(height: 10),
            Text(
              tr('Recordings for the cloud: {count}', {'count': sounds}),
              style: theme.textTheme.titleSmall,
            ),
          ],
          if (ref.watch(videoCloudUnsentProvider) case final videos when videos > 0) ...[
            const SizedBox(height: 10),
            Text(
              tr('Videos for the cloud: {count}', {'count': videos}),
              style: theme.textTheme.titleSmall,
            ),
          ],
          if (offline || waiting > 0) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: trying ? null : onTry,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: Text(trying ? tr('One moment…') : tr('Try now')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The things of the collection, by where they're found in the app, and the photos of them.
class _Collection extends ConsumerWidget {
  const _Collection();

  static String _megabytes(int bytes) =>
      '${math.max(0.1, bytes / (1 << 20)).toStringAsFixed(bytes < 10 << 20 ? 1 : 0)} MB';

  static List<(String, IconData, String)> get _kinds => [
    ('consumable', Icons.inventory_2_outlined, KindEnum.consumable.plural),
    ('durable', Icons.handyman_outlined, KindEnum.durable.plural),
    ('creation', Icons.auto_stories_outlined, KindEnum.creation.plural),
    ('draft', Icons.edit_note_rounded, tr('Drafts')),
    ('wanted', Icons.card_giftcard_rounded, StatusEnum.wanted.label),
    ('used_up', Icons.hourglass_bottom_rounded, StatusEnum.usedUp.label),
    ('broken', Icons.heart_broken_outlined, StatusEnum.broken.label),
    ('lost', Icons.help_outline_rounded, StatusEnum.lost.label),
    ('archived', Icons.archive_outlined, tr('Archived')),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(keptProvider), stock = now.stock;
    if (stock == null || stock.items == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 34),
      child: TapedSheet(
        tape: const Color(0xFFE98A9B),
        pattern: WashiPattern.dots,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Collection'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
            for (final (kind, icon, name) in _kinds)
              if (stock.kinds[kind] case final count? when count > 0)
                _Count((icon, name), count, waiting: stock.waiting[kind] ?? 0),
            if (stock.pictures > 0) const SizedBox(height: 14),
            _Pictures(stock: stock, fetching: now.fetching, offline: now.offline),
            if (stock.bytes > 0) ...[
              const SizedBox(height: 6),
              Text(
                tr('Photos take up {size}', {'size': _megabytes(stock.bytes)}),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// How many there are of something, and how many of those only this phone has.
class _Count extends StatelessWidget {
  const _Count(this.look, this.here, {this.waiting = 0});

  final (IconData, String) look;
  final int here, waiting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: MergeSemantics(
        child: Row(
          children: [
            Icon(look.$1, size: 22, color: quiet),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(look.$2, style: theme.textTheme.bodyLarge),
                  if (waiting > 0)
                    Text(
                      tr('Not sent yet: {count}', {'count': waiting}),
                      style: theme.textTheme.bodySmall?.copyWith(color: quiet),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text('$here', style: theme.textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}

/// How many of the photos are here, and the way to get the others.
class _Pictures extends ConsumerWidget {
  const _Pictures({required this.stock, required this.fetching, required this.offline});

  final KeptStock stock;
  final bool fetching, offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (stock.pictures == 0) return const SizedBox.shrink();
    final all = stock.here >= stock.pictures;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          all
              ? tr('All photos ({count}) are on this phone too, in small.', {
                  'count': stock.pictures,
                })
              : tr('Photos on this phone, in small: {here} of {all}', {
                  'here': stock.here,
                  'all': stock.pictures,
                }),
          style: theme.textTheme.titleSmall,
        ),
        if (!all) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: stock.here / stock.pictures,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 8),
          if (fetching)
            Text(tr('They’re coming in…'), style: theme.textTheme.bodySmall)
          else if (stock.full)
            Text(
              tr('That’s as many as fit. The covers come first.'),
              style: theme.textTheme.bodySmall,
            )
          else if (!offline) ...[
            Text(tr('The others come by themselves on Wi-Fi.'), style: theme.textTheme.bodySmall),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () =>
                    unawaited(ref.read(keptProvider.notifier).getPictures(asked: true)),
                icon: const Icon(Icons.download_rounded, size: 20),
                label: Text(tr('Get them now')),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// The digital journals live on the phone in any case: what there is, by its kind, and how much
/// of that only this phone has so far.
class _Journals extends ConsumerWidget {
  const _Journals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(journalStockProvider);
    if (stock == null || stock.isNothing) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 34),
      child: TapedSheet(
        tape: const Color(0xFFE3A857),
        pattern: WashiPattern.stripes,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Digital journal'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
            Text(
              tr(
                'Writing, decorating and making stickers or postage stamps work without internet too.',
              ),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            for (final part in JournalPart.values)
              if ((stock.here[part] ?? 0, stock.waiting[part] ?? 0) case (final here, final waiting)
                  when here + waiting > 0)
                _Count(part.look, here, waiting: waiting),
            const SizedBox(height: 12),
            const JournalKeptLine(),
          ],
        ),
      ),
    );
  }
}

/// One of them: what it was about, what it was, and when.
class _Row extends StatelessWidget {
  const _Row(this.one, {this.onAgain, this.onLetGo});

  final _Waiting one;
  final VoidCallback? onAgain, onLetGo;

  /// What it looks like, what it's about, and what was done.
  (IconData, String, String) get _words => switch (one) {
    _Moment(:final moment) => (
      switch (moment) {
        PendingMoment(video: _?) => Icons.videocam_outlined,
        PendingMoment(photoName: _?) => Icons.photo_outlined,
        _ => Icons.notes_rounded,
      },
      tr('Live'),
      switch (moment.note ?? '') {
        '' when moment.video != null => '${tr('Video')} · ${clockText(moment.video!.ms)}',
        '' => tr('Photo'),
        final note => note,
      },
    ),
    _Done(:final act) => switch ((act.errand, act.event)) {
      // Not everything is about something with a name.
      (final errand?, _) when errand.about.isEmpty => (errand.icon, errand.what, ''),
      (final errand?, _) => (errand.icon, errand.about, errand.what),
      (_, final event) => (
        Icons.inventory_2_outlined,
        act.items['${event?['item']}'] ?? act.items.values.firstOrNull ?? tr('Collection'),
        event == null ? tr('Changed') : describeEvent(ItemEvent.fromJson(event)),
      ),
    },
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (icon, name, what) = _words;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        boxShadow: paperShadow,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 14, 16, onAgain == null ? 14 : 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: switch (one) {
                    _Moment(:final moment) when moment.photoName != null => _Taken(moment.id),
                    _ => Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant),
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (what.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          what,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(timeAgo(context, one.at), style: muted),
                ),
              ],
            ),
            if (one.refused case final why?) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.rose.of(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(why, style: theme.textTheme.bodyMedium?.copyWith(color: AppTheme.ink)),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(onPressed: onLetGo, child: Text(tr('Let it go'))),
                  TextButton(onPressed: onAgain, child: Text(tr('Try again'))),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The photo itself, small.
class _Taken extends StatelessWidget {
  const _Taken(this.id);

  final String id;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Image(
      image: ResizeImage(
        pictureAt(context, KeptRules.addressOf(id, small: true)),
        width: (48 * MediaQuery.devicePixelRatioOf(context)).round(),
      ),
      width: 48,
      height: 48,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) =>
          const SizedBox.square(dimension: 48, child: Icon(Icons.photo_outlined, size: 22)),
    ),
  );
}
