import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/photo_upload.dart';
import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/skeleton.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../collection/presentation/item_photos.dart' show photosPickerProvider;
import '../../feed/application/feed_providers.dart' show myProfileProvider, tagsFoundProvider;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar;
import '../application/conversation.dart';
import '../application/draft.dart';
import 'words.dart';

/// What the field says before anything is in it.
String replyHint(FeedItem item, Comment? to) => switch (to?.author ?? item.author) {
  _ when (to?.mine ?? item.mine) => tr('Add a comment…'),
  final author => tr('Reply to {name}…', {'name': author.handle ?? author.name}),
};

/// Sends what's in [draft] and empties it. Where the new one isn't [shown], it's said how that
/// went, with the way to it.
Future<void> sendDraft(
  BuildContext context,
  WidgetRef ref, {
  required FeedItem item,
  required Draft draft,
  Comment? to,
  bool shown = true,
}) async {
  if (!draft.isReady) return;
  final me = ref.read(myProfileProvider).value;
  final talk = ref.read(conversationProvider(item.id).notifier);
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.maybeOf(context);
  final (text, photos) = (draft.words.text, [for (final photo in draft.photos) photo.ready!]);
  draft.clear();
  unawaited(HapticFeedback.lightImpact());
  final arrived = await talk.say(
    text: text,
    photos: photos,
    parent: to?.id,
    me: Author(handle: me?.handle, name: me?.name ?? '', avatar: me?.avatar),
    byMaker: item.mine,
  );
  if (shown || to == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text(switch (arrived) {
          true => tr('Posted'),
          false => tr('Not posted.'),
          null => tr('Posted once you’re online again'),
        }),
        action: SnackBarAction(
          label: tr('View'),
          onPressed: () => router?.push(Routes.comment(item.id, to.id), extra: item),
        ),
      ),
    );
}

/// Photos from the camera or the library, as many as still fit.
Future<void> addPhotos(BuildContext context, WidgetRef ref, Draft draft) async {
  if (draft.room == 0) return;
  final uploader = ref.read(photoUploaderProvider);
  final List<XFile> files = await ref.read(photosPickerProvider)(context, draft.room);
  if (files.isEmpty || !context.mounted) return;
  await runAction(context, () => draft.add(files, uploader));
}

/// The photos that go with it, each with a way to leave it out.
class DraftPhotos extends StatelessWidget {
  const DraftPhotos(this.draft, {this.height = 92, super.key});

  final Draft draft;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: draft.photos.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final photo = draft.photos[index];
        final ready = photo.ready;
        final width = height * (ready?.aspectRatio ?? 0.8).clamp(0.6, 1.8);
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              if (ready == null)
                Skeleton(
                  label: tr('Photo'),
                  child: SkeletonBox(width: width, height: height, radius: 12),
                )
              else
                Image.memory(
                  ready.thumbnail,
                  width: width,
                  height: height,
                  cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).ceil(),
                  fit: BoxFit.cover,
                  semanticLabel: tr('Photo'),
                  errorBuilder: (_, _, _) => SkeletonBox(width: width, height: height),
                ),
              if (ready != null)
                Positioned(
                  right: 0,
                  top: 0,
                  child: IconButton(
                    tooltip: tr('Remove photo'),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 40, height: 40),
                    onPressed: () => draft.remove(photo),
                    icon: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded, size: 15, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// What goes into it besides words.
class DraftTools extends ConsumerWidget {
  const DraftTools({required this.draft, required this.focus, super.key});

  final Draft draft;

  /// Of the field: it's written on after one of these.
  final FocusNode focus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget tool(IconData icon, String tip, VoidCallback? onPressed) => IconButton(
      tooltip: tip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 42, height: 42),
      style: IconButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 21),
    );
    void begin(String sign) {
      draft.words.begin(sign);
      focus.requestFocus();
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        tool(
          Icons.image_outlined,
          tr('Add photos'),
          draft.room == 0 ? null : () => unawaited(addPhotos(context, ref, draft)),
        ),
        tool(Icons.alternate_email_rounded, tr('Mention someone'), () => begin('@')),
        tool(Icons.tag_rounded, tr('Hashtag'), () => begin('#')),
      ],
    );
  }
}

/// How much still fits, once that matters; and sending it.
class PostButton extends StatelessWidget {
  const PostButton({
    required this.draft,
    required this.ready,
    required this.label,
    required this.onPost,
    super.key,
  });

  final Draft draft;
  final bool ready;
  final String label;
  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = draft.left;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (left <= 50)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              '$left',
              style: theme.textTheme.bodySmall?.copyWith(
                color: left < 0 ? theme.colorScheme.error : null,
                fontWeight: left < 0 ? FontWeight.w700 : null,
              ),
            ),
          ),
        FilledButton(
          key: const Key('post-comment'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 40),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          onPressed: ready ? onPost : null,
          child: Text(label),
        ),
      ],
    );
  }
}

/// Whom or which hashtag the word that's being typed could be.
class Suggestions extends ConsumerStatefulWidget {
  const Suggestions({required this.item, required this.words, required this.room, super.key});

  final String item;
  final WordsController words;

  /// How high the place is that it shares with the words.
  final double room;

  @override
  ConsumerState<Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends ConsumerState<Suggestions> {
  Timer? _soon;
  String? _asked;
  List<(String, Widget)> _last = const [];

  @override
  void initState() {
    super.initState();
    widget.words.addListener(_typed);
    _asked = widget.words.sought;
  }

  @override
  void didUpdateWidget(Suggestions old) {
    super.didUpdateWidget(old);
    if (identical(old.words, widget.words)) return;
    old.words.removeListener(_typed);
    widget.words.addListener(_typed);
  }

  @override
  void dispose() {
    _soon?.cancel();
    widget.words.removeListener(_typed);
    super.dispose();
  }

  void _typed() {
    final sought = widget.words.sought;
    if (sought == _asked) return;
    _soon?.cancel();
    if (sought == null) return setState(() => _asked = null);
    // Not for every letter.
    _soon = Timer(Duration(milliseconds: _asked == null ? 0 : 180), () {
      if (mounted) setState(() => _asked = widget.words.sought);
    });
  }

  @override
  Widget build(BuildContext context) {
    final asked = _asked;
    if (asked == null) {
      _last = const [];
      return const SizedBox.shrink();
    }
    final rows = _found(asked.substring(1).toLowerCase(), people: asked.startsWith('@'));
    // What was there stays until there's something else.
    if (rows != null) _last = rows;
    if (_last.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: math.min(224, widget.room * 0.45)),
      child: ListView(
        key: const Key('suggestions'),
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        children: [
          for (final (whole, row) in _last)
            InkWell(onTap: () => widget.words.complete(whole), child: row),
        ],
      ),
    );
  }

  List<(String, Widget)>? _found(String begins, {required bool people}) {
    final theme = Theme.of(context);
    const space = EdgeInsets.symmetric(horizontal: 16, vertical: 7);
    final strong = theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700);
    if (!people) {
      final tags = ref.watch(tagsFoundProvider(begins)).value;
      if (tags == null) return null;
      return [
        for (final tag in tags)
          (
            '#${tag.name}',
            Padding(
              padding: space,
              child: Row(
                children: [
                  Flexible(child: Text('#${tag.name}', style: strong, maxLines: 1)),
                  const SizedBox(width: 10),
                  Text(
                    tag.posts == 1 ? tr('1 post') : tr('{count} posts', {'count': tag.posts}),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
      ];
    }
    final found = ref.watch(peopleProvider((item: widget.item, begins: begins))).value;
    if (found == null) return null;
    return [
      for (final person in found)
        if (person.handle case final handle?)
          (
            '@$handle',
            Padding(
              padding: space,
              child: Row(
                children: [
                  AuthorAvatar(name: person.name, url: person.avatar, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(handle, maxLines: 1, overflow: TextOverflow.ellipsis, style: strong),
                        Text(
                          person.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
    ];
  }
}

/// A field without a frame, for the words of [draft].
class WordsField extends StatelessWidget {
  const WordsField({
    required this.draft,
    required this.focus,
    required this.hint,
    this.maxLines,
    this.autofocus = false,
    this.style,
    super.key,
  });

  final Draft draft;
  final FocusNode focus;
  final String hint;
  final int? maxLines;
  final bool autofocus;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = this.style ?? theme.textTheme.bodyMedium;
    return TextField(
      key: const Key('comment-words'),
      controller: draft.words,
      focusNode: focus,
      autofocus: autofocus,
      minLines: 1,
      maxLines: maxLines,
      keyboardType: TextInputType.multiline,
      textCapitalization: TextCapitalization.sentences,
      style: style,
      decoration: InputDecoration(
        hintText: hint,
        hintMaxLines: 1,
        hintStyle: style?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        filled: false,
        isCollapsed: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
    );
  }
}
