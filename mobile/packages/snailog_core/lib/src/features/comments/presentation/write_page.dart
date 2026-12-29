import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../ui/responsive.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../collection/presentation/savable_page.dart' show confirmLeave;
import '../../feed/application/feed_providers.dart' show myProfileProvider;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../application/conversation.dart';
import '../application/draft.dart';
import 'comment_photos.dart';
import 'comment_tile.dart';
import 'root_tile.dart';
import 'write_parts.dart';

/// A comment being written with the whole screen for it, under what it's about. What's in it
/// is what the bar under a conversation has: either of them goes on where the other was left.
class WritePage extends ConsumerStatefulWidget {
  const WritePage._({required this.item, this.to, this.changing, this.shown = true});

  final FeedItem item;

  /// What it's a reply to; null: the creation itself.
  final Comment? to;

  /// One of mine that's there already.
  final Comment? changing;

  /// Whether the page under this one shows it once it's said.
  final bool shown;

  /// Whether something was said.
  static Future<bool> reply(
    BuildContext context, {
    required FeedItem item,
    Comment? to,
    bool shown = true,
  }) => _open(context, WritePage._(item: item, to: to, shown: shown));

  static Future<void> change(
    BuildContext context, {
    required FeedItem item,
    required Comment comment,
  }) => _open(context, WritePage._(item: item, changing: comment));

  static Future<bool> _open(BuildContext context, WritePage page) async =>
      await Navigator.of(
        context,
        rootNavigator: true,
      ).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => page)) ??
      false;

  @override
  ConsumerState<WritePage> createState() => _WritePageState();
}

class _WritePageState extends ConsumerState<WritePage> {
  final _focus = FocusNode();

  /// Only for a change: nothing of it is kept when it's left.
  late final Draft? _change = widget.changing == null ? null : Draft(widget.changing!.text);
  bool _busy = false;

  @override
  void dispose() {
    _focus.dispose();
    _change?.dispose();
    super.dispose();
  }

  void _post(Draft draft) {
    if (widget.changing case final comment?) {
      unawaited(_save(comment, draft));
      return;
    }
    if (!draft.isReady) return;
    unawaited(
      sendDraft(context, ref, item: widget.item, draft: draft, to: widget.to, shown: widget.shown),
    );
    Navigator.pop(context, true);
  }

  Future<void> _save(Comment comment, Draft draft) async {
    if (draft.words.text.trim() == comment.text) return Navigator.pop(context);
    setState(() => _busy = true);
    final done = await runAction(
      context,
      () => ref
          .read(conversationProvider(widget.item.id).notifier)
          .change(comment.id, draft.words.text),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) Navigator.pop(context);
  }

  /// The line that's being written, when something below takes its room.
  void _keepInSight(Draft draft) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !draft.words.selection.isValid) return;
    _focus.context?.findAncestorStateOfType<EditableTextState>()?.bringIntoView(
      draft.words.selection.extent,
    );
  });

  Future<void> _leave() async {
    if (!await confirmLeave(context, tr('Your changes on this page will be lost.'))) return;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final changing = widget.changing;
    final Draft draft =
        _change ?? ref.watch(draftProvider((item: widget.item.id, parent: widget.to?.id)));
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => PopScope(
        canPop: changing == null || draft.words.text.trim() == changing.text,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !_busy) unawaited(_leave());
        },
        child: Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leadingWidth: 128,
            leading: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TextButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: Text(tr('Cancel'), maxLines: 1),
                  ),
                ),
              ),
            ),
            centerTitle: true,
            title: Text(
              changing != null
                  ? tr('Edit')
                  : widget.to == null
                  ? tr('Comment')
                  : tr('Reply'),
            ),
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, room) => Column(
                children: [
                  const Divider(),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: readable(context, const EdgeInsets.only(bottom: 16), max: 620),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [if (changing == null) _about(), _mine(context, draft)],
                      ),
                    ),
                  ),
                  if (changing == null)
                    NotificationListener<SizeChangedLayoutNotification>(
                      onNotification: (_) {
                        _keepInSight(draft);
                        return true;
                      },
                      child: SizeChangedLayoutNotifier(
                        child: Suggestions(
                          item: widget.item.id,
                          words: draft.words,
                          room: room.maxHeight,
                        ),
                      ),
                    ),
                  _bar(context, draft),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What it's a reply to, only to read.
  Widget _about() => IgnorePointer(
    child: switch (widget.to) {
      final to? => CommentTile(
        item: widget.item,
        comment: to,
        lines: const TalkLines(below: true),
        opens: false,
        instead: const SizedBox(height: 10),
        onReply: (_) {},
      ),
      null => RootTile(
        item: widget.item,
        whole: false,
        acts: false,
        lines: const TalkLines(below: true),
      ),
    },
  );

  Widget _mine(BuildContext context, Draft draft) {
    final theme = Theme.of(context);
    final changing = widget.changing;
    final me = ref.watch(myProfileProvider).value;
    final (name, handle, avatar) = changing == null
        ? (me?.name ?? '', me?.handle, me?.avatar)
        : (changing.author.name, changing.author.handle, changing.author.avatar);
    const depth = 0;
    return CustomPaint(
      painter: TalkLinesPainter(
        lines: TalkLines(above: changing == null),
        depth: depth,
        color: talkLine(context),
        at: TalkShape.top + TalkShape.avatar(depth) / 2,
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: TalkShape.side, top: TalkShape.top),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AuthorAvatar(name: name, url: avatar, size: TalkShape.avatar(depth)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    handle ?? name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: TalkShape.side),
                    child: WordsField(
                      draft: draft,
                      focus: _focus,
                      autofocus: true,
                      hint: changing == null
                          ? replyHint(widget.item, widget.to)
                          : tr('Add a comment…'),
                    ),
                  ),
                  if (draft.photos.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    DraftPhotos(draft, height: 190),
                  ],
                  if (changing != null && changing.photos.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    IgnorePointer(
                      child: PhotoStrip(
                        height: 170,
                        photos: [
                          for (final photo in changing.photos)
                            (
                              image: photo.image,
                              thumbnail: photo.thumbnail,
                              aspectRatio: photo.aspectRatio.toDouble(),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (changing == null)
                    Transform.translate(
                      // Its first icon under the words, not the room around it.
                      offset: const Offset(-10, 0),
                      child: DraftTools(draft: draft, focus: _focus),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, Draft draft) {
    final changing = widget.changing;
    final canSave =
        changing != null &&
        draft.left >= 0 &&
        (draft.words.text.trim().isNotEmpty || changing.photos.isNotEmpty);
    return Padding(
      padding: readable(context, const EdgeInsets.fromLTRB(16, 8, 16, 10), max: 588),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        heightFactor: 1,
        child: PostButton(
          draft: draft,
          ready: changing == null ? draft.isReady : canSave && !_busy,
          label: changing == null ? tr('Post|verb') : tr('Save'),
          onPost: () => _post(draft),
        ),
      ),
    );
  }
}
