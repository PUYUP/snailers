import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';

import '../../../core/network/photo_upload.dart' show PreparedPhoto;
import '../../../i18n/tr.dart';
import '../../../routing/router.dart';
import '../../../ui/bubble.dart';
import '../../../ui/surely.dart';
import '../../collection/presentation/collection_widgets.dart' show runAction;
import '../../feed/presentation/feed_card.dart' show AuthorAvatar, timeAgo;
import '../../kept/kept_collection.dart' show keptProvider;
import '../application/conversation.dart';
import 'comment_menu.dart';
import 'comment_photos.dart';
import 'words.dart';

/// Where things are in a row of a conversation. A reply is one step in, under the words of
/// what it answers.
abstract final class TalkShape {
  static const side = 16.0;
  static const top = 12.0;
  static const _avatar = 36.0;
  static const _small = 28.0;
  static const _gap = 12.0;

  static double avatar(int depth) => depth == 0 ? _avatar : _small;

  /// Where the avatar begins, or the line to it ends.
  static double start(int depth) => depth == 0 ? side : side + _avatar + _gap;

  /// Where the words begin.
  static double words(int depth) => start(depth) + avatar(depth) + (depth == 0 ? _gap : 10);

  /// The line down from an avatar.
  static double line(int depth) => start(depth) + avatar(depth) / 2;
}

/// The lines around a row: from whom it answers to whoever answers it.
@immutable
class TalkLines {
  const TalkLines({
    this.above = false,
    this.below = false,
    this.branch = false,
    this.past = false,
    this.under = false,
  });

  /// It answers what's right above it.
  final bool above;

  /// There's an answer to it below.
  final bool below;

  /// One of the replies to what's above, one step in.
  final bool branch;

  /// More of those follow.
  final bool past;

  /// A branch of a reply: two steps in.
  final bool under;
}

/// Draws [lines] behind a row that is [depth] steps in. [at] is how high its middle is, where a
/// line from the side comes in.
class TalkLinesPainter extends CustomPainter {
  const TalkLinesPainter({
    required this.lines,
    required this.depth,
    required this.color,
    required this.at,
    this.avatar = true,
  });

  final TalkLines lines;
  final int depth;
  final Color color;
  final double at;

  /// Whether there's an avatar for the lines to stay away from.
  final bool avatar;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.8;
    final radius = TalkShape.avatar(depth) / 2;
    const air = 5.0;
    final own = TalkShape.line(depth);
    if (lines.above) canvas.drawLine(Offset(own, 0), Offset(own, at - radius - air), pen);
    if (lines.below) {
      canvas.drawLine(Offset(own, at + radius + air), Offset(own, size.height), pen);
    }
    if (depth > 0) {
      final from = TalkShape.line(0);
      if (lines.past) canvas.drawLine(Offset(from, 0), Offset(from, size.height), pen);
      if (lines.branch) _branch(canvas, pen, from, TalkShape.start(1) - (avatar ? air : 2));
    }
    if (lines.under) _branch(canvas, pen, TalkShape.line(1), TalkShape.words(1) - 6);
  }

  /// Down from the line at [from], and round the corner to [to].
  void _branch(Canvas canvas, Paint pen, double from, double to) {
    final round = math.min(12.0, math.min(at, to - from));
    canvas.drawPath(
      Path()
        ..moveTo(from, 0)
        ..lineTo(from, at - round)
        ..quadraticBezierTo(from, at, from + round, at)
        ..lineTo(to, at),
      pen,
    );
  }

  @override
  bool shouldRepaint(TalkLinesPainter old) =>
      old.lines != lines || old.color != color || old.depth != depth || old.at != at;
}

/// The colour of those lines.
Color talkLine(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return Color.alphaBlend(colors.onSurfaceVariant.withValues(alpha: 0.12), colors.outlineVariant);
}

/// What was said, by whom and when, with what can be done with it.
class CommentTile extends ConsumerWidget {
  const CommentTile({
    required this.item,
    required this.comment,
    required this.onReply,
    this.sending,
    this.sent = const [],
    this.depth = 0,
    this.lines = const TalkLines(),
    this.whole = false,
    this.opens = true,
    this.instead,
    super.key,
  });

  /// What it's about.
  final FeedItem item;
  final Comment comment;

  /// It isn't with the server yet.
  final Sending? sending;

  /// The photos in it, when it was sent from here.
  final List<PreparedPhoto> sent;
  final ValueChanged<Comment> onReply;
  final int depth;
  final TalkLines lines;

  /// The one a page is about: larger, over the whole width.
  final bool whole;

  /// Whether a tap leads to the page of its own.
  final bool opens;

  /// Under it, in place of what can be done with it elsewhere.
  final Widget? instead;

  void _open(BuildContext context) =>
      unawaited(context.push(Routes.comment(item.id, comment.id), extra: item));

  Future<void> _like(BuildContext context, WidgetRef ref, {required bool on}) {
    if (on) unawaited(HapticFeedback.lightImpact());
    return runAction(
      context,
      () => ref.read(conversationProvider(item.id).notifier).like(comment.id, on: on),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final there = sending == null && !comment.deleted;
    final said = comment.deleted
        ? _gone(context)
        : whole
        ? _whole(context, ref)
        : _row(context, ref);
    return CustomPaint(
      painter: TalkLinesPainter(
        lines: lines,
        depth: depth,
        color: talkLine(context),
        at: TalkShape.top + TalkShape.avatar(depth) / 2,
      ),
      child: Semantics(
        container: true,
        child: there
            ? Taps(
                onTap: opens && !whole ? () => _open(context) : null,
                // A second time doesn't take it back.
                onTwice: () => unawaited(_like(context, ref, on: true)),
                onLong: instead != null
                    ? null
                    : () => unawaited(CommentMenu.open(context, ref, item: item, comment: comment)),
                child: said,
              )
            : said,
      ),
    );
  }

  Widget _avatar(BuildContext context) {
    final author = comment.author;
    return GestureDetector(
      onTap: _openAuthor(context),
      child: AuthorAvatar(name: author.name, url: author.avatar, size: TalkShape.avatar(depth)),
    );
  }

  VoidCallback? _openAuthor(BuildContext context) => switch (comment.author.handle) {
    null => null,
    final handle => () => unawaited(context.push(Routes.author(handle))),
  };

  Widget _row(BuildContext context, WidgetRef ref) => Padding(
    padding: EdgeInsets.only(left: TalkShape.start(depth), top: TalkShape.top, bottom: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _avatar(context),
        SizedBox(width: TalkShape.words(depth) - TalkShape.start(depth) - TalkShape.avatar(depth)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_head(context, ref), ..._body(context, ref)],
          ),
        ),
      ],
    ),
  );

  Widget _whole(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(left: TalkShape.side, top: TalkShape.top, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _avatar(context),
            const SizedBox(width: 12),
            Expanded(child: _head(context, ref)),
          ],
        ),
        const SizedBox(height: 8),
        ..._body(context, ref),
      ],
    ),
  );

  /// Who and when, and the way to what else can be done.
  Widget _head(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!;
    final author = comment.author;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (comment.pinned)
          _Mark(icon: Icons.push_pin_outlined, text: tr('Pinned'))
        else if (comment.hidden && instead == null)
          _Mark(icon: Icons.visibility_off_outlined, text: tr('Hidden for everyone else')),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: _openAuthor(context),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: author.handle ?? author.name,
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text: [
                          '',
                          timeAgo(context, comment.createdAt),
                          if (comment.byMaker) '· ${tr('Maker')}',
                          if (comment.editedAt != null) '· ${tr('Edited')}',
                        ].join('  '),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
            ),
            if (sending == null && instead == null)
              _Dots(
                onPressed: () =>
                    unawaited(CommentMenu.open(context, ref, item: item, comment: comment)),
              )
            else
              const SizedBox(width: TalkShape.side, height: _Dots.height),
          ],
        ),
      ],
    );
  }

  double get _photoHeight => whole ? 260 : (depth == 0 ? 200 : 160);

  List<Widget> _body(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final style = whole ? theme.textTheme.bodyLarge : theme.textTheme.bodyMedium;
    final waiting = sending;
    return [
      if (comment.text.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(right: TalkShape.side),
          child: Said(comment.text, mentions: comment.mentions, style: style, whole: whole),
        ),
      if (comment.photos.isNotEmpty) ...[
        const SizedBox(height: 10),
        PhotoStrip(
          height: _photoHeight,
          meanwhile: sent,
          photos: [
            for (final photo in comment.photos)
              (
                image: photo.image,
                thumbnail: photo.thumbnail,
                aspectRatio: photo.aspectRatio.toDouble(),
              ),
          ],
        ),
      ],
      if (waiting != null) ...[
        if (waiting.photos.isNotEmpty) ...[
          const SizedBox(height: 10),
          WaitingPhotos(waiting.photos, height: _photoHeight),
        ],
        _OnItsWay(item: item, comment: comment, sending: waiting),
      ] else
        instead ?? _acts(context, ref),
    ];
  }

  Widget _acts(BuildContext context, WidgetRef ref) => Transform.translate(
    // Its icon under the words, not the room around it.
    offset: const Offset(-TalkAct.air, 0),
    child: Row(
      children: [
        TalkAct(
          key: const Key('comment-like'),
          tooltip: comment.liked ? tr('Unlike') : tr('Like'),
          icon: _Heart(liked: comment.liked),
          count: comment.likeCount,
          onPressed: () => unawaited(_like(context, ref, on: !comment.liked)),
        ),
        TalkAct(
          key: const Key('comment-reply'),
          tooltip: tr('Reply'),
          icon: const Bubble(size: 19),
          count: comment.replyCount,
          onPressed: item.canComment ? () => onReply(comment) : null,
        ),
      ],
    ),
  );

  /// Taken back; what was said under it is still there.
  Widget _gone(BuildContext context) {
    final theme = Theme.of(context);
    final size = TalkShape.avatar(depth);
    return Padding(
      padding: EdgeInsets.fromLTRB(TalkShape.start(depth), TalkShape.top, TalkShape.side, 12),
      child: Row(
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              shape: BoxShape.circle,
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Icon(
              Icons.delete_outline_rounded,
              size: size * 0.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          SizedBox(width: TalkShape.words(depth) - TalkShape.start(depth) - size),
          Expanded(child: Text(tr('This comment was deleted.'), style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

/// What was said, whole; but many short lines below each other don't push the others away.
class Said extends StatefulWidget {
  const Said(
    this.text, {
    required this.style,
    required this.whole,
    this.mentions = const [],
    super.key,
  });

  final String text;
  final List<String> mentions;
  final TextStyle? style;
  final bool whole;

  @override
  State<Said> createState() => _SaidState();
}

class _SaidState extends State<Said> {
  static const _most = 10;
  late bool _all = widget.whole;

  @override
  Widget build(BuildContext context) {
    final long = !_all && '\n'.allMatches(widget.text).length > _most;
    final words = Words(
      widget.text,
      mentions: widget.mentions,
      style: widget.style,
      maxLines: long ? _most : null,
    );
    if (!long) return words;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        words,
        InkWell(
          onTap: () => setState(() => _all = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(tr('See more'), style: Theme.of(context).textTheme.bodySmall),
          ),
        ),
      ],
    );
  }
}

/// A small word above who said it.
class _Mark extends StatelessWidget {
  const _Mark({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall;
    return Row(
      children: [
        Icon(icon, size: 14, color: style?.color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
      ],
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.onPressed});

  final VoidCallback onPressed;
  static const height = 28.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: height,
    child: IconButton(
      tooltip: tr('More options'),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(48, height),
      ),
      onPressed: onPressed,
      icon: const Icon(Icons.more_horiz_rounded, size: 20),
    ),
  );
}

/// An icon with how many, under something that was said.
class TalkAct extends StatelessWidget {
  const TalkAct({
    required this.tooltip,
    required this.icon,
    required this.count,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final Widget icon;
  final int count;

  /// Null: not possible here; how many there are is still told.
  final VoidCallback? onPressed;

  /// Around the icon, for the finger.
  static const air = 10.0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (onPressed == null && count == 0) return const SizedBox(height: 40);
    return Semantics(
      button: true,
      label: count == 0 ? tooltip : '$tooltip, $count',
      excludeSemantics: true,
      onTap: onPressed,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: air),
            child: IconTheme.merge(
              data: IconThemeData(color: colors.onSurfaceVariant),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  if (count > 0) ...[
                    const SizedBox(width: 5),
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// It jumps when it's liked.
class _Heart extends StatelessWidget {
  const _Heart({required this.liked});

  final bool liked;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: liked ? 1 : 0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 320),
    builder: (_, value, child) =>
        Transform.scale(scale: liked ? 1 + math.sin(value * math.pi) * 0.35 : 1, child: child),
    child: Icon(
      liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      size: 20,
      color: liked ? Theme.of(context).colorScheme.primary : null,
    ),
  );
}

/// Under one of mine that isn't with the server: that it's going there, or why it isn't.
class _OnItsWay extends ConsumerWidget {
  const _OnItsWay({required this.item, required this.comment, required this.sending});

  final FeedItem item;
  final Comment comment;
  final Sending sending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final talk = ref.read(conversationProvider(item.id).notifier);
    final compact = TextButton.styleFrom(
      minimumSize: const Size(48, 40),
      padding: const EdgeInsets.only(right: 16),
    );
    final goes = !sending.kept || ref.watch(keptProvider.select((now) => now.sending));
    if (sending.error == null && !goes) {
      return Padding(
        padding: const EdgeInsets.only(top: 6, right: TalkShape.side),
        child: Row(
          children: [
            Icon(Icons.cloud_upload_outlined, size: 16, color: theme.textTheme.bodySmall?.color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('Posted once you’re online again'), style: theme.textTheme.bodySmall),
            ),
            TextButton(
              style: compact.copyWith(
                foregroundColor: WidgetStatePropertyAll(theme.colorScheme.onSurfaceVariant),
              ),
              onPressed: () => unawaited(() async {
                if (!await _sureUnsent(context) || !context.mounted) return;
                await runAction(context, () => talk.takeBack(comment.id));
              }()),
              child: Text(tr('Delete')),
            ),
          ],
        ),
      );
    }
    if (sending.error == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 12),
        child: Row(
          children: [
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            ),
            const SizedBox(width: 8),
            Text(tr('Posting…'), style: theme.textTheme.bodySmall),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, right: TalkShape.side),
          child: Text(
            '${tr('Not posted.')} ${sending.why}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        ),
        Wrap(
          children: [
            TextButton(
              style: compact,
              onPressed: () => unawaited(talk.tryAgain(comment.id)),
              child: Text(tr('Try again')),
            ),
            TextButton(
              style: compact.copyWith(
                foregroundColor: WidgetStatePropertyAll(theme.colorScheme.onSurfaceVariant),
              ),
              onPressed: () => unawaited(() async {
                if (await _sureUnsent(context)) talk.letGo(comment.id);
              }()),
              child: Text(tr('Delete')),
            ),
          ],
        ),
      ],
    );
  }
}

/// What was written is only here still.
Future<bool> _sureUnsent(BuildContext context) => surely(
  context,
  grave: true,
  title: tr('Delete this comment?'),
  action: tr('Delete'),
  points: [
    (Icons.cloud_off_rounded, tr('It isn’t posted yet, so what you wrote is only here.')),
    forGood,
  ],
);

/// One tap opens it, two give it a heart, and holding it shows what else there is. The first
/// tap waits a moment to see whether there's another.
class Taps extends StatefulWidget {
  const Taps({required this.onTwice, required this.child, this.onTap, this.onLong, super.key});

  final VoidCallback? onTap;
  final VoidCallback onTwice;
  final VoidCallback? onLong;
  final Widget child;

  @override
  State<Taps> createState() => _TapsState();
}

class _TapsState extends State<Taps> {
  static const _wait = Duration(milliseconds: 230);
  Timer? _once;
  Offset _at = Offset.zero;

  /// Where the last heart is on its way up, and which one that is.
  Offset? _heart;
  int _hearts = 0;

  @override
  void dispose() {
    _once?.cancel();
    super.dispose();
  }

  void _tap() {
    if (_once?.isActive ?? false) {
      _once!.cancel();
      setState(() {
        _heart = _at;
        _hearts++;
      });
      widget.onTwice();
      return;
    }
    // Who can't see it doesn't tap twice.
    if (MediaQuery.accessibleNavigationOf(context)) return widget.onTap?.call();
    _once = Timer(_wait, () {
      if (mounted) widget.onTap?.call();
    });
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      InkWell(
        onTapUp: (details) => _at = details.localPosition,
        onTap: _tap,
        onLongPress: widget.onLong == null
            ? null
            : () {
                unawaited(HapticFeedback.mediumImpact());
                widget.onLong!();
              },
        child: widget.child,
      ),
      if (_heart case final at?)
        Positioned(
          left: at.dx - _Burst.size / 2,
          top: at.dy - _Burst.size,
          child: IgnorePointer(
            child: _Burst(key: ValueKey(_hearts), onDone: () => setState(() => _heart = null)),
          ),
        ),
    ],
  );
}

/// The heart where it was tapped: there with a jump, and up and away.
class _Burst extends StatelessWidget {
  const _Burst({required this.onDone, super.key});

  final VoidCallback onDone;
  static const size = 64.0;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 760),
    onEnd: onDone,
    builder: (_, value, child) => Opacity(
      opacity: value < 0.6 ? 1 : (1 - value) / 0.4,
      child: Transform.translate(
        offset: Offset(0, value < 0.6 ? 0 : -46 * (value - 0.6) / 0.4),
        child: Transform.scale(
          scale: value < 0.35 ? Curves.easeOutBack.transform(value / 0.35) : 1,
          child: child,
        ),
      ),
    ),
    child: Icon(
      Icons.favorite_rounded,
      size: size,
      color: Theme.of(context).colorScheme.primary,
      shadows: const [Shadow(color: Color(0x33000000), blurRadius: 10)],
    ),
  );
}
