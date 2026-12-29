import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show ItemEvent;

import '../../i18n/tr.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../ui/responsive.dart';
import '../../ui/washi.dart';
import '../collection/presentation/collection_widgets.dart' show runAction;
import '../collection/presentation/labels.dart' show describeEvent;
import '../feed/presentation/feed_card.dart' show timeAgo;
import 'kept_collection.dart';
import 'kept_pictures.dart' show KeptStock;
import 'kept_store.dart' show KeptAct;

/// The collection on this phone: how much of it is here, what the server has yet to hear, and
/// what it didn't take.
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
  }

  Future<void> _tryNow() async {
    setState(() => _trying = true);
    await ref.read(keptProvider.notifier).now();
    if (mounted) setState(() => _trying = false);
  }

  Future<void> _letGo(KeptAct act) async {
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
    if (sure ?? false) await ref.read(keptProvider.notifier).letGo(act);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(keptProvider);
    // What's here is counted again once there's a copy, or a newer one.
    ref.listen(keptProvider.select((now) => (now.whole, now.sending, now.acts.length)), (_, now) {
      if (!now.$2) unawaited(ref.read(keptProvider.notifier).count());
    });
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final refused = now.refused.toList();
    final waiting = [
      for (final act in now.acts)
        if (act.waiting) act,
    ];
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
      appBar: AppBar(title: Text(tr('Collection without internet'))),
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
          box(_Here(now: now, trying: _trying, onTry: _tryNow)),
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
                itemBuilder: (context, index) => _Act(
                  act: refused[index],
                  onAgain: () => runAction(
                    context,
                    () => ref.read(keptProvider.notifier).tryAgain(refused[index]),
                  ),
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
                itemBuilder: (context, index) => _Act(act: waiting[index]),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    );
  }
}

/// What it's for, and how much is here.
class _Here extends ConsumerWidget {
  const _Here({required this.now, required this.trying, required this.onTry});

  final KeptNow now;
  final bool trying;
  final VoidCallback onTry;

  static String _megabytes(int bytes) =>
      '${math.max(0.1, bytes / (1 << 20)).toStringAsFixed(bytes < 10 << 20 ? 1 : 0)} MB';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (icon, title) = switch (now) {
      KeptNow(whole: false, offline: false) => (
        Icons.cloud_download_outlined,
        tr('Your collection is on its way to this phone'),
      ),
      KeptNow(offline: true) => (Icons.cloud_off_outlined, tr('No connection right now')),
      KeptNow(waiting: > 0) => (Icons.cloud_upload_outlined, tr('Sending…')),
      _ => (Icons.cloud_done_outlined, tr('Your collection is on this phone')),
    };
    final stock = now.stock;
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
              'In a shop without a signal, or on a plane: look things up, add them and use them as always. What you do is sent once you’re online again.',
            ),
            style: theme.textTheme.bodyMedium,
          ),
          if (now.offline || now.waiting > 0) ...[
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
          if (stock != null) ...[
            const SizedBox(height: 18),
            _Pictures(stock: stock, fetching: now.fetching, offline: now.offline),
            const SizedBox(height: 6),
            Text(
              stock.bytes == 0
                  ? counted(stock.items, 'item', 'items')
                  : tr('{items} · {size} of photos', {
                      'items': counted(stock.items, 'item', 'items'),
                      'size': _megabytes(stock.bytes),
                    }),
              style: muted,
            ),
          ],
        ],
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
              ? tr('All photos are on this phone too, in small.')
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

/// One thing that was done here: what it was about, what it was, and when.
class _Act extends StatelessWidget {
  const _Act({required this.act, this.onAgain, this.onLetGo});

  final KeptAct act;
  final VoidCallback? onAgain, onLetGo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final event = act.event;
    final name = act.items['${event?['item']}'] ?? act.items.values.firstOrNull ?? '';
    final what = event == null ? tr('Changed') : describeEvent(ItemEvent.fromJson(event));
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
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 12),
                Text(timeAgo(context, act.at), style: muted),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              what,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
            if (act.refused case final why?) ...[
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
