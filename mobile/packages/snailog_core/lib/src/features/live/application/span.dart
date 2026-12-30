/// From when to when, in milliseconds since 1970. No end: it's still going on.
typedef Span = ({int began, int? ended});

/// [spans] the oldest first, with those that follow each other at once as one: a recording is cut
/// every few minutes, and nobody paused it there.
List<Span> spansOf(Iterable<Span> spans) {
  final out = <Span>[];
  for (final span in [...spans]..sort((a, b) => a.began.compareTo(b.began))) {
    final last = out.lastOrNull;
    if (last == null) {
      out.add(span);
    } else if (last.ended case final ended? when span.began - ended > _noPause) {
      out.add(span);
    } else {
      final (before, now) = (last.ended, span.ended);
      out.last = (
        began: last.began,
        ended: before == null || now == null
            ? null
            : now > before
            ? now
            : before,
      );
    }
  }
  return out;
}

const _noPause = 3000;
