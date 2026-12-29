import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../collection/presentation/collection_widgets.dart' show ItemThumb, runAction;
import '../../collection/presentation/labels.dart';
import '../application/live_outbox.dart';
import '../application/live_providers.dart';
import '../application/live_waiting.dart';
import '../../../i18n/tr.dart';

/// What sort of moment an entry is, for the maker's review.
enum MomentKind { photo, note, material }

MomentKind kindOf(TimelineEntry entry) => switch (entry) {
  TimelineEntry(kind: TimelineKindEnumKnown(value: TimelineKindEnumValue.material)) =>
    MomentKind.material,
  TimelineEntry(image: _?) => MomentKind.photo,
  _ => MomentKind.note,
};

/// "2 × Cat from Cats & Friends", for a material moment.
String materialLabel(TimelineEntry entry) => [
  entry.materialName ?? tr('A private material'),
  if (entry.partName case final part?) '· $part',
  if (entry.quantity case final quantity?) '× $quantity',
].join(' ');

String _time(BuildContext context, DateTime at) =>
    MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(at.toLocal()));

/// Takes a moment back: a photo or note is removed, a material is undone (stock back).
Future<void> takeBack(BuildContext context, WidgetRef ref, String sessionId, TimelineEntry entry) =>
    runAction(
      context,
      () => kindOf(entry) == MomentKind.material
          ? ref.read(liveActionsProvider).undoUsage(sessionId, entry.id)
          : ref.read(liveActionsProvider).removeUpdate(sessionId, entry.id),
    );

/// Under the maker's stage: the last thing they added, to undo it, and the way to every
/// moment of the session. Stays put, so it never covers the timeline.
class LastActionBar extends ConsumerWidget {
  const LastActionBar({required this.session, this.tab = MomentKind.photo, super.key});

  final LiveSessionDetail session;

  /// The list to open on: the kind the stage is making right now.
  final MomentKind tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final outbox = ref.watch(liveOutboxProvider);
    final waiting = outbox.waiting.where((moment) => moment.sessionId == session.id).length;
    final last = waiting > 0 ? null : session.timeline.lastOrNull;
    final kind = last == null ? null : kindOf(last);
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 36,
            child: switch (kind) {
              MomentKind.photo => ItemThumb(
                photoUrl: last!.thumbnail,
                kind: KindEnum.creation,
                radius: 10,
              ),
              MomentKind.material => _Glyph(
                KindEnum.fromJson(last!.materialKind ?? 'consumable').icon,
              ),
              MomentKind.note => const _Glyph(Icons.notes),
              null => _Glyph(
                waiting == 0
                    ? Icons.schedule
                    : outbox.offline
                    ? Icons.cloud_off_outlined
                    : Icons.cloud_upload_outlined,
              ),
            },
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              switch (kind) {
                MomentKind.photo => tr('Photo · {time}', {'time': _time(context, last!.at)}),
                MomentKind.material => materialLabel(last!),
                MomentKind.note => '“${last!.note}”',
                null when waiting > 0 =>
                  outbox.offline
                      ? tr('No connection · {waiting} kept, sent later', {'waiting': waiting})
                      : tr('Sending…'),
                null => tr('Nothing added yet'),
              },
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (last != null)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: kind == MomentKind.material ? null : theme.colorScheme.error,
              ),
              onPressed: () => takeBack(context, ref, session.id, last),
              child: Text(kind == MomentKind.material ? tr('Undo') : tr('Remove')),
            ),
          IconButton(
            tooltip: tr('Everything in this session'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => MomentsSheet(sessionId: session.id, initialTab: tab),
            ),
            icon: const Icon(Icons.view_list_outlined),
          ),
        ],
      ),
    );
  }
}

class _Glyph extends StatelessWidget {
  const _Glyph(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: colors.primary),
    );
  }
}

/// Every moment of the session by kind (photos, notes, materials), to review and take
/// back any of them. Follows the session as it changes.
class MomentsSheet extends ConsumerStatefulWidget {
  const MomentsSheet({required this.sessionId, this.initialTab = MomentKind.photo, super.key});

  final String sessionId;
  final MomentKind initialTab;

  @override
  ConsumerState<MomentsSheet> createState() => _MomentsSheetState();
}

class _MomentsSheetState extends ConsumerState<MomentsSheet> {
  late MomentKind _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = switch (ref.watch(liveSessionProvider(widget.sessionId)).value) {
      null => const <TimelineEntry>[],
      final session => ref.asItIs(session).timeline,
    };
    final shown = [
      for (final entry in all.reversed)
        if (kindOf(entry) == _tab) entry,
    ];
    int count(MomentKind kind) => all.where((entry) => kindOf(entry) == kind).length;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(tr('This session'), style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<MomentKind>(
                segments: [
                  ButtonSegment(
                    value: MomentKind.photo,
                    label: Text(tr('Photos {count}', {'count': count(MomentKind.photo)})),
                  ),
                  ButtonSegment(
                    value: MomentKind.note,
                    label: Text(tr('Notes {count}', {'count': count(MomentKind.note)})),
                  ),
                  ButtonSegment(
                    value: MomentKind.material,
                    label: Text(tr('Materials {count}', {'count': count(MomentKind.material)})),
                  ),
                ],
                selected: {_tab},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => setState(() => _tab = selection.first),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(switch (_tab) {
                        MomentKind.photo => tr('No photos yet.'),
                        MomentKind.note => tr('No notes yet.'),
                        MomentKind.material => tr('No materials used yet.'),
                      }, style: theme.textTheme.bodyMedium),
                    )
                  : _tab == MomentKind.photo
                  ? GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 140,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                      ),
                      itemCount: shown.length,
                      itemBuilder: (context, index) => _PhotoTile(
                        entry: shown[index],
                        onRemove: () => takeBack(context, ref, widget.sessionId, shown[index]),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: shown.length,
                      separatorBuilder: (_, _) => const Divider(indent: 24, endIndent: 24),
                      itemBuilder: (context, index) {
                        final entry = shown[index];
                        final material = _tab == MomentKind.material;
                        return ListTile(
                          contentPadding: const EdgeInsets.only(left: 24, right: 12),
                          title: Text(material ? materialLabel(entry) : entry.note),
                          subtitle: Text(_time(context, entry.at)),
                          trailing: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: material ? null : theme.colorScheme.error,
                            ),
                            onPressed: () => takeBack(context, ref, widget.sessionId, entry),
                            child: Text(material ? tr('Undo') : tr('Remove')),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.entry, required this.onRemove});

  final TimelineEntry entry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ItemThumb(photoUrl: entry.thumbnail, kind: KindEnum.creation),
      Positioned(
        right: 4,
        top: 4,
        child: IconButton.filled(
          tooltip: tr('Remove photo from {time}', {'time': _time(context, entry.at)}),
          style: IconButton.styleFrom(backgroundColor: const Color(0xB3241D18)),
          iconSize: 18,
          onPressed: onRemove,
          icon: const Icon(Icons.delete_outline, color: Colors.white),
        ),
      ),
    ],
  );
}
