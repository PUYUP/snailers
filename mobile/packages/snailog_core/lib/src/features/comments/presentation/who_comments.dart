import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';

typedef _Choice = ({WhoCommentsEnumValue who, IconData icon, String label});

List<_Choice> get _choices => [
  (who: WhoCommentsEnumValue.everyone, icon: Icons.public_rounded, label: tr('Anyone')),
  (
    who: WhoCommentsEnumValue.followers,
    icon: Icons.group_outlined,
    label: tr('People who follow you'),
  ),
  (
    who: WhoCommentsEnumValue.following,
    icon: Icons.how_to_reg_outlined,
    label: tr('People you follow'),
  ),
  (who: WhoCommentsEnumValue.nobody, icon: Icons.comments_disabled_outlined, label: tr('Nobody')),
];

WhoCommentsEnumValue? _known(WhoCommentsEnum who) => switch (who) {
  WhoCommentsEnumKnown(:final value) => value,
  _ => null,
};

/// Who may comment, in words for whoever chose it.
String whoWords(WhoCommentsEnum who) =>
    _choices.where((one) => one.who == _known(who)).firstOrNull?.label ?? tr('Anyone');

/// Why there's nowhere to write.
String whyNot(FeedItem item) => switch (_known(item.whoComments)) {
  WhoCommentsEnumValue.followers => tr('Only their followers can comment here.'),
  WhoCommentsEnumValue.following => tr('Only people they follow can comment here.'),
  WhoCommentsEnumValue.nobody => tr('Comments are closed here.'),
  _ => tr('You can’t comment here.'),
};

/// Whether following them is all it takes.
bool wantsFollowers(FeedItem item) => _known(item.whoComments) == WhoCommentsEnumValue.followers;

/// Asks who may comment. Null when it stays as it is.
Future<WhoCommentsEnum?> chooseWho(
  BuildContext context, {
  required WhoCommentsEnum now,
  required String about,
}) async {
  final chosen = await showModalBottomSheet<WhoCommentsEnumValue>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
                child: Text(tr('Who can comment'), style: theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  about,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (final (:who, :icon, :label) in _choices)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 2),
                  leading: Icon(icon),
                  title: Text(label),
                  selected: who == _known(now),
                  trailing: who == _known(now) ? const Icon(Icons.check_rounded) : null,
                  onTap: () => Navigator.pop(context, who),
                ),
            ],
          ),
        ),
      );
    },
  );
  return chosen == null || chosen == _known(now) ? null : WhoCommentsEnumKnown(chosen);
}
