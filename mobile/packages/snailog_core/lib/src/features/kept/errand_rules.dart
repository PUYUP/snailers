import 'kept_rules.dart' show Json;
import 'kept_store.dart' show KeptAct;

/// What can wait for a connection besides what's about the collection, and what's left to tell
/// when more is done with the same thing meanwhile: a like that was taken back before anybody
/// heard of it never was.
abstract final class ErrandRules {
  static const root = '/api/v1/';

  /// The parts of a path, without what they all begin with.
  static List<String> way(String path) => [
    for (final part in path.replaceFirst(root, '').split('/'))
      if (part.isNotEmpty) Uri.decodeComponent(part),
  ];

  /// What's done with a POST, and undone with a DELETE of the same.
  static bool isSwitch(String path) => switch (way(path)) {
    ['feed', 'authors', _, 'follow' || 'bell' || 'block'] => true,
    ['feed', 'tags', _, 'follow'] => true,
    ['feed', 'drawer', _, 'wish'] => true,
    ['feed', 'comments', _, 'like' || 'hide' || 'pin'] => true,
    ['feed', _, 'like' || 'collect'] => true,
    ['feed', _, 'stickers', _] => true,
    ['live', 'planned', _, 'remind'] => true,
    ['people', 'door', _] => true,
    _ => false,
  };

  /// What makes no difference any more once the thing it's about is gone.
  static bool _isPassing(String method, String path) =>
      isSwitch(path) ||
      method == 'DELETE' ||
      switch (way(path)) {
        [..., 'report'] || ['feed', _, 'hide'] || ['notifications', 'read'] => true,
        _ => false,
      };

  static bool fits(String method, String path) => switch ((method, way(path))) {
    ('POST' || 'DELETE', _) when isSwitch(path) => true,
    ('POST', ['feed', 'authors' || 'drawer' || 'comments', _, 'report']) => true,
    ('POST', ['feed', _, 'report' || 'hide' || 'comments']) => true,
    ('PATCH' || 'DELETE', ['feed', 'comments', _]) => true,
    ('PUT', ['feed', _, 'comments', 'who']) => true,
    ('PATCH', ['users', 'me', 'profile']) => true,
    ('POST', ['users', 'me', 'profile', 'avatar']) => true,
    ('POST', ['notifications', 'read']) => true,
    ('PATCH', ['notifications', 'settings']) => true,
    ('PUT', ['notifications', 'writing']) => true,
    ('POST', ['live', 'planned']) => true,
    ('DELETE', ['live', 'planned', _]) => true,
    ('PATCH', ['live', _]) => true,
    ('DELETE', ['live', _, 'updates', _]) => true,
    ('POST', ['live', _, 'report' || 'finish' || 'cancel' || 'cover']) => true,
    ('PUT', ['journal', 'made']) => true,
    ('POST', ['journal', 'made', _, 'report']) => true,
    ('PATCH', ['people', 'guests', _]) => true,
    ('POST', ['people', 'circles']) => true,
    ('PATCH' || 'DELETE', ['people', 'circles', _]) => true,
    _ => false,
  };

  /// What it's about: what was done with that before has to be told first.
  static Set<String> about(String path, Json body) => {
    path,
    for (final (at, part) in way(path).indexed)
      if (_id.hasMatch(part) || (at == 2 && const {'authors', 'tags'}.contains(way(path)[1]))) part,
    for (final name in const ['id', 'parent_id', 'key']) ?body[name] as String?,
  };

  static final _id = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false);

  /// Where it matters when it was done, the server wants to know.
  static bool isTimed(KeptAct act) => switch ((act.method, way(act.path))) {
    ('PATCH', ['feed', 'comments', _]) => true,
    ('POST', ['notifications', 'read']) => true,
    ('POST', ['live', _, 'finish' || 'cancel']) => true,
    _ => false,
  };

  /// What's told by itself: a @handle can be somebody else's by the time the server hears of it,
  /// and the name that came with it is no worse for that.
  static List<Json> apart(String path, Json body) =>
      way(path).lastOrNull == 'profile' && body.containsKey('handle') && body.length > 1
      ? [
          {...body}..remove('handle'),
          {'handle': body['handle']},
        ]
      : [body];

  /// It was done before and only the answer got lost, or what it's about is gone.
  static bool isThere(KeptAct act, int? status) =>
      status == 409 || (status == 404 && _isPassing(act.method, act.path));

  /// [act] is done after those that are [waiting] still: which of them it takes the place of,
  /// which go on [changed], and what's left of it. [unheard]: the server can't know of it yet.
  static ({Set<int> gone, List<KeptAct> changed, KeptAct? act}) join(
    KeptAct act,
    List<KeptAct> waiting, {
    required bool Function(KeptAct) unheard,
  }) {
    final gone = <int>{}, changed = <KeptAct>[];
    final same = [
      for (final one in waiting)
        if (one.path == act.path) one,
    ];
    KeptAct? left = act;
    switch ((act.method, way(act.path))) {
      case _ when isSwitch(act.path):
        for (final one in same) {
          gone.add(one.number);
          if (one.waiting && one.method != act.method && unheard(one)) left = null;
        }
      case ('PUT', ['journal', 'made']):
        gone.addAll([
          for (final one in same)
            if (one.body['key'] == act.body['key']) one.number,
        ]);
      case ('PATCH', ['people', ...]):
        if (_begun(act, waiting) case final begun? when unheard(begun)) {
          return (gone: gone, changed: [begun.but(body: chosen(begun.body, act.body))], act: null);
        }
        for (final one in same) {
          if (!one.waiting) continue;
          left = left!.but(body: chosen(one.body, left.body));
          gone.add(one.number);
        }
      case ('PATCH', _):
        var body = act.body;
        if (_begun(act, waiting) case final begun? when unheard(begun)) {
          return (
            gone: gone,
            changed: [
              begun.but(body: {...begun.body, ...body}),
            ],
            act: null,
          );
        }
        for (final one in same) {
          if (one.waiting && one.body.containsKey('handle') == body.containsKey('handle')) {
            body = {...one.body, ...body};
            gone.add(one.number);
          } else if (one.body.keys.every(body.containsKey)) {
            gone.add(one.number);
          }
        }
        left = act.but(body: body);
      case ('POST', ['notifications', 'read']):
        if (act.body['ids'] case final List<Object?> ids) {
          for (final one in same) {
            final before = one.body['ids'];
            if (before is! List || before.length + ids.length > 1000) continue;
            gone.add(one.number);
            left = left!.but(
              body: {
                'ids': {...before, ...left.body['ids']! as List}.toList(),
              },
            );
          }
        } else {
          gone.addAll([
            for (final one in same)
              if (act.body['module'] == null || one.body['module'] == act.body['module'])
                one.number,
          ]);
        }
      case ('DELETE', _):
        if (_begun(act, waiting) case final begun?) {
          final ids = {'${begun.body['id']}'};
          gone.add(begun.number);
          for (final one in waiting) {
            // With what was said under it.
            if (!about(one.path, one.body).any(ids.contains)) continue;
            gone.add(one.number);
            if (one.body['id'] case final String id) ids.add(id);
          }
          if (begun.refused != null || unheard(begun)) left = null;
        }
      case ('POST', ['feed', _, 'comments'] || ['live', 'planned'] || ['people', 'circles']):
        break; // each is one of its own
      default:
        gone.addAll([for (final one in same) one.number]);
    }
    return (gone: gone, changed: changed, act: left);
  }

  /// Who's added and who's taken off, first by [before] and then by [after], in one.
  static Json chosen(Json before, Json after) {
    Iterable<Object?> who(Json body, String what) => body[what] as List? ?? const [];
    final (added, off) = ({...who(after, 'add')}, {...who(after, 'take_off')});
    final add = {...who(before, 'add').where((one) => !off.contains(one)), ...added};
    final takeOff = {...who(before, 'take_off').where((one) => !added.contains(one)), ...off};
    final body = {...before, ...after}
      ..remove('add')
      ..remove('take_off');
    return {
      ...body,
      if (before['add_all'] == true) 'add_all': true,
      if (add.isNotEmpty) 'add': [...add],
      if (takeOff.isNotEmpty) 'take_off': [...takeOff],
    };
  }

  /// What [act] is about, if it's still to be told itself.
  static KeptAct? _begun(KeptAct act, List<KeptAct> waiting) {
    final id = way(act.path).last;
    return waiting.where((one) => one.method == 'POST' && one.body['id'] == id).firstOrNull;
  }
}
