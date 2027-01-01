part of 'shelf.dart';

const _planMark = 'plan_';

/// Counted up when pages are set out in another way: then those there are get it too.
const _wayOfLaying = 6;

/// And the id of its book: the page that says how those of a planner are set out.
const patternMark = 'pattern_';

/// The page of a planner that begins on [day]: two phones make the same one.
String planPage(String book, DateTime day) => '$_planMark${book}_${dayMark(day)}';

final _planned = RegExp(r'^plan_(.+)_(\d{8})$');

/// The planner that [page] is in and the first day it's for; null for any other page.
(String, DateTime)? planIn(String page) {
  if (!page.startsWith(_planMark)) return null;
  final found = _planned.firstMatch(page);
  return found == null ? null : (found[1]!, DateTime.parse(found[2]!));
}

/// Planners: books whose pages show what's planned. What that is, is in [Shelf.plans]; the
/// pages are made from it, and are like any other page from then on.
extension Planning on Shelf {
  File get plansFile => File('${_folder.path}/plans.json');

  Future<void> _readPlans() async {
    try {
      if (!plansFile.existsSync()) return;
      final json = jsonOf(await plansFile.readAsBytes()) as Json;
      plans.read(json);
      stale.addAll((json['stale'] as List<Object?>? ?? const []).cast());
      _laidBefore = json['laid'] != _wayOfLaying;
      unawaited(Hands.clear(_folder, [..._hands], plans.hands.toSet()));
    } on Object {
      // The server has it too.
      await plansFile.copy('${plansFile.path}.${DateTime.now().millisecondsSinceEpoch}');
    }
    plans.touched = false;
  }

  /// Null when nothing of it changed.
  Future<void>? _savePlans() {
    if (!plans.touched) return null;
    plans.touched = false;
    planned.value++;
    final text =
        '{"laid":$_wayOfLaying,"stale":${jsonEncode([...stale])},${plans.text.substring(1)}';
    final hands = plans.hands.toSet();
    final written = _next(() async {
      try {
        await Hands.keep(_folder, hands);
        await Shelf._keepText(plansFile, text);
      } on Object {
        plans.touched = true;
        rethrow;
      }
    });
    // Also when the shelf itself is waited for instead.
    return written..ignore();
  }

  /// The page of [planner] that [day] is on.
  String pageOf(String planner, DateTime day) =>
      planPage(planner, plans.eachOf(planner).startOf(day));

  bool isPlanner(Book book) => plans.looks.containsKey(book.id);
  String? patternOf(Book book) => isPlanner(book) ? '$patternMark${book.id}' : null;

  /// Its pages by their day.
  void _byDay(Book book) {
    int place(String page) => planIn(page) == null ? 1 : 0;
    final now = [...book.pages]
      ..sort((a, b) => place(a) != place(b) ? place(a) - place(b) : a.compareTo(b));
    book.pages
      ..clear()
      ..addAll(now);
  }

  /// Those that look otherwise when something of [some] changed: a planner or all of them, and
  /// one day or each. Also in the planners that gather it.
  Set<String> _pagesFor(Iterable<(String?, DateTime?)> some) {
    final all = <String>{};
    for (final (planner, day) in some) {
      final also = planner == null ? const <String>{} : plans.gatherersOf(planner);
      for (final book in [...books, ...bin]) {
        if (planner == null
            ? !isPlanner(book)
            : book.id != planner && !(also.contains(book.id) && isPlanner(book))) {
          continue;
        }
        if (day == null) {
          all.addAll(book.pages.where((page) => planIn(page) != null));
        } else if (pageOf(book.id, day) case final page when book.pages.contains(page)) {
          all.add(page);
        }
      }
    }
    return all;
  }

  /// [planner] came, went or is called otherwise: that's seen in those that gather it.
  void _gatheredAnew(String planner) {
    final all = {
      for (final one in plans.gatherersOf(planner)) ..._pagesFor([(one, null)]),
    };
    if (all.isEmpty) return;
    stale.addAll(all);
    plans.touched = true;
  }

  void _renewSoon() => unawaited(
    renewStale()
        .then((other) {
          if (other) arrived.value++;
        })
        .onError((_, _) {}),
  );

  // --------------------------------------------------------------- what's on the pages ----

  Book? _bookOfPlan(String id) =>
      [...books, ...bin].where((one) => one.id == id && isPlanner(one)).firstOrNull;

  /// How the page of [day] in [book] is set out by itself; [leaf] is what's on it now.
  Future<PlanPage> setOut(Book book, DateTime day, [Leaf? leaf]) async =>
      _outWith(book, day, await read('$patternMark${book.id}'), leaf);

  PlanPage _outWith(Book book, DateTime day, Leaf pattern, Leaf? leaf) => PlanPage(
    size: book.size.page,
    look: plans.looks[book.id]!,
    days: plans.onPage(book.id, day),
    gathered: gatheredFor(plans.looks[book.id]!, day),
    pattern: pattern,
    lines: leaf?.paper.gone ?? const {},
    pens: plans.pens,
    ground: PlanPage.groundOf(leaf?.paper),
    also: {
      for (final thing in leaf?.things ?? const <Thing>[])
        if (isPlanned(thing.id) && !thing.printed) ?PlanPage.sectionOf(thing.id),
    },
  );

  /// What of other planners is on the page of [day] in one that looks like [look].
  List<GatheredPlanner> gatheredFor(PlanLook look, DateTime day) => look.gathers.isEmpty
      ? const []
      : plans.gathered(look, day, (planner) => bookById(planner)?.name ?? '');

  /// The planners that one with a page for [each] can gather: those whose pages are about less.
  List<Book> toGather(PlanEach each, {String? but}) => [
    for (final book in planners)
      if (book.id != but && plans.eachOf(book.id).isWithin(each)) book,
  ];

  /// [book] gathers the planners called [from] from now on, and no others.
  Future<Undo> gather(Book book, List<String> from, [DateTime? day]) =>
      restyle(book, plans.looks[book.id]!.but(gathers: from), day);

  /// Puts the pages in [book] that only have something on them from the planners it gathers: to
  /// look through all of them, or to print them.
  Future<void> bringGathered(Book book) async {
    final days = {for (final one in plans.sourcesOf(book.id)) ...plans.daysWith(one)};
    final there = {...book.pages};
    final news = {
      for (final day in days)
        if (pageOf(book.id, day) case final page when !there.contains(page)) page,
    };
    if (news.isEmpty) return;
    book.pages.addAll(news);
    _byDay(book);
    stale.addAll(news);
    plans.touched = true;
    await save();
    await renewStale();
  }

  /// The page of [day] as it is now, also when it's in the book only once something is written
  /// on it; and what it's made of.
  Future<(PlanPage, Leaf)> dayOn(Book book, DateTime day) async {
    final page = pageOf(book.id, day);
    final leaf = changedAt(page) == null ? null : await read(page);
    final out = await setOut(book, day, leaf);
    return (out, out.over(leaf));
  }

  Future<Leaf> dayPage(Book book, DateTime day) async => (await dayOn(book, day)).$2;

  /// Sets out [page] with what's planned now. Whether that made it another one.
  Future<bool> renew(String page) async {
    final (id, day) = planIn(page) ?? ('', DateTime(0));
    final book = _bookOfPlan(id);
    if (book == null || coming.contains(page) || holds(page)) return false;
    while (true) {
      final times = timesWritten(page);
      final here = changedAt(page) == null ? null : await readable(page);
      // One that can't be read isn't written over.
      if (here == null && changedAt(page) != null) return false;
      final now = (await setOut(book, day, here)).over(here);
      if (holds(page)) return false;
      if (timesWritten(page) != times) continue;
      if (now.text == here?.text) return false;
      await write(page, now);
      return true;
    }
  }

  /// All of [stale], but what somebody has in hand. Whether any is another one now.
  Future<bool> renewStale() => _renewing ??= _renewStale().whenComplete(() => _renewing = null);

  Future<bool> _renewStale() async {
    if (stale.isEmpty) return false;
    var other = false;
    final all = [...stale]..sort((a, b) => b.compareTo(a));
    // The one that's looked at first.
    if (all.remove(page)) all.insert(0, page);
    for (final page in all) {
      if (holds(page) || coming.contains(page)) continue;
      stale.remove(page);
      try {
        other |= await renew(page);
      } on Object {
        stale.add(page);
        rethrow;
      }
    }
    plans.touched = true;
    await save();
    return other;
  }

  // --------------------------------------------------------------------- what's done ----

  /// Puts what's in [changes], by `kind id`, in its place; null takes it away. With [on], its
  /// page of [day] is there from now on.
  Future<Undo> plan(Map<String, Json?> changes, {Book? on, DateTime? day}) async {
    final (:before, pages: others) = _taken(changes);
    if (on != null && day != null) {
      final page = pageOf(on.id, day);
      if (!on.pages.contains(page)) {
        on.pages.add(page);
        _byDay(on);
      }
      others.remove(page);
      await renew(page);
    }
    stale.addAll(others);
    plans.touched = true;
    await save();
    if (others.isNotEmpty) _renewSoon();
    return () async => plan(before, on: on, day: day);
  }

  /// Puts [changes] in their place: what was there before, and the pages that look otherwise now.
  ({Map<String, Json?> before, Set<String> pages}) _taken(Map<String, Json?> changes) {
    final before = <String, Json?>{};
    final pages = <String>{};
    for (final MapEntry(key: name, value: data) in changes.entries) {
      final space = name.indexOf(' ');
      final (kind, id) = (name.substring(0, space), name.substring(space + 1));
      final had = plans.tell(kind, id);
      before[name] = had == null ? null : jsonDecode(had) as Json;
      pages.addAll(_pagesFor(plans.take(kind, id, data)));
    }
    return (before: before, pages: pages);
  }

  /// [now] in the place of [before], or taken away. One day of something that comes back isn't
  /// taken away but skipped, or it would be there again.
  static Map<String, Json?> _entry(PlanEntry? before, PlanEntry? now) => {
    if (now != null) 'entry ${now.id}': now.toJson(),
    if (before != null && before.id != now?.id)
      'entry ${before.id}': before.routine == null ? null : before.but(skipped: true).toJson(),
  };

  Book _planner(String id) => _bookOfPlan(id)!;

  /// Something new, or another text, hour or whatever for what's there.
  Future<Undo> putEntry(PlanEntry now, {PlanEntry? before}) =>
      plan(_entry(before, now), on: _planner(now.planner), day: now.day);

  Future<Undo> dropEntry(PlanEntry one) =>
      plan(_entry(one, null), on: _planner(one.planner), day: one.day);

  /// Puts lines on the page of [day] or takes them off it, by the marks of [PlanPage.lineMark];
  /// and [changes] what's planned along with that. Nothing is said any more about the others of
  /// [about]. On the other days nothing changes.
  Future<Undo> setLines(
    Book book,
    DateTime day,
    Set<String> marks, {
    Map<String, Json?> changes = const {},
    Set<String> about = const {},
  }) async {
    final page = pageOf(book.id, day);
    final all = {...about, for (final mark in marks) ...PlanPage.bothMarks(mark)};
    final undo = await plan(changes, on: book, day: day);
    Future<void> put(Set<String> marks) async {
      final leaf = await read(page);
      final gone = {...leaf.paper.gone.where((id) => !all.contains(id)), ...marks};
      await write(page, Leaf(paper: leaf.paper.without(gone), things: leaf.things));
      await renew(page);
      await save();
    }

    final before = (await read(page)).paper.gone.intersection(all);
    await put(marks);
    return () async {
      await undo();
      await put(before);
    };
  }

  /// Puts ink on the page of [day] that's about nothing planned, as beside the lines on paper: by
  /// its id, null takes it off.
  Future<Undo> putLoose(Book book, DateTime day, Map<String, Ink?> ink) async {
    final page = pageOf(book.id, day);
    await plan(const {}, on: book, day: day);
    Future<Map<String, Ink?>> put(Map<String, Ink?> ink) async {
      final leaf = await read(page);
      final before = {for (final id in ink.keys) id: null as Ink?};
      final things = <Thing>[];
      for (final one in leaf.things) {
        if (!ink.containsKey(one.id)) {
          things.add(one);
        } else {
          before[one.id] = one as Ink;
          if (ink[one.id] case final now?) things.add(now);
        }
      }
      for (final MapEntry(:key, :value) in ink.entries) {
        if (before[key] == null && value != null) things.add(value);
      }
      await write(page, Leaf(paper: leaf.paper, things: things));
      await save();
      return before;
    }

    final before = await put(ink);
    return () async => put(before);
  }

  /// What's written by hand and not read yet, read now: no more than [most] of it. [tried] is
  /// what can't be read. How much there was.
  Future<int> readInk(
    Future<String?> Function(Hand hand) reader, {
    required Set<String> tried,
    int most = 30,
  }) async {
    final all = [
      for (final MapEntry(:key, :value) in plans.entries.entries)
        if (value.isUnread && !value.skipped) (key, value.hand!, value.day),
      for (final MapEntry(:key, :value) in plans.routines.entries)
        if (value.text.isEmpty && value.hand != null) (key, value.hand!, value.since),
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    final found = <String, Json?>{};
    var count = 0;
    for (final (id, hand, _) in all) {
      if (count >= most) break;
      if (tried.contains(hand.mark) || hand.rows.isEmpty) continue;
      count++;
      final text = await reader(hand);
      if (text == null || text.isEmpty) {
        tried.add(hand.mark);
        continue;
      }
      // Somebody can have written on it in the meantime.
      if (plans.entries[id] case final now? when now.isUnread && Hand.same(now.hand, hand)) {
        found['entry $id'] = now.but(text: text).toJson();
      } else if (plans.routines[id] case final now?
          when now.text.isEmpty && Hand.same(now.hand, hand)) {
        found['routine $id'] = {...now.toJson(), 'text': text};
      }
    }
    if (found.isNotEmpty) await plan(found);
    return found.length;
  }

  /// One hour more with a line on every page, or one less; and so it is on that of [day] as well.
  Future<Undo> setHours(Book book, DateTime day, {int? off, int? on}) async {
    final look = plans.looks[book.id]!;
    final hours = {...look.hours}..remove(off);
    if (on != null) hours.add(on);
    final about = {
      for (final at in [?off, ?on])
        ...PlanPage.bothMarks(PlanPage.lineMark(PlanKind.plan, PlanPage.slotOf(at), there: true)),
    };
    final undos = [
      await restyle(book, look.but(hours: [...hours]..sort()), day),
    ];
    final pattern = await read('$patternMark${book.id}');
    final gone = pattern.paper.gone.difference(about);
    if (gone.length != pattern.paper.gone.length) {
      final now = Leaf(paper: pattern.paper.without(gone), things: pattern.things);
      undos.add(await _setPattern(book, now));
    }
    undos.add(await setLines(book, day, const {}, about: about));
    return () async {
      for (final undo in undos.reversed) {
        await undo();
      }
    };
  }

  /// What wasn't done goes to the first free rows of [day].
  Future<Undo> takeAlong(List<PlanEntry> left, Book book, DateTime day) {
    final rows = {...plans.on(book.id, day).tasks.keys};
    var row = -1;
    return plan(
      {
        for (final one in left)
          'entry ${one.id}': one
              .but(
                day: day,
                place: () {
                  do {
                    row++;
                  } while (rows.contains(row));
                  return row;
                }(),
              )
              .toJson(),
      },
      on: book,
      day: day,
    );
  }

  Future<Undo> keepHabit(Book book, DateTime day, String habit, {required bool kept}) => plan(
    {
      'habitday ${Plans.keptId(book.id, habit, day)}': kept
          ? {'planner': book.id, 'habit': habit, 'day': PageLabel.dayKey(day)}
          : null,
    },
    on: book,
    day: day,
  );

  Future<Undo> feel(Book book, DateTime day, DayMood? mood) => plan(
    {
      'mood ${Plans.moodId(book.id, day)}': mood == null
          ? null
          : {'planner': book.id, 'day': PageLabel.dayKey(day), 'mood': mood.name},
    },
    on: book,
    day: day,
  );

  /// What makes [faced] look like [face] on every page of [book]: nothing, when that's as it was
  /// to begin with.
  (String, Json?) _everywhereLike(Book book, Faced faced, Face? face) => Plans.faceChange(
    book.id,
    faced,
    face != null && face.isLike(plans.usualFace(book.id, faced)) ? null : face,
  );

  /// How moods and habits look on every page of [book] that has none of its own; null for how
  /// they were to begin with.
  Future<Undo> showFaces(Book book, Map<Faced, Face?> faces) => plan({
    for (final MapEntry(:key, :value) in faces.entries)
      if (_everywhereLike(book, key, value) case (final name, final data)) name: data,
  });

  /// How they look on the page of [day] only; null for how they are everywhere.
  Future<Undo> showFacesOn(Book book, DateTime day, Map<Faced, Face?> faces) =>
      changeOn(book, day, {
        for (final MapEntry(:key, :value) in faces.entries)
          if (Plans.faceChange(book.id, key, value, day) case (final name, final data)) name: data,
      });

  /// Puts [changes] in their place, as with [plan]. The page of [day] is set out anew right away,
  /// also when it's the one that's open.
  Future<Undo> changeOn(Book book, DateTime day, Map<String, Json?> changes) async {
    final page = pageOf(book.id, day);
    final leaf = await read(page);
    Future<Map<String, Json?>> put(Map<String, Json?> changes, [Leaf? back]) async {
      final (:before, pages: others) = _taken(changes);
      stale.addAll(others..remove(page));
      await write(page, back ?? (await setOut(book, day, leaf)).over(leaf));
      plans.touched = true;
      await save();
      if (others.isNotEmpty) _renewSoon();
      return before;
    }

    final before = await put(changes);
    return () => put(before, leaf).then((_) {});
  }

  static List<Habit> _usualHabits(String planner) => [
    for (final (place, (id, name, icon)) in [
      ('habit_water', tr('Drink water'), 'glass'),
      ('habit_read', tr('Read'), 'book'),
      ('habit_move', tr('Exercise'), 'shoe'),
      ('habit_sleep', tr('Enough sleep'), 'moon'),
    ].indexed)
      Habit(id: id, planner: planner, name: name, icon: icon, place: place),
  ];

  /// Those that can be had in [planner] on [day] with a tap: what was taken away last first, and
  /// then the usual ones that aren't there. As many as can be looked over.
  List<Habit> habitsBefore(String planner, DateTime day, {int most = 8}) {
    final here = {for (final one in plans.habitsOn(planner, day)) one.name.toLowerCase()};
    final gone = [
      for (final one in plans.habitsOf(planner).values)
        if (one.until?.isBefore(day) ?? false) one,
    ]..sort((a, b) => b.until!.compareTo(a.until!));
    return [
      for (final one in [
        ...gone,
        for (final one in _usualHabits(planner))
          if (!plans.habitsOf(planner).containsKey(one.id)) one.from(day),
      ])
        // The same name once.
        if (here.add(one.name.toLowerCase())) one,
    ].take(most).toList();
  }

  /// The planners there are habits to copy from, on [day].
  List<Book> habitsElsewhere(Book book, DateTime day) => [
    for (final one in planners)
      if (one.id != book.id && habitsToCopy(one, book, day).isNotEmpty) one,
  ];

  /// Those of [from] that aren't in [to] on [day], as many as there's room for.
  List<Habit> habitsToCopy(Book from, Book to, DateTime day) {
    final there = plans.habitsOn(to.id, day);
    final names = {for (final one in there) one.name.toLowerCase()};
    return [
      for (final one in plans.habitsOn(from.id, day))
        if (names.add(one.name.toLowerCase())) one,
    ].take(math.max(0, Habit.most - there.length)).toList();
  }

  /// Puts [habitsToCopy] in [to] from [day] on: their names and how they look, not when they
  /// were ticked. From then on they're their own.
  Future<Undo> copyHabits(Book from, Book to, DateTime day) {
    var place = plans.habitsOn(to.id, day).lastOrNull?.place ?? -1;
    final changes = <String, Json?>{};
    for (final one in habitsToCopy(from, to, day)) {
      final now = Habit(
        id: 'habit_${freshId()}',
        planner: to.id,
        name: one.name,
        icon: one.icon,
        place: ++place,
        since: day,
      );
      changes['habit ${now.key}'] = now.toJson();
      final face = plans.faceOf(from.id, one.id);
      if (face.isLike(now.usual)) continue;
      final (name, data) = Plans.faceChange(to.id, now.id, face);
      changes[name] = data;
    }
    return plan(changes);
  }

  /// A new planner, open at [day], with [boxes] as someone picked them.
  Future<void> addPlanner(
    Book added,
    PlanLook look,
    DateTime day, [
    Map<Faced, Face> boxes = const {},
  ]) async {
    plans.take('planner', added.id, look.toJson());
    for (final MapEntry(:key, :value) in boxes.entries) {
      final (name, data) = Plans.faceChange(added.id, key, value);
      plans.take(faceKind(key), name.substring(name.indexOf(' ') + 1), data);
    }
    if (plans.looks.length == 1) {
      // To begin with: they can be changed and left out. In a second one they'd be in the way.
      for (final one in _usualHabits(added.id)) {
        plans.take('habit', one.key, one.toJson());
      }
    }
    try {
      await addBook(added);
    } on Object {
      plans.forget(added.id);
      rethrow;
    }
    await renew(pageOf(added.id, day));
    await save();
  }

  /// Another look for all pages of [book]; that of [day] has it at once. With [boxes] also what
  /// was picked for those: see [Plans.boxesOf].
  Future<Undo> restyle(Book book, PlanLook look, [DateTime? day, Map<Faced, Face>? boxes]) async {
    // How the pages are set out was made for the colours there were.
    final name = '$patternMark${book.id}';
    final pattern = await read(name);
    final now = _outWith(book, DateTime.now(), pattern, null).patternNow;
    if (pattern.things.isNotEmpty && pattern.text != now.text) await write(name, now);
    final undo = await plan({
      'planner ${book.id}': look.toJson(),
      if (boxes != null)
        for (final part in ofBoxes)
          if (Plans.faceChange(
                book.id,
                part,
                boxes[part]?.isLike(look.usual(part)) ?? true ? null : boxes[part],
              )
              case (final name, final data))
            name: data,
    });
    if (day != null && book.pages.contains(pageOf(book.id, day))) {
      await renew(pageOf(book.id, day));
    }
    return undo;
  }

  List<Book> get planners => [
    for (final book in books)
      if (isPlanner(book)) book,
  ];

  /// Those that pages can be begun in, brought to and taken from: all but the planners.
  List<Book> get journals => [
    for (final book in books)
      if (!isPlanner(book)) book,
  ];

  // -------------------------------------------------------- what's done to a page by hand ----

  /// [leaf] as it's kept on [page] after someone was at it in the editor: what they wrote or
  /// took away there is changed in the plans too. `other` when it looks otherwise by that.
  Future<({Leaf leaf, bool other})> settled(String page, Leaf leaf) async {
    final (id, day) = planIn(page) ?? ('', DateTime(0));
    final book = _bookOfPlan(id);
    if (book == null) return (leaf: leaf, other: false);
    final out = await setOut(book, day, leaf);
    final (leaf: seen, :said, :undone) = out.changedOn(leaf);
    // As it is for the colours that are there from now on.
    Future<Leaf> anew() async => (await setOut(
      book,
      day,
      Leaf(paper: PlanPage.madeFor(seen.paper), things: seen.things),
    )).over(seen);
    final changes = <String, Json?>{};
    final inHand = {
      for (final one in leaf.things)
        if (one is Words) one.id: ?one.hand,
    };
    for (final MapEntry(key: name, value: text) in said.entries) {
      final spot = out.spots[name];
      if (spot == null) continue;
      final (had, slot) = (spot.entry, '$page $name');
      if (text == null || text.isEmpty) {
        if (had == null) continue;
        _letGo[slot] = had;
        changes.addAll(_entry(had, null));
        continue;
      }
      final entry =
          had ??
          // Back again: with its bell and all.
          _letGo.remove(slot) ??
          PlanEntry(
            id: freshId(),
            planner: id,
            day: spot.day ?? day,
            kind: spot.kind,
            begins: spot.begins,
            place: spot.place,
          );
      changes.addAll(
        _entry(
          null,
          entry.but(
            text: text,
            skipped: false,
            // None any more when someone typed over it.
            hand: () => inHand[name] == null ? null : entry.hand ?? inHand[name],
          ),
        ),
      );
    }
    for (final slot in undone) {
      final one = out.spots['plan.task.$slot']?.entry;
      if (one == null || changes.containsKey('entry ${one.id}')) continue;
      changes['entry ${one.id}'] = one.but(done: false).toJson();
    }
    if (changes.isEmpty) {
      // On another paper what's written can be read only in other colours.
      if (out.isOtherOn(seen.paper)) return (leaf: await anew(), other: true);
      // Something long that has more room now, or less.
      List<String> shown(Leaf of) => [
        for (final one in of.things.whereType<Words>())
          if (isWritten(one.id)) one.text,
      ];
      return (leaf: seen, other: !listEquals(shown(seen), shown(leaf)));
    }
    stale.addAll(_taken(changes).pages..remove(page));
    return (leaf: await anew(), other: true);
  }

  // ------------------------------------------------------------- the same on all pages ----

  /// Writes how the pages of [book] are set out, and what else is to be on [pages]. They're all
  /// set out anew then.
  Future<Undo> _setPattern(Book book, Leaf now, [Map<String, Leaf> pages = const {}]) async {
    final name = '$patternMark${book.id}';
    final before = {name: await read(name), for (final page in pages.keys) page: await read(page)};
    Future<void> put(Leaf pattern, Map<String, Leaf> pages) async {
      await write(name, pattern);
      for (final MapEntry(key: page, value: leaf) in pages.entries) {
        await write(page, leaf);
      }
      stale.addAll(_pagesFor([(book.id, null)]));
      plans.touched = true;
      await save();
      if (await renewStale()) arrived.value++;
    }

    await put(now, pages);
    return () => put(before[name]!, {...before}..remove(name));
  }

  /// The first task that one of [some] is the box of.
  PlanEntry? _taskOf(Book book, DateTime day, Iterable<Thing> some) =>
      [for (final one in some) ?PlanPage.taskAt(one.id, plans, book.id, day)].firstOrNull;

  /// How [faced] looks on the page of [day], for all pages. A box that was coloured by hand there
  /// says itself in which colour: what was picked for all of them doesn't count any more.
  Face _faceForAll(Book book, DateTime day, Faced faced, Iterable<Thing> some) {
    final face =
        _taskOf(book, day, some)?.boxes[faced] ??
        plans.ownFace(faced, book.id, day) ??
        plans.faceOf(book.id, faced);
    final said = face.isPlain && some.any((one) => isOfBox(one.id) && roleOf(one.id) == faced);
    return said ? face.but(color: () => null, chosen: () => null) : face;
  }

  /// All of the same kind look like [some], on every page; where they are stays. [some] are on
  /// the page of [day]. Moods, habits and boxes that look otherwise on that page do so on all of
  /// them then.
  Future<Undo> styleAll(Book book, DateTime day, Iterable<Thing> some) async {
    final (:before, :pages) = _taken({
      for (final faced in {for (final one in some) ...facesOf(one)})
        if (_faceForAll(book, day, faced, some) case final face
            when plans.ownFace(faced, book.id, day) != null ||
                !face.isLike(plans.faceOf(book.id, faced)))
          for (final (name, data) in [
            _everywhereLike(book, faced, face),
            Plans.faceChange(book.id, faced, null, day),
          ])
            name: data,
    });
    stale.addAll(pages);
    final page = pageOf(book.id, day);
    final leaf = await read(page);
    final pattern = (await setOut(book, day, leaf)).patternNow;
    final looks = {
      for (final one in some)
        if (isPlanned(one.id)) everyOne(one.id): _lookOf(one, pattern),
    };
    final fresh = Leaf(
      paper: pattern.paper,
      things: [
        for (final thing in pattern.things)
          if (!looks.containsKey(thing.id)) thing,
        for (final MapEntry(key: id, value: one) in looks.entries)
          one.marked(id: id, locked: false, printed: true, flow: () => null, group: () => null),
      ],
    );
    final roles = {for (final id in looks.keys) roleOf(id)};
    final out = _outWith(book, day, fresh, leaf);
    // Set out anew right away: it's the open one, which isn't written over while someone's at it.
    final undo = await _setPattern(book, fresh, {page: out.over(out.alike(leaf, roles))});
    return () async {
      stale.addAll(_taken(before).pages);
      await undo();
    };
  }

  /// What [one] says about all of its kind. A picture that someone chose for a box only says how
  /// large and how turned: which one it is, is said for the whole planner.
  static Thing _lookOf(Thing one, Leaf pattern) {
    if (one is! Boxed || !isOfBox(one.id)) return one;
    final isPicture = switch (one) {
      Sticker() => true,
      Ink() => roleOf(one.id) == emptyBox || !PlanPage.isSign(one),
      _ => false,
    };
    if (!isPicture) return one;
    final before = pattern.things.where((it) => it.id == everyOne(one.id)).firstOrNull;
    if (before is Boxed) {
      return before.posed(Pose(before.pose.at, turn: one.pose.turn, scale: one.pose.scale));
    }
    return Sticker(id: one.id, picture: Face.emoji('✅'), pose: one.pose, size: one.size);
  }

  /// The pages from that of [day] on are set out like it, where nobody changed them. Those
  /// before it stay as they are.
  Future<Undo> arrangeLike(Book book, DateTime day) async {
    final name = pageOf(book.id, day);
    final pattern = await read('$patternMark${book.id}');
    final leaf = await read(name);
    final fresh = (await setOut(book, day, leaf)).asPattern(leaf);
    final since = pattern.paper.since;
    final pages = {name: _outWith(book, day, fresh, leaf).eased(leaf)};
    if (pattern.things.any((one) => one.id != everyOne(one.id)) || PlanPage.isLess(pattern.paper)) {
      for (final page in book.pages) {
        final at = planIn(page)?.$2;
        if (at == null || !at.isBefore(day) || (since != null && at.isBefore(since))) continue;
        if (changedAt(page) == null) continue;
        final here = await read(page);
        pages[page] = (await setOut(book, at, here)).asOwn(here);
      }
    }
    return _setPattern(book, fresh, pages);
  }

  /// The page of [day] is in the book from now on, whatever is on it.
  Future<String> openDay(Book book, DateTime day) async {
    await plan(const {}, on: book, day: day);
    return pageOf(book.id, day);
  }
}
