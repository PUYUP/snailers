import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../ui/say.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../safety/report_sheet.dart';
import '../application/conversation.dart';
import 'write_page.dart';

enum _Do { copy, edit, delete, pin, unpin, hide, show, block, report }

/// What else can be done with a comment: with one of mine, as the maker, or with somebody
/// else's.
abstract final class CommentMenu {
  static Future<void> open(
    BuildContext context,
    WidgetRef ref, {
    required FeedItem item,
    required Comment comment,
  }) async {
    final handle = comment.author.handle;
    final minutes = switch (comment.editableUntil) {
      null => 0,
      final until => (until.difference(DateTime.now()).inSeconds / 60).ceil(),
    };
    final chosen = await showModalBottomSheet<_Do>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        ListTile row(_Do what, IconData icon, String text, {bool grave = false, String? note}) {
          final color = grave ? colors.error : colors.onSurface;
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(text, style: TextStyle(color: color)),
            subtitle: note == null ? null : Text(note),
            trailing: Icon(icon, color: color),
            onTap: () => Navigator.pop(context, what),
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (comment.text.isNotEmpty) row(_Do.copy, Icons.copy_rounded, tr('Copy text')),
                if (comment.mine && minutes > 0)
                  row(
                    _Do.edit,
                    Icons.edit_outlined,
                    tr('Edit'),
                    note: tr('{n} min left', {'n': minutes}),
                  ),
                if (item.mine && comment.parentId == null && !comment.hidden)
                  comment.pinned
                      ? row(_Do.unpin, Icons.push_pin_outlined, tr('Unpin'))
                      : row(_Do.pin, Icons.push_pin_outlined, tr('Pin on top')),
                if (item.mine && !comment.mine)
                  comment.hidden
                      ? row(_Do.show, Icons.visibility_outlined, tr('Show to everyone again'))
                      : row(_Do.hide, Icons.visibility_off_outlined, tr('Hide for everyone')),
                if (comment.mine)
                  row(_Do.delete, Icons.delete_outline_rounded, tr('Delete'), grave: true)
                else ...[
                  if (handle != null)
                    row(
                      _Do.block,
                      Icons.block_rounded,
                      tr('Block @{handle}', {'handle': handle}),
                      grave: true,
                    ),
                  row(_Do.report, Icons.flag_outlined, tr('Report…'), grave: true),
                ],
              ],
            ),
          ),
        );
      },
    );
    if (chosen == null || !context.mounted) return;
    final talk = ref.read(conversationProvider(item.id).notifier);
    switch (chosen) {
      case _Do.copy:
        await Clipboard.setData(ClipboardData(text: comment.text));
        if (context.mounted) say(context, tr('Copied'));
      case _Do.edit:
        await WritePage.change(context, item: item, comment: comment);
      case _Do.delete:
        await _delete(context, talk, comment);
      case _Do.pin || _Do.unpin:
        await runAction(context, () => talk.pin(comment.id, on: chosen == _Do.pin));
      case _Do.hide:
        await hide(context, talk, comment);
      case _Do.show:
        await runAction(context, () => talk.hide(comment.id, on: false));
      case _Do.block:
        if (await confirmBlock(context, ref, handle!)) talk.without(handle);
      case _Do.report:
        await ReportSheet.open(
          context,
          said: true,
          send: (reason, note) => talk.report(comment.id, reason, note),
        );
    }
  }

  /// With the way back.
  static Future<void> hide(BuildContext context, Conversation talk, Comment comment) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await runAction(context, () => talk.hide(comment.id, on: true))) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          persist: false,
          content: Text(tr('Only you and whoever wrote it see it now.')),
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () => talk.hide(comment.id, on: false).ignore(),
          ),
        ),
      );
  }

  static Future<void> _delete(BuildContext context, Conversation talk, Comment comment) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Delete this comment?')),
        content: Text(
          comment.replyCount > 0
              ? tr('It can’t be brought back. The replies to it stay.')
              : tr('It can’t be brought back.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (sure == true && context.mounted) {
      await runAction(context, () => talk.takeBack(comment.id));
    }
  }
}
