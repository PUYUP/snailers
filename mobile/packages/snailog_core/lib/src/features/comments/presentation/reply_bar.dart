import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../i18n/tr.dart';
import '../../../ui/responsive.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../feed/application/feed_providers.dart';
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../application/draft.dart';
import 'who_comments.dart';
import 'write_page.dart';
import 'write_parts.dart';

/// Always at hand under a conversation: a place to answer what the page is about. It grows
/// while it's written in, and opens up to the whole screen.
class ReplyBar extends ConsumerStatefulWidget {
  const ReplyBar({
    required this.item,
    required this.focus,
    required this.onPosted,
    this.to,
    super.key,
  });

  final FeedItem item;

  /// What it's a reply to; null: the creation itself.
  final Comment? to;
  final FocusNode focus;

  /// It's among the others now, on its way to the server.
  final VoidCallback onPosted;

  @override
  ConsumerState<ReplyBar> createState() => _ReplyBarState();
}

class _ReplyBarState extends ConsumerState<ReplyBar> {
  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_look);
  }

  @override
  void didUpdateWidget(ReplyBar old) {
    super.didUpdateWidget(old);
    if (identical(old.focus, widget.focus)) return;
    old.focus.removeListener(_look);
    widget.focus.addListener(_look);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_look);
    super.dispose();
  }

  void _look() => setState(() {});

  void _post(Draft draft) {
    widget.focus.unfocus();
    unawaited(sendDraft(context, ref, item: widget.item, draft: draft, to: widget.to));
    widget.onPosted();
  }

  Future<void> _openUp() async {
    widget.focus.unfocus();
    final posted = await WritePage.reply(context, item: widget.item, to: widget.to);
    if (posted && mounted) widget.onPosted();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final screen = MediaQuery.of(context);
    // It isn't moved by the page: the keyboard, or else the edge of the screen, is under it.
    final under = math.max(screen.viewInsets.bottom, screen.viewPadding.bottom);
    final most = math.max(
      96.0,
      screen.size.height - under - screen.viewPadding.top - kToolbarHeight,
    );
    return Material(
      color: colors.surface,
      child: Padding(
        padding: EdgeInsets.only(bottom: under),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: most),
          child: SingleChildScrollView(
            reverse: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Divider(),
                if (widget.item.canComment) _field(context, most) else _closed(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(BuildContext context, double room) {
    final colors = Theme.of(context).colorScheme;
    // On a small screen, or with large letters, it leaves room for what's around it.
    final line = MediaQuery.textScalerOf(context).scale(20);
    final lines = ((room - 150) / line).floor().clamp(1, 6);
    final draft = ref.watch(draftProvider((item: widget.item.id, parent: widget.to?.id)));
    final me = ref.watch(myProfileProvider).value;
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final open = widget.focus.hasFocus || !draft.isEmpty;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.focus.hasFocus)
              Suggestions(item: widget.item.id, words: draft.words, room: room),
            Padding(
              padding: readable(context, const EdgeInsets.fromLTRB(12, 8, 12, 8), max: 596),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border.all(color: colors.outlineVariant),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                            child: AuthorAvatar(name: me?.name ?? '', url: me?.avatar, size: 28),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: WordsField(
                                draft: draft,
                                focus: widget.focus,
                                hint: replyHint(widget.item, widget.to),
                                maxLines: lines,
                              ),
                            ),
                          ),
                          if (open)
                            IconButton(
                              tooltip: tr('Open up'),
                              onPressed: () => unawaited(_openUp()),
                              icon: const Icon(Icons.open_in_full_rounded, size: 18),
                            )
                          else
                            IconButton(
                              tooltip: tr('Add photos'),
                              onPressed: () => unawaited(addPhotos(context, ref, draft)),
                              icon: const Icon(Icons.image_outlined, size: 22),
                            ),
                        ],
                      ),
                      if (draft.photos.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(48, 0, 12, 6),
                          child: DraftPhotos(draft),
                        ),
                      if (open)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(38, 0, 6, 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: DraftTools(draft: draft, focus: widget.focus),
                                  ),
                                ),
                              ),
                              PostButton(
                                draft: draft,
                                ready: draft.isReady,
                                label: tr('Post|verb'),
                                onPost: () => _post(draft),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Why there's nothing to write in, and what helps.
  Widget _closed(BuildContext context) {
    final theme = Theme.of(context);
    final handle = widget.item.author.handle;
    return Padding(
      padding: readable(context, const EdgeInsets.fromLTRB(20, 12, 16, 12), max: 588),
      child: Row(
        children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(whyNot(widget.item), style: theme.textTheme.bodySmall)),
          if (wantsFollowers(widget.item) && handle != null) ...[
            const SizedBox(width: 12),
            _FollowToComment(item: widget.item, handle: handle),
          ],
        ],
      ),
    );
  }
}

class _FollowToComment extends ConsumerStatefulWidget {
  const _FollowToComment({required this.item, required this.handle});

  final FeedItem item;
  final String handle;

  @override
  ConsumerState<_FollowToComment> createState() => _FollowToCommentState();
}

class _FollowToCommentState extends ConsumerState<_FollowToComment> {
  bool _busy = false;

  Future<void> _follow() async {
    setState(() => _busy = true);
    final item = feedItemProvider(widget.item.id);
    await runAction(context, () async {
      await ref.read(feedActionsProvider).follow(widget.handle, on: true);
      if (mounted) ref.invalidate(item);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(72, 40),
      padding: const EdgeInsets.symmetric(horizontal: 18),
    ),
    onPressed: _busy ? null : () => unawaited(_follow()),
    child: Text(tr('Follow')),
  );
}
