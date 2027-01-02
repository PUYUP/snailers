part of 'shelf.dart';

typedef Json = Map<String, Object?>;

/// The shelf as the server knows it: what's on it one by one, each by its kind and its id.
/// Pages come and go by themselves.
extension KeptShelf on Shelf {
  File get keptFile => File('${_folder.path}/kept.json');

  /// All there is but the pages, under `kind id`: what's told of it, encoded. Two texts are
  /// the same when nothing changed.
  Map<String, String> get told => {
    // Those a page went to come before those it's gone from.
    for (final book in [...bin, ...books])
      if (!isUntouched(book)) 'book ${book.id}': jsonEncode(_bookData(book)),
    for (final one in stickers) 'sticker ${one.id}': _keptAs(one, () => {'ratio': one.ratio}),
    for (final id in stamps) 'stamp $id': '{}',
    for (final one in washi) 'washi ${one.id}': _keptAs(one, () => one.toJson()..remove('id')),
    for (final one in papers) 'paper ${one.id}': _keptAs(one, () => one.toJson()..remove('id')),
    for (final one in layouts) 'layout ${one.id}': _keptAs(one, () => _layoutData(one)),
    if (ownColours.value.isNotEmpty) 'palette own': jsonEncode(_palette(ownColours.value)),
    for (final MapEntry(:key, :value) in tags.entries) 'tags $key': _tagsText(value),
    for (final MapEntry(:key, :value) in posts.entries) 'post $key': _onceTold(value, value.toJson),
    for (final MapEntry(:key, :value) in labels.entries)
      'label $key': _onceTold(value, value.toJson),
    for (final MapEntry(:key, :value) in recalls.entries)
      'recall $key': _onceTold(value, value.toJson),
    for (final MapEntry(:key, :value) in _gone.entries) 'roll $key': jsonEncode({'used': value}),
    ...plans.told,
  };

  /// The same of one of them; null when it isn't there.
  String? tell(String kind, String id) => switch (kind) {
    'book' => switch ([...books, ...bin].where((one) => one.id == id).firstOrNull) {
      final book? when !isUntouched(book) => jsonEncode(_bookData(book)),
      _ => null,
    },
    'sticker' => switch (stickers.where((one) => one.id == id).firstOrNull) {
      final one? => _keptAs(one, () => {'ratio': one.ratio}),
      null => null,
    },
    'stamp' => stamps.contains(id) ? '{}' : null,
    'washi' => switch (washi.where((one) => one.id == id).firstOrNull) {
      final one? => _keptAs(one, () => one.toJson()..remove('id')),
      null => null,
    },
    'paper' => switch (papers.where((one) => one.id == id).firstOrNull) {
      final one? => _keptAs(one, () => one.toJson()..remove('id')),
      null => null,
    },
    'layout' => switch (layouts.where((one) => one.id == id).firstOrNull) {
      final one? => _keptAs(one, () => _layoutData(one)),
      null => null,
    },
    'palette' => ownColours.value.isEmpty ? null : jsonEncode(_palette(ownColours.value)),
    'tags' => switch (tags[id]) {
      final all? => _tagsText(all),
      null => null,
    },
    'post' => switch (posts[id]) {
      final post? => _onceTold(post, post.toJson),
      null => null,
    },
    'label' => switch (labels[id]) {
      final label? => _onceTold(label, label.toJson),
      null => null,
    },
    'recall' => switch (recalls[id]) {
      final recall? => _onceTold(recall, recall.toJson),
      null => null,
    },
    'roll' => _gone.containsKey(id) ? jsonEncode({'used': _gone[id]}) : null,
    _ => plans.tell(kind, id),
  };

  /// Without their id, unlike in the file of the shelf.
  static final _keptTexts = Expando<String>();
  static String _keptAs(Object one, Json Function() tell) => _keptTexts[one] ??= jsonEncode(tell());

  static String _tagsText(Iterable<String> all) => jsonEncode({'words': _words(all)});

  /// [data] the way this phone would tell it: what it can't show would look like a change.
  static String asKept(String kind, String id, Json data) => jsonEncode(switch (kind) {
    'book' => _bookData(_bookOf(id, data)),
    'sticker' => {'ratio': _double(data['ratio'])},
    'washi' => OwnWashi.fromJson({...data, 'id': id}).toJson()..remove('id'),
    'paper' => PhotoPaper.fromJson({...data, 'id': id}).toJson()..remove('id'),
    'layout' => _layoutData(_layoutOf(id, data)),
    'palette' => _palette(_colors(data)),
    'tags' => {'words': _words(_strings(data['words']))},
    'post' => Post.fromJson(data).toJson(),
    'label' => PageLabel.fromJson(data).toJson(),
    'recall' => Recall.fromJson(id, data).toJson(),
    'roll' => {'used': _double(data['used'])},
    _ => Plans.asKept(kind, id, data),
  });

  static double _double(Object? value) => (value! as num).toDouble();
  static List<String> _strings(Object? all) => [...(all! as List<Object?>).cast<String>()];
  static List<String> _words(Iterable<String> all) => [...all]..sort();
  static List<Color> _colors(Json data) => [
    for (final one in data['colors']! as List<Object?>) Color(one! as int),
  ];
  static Json _palette(List<Color> all) => {
    'colors': [for (final one in all) one.toARGB32()],
  };

  static Json _bookData(Book book) {
    final cover = book.cover.toJson();
    final print = cover.remove('print');
    return {
      'name': book.name,
      'size': book.size.name,
      'color': book.cover.color.toARGB32(),
      'pattern': ?print,
      ...cover,
      ...Moving.thrownData(book),
      'pages': [...book.pages],
    };
  }

  static Book _bookOf(String id, Json data) => Book(
    id: id,
    name: data['name']! as String,
    size: BookSize.values.asNameMap()[data['size']] ?? BookSize.a5,
    cover: Cover.fromJson({...data, 'print': data['pattern']}, Color(data['color']! as int)),
    pages: _strings(data['pages']),
    thrown: data['thrown'] == null
        ? null
        : Thrown(
            DateTime.fromMillisecondsSinceEpoch(data['thrown']! as int),
            from: data['from'] as String?,
            place: data['place'] as int? ?? 0,
          ),
  );

  static Json _layoutData(Layout one) => {
    'name': one.name,
    'width': one.size.width,
    'height': one.size.height,
    'things': [for (final thing in one.things) thing.toJson()],
  };

  static Layout _layoutOf(String id, Json data) => Layout(
    id: id,
    name: data['name']! as String,
    size: Size(_double(data['width']), _double(data['height'])),
    things: Leaf.fromJson(data).things,
  );

  /// The book that's there to begin with, as long as nothing was done with it.
  bool isUntouched(Book book) =>
      book.fresh &&
      book.pages.length == 1 &&
      changedAt(book.pages.single) == null &&
      changedAt(book.front) == null &&
      (_times[book.pages.single] ?? 0) == 0;

  /// Every page there is, covers too, and what's in the bin.
  Iterable<String> get allPages => [
    for (final book in books) ...[...book.pages, book.front, ?patternOf(book)],
    for (final book in bin) ...[
      ...book.pages,
      if (!book.isOnePage) ...[book.front, ?patternOf(book)],
    ],
  ];

  /// How often [page] was written since the app started, on file already or not.
  int timesWritten(String page) => _times[page] ?? 0;

  /// What's on [page]; null when there's nothing, or nothing that can be read.
  Future<Leaf?> readable(String page) async {
    if (_fresh[page] case final leaf?) return leaf;
    await _writing;
    try {
      return Leaf.fromJson(jsonOf(await _leafFile(page).readAsBytes()) as Json);
    } on Object {
      return null;
    }
  }

  /// Puts what came from the server in its place: [data] as from [asKept], null to take it
  /// away. The caller calls [tidy], saves the shelf and rings [Shelf.arrived] when all is
  /// there.
  void take(String kind, String id, Json? data) {
    switch (kind) {
      case 'book':
        _takeBook(id, data);
      case 'sticker':
        final index = stickers.indexWhere((one) => one.id == id);
        _put(stickers, index, data == null ? null : CutSticker(id, _double(data['ratio'])));
      case 'stamp':
        _put(stamps, stamps.indexOf(id), data == null ? null : id);
      case 'washi':
        final one = data == null ? null : OwnWashi.fromJson({...data, 'id': id});
        _put(washi, washi.indexWhere((one) => one.id == id), one);
        one == null ? ownWashi.remove(id) : ownWashi[id] = one;
        _looksOtherwise(id);
      case 'paper':
        final one = data == null ? null : PhotoPaper.fromJson({...data, 'id': id});
        final index = papers.indexWhere((one) => one.id == id);
        _put(papers, index, one);
        one == null ? photoPapers.remove(id) : photoPapers[id] = one;
        // It can be on any page.
        if (index >= 0) thumbs.forget();
      case 'layout':
        final index = layouts.indexWhere((one) => one.id == id);
        _put(layouts, index, data == null ? null : _layoutOf(id, data));
      case 'palette':
        ownColours
          ..onChange = null
          ..value = data == null ? const [] : _colors(data)
          ..onChange = save;
      case 'tags':
        data == null ? tags.remove(id) : tags[id] = {..._strings(data['words'])};
      case 'post':
        final before = posts[id]?.pictures ?? const [];
        data == null ? posts.remove(id) : posts[id] = Post.fromJson(data);
        final now = {...?posts[id]?.pictures};
        for (final name in before) {
          if (!now.contains(name)) unawaited(dropPicture(name));
        }
      case 'label':
        data == null ? labels.remove(id) : labels[id] = PageLabel.fromJson(data);
      case 'recall':
        data == null ? recalls.remove(id) : recalls[id] = Recall.fromJson(id, data);
      case 'roll':
        data == null ? _gone.remove(id) : _gone[id] = _double(data['used']);
      default:
        stale.addAll(_pagesFor(plans.take(kind, id, data)));
    }
  }

  /// Everything in the order it has here, after [take].
  void tidy() {
    books.sort((a, b) => a.id.compareTo(b.id));
    _once();
    books.where(isPlanner).forEach(_byDay);
    stickers.sort((a, b) => a.id.compareTo(b.id));
    stamps.sort((a, b) => b.compareTo(a));
    washi.sort((a, b) => b.id.compareTo(a.id));
    papers.sort((a, b) => b.id.compareTo(a.id));
    layouts.sort((a, b) => b.id.compareTo(a.id));
  }

  static void _put<T>(List<T> all, int index, T? one) {
    if (index >= 0) one == null ? all.removeAt(index) : all[index] = one;
    if (index < 0 && one != null) all.add(one);
  }

  void _takeBook(String id, Json? data) {
    final old = [...books, ...bin].where((one) => one.id == id).firstOrNull;
    if (data == null) {
      if (old == null) return;
      books.remove(old);
      bin.remove(old);
      unawaited(_dropCover(old.cover));
      // Of its pages it's told by itself that they're gone: one can have gone to another book.
      _forgetPage(old.front);
      _gatheredAnew(id);
      return;
    }
    final now = _bookOf(id, data);
    books.remove(old);
    bin.remove(old);
    (now.thrown == null ? books : bin).add(old ?? now);
    if (old == null || old.name != now.name || (old.thrown == null) != (now.thrown == null)) {
      _gatheredAnew(id);
    }
    if (old == null) return;
    final before = old.cover;
    // The same one: pages of the app are holding it.
    old
      ..name = now.name
      ..cover = now.cover
      ..thrown = now.thrown
      ..fresh = false
      ..pages.clear()
      ..pages.addAll(now.pages);
    unawaited(_dropCover(before, keep: now.cover));
  }

  /// [page] was torn out on another device. Its washi is counted there.
  void dropPage(String page) {
    for (final book in [...books, ...bin]) {
      book.pages.remove(page);
      if (book.front == page) book.decorated = false;
    }
    bin.removeWhere((book) => book.pages.isEmpty);
    labels.remove(page);
    recalls.removeWhere((_, one) => one.page == page);
    burnt.remove(page);
    _forgetPage(page);
  }

  void _forgetPage(String page) {
    _usedOn(page, null);
    thumbs.forget(page);
    unawaited(
      _next(() async {
        await _dropLeaf(page);
        await _forgetRecordings(page);
      }),
    );
  }

  /// A page that two phones took to different journals stays in one of them, the same one on
  /// each phone.
  void _once() {
    final seen = <String>{};
    for (final book in books) {
      book.pages.retainWhere(seen.add);
    }
  }

  /// The journal nobody touched goes when there are others after all. Planners don't count:
  /// they're somewhere else.
  void dropUntouched() => books.removeWhere((book) => journals.length > 1 && isUntouched(book));

  void settle() => _settle();

  /// There's always a journal, a page in every book, and one that's open.
  void _settle() {
    if (journals.isEmpty) {
      books.add(
        Book(
          id: freshId(),
          name: tr('Daily journal'),
          size: BookSize.a5,
          cover: const Cover(color: Color(0xFFC9654F)),
          pages: [freshId()],
          fresh: true,
        ),
      );
    }
    for (final book in books) {
      if (book.pages.isEmpty) {
        book.pages.add(isPlanner(book) ? pageOf(book.id, DateTime.now()) : freshId());
      }
    }
    final open = books.where((one) => one.id == book).firstOrNull ?? books.last;
    book = open.id;
    if (!open.pages.contains(page)) page = open.pages.first;
  }
}
