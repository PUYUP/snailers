import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Notification;
import 'package:snailog_api/api_v1.dart';

import '../../../theme/app_theme.dart';
import '../../../ui/responsive.dart';
import '../../../ui/washi.dart';
import '../../collection/presentation/collection_widgets.dart';
import '../../kept/kept_bar.dart';
import '../application/notifications_providers.dart';
import 'ring_switch.dart';
import 'writing_reminder.dart';
import '../../../i18n/tr.dart';

/// Which news makes the phone ring. Saved as each switch is turned.
class NotificationSettingsPage extends ConsumerWidget {
  const NotificationSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(notificationSettingsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Notification settings'))),
      body: ListView(
        padding: readable(context, const EdgeInsets.fromLTRB(22, 28, 22, 40)),
        children: [
          const KeptBar(margin: EdgeInsets.only(bottom: 26)),
          const SilentPhone(),
          const TapedSheet(
            tape: Color(0xFFE98A9B),
            pattern: WashiPattern.dots,
            padding: EdgeInsets.fromLTRB(16, 24, 12, 4),
            child: Material(type: MaterialType.transparency, child: WritingReminderChoice()),
          ),
          const SizedBox(height: 36),
          AsyncSection(
            value: settings,
            onRetry: () => ref.invalidate(notificationSettingsProvider),
            builder: (value) => _Switches(settings: value),
          ),
        ],
      ),
    );
  }
}

class _Switches extends ConsumerWidget {
  const _Switches({required this.settings});

  final NotificationSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget row(
      String key,
      Color color,
      IconData icon,
      String title,
      String body,
      bool value,
      PatchedNotificationSettingsRequest Function(bool on) change,
    ) => RingSwitch(
      key: Key('ring-$key'),
      color: color,
      icon: icon,
      title: title,
      body: body,
      value: value,
      onChanged: (on) => runAction(
        context,
        () => ref.read(notificationSettingsProvider.notifier).change(change(on)),
      ),
    );

    return TapedSheet(
      tape: const Color(0xFFF5B63F),
      pattern: WashiPattern.zigzag,
      padding: const EdgeInsets.fromLTRB(16, 24, 12, 12),
      // For the ripple of the rows.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            row(
              'live',
              AppTheme.rose,
              Icons.sensors_rounded,
              tr('Live'),
              tr('Makers you follow, and what you asked to be reminded of'),
              settings.live,
              (on) => PatchedNotificationSettingsRequest(live: on),
            ),
            row(
              'discover',
              AppTheme.butter,
              Icons.auto_awesome_outlined,
              tr('Live from someone new'),
              tr('Once a day at most, between 9 AM and 9 PM, until you follow three makers'),
              settings.discover,
              (on) => PatchedNotificationSettingsRequest(discover: on),
            ),
            row(
              'published',
              AppTheme.sage,
              Icons.auto_stories_outlined,
              tr('New creations'),
              tr('From makers you follow'),
              settings.published,
              (on) => PatchedNotificationSettingsRequest(published: on),
            ),
            row(
              'comments',
              AppTheme.butter,
              Icons.chat_bubble_outline_rounded,
              tr('Comments'),
              tr('On your creations, replies to you, and when someone mentions you'),
              settings.comments,
              (on) => PatchedNotificationSettingsRequest(comments: on),
            ),
            row(
              'reactions',
              AppTheme.peach,
              Icons.favorite_border_rounded,
              tr('Likes and stickers'),
              tr('On your creations'),
              settings.reactions,
              (on) => PatchedNotificationSettingsRequest(reactions: on),
            ),
            row(
              'followers',
              AppTheme.lilac,
              Icons.person_add_alt_outlined,
              tr('New followers'),
              tr('When someone starts following you'),
              settings.followers,
              (on) => PatchedNotificationSettingsRequest(followers: on),
            ),
            row(
              'reminders',
              AppTheme.sand,
              Icons.event_repeat_rounded,
              tr('Reminders'),
              tr('Last month’s book, or this week’s challenge: once a week at most'),
              settings.reminders,
              (on) => PatchedNotificationSettingsRequest(reminders: on),
            ),
          ],
        ),
      ),
    );
  }
}
