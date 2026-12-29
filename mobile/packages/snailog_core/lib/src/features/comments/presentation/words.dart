import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../routing/router.dart';
import '../../shared_links/shared_links.dart' show sharedRoute;

/// What a piece of a text is: words, or the way to somebody, to a hashtag or to a page.
enum PieceKind { words, person, tag, link }

typedef Piece = ({PieceKind kind, String text});

final _special = RegExp(
  [
    r'(?<person>(?<![\w@./-])@[a-z0-9][a-z0-9_.]{1,28}[a-z0-9])', // as the server reads them
    r'(?<tag>(?<![\p{L}\p{N}_&/#])#(?=[\p{N}_]*[\p{L}])[\p{L}\p{M}\p{N}_]{1,40})',
    r'(?<link>(?<![\p{L}\p{N}])(?:https?://|www\.)[^\s<>"“”]+)',
  ].join('|'),
  caseSensitive: false,
  unicode: true,
);

/// Belongs to the sentence, not to the address before it.
final _after = RegExp(r'''[.,;:!?'’)\]}]+$''');

/// [text] in pieces. With [people] only their handles lead somewhere.
List<Piece> piecesOf(String text, {Set<String>? people}) {
  final pieces = <Piece>[];
  var from = 0;
  void words(int to) {
    if (to > from) pieces.add((kind: PieceKind.words, text: text.substring(from, to)));
  }

  for (final found in _special.allMatches(text)) {
    var said = found[0]!;
    final kind = found.namedGroup('person') != null
        ? PieceKind.person
        : found.namedGroup('tag') != null
        ? PieceKind.tag
        : PieceKind.link;
    if (kind == PieceKind.person && !(people?.contains(said.substring(1).toLowerCase()) ?? true)) {
      continue;
    }
    if (kind == PieceKind.link) {
      said = said.replaceFirst(_after, '');
      if (Uri.tryParse(said)?.toString().isEmpty ?? true) continue;
    }
    words(found.start);
    pieces.add((kind: kind, text: said));
    from = found.start + said.length;
  }
  words(text.length);
  return pieces;
}

/// A text in which people, hashtags and links can be tapped. A tap elsewhere is for whatever
/// it's on.
class Words extends StatefulWidget {
  const Words(this.text, {this.mentions = const [], this.style, this.maxLines, super.key});

  final String text;

  /// Whose handles lead somewhere.
  final List<String> mentions;
  final TextStyle? style;
  final int? maxLines;

  @override
  State<Words> createState() => _WordsState();
}

class _WordsState extends State<Words> {
  late List<(Piece, TapGestureRecognizer?)> _pieces = _read();

  List<(Piece, TapGestureRecognizer?)> _read() => [
    for (final piece in piecesOf(widget.text, people: {...widget.mentions}))
      (
        piece,
        piece.kind == PieceKind.words ? null : (TapGestureRecognizer()..onTap = () => _open(piece)),
      ),
  ];

  void _open(Piece piece) {
    switch (piece.kind) {
      case PieceKind.person:
        unawaited(context.push(Routes.author(piece.text.substring(1).toLowerCase())));
      case PieceKind.tag:
        unawaited(context.push(Routes.tag(piece.text.substring(1).toLowerCase())));
      case PieceKind.link:
        final link = Uri.tryParse(
          piece.text.toLowerCase().startsWith('www.') ? 'https://${piece.text}' : piece.text,
        );
        if (link == null) return;
        // One of ours stays in the app.
        final here = link.host == 'snailog.com' ? sharedRoute(link) : null;
        here != null
            ? unawaited(context.push(here))
            : launchUrl(link, mode: LaunchMode.externalApplication).ignore();
      case PieceKind.words:
        break;
    }
  }

  @override
  void didUpdateWidget(Words old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text && old.mentions.join(' ') == widget.mentions.join(' ')) return;
    _letGo();
    _pieces = _read();
  }

  void _letGo() {
    for (final (_, taps) in _pieces) {
      taps?.dispose();
    }
  }

  @override
  void dispose() {
    _letGo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = TextStyle(color: Theme.of(context).colorScheme.primary);
    return Text.rich(
      TextSpan(
        children: [
          for (final (piece, taps) in _pieces)
            TextSpan(text: piece.text, style: taps == null ? null : link, recognizer: taps),
        ],
      ),
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

/// Colours people, hashtags and links while they're being typed.
class WordsController extends TextEditingController {
  WordsController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    final link = TextStyle(color: Theme.of(context).colorScheme.primary);
    const typing = TextStyle(decoration: TextDecoration.underline);
    final now = withComposing && value.isComposingRangeValid ? value.composing : TextRange.empty;
    final spans = <TextSpan>[];
    var at = 0;
    for (final piece in piecesOf(text)) {
      final own = piece.kind == PieceKind.words ? null : link;
      final end = at + piece.text.length;
      // What the keyboard is still making up its mind about is underlined.
      final (from, to) = (now.start.clamp(at, end), now.end.clamp(at, end));
      for (final (start, stop, underlined) in [
        (at, from, false),
        (from, to, true),
        (to, end, false),
      ]) {
        if (stop <= start) continue;
        spans.add(
          TextSpan(text: text.substring(start, stop), style: underlined ? typing.merge(own) : own),
        );
      }
      at = end;
    }
    return TextSpan(style: style, children: spans);
  }

  /// What's being typed in front of the cursor, when that's somebody's handle or a hashtag:
  /// with its sign.
  String? get sought {
    if (!selection.isValid || !selection.isCollapsed) return null;
    final before = text.substring(0, selection.end);
    return _sought.firstMatch(before)?[0];
  }

  static final _sought = RegExp(
    r'(?<![\w@./-])@[a-z0-9_.]{0,30}$|(?<![\p{L}\p{N}_&/#])#[\p{L}\p{M}\p{N}_]{1,40}$',
    caseSensitive: false,
    unicode: true,
  );

  /// [whole] in place of what's [sought], ready to type on.
  void complete(String whole) {
    final begun = sought;
    if (begun == null) return;
    final (from, to) = (selection.end - begun.length, selection.end);
    final after = text.substring(to);
    final said = after.startsWith(' ') ? whole : '$whole ';
    value = TextEditingValue(
      text: text.replaceRange(from, to, said),
      selection: TextSelection.collapsed(
        offset: from + said.length + (after.startsWith(' ') ? 1 : 0),
      ),
    );
  }

  /// [sign] at the cursor, with room before it.
  void begin(String sign) {
    final at = selection.isValid ? selection.start : text.length;
    final till = selection.isValid ? selection.end : text.length;
    final room = at == 0 || RegExp(r'\s').hasMatch(text[at - 1]) ? '' : ' ';
    value = TextEditingValue(
      text: text.replaceRange(at, till, '$room$sign'),
      selection: TextSelection.collapsed(offset: at + room.length + sign.length),
    );
  }
}
