part of 'shelf.dart';

/// Takes back what was just done.
typedef Undo = Future<void> Function();

/// A page that's needed now is still on the server, and can't be had.
class NotHereYet implements Exception {
  const NotHereYet();
}

/// Pages and books that go to the bin and come back, or go somewhere else. Nothing that lies
/// on a page is lost by any of it: only [burn] is for good.
extension Moving on Shelf {
  /// How long something stays in the bin. The server empties it: a phone with another date
  /// could throw away too much (`empty_bins` in services.py).
  static const keeps = Duration(days: 30);

  static Map<String, Object?> thrownData(Book book) => {
    if (book.thrown case final thrown?) ...{
      'thrown': thrown.at.millisecondsSinceEpoch,
      if (thrown.from case final from?) ...{'from': from, 'place': thrown.place},
    },
  };

  /// What's to be seen in the bin, the last one thrown away first. A page that's in a journal
  /// all the same (it was put back on another phone, say) isn't.
  List<Book> get inBin {
    final here = {for (final book in books) ...book.pages};
    return [
      for (final book in bin)
        if (!book.isOnePage || !book.pages.every(here.contains)) book,
    ]..sort((a, b) => b.thrown!.at.compareTo(a.thrown!.at));
  }

  bool isInBin(String page) => bin.any((book) => book.pages.contains(page));

  /// Days until [book] is gone for good; 0 on the last one.
  int daysLeft(Book book) {
    final until = book.thrown!.at.add(keeps);
    return math.max(0, until.difference(DateTime.now()).inHours ~/ 24);
  }

  Book? bookById(String? id) => books.where((one) => one.id == id).firstOrNull;
  Book? bookOf(String page) => books.where((one) => one.pages.contains(page)).firstOrNull;

  /// The empty page [book] ends with, if it does: that's where a new one is begun, so it stays
  /// the last. One that's on its way from another phone only looks empty.
  Future<String?> blankOf(Book book) async {
    final last = book.pages.lastOrNull;
    if (last == null || coming.contains(last) || !(await read(last)).isEmpty) return null;
    return last;
  }

  /// [pages] out of their books and into the bin, each by itself.
  Future<Undo> throwPages(Iterable<String> which) async {
    final (now, pages) = (DateTime.now(), which.toSet());
    final (seen, pictures) = _unseen(pages);
    final thrown = <Book>[];
    for (final book in [...books]) {
      final gone = [
        for (final (place, page) in book.pages.indexed)
          if (pages.contains(page)) (place, page),
      ];
      if (gone.isEmpty) continue;
      // The one that was open is gone: what comes after it is open then.
      final open = book.pages.indexOf(page);
      final staying = book.pages.take(math.max(0, open)).where((one) => !pages.contains(one));
      final next = staying.length;
      for (final (place, page) in gone) {
        thrown.add(
          Book(
            id: '${Book.pageMark}$page',
            name: book.name,
            size: book.size,
            cover: Cover(color: book.cover.color),
            pages: [page],
            thrown: Thrown(now, from: book.id, place: place),
          ),
        );
        book.pages.remove(page);
      }
      if (this.book == book.id && pages.contains(page) && book.pages.isNotEmpty) {
        page = book.pages[math.min(next, book.pages.length - 1)];
      }
    }
    bin
      ..removeWhere((one) => thrown.any((other) => other.id == one.id))
      ..addAll(thrown);
    _settle();
    await save();
    await _dropAll(pictures);
    return () async {
      final back = thrown.where(bin.contains).toList();
      for (final one in back) {
        final book = bookById(one.thrown!.from);
        if (book == null) continue;
        bin.remove(one);
        book.pages.insert(math.min(one.thrown!.place, book.pages.length), one.pages.single);
      }
      seen();
      _settle();
      await save();
    };
  }

  /// All of a journal into the bin.
  Future<Undo> throwBook(Book book) async {
    final (seen, pictures) = _unseen({...book.pages});
    book.thrown = Thrown(DateTime.now());
    books.remove(book);
    bin.add(book);
    _gatheredAnew(book.id);
    _settle();
    await save();
    _renewSoon();
    await _dropAll(pictures);
    return () async {
      if (!bin.remove(book)) return;
      book.thrown = null;
      books
        ..add(book)
        ..sort((a, b) => a.id.compareTo(b.id));
      _gatheredAnew(book.id);
      seen();
      dropUntouched();
      _settle();
      await save();
      _renewSoon();
    };
  }

  /// Out of the feed with [pages], also where one goes with others. What was said about them
  /// stays. Gives the way to show them again as they were, and the pictures nobody needs now.
  (VoidCallback, List<String>) _unseen(Set<String> pages) {
    final before = <String, (Post, Post)>{};
    final pictures = <String>[];
    for (final MapEntry(key: page, value: post) in posts.entries.toList()) {
      var now = post;
      if (pages.contains(page)) {
        if (post.isForOthers) now = post.but(sight: VisibilityEnum.private);
      } else {
        for (final gone in pages) {
          now = now.without(gone);
        }
      }
      if (identical(now, post)) continue;
      posts[page] = now;
      before[page] = (post, now);
      final stay = {...now.pictures};
      pictures.addAll(post.pictures.where((name) => !stay.contains(name)));
    }
    void seen() {
      for (final MapEntry(key: page, value: (post, now)) in before.entries) {
        // Something else was said about it meanwhile.
        if (!identical(posts[page], now)) continue;
        posts[page] = post.more.length == now.more.length
            ? post
            // The pictures of those that were away are made anew.
            : post.but(
                more: [
                  for (final one in post.more)
                    now.more.contains(one) ? one : (page: one.page, photo: null),
                ],
              );
      }
    }

    return (seen, pictures);
  }

  Future<void> _dropAll(Iterable<String> pictures) async {
    for (final id in pictures) {
      await dropPicture(id);
    }
  }

  /// Out of the bin again: a journal to the others, a page to where it was, or to the end of
  /// [into]. False when the journal it was in isn't there any more.
  Future<bool> putBack(Book thrown, {Book? into}) async {
    if (!bin.contains(thrown)) return true;
    if (!thrown.isOnePage) {
      bin.remove(thrown);
      thrown.thrown = null;
      books
        ..add(thrown)
        ..sort((a, b) => a.id.compareTo(b.id));
      _gatheredAnew(thrown.id);
      dropUntouched();
      _settle();
      await save();
      _renewSoon();
      return true;
    }
    final from = bookById(thrown.thrown!.from);
    final to = into ?? from;
    if (to == null) return false;
    final page = thrown.pages.single;
    if (to.size != thrown.size) await _fit(page, thrown.size, to.size);
    final blank = await blankOf(to);
    final end = blank == null ? to.pages.length : to.pages.length - 1;
    final place = to == from ? math.min(thrown.thrown!.place, end) : end;
    if (!bin.remove(thrown)) return true;
    to.pages.insert(place, page);
    // What went with it in one post can be somewhere else by now.
    if (posts[page] case final post? when post.more.isNotEmpty) {
      var now = post;
      for (final one in post.more) {
        final other = posts.entries.any(
          (its) => its.key != page && its.value.more.any((two) => two.page == one.page),
        );
        if (other || bookOf(one.page) == null) now = now.without(one.page);
      }
      posts[page] = now;
    }
    await save();
    return true;
  }

  /// A page that's in no journal, though nobody threw it away: two phones were at it at once.
  /// It's to be found in the bin then.
  void rescue(String page) => bin.add(
    Book(
      id: '${Book.pageMark}$page',
      name: '',
      size: BookSize.a5,
      cover: const Cover(color: Color(0xFFC9654F)),
      pages: [page],
      thrown: Thrown(DateTime.now()),
    ),
  );

  /// Gone for good, here and on the server. The washi that's on them is used up all the same.
  Future<void> burn(Iterable<Book> gone) async {
    final here = {for (final book in books) ...book.pages};
    final all = [...gone];
    bin.removeWhere(all.contains);
    final pages = [
      for (final book in all) ...[
        for (final page in book.pages)
          if (!here.contains(page)) page,
        if (!book.isOnePage) ...[book.front, ?patternOf(book)],
      ],
    ];
    for (final book in all) {
      if (isPlanner(book)) plans.forget(book.id);
    }
    await _burn(pages);
    for (final book in all) {
      await _dropCover(book.cover);
    }
  }

  Future<void> _burn(List<String> pages) async {
    final gone = pages.toSet();
    final pictures = <String>[];
    for (final page in pages) {
      _throwAway(page);
      _unlink(page);
      labels.remove(page);
      pictures.addAll([...?posts.remove(page)?.pictures]);
      burnt.add(page);
    }
    recalls.removeWhere((_, one) => gone.contains(one.page));
    for (final MapEntry(:key, value: post) in posts.entries.toList()) {
      if (!post.more.any((one) => gone.contains(one.page))) continue;
      final left = pages.fold<Post>(post, (post, page) => post.without(page));
      posts[key] = left;
      pictures.addAll(post.pictures.where((name) => !left.pictures.contains(name)));
    }
    await save();
    for (final page in pages) {
      thumbs.forget(page);
      await _forgetRecordings(page);
      // After what was still being written of it.
      await _next(() => _dropLeaf(page));
    }
    await _dropAll(pictures);
  }

  /// [pages], in this order, into [to] from the place [at] on: counted among the pages that
  /// aren't moved.
  Future<Undo> movePages(List<String> pages, Book to, int at) async {
    final moved = pages.toSet();
    final before = <(Book, int, String)>[
      for (final book in books)
        for (final (place, page) in book.pages.indexed)
          if (moved.contains(page)) (book, place, page),
    ];
    final leaves = <String, (Leaf, BookSize, BookSize)>{};
    for (final (book, _, page) in before) {
      if (book.size == to.size) continue;
      leaves[page] = (await _here(page), book.size, to.size);
    }
    for (final MapEntry(key: page, value: (leaf, from, size)) in leaves.entries) {
      await write(page, fitted(leaf, from.page, size.page));
    }
    void put() {
      for (final book in books) {
        book.pages.removeWhere(moved.contains);
      }
      to.pages.insertAll(math.min(at, to.pages.length), pages);
      if (moved.contains(page)) book = to.id;
      _settle();
    }

    put();
    await save();
    return () async {
      for (final MapEntry(key: page, value: (leaf, _, _)) in leaves.entries) {
        await write(page, leaf);
      }
      for (final book in books) {
        book.pages.removeWhere(moved.contains);
      }
      for (final (book, place, page) in before) {
        // Unless its journal was thrown away in the meantime: then it stays here.
        final back = books.contains(book) ? book : to;
        back.pages.insert(math.min(place, back.pages.length), page);
        if (page == this.page) this.book = back.id;
      }
      _settle();
      await save();
    };
  }

  /// The same with copies of [pages]: private, and of today. Gives their ids too.
  Future<(List<String>, Undo)> copyPages(List<String> pages, Book to, int at) async {
    final leaves = <Leaf>[];
    for (final page in pages) {
      final leaf = await _here(page);
      final size = [...books, ...bin].firstWhere((book) => book.pages.contains(page)).size;
      final groups = <String, String>{};
      leaves.add(
        Leaf(
          paper: leaf.paper.without(const {}),
          things: [
            for (final thing in fitted(leaf, size.page, to.size.page).things)
              thing.marked(
                id: freshId(),
                group: () => thing.group == null ? null : groups[thing.group!] ??= freshId(),
              ),
          ],
        ),
      );
    }
    final ids = await _bind(to, math.min(at, to.pages.length), leaves);
    for (final (index, id) in ids.indexed) {
      final name = labels[pages[index]]?.name ?? '';
      if (name.isNotEmpty) labels[id] = PageLabel(name: name);
    }
    await save();
    return (
      ids,
      () async {
        for (final book in books) {
          book.pages.removeWhere(ids.contains);
        }
        _settle();
        await _burn(ids);
        // A copy that's taken back never used any washi.
        for (final leaf in leaves) {
          leaf.tape.forEach((roll, length) {
            final left = (_gone[roll] ?? 0) - length;
            left < 0.01 ? _gone.remove(roll) : _gone[roll] = left;
          });
        }
        await save();
      },
    );
  }

  /// The first roll there isn't enough of for copies of [pages]; null when there is.
  String? lackingFor(Iterable<String> pages) {
    final wanted = Shelf._sumOf([for (final page in pages) tapeOn(page)]);
    final used = _onAll ??= Shelf._sumOf(_onPages.values);
    for (final MapEntry(key: roll, value: length) in wanted.entries) {
      if (endlessRolls.contains(roll)) continue;
      if (CanvasLimits.freeRoll - (_gone[roll] ?? 0) - (used[roll] ?? 0) < length) return roll;
    }
    return null;
  }

  Future<Leaf> _here(String page) async {
    if (coming.contains(page)) await onComing?.call(page);
    if (coming.contains(page)) throw const NotHereYet();
    return read(page);
  }

  Future<void> _fit(String page, BookSize from, BookSize to) async =>
      write(page, fitted(await _here(page), from.page, to.page));

  // -------------------------------------------------------------- what pages are called ----

  /// The day [page] is about: as someone said, else when it was begun.
  DateTime? dayOf(String page) =>
      labels[page]?.day ??
      switch (madeAt(page)) {
        final at? => DateTime(at.year, at.month, at.day),
        null => null,
      };

  String nameOf(String page) => labels[page]?.name ?? '';

  Future<void> label(String page, {required String name, required DateTime? day}) {
    final made = switch (madeAt(page)) {
      final at? => PageLabel.dayKey(at),
      null => null,
    };
    // Only when it's another day than it would be anyway.
    final other = day == null || PageLabel.dayKey(day) == made ? null : day;
    final label = labels[page] ?? const PageLabel();
    _call(page, label.but(name: name.trim(), day: () => other));
    return save();
  }

  void _call(String page, PageLabel now) =>
      now.isNothing ? labels.remove(page) : labels[page] = now;

  // ------------------------------------------------------------------------------ tabs ----

  PageTab? tabOf(String page) => labels[page]?.tab;

  /// The pages of [book] with a tab, the one furthest on in it first.
  List<String> markedIn(Book book) => [
    for (final page in book.pages.reversed)
      if (tabOf(page) != null) page,
  ];

  /// The tabs on [pages] and how many have each, the most used first.
  List<(PageTab, int)> tabsOn(Iterable<String> pages) {
    final count = <PageTab, int>{};
    for (final page in pages) {
      if (tabOf(page) case final tab?) count[tab] = (count[tab] ?? 0) + 1;
    }
    return [for (final MapEntry(:key, :value) in count.entries) (key, value)]..sort((a, b) {
      final more = b.$2.compareTo(a.$2);
      if (more != 0) return more;
      final colour = a.$1.colour.index.compareTo(b.$1.colour.index);
      return colour != 0 ? colour : a.$1.word.compareTo(b.$1.word);
    });
  }

  /// [tab] on [which] pages, or none.
  Future<Undo> mark(Iterable<String> which, PageTab? tab) async {
    final before = {for (final page in which) page: tabOf(page)};
    void put(String page, PageTab? tab) {
      _call(page, (labels[page] ?? const PageLabel()).but(tab: () => tab));
    }

    for (final page in before.keys) {
      put(page, tab);
    }
    await save();
    return () {
      before.forEach(put);
      return save();
    };
  }

  /// Something is put on the empty [page] for the first time. It can have been waiting there for
  /// days: it's of today.
  void beginsNow(String page) {
    final (label, now) = (labels[page] ?? const PageLabel(), DateTime.now());
    if (label.day != null || page.startsWith(Book.frontMark) || planIn(page) != null) return;
    if (dayOf(page) case final day? when PageLabel.dayKey(day) != PageLabel.dayKey(now)) {
      labels[page] = label.but(day: () => DateTime(now.year, now.month, now.day));
    }
  }
}

/// [leaf] of a page of [from], on one of [to]: as large as fits there.
Leaf fitted(Leaf leaf, Size from, Size to) => from == to
    ? leaf
    : Leaf(
        paper: leaf.paper,
        things: [for (final thing in leaf.things) fittedThing(thing, from, to)],
      );

Thing fittedThing(Thing thing, Size from, Size to) => thing.moved(
  from.center(Offset.zero),
  to.center(Offset.zero),
  scale: math.min(to.width / from.width, to.height / from.height),
);
