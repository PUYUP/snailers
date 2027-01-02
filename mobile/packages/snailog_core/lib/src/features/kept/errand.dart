import 'package:material_ui/material_ui.dart';

import '../../i18n/tr.dart';
import 'kept_rules.dart' show Json;

/// What can be done without a connection besides what's about the collection, in the words of
/// the page that lists what waits.
enum ErrandKind {
  like,
  collect,
  sticker,
  uninteresting,
  report,
  follow,
  bell,
  tag,
  block,
  wish,
  drawer,
  comment,
  changed,
  gone,
  hidden,
  pin,
  whoComments,
  profile,
  face,
  read,
  rings,
  writing,
  planned,
  remind,
  live,
  moment,
  finish,
  cancel,
  cover,
  show,
  guests,
  circle,
  ask;

  static ErrandKind? of(Object? name) => values.where((one) => one.name == name).firstOrNull;

  (IconData, String) get look => switch (this) {
    like => (Icons.favorite_border_rounded, tr('Like')),
    collect => (Icons.bookmark_border_rounded, tr('Collect')),
    sticker => (Icons.emoji_emotions_outlined, tr('Sticker')),
    uninteresting => (Icons.visibility_off_outlined, tr('Not interested')),
    report => (Icons.flag_outlined, tr('Report')),
    follow => (Icons.person_add_alt_outlined, tr('Follow')),
    bell => (Icons.notifications_none_rounded, tr('Remind me when they go live')),
    tag => (Icons.tag_rounded, tr('Follow')),
    block => (Icons.block_rounded, tr('Block')),
    wish => (Icons.card_giftcard_rounded, tr('Wishlist')),
    drawer => (Icons.inventory_2_outlined, tr('Your drawer')),
    comment => (Icons.chat_bubble_outline_rounded, tr('Comment')),
    changed => (Icons.edit_outlined, tr('Comment changed')),
    gone => (Icons.delete_outline_rounded, tr('Comment deleted')),
    hidden => (Icons.visibility_off_outlined, tr('Hide for everyone')),
    pin => (Icons.push_pin_outlined, tr('Pin on top')),
    whoComments => (Icons.chat_bubble_outline_rounded, tr('Who can comment')),
    profile => (Icons.person_outline_rounded, tr('Profile')),
    face => (Icons.account_circle_outlined, tr('Profile photo')),
    read => (Icons.mark_email_read_outlined, tr('Marked as read')),
    rings => (Icons.notifications_none_rounded, tr('Notifications')),
    writing => (Icons.alarm_rounded, tr('Time to write')),
    planned => (Icons.event_outlined, tr('Planned live')),
    remind => (Icons.notifications_none_rounded, tr('Remind me')),
    live => (Icons.radio_button_checked, tr('Live')),
    moment => (Icons.photo_outlined, tr('Moment removed')),
    finish => (Icons.flag_outlined, tr('Live finished')),
    cancel => (Icons.radio_button_unchecked, tr('Live cancelled')),
    cover => (Icons.star_outline_rounded, tr('Cover')),
    show => (Icons.visibility_outlined, tr('On my profile')),
    guests => (Icons.key_rounded, tr('Chosen people')),
    circle => (Icons.groups_outlined, tr('Group of people')),
    ask => (Icons.waving_hand_outlined, tr('Ask to come in')),
  };
}

/// Something that was done and that the server has to hear of, in words.
class Errand {
  const Errand(this.kind, {this.on = true, this.about = '', this.more = const {}});

  static Errand? fromJson(Object? json) => switch (json) {
    {'kind': final Object kind} && final Map<dynamic, dynamic> all => switch (ErrandKind.of(kind)) {
      final kind? => Errand(
        kind,
        on: all['on'] as bool? ?? true,
        about: all['about'] as String? ?? '',
        more: (all['more'] as Map?)?.cast<String, Object?>() ?? const {},
      ),
      null => null,
    },
    _ => null,
  };

  final ErrandKind kind;

  /// It was done; or else what was done before was taken back.
  final bool on;

  /// What or whom it's about.
  final String about;

  /// What the pages of this phone need to know of it, and the server doesn't.
  final Json more;

  IconData get icon => kind.look.$1;

  String get what => switch (kind.look.$2) {
    final name when on => name,
    final name => tr('Taken back: {what}', {'what': name}),
  };

  Json toJson() => {
    'kind': kind.name,
    if (!on) 'on': false,
    if (about.isNotEmpty) 'about': about,
    if (more.isNotEmpty) 'more': more,
  };
}
