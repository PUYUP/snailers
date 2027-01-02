import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../i18n/tr.dart';
import '../../ui/surely.dart';

/// How many see something there is no telling: with the link, or everyone.
bool _isOpen(VisibilityEnum sight) =>
    sight == VisibilityEnum.public || sight == VisibilityEnum.unlisted;

/// Whether it's meant that way when others see something of mine from now on, or no longer do.
/// [live]: while it's being made, with people watching; [also]: what there is to say besides,
/// of a page of a digital journal, which has no materials to speak of.
Future<bool> sureOfSight(
  BuildContext context, {
  required VisibilityEnum before,
  required VisibilityEnum now,
  required bool live,
  List<(IconData, String)>? also,
}) async {
  if (now == before) return true;
  // Somebody who saw it may be somebody who doesn't any more.
  final fewer = before != VisibilityEnum.private && !_isOpen(now);
  return switch (now) {
    VisibilityEnum.public => surely(
      context,
      title: live ? tr('Let everyone watch?') : tr('Show it to everyone?'),
      action: tr('Make it public'),
      points: live
          ? [
              (
                Icons.public_rounded,
                tr('Everyone can watch right away, also what’s on the timeline already.'),
              ),
              (Icons.notifications_active_outlined, tr('Your followers are told.')),
            ]
          : [
              (Icons.public_rounded, tr('Everyone sees it right away.')),
              if (also == null) (Icons.lock_outline_rounded, tr('Private materials stay hidden.')),
              ...?also,
            ],
    ),
    VisibilityEnum.followers => surely(
      context,
      title: live ? tr('Let your followers watch?') : tr('Show it to your followers?'),
      action: tr('Only my followers'),
      points: [
        (
          Icons.group_outlined,
          live
              ? tr('They can watch right away, also what’s on the timeline already.')
              : tr('They see it right away.'),
        ),
        (Icons.person_add_alt_outlined, tr('Anyone can follow you without asking.')),
        if (fewer || _isOpen(before))
          (Icons.visibility_off_outlined, tr('Who doesn’t follow you can’t see it any more.')),
        ...?also,
      ],
    ),
    // From private nobody sees more or less of it than who's chosen: nothing to ask.
    VisibilityEnum.selected when fewer => surely(
      context,
      title: tr('Only for chosen people?'),
      action: tr('Only chosen people'),
      points: [
        (Icons.visibility_off_outlined, tr('Who isn’t chosen can’t see it any more.')),
        (Icons.waving_hand_outlined, tr('With the link they can ask to come in.')),
        ...?also,
      ],
    ),
    VisibilityEnum.private => surely(
      context,
      title: tr('Make it private?'),
      action: tr('Make it private'),
      points: live
          ? [
              (Icons.visibility_off_outlined, tr('Whoever is watching can’t go on watching.')),
              (Icons.play_circle_outline_rounded, tr('You just go on with your session.')),
            ]
          : [
              (Icons.public_off_rounded, tr('Others no longer see it.')),
              (
                Icons.favorite_outline_rounded,
                tr('Its likes and comments stay for when it’s back.'),
              ),
              ...?also,
            ],
    ),
    _ => true,
  };
}
