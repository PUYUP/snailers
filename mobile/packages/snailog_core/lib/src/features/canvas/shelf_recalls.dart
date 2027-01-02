part of 'shelf.dart';

/// Pages that come back, and what was written in answer to them.
extension Recalls on Shelf {
  /// Those of [page], the next one to come first and those that are over last.
  List<Recall> recallsOn(String page) {
    if (recalls.isEmpty) return const [];
    return inTurn(recalls.values.where((one) => one.page == page), DateTime.now());
  }

  static List<Recall> inTurn(Iterable<Recall> all, DateTime now) {
    final next = {for (final one in all) one: one.waiting(now) ?? one.nextAfter(now)};
    return [...next.keys]..sort((a, b) {
      final by = switch ((next[a], next[b])) {
        (final a?, final b?) => a.compareTo(b),
        (null, null) => b.day.compareTo(a.day),
        (null, _) => 1,
        _ => -1,
      };
      return by != 0 ? by : a.id.compareTo(b.id);
    });
  }

  /// A new one, or [one] as it is now.
  Future<Undo> recall(Recall one) async {
    final before = recalls[one.id];
    void back() {
      before == null ? recalls.remove(one.id) : recalls[one.id] = before;
      if (before == null) _forgetPaper(one.page);
    }

    recalls[one.id] = one;
    await _saveOr(back);
    return () {
      back();
      return save();
    };
  }

  /// It doesn't come back.
  Future<Undo> forgetRecall(String id) async {
    final before = recalls.remove(id);
    final label = before == null ? null : _forgetPaper(before.page);
    void back() {
      if (before == null) return;
      recalls[id] = before;
      if (label != null) labels[before.page] = label;
    }

    await _saveOr(back);
    return () {
      back();
      return save();
    };
  }

  /// [one] is as [other] from here on, or there's none any more.
  Future<Undo> changeRecall(Recall one, Recall? other) =>
      other == null ? forgetRecall(one.id) : recall(other);

  // ------------------------------------------------------------------- journals on paper ----

  /// The journal on paper that's [item] is called [name] and is of [day]: what's said about it
  /// where the journals made here are, also without internet.
  void callPaper(String item, {required String name, required DateTime day}) {
    final page = OnPaper.page(item);
    labels[page] = (labels[page] ?? const PageLabel()).but(
      name: _short(name),
      day: () => DateTime(day.year, day.month, day.day),
    );
  }

  /// As much of it as the server keeps of a name.
  static String _short(String name) => String.fromCharCodes(name.trim().runes.take(100));

  /// It got another [name].
  Future<void> renamePaper(String item, String name) async {
    final page = OnPaper.page(item);
    final label = labels[page];
    if (label == null || label.name == _short(name)) return;
    labels[page] = label.but(name: _short(name));
    await save();
  }

  /// [page] is one on paper that doesn't come back any more and isn't tied to another: what it
  /// was called here isn't needed then.
  PageLabel? _forgetPaper(String page) {
    final label = labels[page];
    if (label == null || OnPaper.item(page) == null || label.answers != null) return null;
    if (recalls.values.any((one) => one.page == page)) return null;
    if (labels.values.any((one) => one.answers == page)) return null;
    return labels.remove(page);
  }

  /// The journal on paper that's [made] is the answer to the one that's [before]: what brought
  /// that back is done with. Nothing changes when it's said twice.
  Future<void> answerOnPaper(
    String before,
    String made, {
    required String name,
    required DateTime day,
  }) async {
    final (then, page, now) = (OnPaper.page(before), OnPaper.page(made), DateTime.now());
    final (label, old) = (labels[page], recallsOn(then));
    callPaper(made, name: name, day: day);
    labels[page] = labels[page]!.answering(then);
    for (final one in old) {
      if (one.waiting(now) case final came?) recalls[one.id] = one.but(seen: () => came);
    }
    await _saveOr(() {
      label == null ? labels.remove(page) : labels[page] = label;
      for (final one in old) {
        recalls[one.id] = one;
      }
    });
  }

  // --------------------------------------------------------------------------- answers ----

  /// Whether [page] is in a journal, or one on paper: those are never thrown away.
  bool isThere(String page) => OnPaper.item(page) != null || bookOf(page) != null;

  /// The day something of [one] is from: of its page, else when it was set.
  DateTime? fromDay(Recall one) => dayOf(one.page) ?? one.since;

  /// The page that [page] was written in answer to, if it's still in a journal.
  String? answeredBy(String page) => switch (labels[page]?.answers) {
    final before? when isThere(before) => before,
    _ => null,
  };

  /// [page] is going for good: what answers it answers the one before from now on, so that the
  /// years stay together.
  void _unlink(String page) {
    final before = labels[page]?.answers;
    for (final MapEntry(:key, :value) in labels.entries.toList()) {
      if (value.answers != page) continue;
      final now = value.answering(before);
      now.isNothing ? labels.remove(key) : labels[key] = now;
    }
  }

  /// [page] and all that belongs to it: what it answers, what answers it, and so on; the oldest
  /// first. Just [page] when nothing does.
  List<String> chainOf(String page) {
    final after = <String, List<String>>{};
    for (final MapEntry(:key, :value) in labels.entries) {
      if (value.answers case final before?) (after[before] ??= []).add(key);
    }
    if (after.isEmpty) return [page];
    var first = page;
    final seen = {page};
    // One in between can be in the bin: the others still belong together.
    for (var before = labels[first]?.answers; before != null && seen.add(before);) {
      first = before;
      before = labels[first]?.answers;
    }
    final all = <String>{first};
    final waiting = [first];
    while (waiting.isNotEmpty) {
      for (final next in after[waiting.removeLast()] ?? const <String>[]) {
        if (all.add(next)) waiting.add(next);
      }
    }
    final here = {for (final book in books) ...book.pages};
    bool isHere(String page) => here.contains(page) || OnPaper.item(page) != null;
    DateTime dayOn(String page) => dayOf(page) ?? DateTime(1970);
    // On the same day: first what was answered, then the answer.
    final place = {for (final (index, one) in all.indexed) one: index};
    return [
      for (final one in all)
        if (isHere(one)) one,
    ]..sort((a, b) {
      final by = dayOn(a).compareTo(dayOn(b));
      return by != 0 ? by : place[a]!.compareTo(place[b]!);
    });
  }

  /// A page to answer [page] on, at the end of its journal: like it, with its washi and boxes
  /// where they are and nothing in them, or [alike] not. Of a roll that hasn't enough left the
  /// washi stays away: `short` then.
  Future<({String page, bool short})> answer(
    String page, {
    required bool alike,
    required bool pro,
  }) async {
    final book = bookOf(page)!;
    final leaf = await _here(page);
    var short = false;
    final things = <Thing>[];
    if (alike) {
      final left = <String, double>{};
      for (final thing in emptied(leaf.things)) {
        if (thing is Tape) {
          final has = left[thing.roll] ??= this.left(thing.roll, open: tapeOn(this.page), pro: pro);
          if (has < thing.length) {
            short = true;
            continue;
          }
          left[thing.roll] = has - thing.length;
        }
        things.add(thing);
      }
    }
    final blank = await blankOf(book);
    final [fresh] = await _bind(book, book.pages.length - (blank == null ? 0 : 1), [
      Leaf(paper: leaf.paper.without(const {}), things: things),
    ]);
    labels[fresh] = PageLabel(answers: page);
    await save();
    return (page: fresh, short: short);
  }

  /// What's left of [things] to begin with again: washi and shapes as they lie, and an empty box
  /// for each photo.
  static List<Thing> emptied(Iterable<Thing> things) {
    final groups = <String, String>{};
    return [
      for (final thing in things)
        if (switch (thing) {
              Tape() || Frame() => thing,
              // What was cut out of one lies on top of it.
              Photo(piece: null, :final pose, :final size, :final group) => Frame(
                id: '',
                pose: pose,
                size: size,
                line: const Color(0xFFB49C86),
                group: group,
              ),
              _ => null,
            }
            case final kept?)
          kept.marked(
            id: freshId(),
            group: () => kept.group == null ? null : groups[kept.group!] ??= freshId(),
          ),
    ];
  }
}
