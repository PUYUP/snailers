import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../routing/router.dart';
import '../../../ui/skeleton.dart';
import '../../collection/presentation/collection_widgets.dart' show ItemThumb, SectionHeader;
import '../application/live_providers.dart';
import 'live_moments.dart' show MomentKind, kindOf;

const _tile = 112.0;

/// On a creation that was made live: the session's photos and notes, oldest first, each
/// opening the whole timeline at that moment. Materials have their own section.
class MadeLive extends ConsumerWidget {
  const MadeLive({required this.sessionId, super.key});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(liveSessionProvider(sessionId));
    final live = session.value?.isLive ?? false;
    // Two lines of small text under each tile, however large the reader's text is.
    final height = _tile + 6 + MediaQuery.textScalerOf(context).scale(40);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          live ? 'Live now' : 'Made live',
          action: TextButton(
            onPressed: () => context.push(Routes.liveSession(sessionId)),
            child: Text(live ? 'Open' : 'See timeline'),
          ),
        ),
        switch (session) {
          AsyncValue(:final value?) => _strip(context, height, [
            for (final entry in value.timeline)
              if (kindOf(entry) != MomentKind.material) entry,
          ]),
          AsyncError() => const Text('Could not load the photos and notes.'),
          _ => _loading(height),
        },
      ],
    );
  }

  Widget _strip(BuildContext context, double height, List<TimelineEntry> moments) {
    if (moments.isEmpty) return const Text('No photos or notes were added.');
    return SizedBox(
      height: height,
      child: ScrollConfiguration(
        // Sideways lists can't be reached with a plain mouse wheel: let a mouse drag them.
        behavior: ScrollConfiguration.of(context)
            .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: moments.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, index) => _Moment(
            entry: moments[index],
            onTap: () => context.push(Routes.liveSession(sessionId, moment: moments[index].id)),
          ),
        ),
      ),
    );
  }

  Widget _loading(double height) => Skeleton(
    label: 'Loading the live session',
    child: SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, _) => const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkeletonBox(width: _tile, height: _tile, radius: 8),
            SizedBox(height: 10),
            SkeletonBox(width: 48, height: 10),
          ],
        ),
      ),
    ),
  );
}

class _Moment extends StatelessWidget {
  const _Moment({required this.entry, required this.onTap});

  final TimelineEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(entry.at.toLocal()));
    final photo = kindOf(entry) == MomentKind.photo;
    return Semantics(
      button: true,
      label: '${photo ? 'Photo' : 'Note'}, $time${entry.note.isEmpty ? '' : ', ${entry.note}'}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: _tile,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: _tile,
                child: photo
                    ? ItemThumb(photoUrl: entry.thumbnail, kind: KindEnum.creation)
                    : Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          entry.note,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
              ),
              const SizedBox(height: 6),
              Text(time, maxLines: 1, style: theme.textTheme.bodySmall),
              if (photo && entry.note.isNotEmpty)
                Flexible(
                  child: Text(
                    entry.note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
