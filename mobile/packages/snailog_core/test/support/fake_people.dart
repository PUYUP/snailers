import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/kept/errand_rules.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart' show Json;

import 'fake_server.dart';

Json someone(String handle, {String? name, bool following = false, bool followsMe = false}) => {
  'handle': handle,
  'name': name ?? '${handle[0].toUpperCase()}${handle.substring(1)}',
  'avatar': null,
  'is_following': following,
  'follows_me': followsMe,
};

/// What the server knows of people: who there is, my groups, who something of mine is for, and
/// the door of something that isn't mine.
class PeopleThere {
  PeopleThere(this.server, {List<Json>? people}) : people = people ?? [...few] {
    server.says = says;
  }

  final FakeServer server;
  late final client = PeopleClient(server.dio);

  static final few = [
    someone('sari', name: 'Sari Dewi', following: true, followsMe: true),
    someone('budi', name: 'Budi Santoso', following: true),
    someone('klara', name: 'Klara', followsMe: true),
    someone('tomo', name: 'Tomo'),
  ];

  final List<Json> people;
  final circles = <Json>[];
  final asking = <String>[], letIn = <String>[];

  /// Who was told no, or taken off.
  final out = <String>[];

  Json? door;
  Json profile = {'handle': 'ana'};

  Json _author(String handle) {
    final one = people.firstWhere((one) => one['handle'] == handle, orElse: () => someone(handle));
    return {
      for (final key in ['handle', 'name', 'avatar']) key: one[key],
    };
  }

  Json circle(String id, String name, List<String> who) => {
    'id': id,
    'name': name,
    'count': who.length,
    'people': [
      for (final handle in who)
        people.firstWhere((one) => one['handle'] == handle, orElse: () => someone(handle)),
    ],
  };

  List<String> _who(Json circle) => [
    for (final one in circle['people']! as List) (one as Json)['handle']! as String,
  ];

  (int, Object?)? says(String method, String path, Json body) {
    List<String> named(String what) => [...?(body[what] as List?)?.cast<String>()];
    int asked(String what, int otherwise) => server.query[what] as int? ?? otherwise;
    switch ((method, ErrandRules.way(path))) {
      case ('GET', ['people']):
        final words = '${server.query['q'] ?? ''}'.toLowerCase().replaceFirst('@', '');
        final found = words.isEmpty
            ? people.where((one) => one['is_following']! as bool || one['follows_me']! as bool)
            : people.where(
                (one) =>
                    '${one['handle']}'.startsWith(words) ||
                    '${one['name']}'.toLowerCase().contains(words),
              );
        return (200, [...found.skip(asked('offset', 0)).take(asked('limit', 30))]);
      case ('GET', ['people', 'circles']):
        return (
          200,
          [
            for (final one in circles)
              {...one, 'people': (one['people']! as List).take(5).toList()},
          ],
        );
      case ('POST', ['people', 'circles']):
        circles.add(circle('${body['id']}', '${body['name']}', named('add')));
        return (201, circles.last);
      case (_, ['people', 'circles', final id]):
        final at = circles.indexWhere((one) => one['id'] == id);
        if (at < 0) return (404, null);
        if (method == 'DELETE') {
          circles.removeAt(at);
          return (204, null);
        }
        if (method == 'PATCH') {
          final off = named('take_off');
          circles[at] = circle(id, '${body['name'] ?? circles[at]['name']}', [
            for (final one in _who(circles[at]))
              if (!off.contains(one)) one,
            ...named('add'),
          ]);
        }
        return (200, circles[at]);
      case (_, ['people', 'guests', _]):
        if (method == 'PATCH') {
          for (final one in [if (body['add_all'] == true) ...asking, ...named('add')]) {
            asking.remove(one);
            out.remove(one);
            if (!letIn.contains(one)) letIn.insert(0, one);
          }
          for (final one in named('take_off')) {
            asking.remove(one);
            letIn.remove(one);
            out.add(one);
          }
        }
        return (
          200,
          {
            'asking': [for (final one in asking.take(100)) _author(one)],
            'asking_count': asking.length,
            'let_in': [for (final one in letIn.skip(asked('offset', 0)).take(100)) _author(one)],
            'let_in_count': letIn.length,
          },
        );
      case (_, ['people', 'door', _]):
        final door = this.door;
        if (door == null) return (404, null);
        if (method == 'POST') door['state'] = 'asking';
        if (method == 'DELETE') door['state'] = 'shut';
        return method == 'DELETE' ? (204, null) : (200, door);
      default:
        return null;
    }
  }

  Json shut({String visibility = 'selected', String state = 'shut', String? live = 'l1'}) => {
    'item_id': 'c1',
    'author': {'handle': 'sari', 'name': 'Sari Dewi', 'avatar': null},
    'visibility': visibility,
    'state': state,
    'live_session_id': live,
  };
}
