import 'package:flutter/widgets.dart' show IconData;
import 'package:material_ui/material_ui.dart' show Icons;

import '../../i18n/tr.dart';

/// What can be made of one's own, and is kept in the collection.
enum OwnKind {
  stickers(Icons.content_cut_rounded),
  postage(Icons.local_post_office_outlined),
  stamps(Icons.approval_rounded),
  papers(Icons.texture_rounded),
  washi(Icons.album_outlined);

  const OwnKind(this.icon);

  final IconData icon;

  String get label => switch (this) {
    stickers => tr('Stickers'),
    postage => tr('Postage stamps'),
    stamps => tr('Stamps'),
    papers => tr('Paper'),
    washi => tr('Washi'),
  };

  /// For one of them.
  String get one => switch (this) {
    stickers => tr('Sticker'),
    postage => tr('Postage'),
    stamps => tr('Ink stamp'),
    papers => tr('Paper'),
    washi => tr('Washi'),
  };
}
