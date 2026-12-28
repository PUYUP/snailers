import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/palette.dart';
import '../application/feed_providers.dart';

/// How long this week's challenge still is.
String _left(Challenge challenge) {
  final days = challenge.endsAt.difference(DateTime.now()).inDays;
  return switch (days) {
    < 1 => tr('Last day'),
    1 => tr('1 day left'),
    _ => tr('{count} days left', {'count': days}),
  };
}

/// The challenge of the week, above the hashtags; opens what others made of it.
class ChallengeCard extends StatelessWidget {
  const ChallengeCard(this.challenge, {super.key});

  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final people = challenge.people;
    return Material(
      color: AppTheme.butter.of(context),
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => unawaited(context.push(Routes.tag(challenge.tag))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: AppTheme.ink),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Challenge of the week'),
                        style: text.titleSmall?.copyWith(
                          color: AppTheme.ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      _left(challenge),
                      style: text.bodyMedium?.copyWith(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  challenge.title,
                  style: AppTheme.handwritten(fontSize: 36, color: AppTheme.ink),
                ),
                Text(challenge.text, style: text.bodyLarge?.copyWith(color: AppTheme.ink)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Flexible(
                      child: DecoratedBox(
                        decoration: const ShapeDecoration(
                          color: AppTheme.ink,
                          shape: StadiumBorder(),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Text(
                            '#${challenge.tag}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        challenge.joined
                            ? tr('You take part')
                            : people == 0
                            ? tr('Be the first')
                            : people == 1
                            ? tr('1 person takes part')
                            : tr('{count} people take part', {'count': people}),
                        style: text.bodyMedium?.copyWith(
                          color: AppTheme.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What to do for it, above what others made.
class ChallengeLine extends ConsumerWidget {
  const ChallengeLine(this.tag, {super.key});

  final String tag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final challenge = ref.watch(challengeProvider).value;
    if (challenge == null || challenge.tag != tag) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: AppTheme.butter.of(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${tr('Challenge of the week')}  ·  ${_left(challenge)}',
            style: text.titleSmall?.copyWith(color: AppTheme.ink, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(challenge.text, style: text.bodyLarge?.copyWith(color: AppTheme.ink)),
          const SizedBox(height: 6),
          Text(
            tr('To take part, put #{tag} on what you share this week.', {'tag': tag}),
            style: text.bodyMedium?.copyWith(color: AppTheme.ink),
          ),
        ],
      ),
    );
  }
}

/// On something that took part, like a stamp put on it by hand.
class ChallengeMark extends StatelessWidget {
  const ChallengeMark(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: '${tr('Challenge of the week')}: $title',
      excludeSemantics: true,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
          child: Transform.rotate(
            angle: -0.035,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 3, 11, 3),
              decoration: BoxDecoration(
                border: Border.all(color: color, width: 1.8),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 15, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: color, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where hashtags are given to what will be shared: this week's is one tap away.
class JoinChallenge extends ConsumerWidget {
  const JoinChallenge({required this.tags, required this.onChanged, super.key});

  final List<String> tags;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final challenge = ref.watch(challengeProvider).value;
    if (challenge == null || tags.contains(challenge.tag)) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ActionChip(
        avatar: const Icon(Icons.auto_awesome_rounded, size: 18),
        label: Text(
          tr('This week: {title}', {'title': challenge.title}),
          overflow: TextOverflow.ellipsis,
        ),
        onPressed: () => onChanged([...tags, challenge.tag]),
      ),
    );
  }
}
