import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import '../../ui/responsive.dart';
import '../../ui/search_box.dart';
import '../live/presentation/live_tab.dart' show duration;
import 'cloud/video_cloud.dart';
import 'cloud/where_a_video_is.dart';
import 'video_list.dart';
import 'video_menu.dart';
import 'video_piece.dart';
import 'videos.dart';

enum _Only { all, here, cloud }

/// Every video of theirs, of all sessions: to find one again, and to see how much room they take.
class VideosPage extends ConsumerStatefulWidget {
  const VideosPage({super.key});

  @override
  ConsumerState<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends ConsumerState<VideosPage> {
  String _wanted = '';
  _Only _only = _Only.all;

  @override
  void initState() {
    super.initState();
    unawaited(Future.microtask(() => ref.read(videoCloudProvider.notifier).go()));
  }

  /// Short, so that its size fits beside it.
  String _day(DateTime at) {
    final (now, words) = (DateTime.now(), MaterialLocalizations.of(context));
    if (DateUtils.isSameDay(at, now)) return tr('Today');
    return at.year == now.year ? words.formatShortMonthDay(at) : words.formatShortDate(at);
  }

  /// By what was made, or its day as it's written here.
  bool _fits(VideoTake take) {
    if (_only == _Only.here && !take.isHere) return false;
    if (_only == _Only.cloud && !take.partInCloud) return false;
    if (_wanted.isEmpty) return true;
    final words = MaterialLocalizations.of(context);
    final all = '${take.title} ${_day(take.at)} ${words.formatFullDate(take.at)}'.toLowerCase();
    return _wanted.toLowerCase().split(' ').every(all.contains);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final read = ref.watch(videosProvider);
    final all = VideoTake.all(read.value ?? const []).reversed.toList();
    final shown = [
      for (final take in all)
        if (_fits(take)) take,
    ];
    final here = shown.where((take) => take.isHere).fold(0, (sum, take) => sum + take.bytes);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Your videos'))),
      body: read.isLoading && all.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(36),
                child: Text(
                  tr('Record a video while you’re live, and it’s kept here.'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            )
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: readable(context, const EdgeInsets.fromLTRB(20, 8, 20, 4)),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        VideoCloudCard(all),
                        SearchBox(
                          hint: tr('Search a title or date'),
                          onChanged: (wanted) => setState(() => _wanted = wanted),
                        ),
                        if (all.any((take) => take.partInCloud)) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final (only, label) in [
                                (_Only.all, tr('All')),
                                (_Only.here, tr('On this phone')),
                                (_Only.cloud, tr('In the cloud')),
                              ])
                                ChoiceChip(
                                  label: Text(label),
                                  selected: _only == only,
                                  onSelected: (_) => setState(() => _only = only),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          [
                            tr('Videos: {count}', {'count': shown.length}),
                            duration(
                              Duration(milliseconds: shown.fold(0, (sum, take) => sum + take.ms)),
                            ),
                            if (here > 0) tr('{size} on this phone', {'size': sizeText(here)}),
                          ].join(' · '),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                if (shown.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(tr('Nothing matches'), style: theme.textTheme.bodyLarge),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: readable(context, const EdgeInsets.fromLTRB(0, 4, 0, 32)),
                  sliver: SliverList.builder(
                    itemCount: shown.length,
                    itemBuilder: (context, index) {
                      final take = shown[index];
                      final time = MaterialLocalizations.of(context)
                          .formatTimeOfDay(TimeOfDay.fromDateTime(take.at));
                      return ListTile(
                        key: ValueKey(take.id),
                        contentPadding: const EdgeInsets.only(left: 20, right: 8),
                        minTileHeight: 84,
                        leading: VideoStill(take),
                        title: Text(
                          take.title.isEmpty ? tr('Video') : take.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_day(take.at)} · $time · ${sizeText(take.bytes)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            WhereAVideoIs(take),
                          ],
                        ),
                        onTap: () => unawaited(watchVideo(context, ref, take)),
                        trailing: VideoMenu(take),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
