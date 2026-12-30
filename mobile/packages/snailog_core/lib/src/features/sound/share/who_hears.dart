import 'package:material_ui/material_ui.dart';

import '../../../i18n/tr.dart';
import '../cloud/where_it_is.dart';
import 'my_shares.dart';
import 'share_wish.dart';
import 'sharing.dart';

/// Whether others hear a recording, in a line.
String heardByText(HeardBy by) => switch (by) {
  (others: false, waits: _, held: _, full: _) => tr('Only you can hear it'),
  (others: _, waits: _, held: ShareHold.notSeen, full: _) => tr(
    'Heard by others once it’s in the feed',
  ),
  (others: _, waits: _, held: ShareHold.usedUp, full: _) => tr(
    'Not shared yet: this month’s are used up',
  ),
  (others: _, waits: _, held: ShareHold.refused, full: _) => tr(
    'Couldn’t be shared. Try it again.',
  ),
  (others: _, waits: _, held: ShareHold.noPlan, full: _) => tr(
    'Not shared yet: that comes with PRO + Recording',
  ),
  (others: _, waits: true, held: _, full: true) => tr('The full session is on its way'),
  (others: _, waits: true, held: _, full: _) => tr('Excerpts are on their way'),
  (others: _, waits: _, held: _, full: true) => tr('Full session shared'),
  _ => tr('Excerpts shared'),
};

/// What others hear of a recording.
enum Hears { nothing, excerpts, all }

/// Who can hear a recording: only its maker, or whoever sees what was made; the excerpts, or
/// all of it.
class WhoHears extends StatelessWidget {
  const WhoHears({
    required this.chosen,
    required this.now,
    required this.long,
    required this.full,
    required this.mine,
    required this.usedUp,
    required this.onChanged,
    super.key,
  });

  final Hears chosen;

  /// How long all of it is, in words.
  final String long;

  /// Sharing all of it is something they can do, or could.
  final bool full;

  /// How it is with what's shared already; null when nothing is.
  final HeardBy? now;
  final MyShares? mine;

  /// There are no more of it this month.
  final bool usedUp;
  final ValueChanged<Hears> onChanged;

  static String _sentence(String words) => '$words.'.replaceFirst('..', '.');

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(tr('Who can hear it?'), style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      _Option(
        title: tr('Only me'),
        about: tr('Not shared with anyone.'),
        chosen: chosen == Hears.nothing,
        onTap: () => onChanged(Hears.nothing),
      ),
      const SizedBox(height: 10),
      _Option(
        title: tr('Excerpts of every step'),
        about: [
          switch (now) {
            final now? when !now.full => _sentence(heardByText(now)),
            _ => tr('Up to 15 seconds each, for whoever sees what you made.'),
          },
          if (now == null || now!.full)
            switch (mine) {
              MyShares(left: final left?) when !usedUp => tr(
                'Creations you can share this month: {count}.',
                {'count': left},
              ),
              MyShares() when usedUp => tr(
                'This month’s creations are used up. With PRO there’s no limit.',
              ),
              _ => null,
            },
        ].nonNulls.join(' '),
        chosen: chosen == Hears.excerpts,
        onTap: () => onChanged(Hears.excerpts),
      ),
      if (full) ...[
        const SizedBox(height: 10),
        _Option(
          title: tr('Full session'),
          badge: const SoundPlanBadge(),
          about: switch (now) {
            (others: true, full: true, waits: _, held: _) => _sentence(heardByText(now!)),
            _ => tr('{long}, from beginning to end.', {'long': long}),
          },
          chosen: chosen == Hears.all,
          onTap: () => onChanged(Hears.all),
        ),
      ],
    ],
  );
}

class _Option extends StatelessWidget {
  const _Option({
    required this.title,
    required this.about,
    required this.chosen,
    required this.onTap,
    this.badge,
  });

  final String title;
  final Widget? badge;
  final String about;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: Material(
        color: chosen ? colors.secondaryContainer : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: chosen ? colors.onSurface : colors.outlineVariant,
            width: chosen ? 2 : 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              spacing: 14,
              children: [
                Icon(
                  chosen ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: chosen ? colors.onSecondaryContainer : colors.onSurfaceVariant,
                  size: 26,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(title, style: theme.textTheme.titleMedium),
                          ?badge,
                        ],
                      ),
                      Text(
                        about,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: chosen ? colors.onSecondaryContainer : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
