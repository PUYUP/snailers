import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:snailog_api/api_v1.dart';

import '../../core/network/api_providers.dart';
import '../../core/paged.dart';
import '../../core/uuid.dart';
import '../kept/errand.dart';
import '../kept/kept_collection.dart';

final peopleApiProvider = Provider<PeopleClient>((ref) => ref.watch(snailogApiProvider).people);

/// People by a part of their name or username; without words those I know.
class PeopleController extends PagedController<Person> {
  PeopleController(this.words);

  final String words;

  @override
  int get pageSize => 30;

  @override
  Object? idOf(Person row) => row.handle;

  @override
  Future<(List<Person>, String?)> fetchPage(String? cursor, int size) async {
    final rows = await ref
        .read(peopleApiProvider)
        .peopleList(q: words.isEmpty ? null : words, limit: size, offset: offsetOf(cursor));
    return partOf(rows, cursor, size);
  }
}

final peopleProvider = AsyncNotifierProvider.autoDispose
    .family<PeopleController, Paged<Person>, String>(PeopleController.new);

/// My groups of people, by name, each with the first few in it.
final circlesProvider = FutureProvider.autoDispose<List<Circle>>(
  (ref) => ref.watch(peopleApiProvider).peopleCirclesList(),
);

/// One of them, with everyone in it.
final circleProvider = FutureProvider.autoDispose.family<Circle, String>(
  (ref, id) => ref.watch(peopleApiProvider).peopleCirclesRetrieve(id: id),
);

/// Who something of mine is for, when it's for chosen people: everyone who's let in, and who
/// asks to be.
typedef GuestList = ({List<Author> asking, int askingCount, List<Author> letIn});

final guestsProvider = FutureProvider.autoDispose.family<GuestList, String>((ref, item) async {
  final api = ref.watch(peopleApiProvider);
  final first = await api.peopleGuestsRetrieve(item: item);
  final letIn = [...first.letIn];
  // The server takes 500 at most, and gives a hundred at once.
  while (letIn.length < first.letInCount) {
    final more = await api.peopleGuestsRetrieve(item: item, offset: letIn.length);
    if (more.letIn.isEmpty) break;
    letIn.addAll(more.letIn);
  }
  return (asking: first.asking, askingCount: first.askingCount, letIn: letIn);
});

/// Where a link leads that I may not follow (yet).
final doorProvider = FutureProvider.autoDispose.family<Door, String>(
  (ref, id) => ref.watch(peopleApiProvider).peopleDoorRetrieve(id: id),
);

extension AsAuthor on Person {
  Author get author => Author(handle: handle, name: name, avatar: avatar);
}

List<String> handlesOf(Iterable<Author> people) => [for (final one in people) ?one.handle];

/// Choosing who something is for, groups of people, and asking to come in. All of it works
/// without a connection too: [KeptCollection.errand].
class PeopleActions {
  PeopleActions(this._ref);

  final Ref _ref;

  PeopleClient get _api => _ref.read(peopleApiProvider);

  Future<T?> _do<T>(ErrandKind kind, String about, Future<T> Function() tell, {bool on = true}) =>
      _ref.read(keptProvider.notifier).errand(Errand(kind, on: on, about: about), tell);

  /// Who may see [item], called [name]: those too, or those not (any more). [everyone]: whoever
  /// asks now.
  Future<void> choose(
    String item, {
    String name = '',
    List<Author> add = const [],
    List<Author> takeOff = const [],
    bool everyone = false,
  }) async {
    await _do<void>(
      ErrandKind.guests,
      name,
      () => _api.peopleGuestsPartialUpdate(
        item: item,
        body: PatchedChooseRequest(
          add: add.isEmpty ? null : handlesOf(add),
          takeOff: takeOff.isEmpty ? null : handlesOf(takeOff),
          addAll: everyone,
        ),
      ),
    );
    _ref.invalidate(guestsProvider(item));
  }

  Future<void> newCircle(String name, List<Author> people) async {
    final id = newUuid();
    await _do<void>(
      ErrandKind.circle,
      name,
      () => _api.peopleCirclesCreate(
        body: SaveCircleRequest(id: id, name: name, add: handlesOf(people)),
      ),
    );
    _ref.invalidate(circlesProvider);
  }

  Future<void> changeCircle(
    Circle circle, {
    String? name,
    List<Author> add = const [],
    List<Author> takeOff = const [],
  }) async {
    await _do<void>(
      ErrandKind.circle,
      name ?? circle.name,
      () => _api.peopleCirclesPartialUpdate(
        id: circle.id,
        body: PatchedSaveCircleRequest(
          name: name,
          add: add.isEmpty ? null : handlesOf(add),
          takeOff: takeOff.isEmpty ? null : handlesOf(takeOff),
        ),
      ),
    );
    _ref
      ..invalidate(circlesProvider)
      ..invalidate(circleProvider(circle.id));
  }

  Future<void> forgetCircle(Circle circle) async {
    await _do<void>(
      ErrandKind.circle,
      circle.name,
      () => _api.peopleCirclesDestroy(id: circle.id),
      on: false,
    );
    _ref.invalidate(circlesProvider);
  }

  /// Ask its maker to let me in, or don't any more.
  Future<void> ask(String id, {required String whose, required bool on}) async {
    await _do<void>(
      ErrandKind.ask,
      whose,
      () => on ? _api.peopleDoorCreate(id: id) : _api.peopleDoorDestroy(id: id),
      on: on,
    );
    _ref.invalidate(doorProvider(id));
  }
}

final peopleActionsProvider = Provider<PeopleActions>(PeopleActions.new);
