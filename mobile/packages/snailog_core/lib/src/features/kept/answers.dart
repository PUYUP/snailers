import 'dart:math' as math;

import 'errand.dart';
import 'errand_rules.dart';
import 'kept_rules.dart' show Json, KeptRules;
import 'kept_store.dart' show KeptAct;

class _Answer {
  const _Answer(this.asked, this.json);

  final int asked;
  final Object? json;
}

/// What the server said last about everything but the collection, to show again when it can't be
/// reached: with what was done here since, as the server would have it.
class Answers {
  /// What's looked at last stays longest.
  final _said = <String, _Answer>{};
  static const _most = 80;

  /// What the server heard, and when: answers from before don't know of it.
  final _told = <(int, KeptAct)>[];
  static const _mostTold = 300;

  int _clock = 0;

  static bool keeps(String path) => switch (ErrandRules.way(path)) {
    ['feed' || 'activity' || 'live' || 'stats', ...] => true,
    ['notifications'] || ['notifications', 'unread-count' || 'settings' || 'writing'] => true,
    ['users', 'me'] || ['users', 'me', 'profile'] => true,
    ['journal', 'made', ...] || ['journal', 'shown', _] => true,
    ['people'] || ['people', 'circles' || 'guests', ...] => true,
    _ => false,
  };

  static String nameOf(String path, Json query) {
    final asked = {
      for (final name in query.keys.toList()..sort())
        if (query[name] case final value?) name: '$value',
    };
    return asked.isEmpty ? path : '$path?${Uri(queryParameters: asked).query}';
  }

  /// A question goes out now.
  int asks() => ++_clock;

  /// What came to a question that went out at [asked], with what the server may not have known
  /// of yet: what [waits], and what it heard since.
  Object? take(String name, Object? json, int asked, Iterable<KeptAct> waits) {
    _said.remove(name);
    _said[name] = _Answer(asked, json);
    if (_said.length > _most) _said.remove(_said.keys.first);
    return _now(name, _said[name]!, waits);
  }

  /// The last answer to it, as it would be now. Null when there's none.
  Object? of(String name, Iterable<KeptAct> waits) {
    final known = _said.containsKey(name) ? name : _asBefore(name, waits);
    final answer = _said.remove(known);
    if (answer == null) return null;
    _said[known] = answer;
    return _now(known, answer, waits);
  }

  /// With my @handle as the server knows it, if I chose another one since.
  String _asBefore(String name, Iterable<KeptAct> waits) {
    for (final act in waits) {
      if (act.path != _profile) continue;
      if ((_me, act.body['handle']) case (final before?, final String now)) {
        return name
            .replaceFirst('/authors/$now/', '/authors/$before/')
            .replaceFirst('author=$now', 'author=$before')
            .replaceFirst('handle=$now', 'handle=$before');
      }
    }
    return name;
  }

  /// The server heard of it just now, and gave this [answer].
  void told(KeptAct act, [Object? answer]) {
    final errand = act.errand;
    if (answer is Map && errand != null) {
      Errand with_(Json more) =>
          Errand(errand.kind, on: errand.on, about: errand.about, more: {...errand.more, ...more});
      switch (ErrandRules.way(act.path)) {
        case ['users', 'me', 'profile', ...]:
          act = act.but(
            body: {...act.body, 'avatar': answer['avatar']},
            errand: with_({'was': ?_me}),
          );
          take(_profile, answer, _clock + 1, const []);
        case ['feed', _, 'comments'] when act.method == 'POST':
          act = act.but(errand: with_({'said': _copy(answer)}));
      }
    }
    _told.add((++_clock, act));
    if (_told.length <= _mostTold) return;
    // An answer that's older than all of these can't be brought up to date any more.
    final (first, _) = _told.removeAt(0);
    _said.removeWhere((_, answer) => answer.asked < first);
  }

  // ----------------------------------------------------------------- my own things ----

  static const _profile = '${ErrandRules.root}users/me/profile/';

  String? get _me => switch (_said[_profile]?.json) {
    {'handle': final String handle} => handle,
    _ => null,
  };

  /// As others see me, as far as that's known.
  Json me(Iterable<KeptAct> waits) => switch (of(_profile, waits)) {
    {'handle': final handle, 'name': final Object name, 'avatar': final avatar} => {
      'handle': handle,
      'name': name,
      'avatar': avatar,
    },
    _ => {'handle': null, 'name': '', 'avatar': null},
  };

  /// What's mine, for when the app is opened without a connection: my face and page, and what I
  /// chose.
  Json mine() => {
    for (final MapEntry(:key, :value) in _said.entries)
      if (isMine(key)) key: _now(key, value, const []),
  };

  void remember(Json mine) {
    for (final MapEntry(:key, :value) in mine.entries) {
      _asNow(value);
      _said.putIfAbsent(key, () => _Answer(0, value));
    }
  }

  /// What an app of before kept doesn't know yet of who it's for.
  static void _asNow(Object? json) {
    if (json is List) return json.forEach(_asNow);
    if (json is! Map) return;
    if (json.containsKey('collect_count')) json.putIfAbsent('visibility', () => 'public');
    if (json.containsKey('timeline') && json.containsKey('creation_id')) {
      json
        ..putIfAbsent('share_url', () => null)
        ..putIfAbsent('asking', () => 0);
    }
    json.values.forEach(_asNow);
  }

  bool isMine(String name) {
    final asked = Uri.parse(name);
    if (asked.queryParameters.containsKey('cursor')) return false;
    final me = _me;
    return switch (ErrandRules.way(asked.path)) {
      // The one that's going on goes on, also when the app is opened again meanwhile.
      ['live', 'mine'] => true,
      // Of all time: those of the last thirty days are other ones each day.
      ['stats'] => !asked.queryParameters.containsKey('start'),
      ['live', _] => switch (_said[name]?.json) {
        {'mine': true, 'is_live': true} => true,
        _ => false,
      },
      ['users', ...] || ['notifications', 'settings' || 'writing'] => true,
      ['journal', 'made', 'shown' || 'taken'] => true,
      ['feed', 'authors', final who] => who == me,
      ['feed'] ||
      ['feed', 'drawer'] ||
      ['activity'] => me != null && asked.queryParameters['author'] == me,
      ['journal', 'made'] => asked.queryParameters['handle'] == me,
      _ => false,
    };
  }

  // ---------------------------------------------------------------- what was done to it ----

  Object? _now(String name, _Answer answer, Iterable<KeptAct> waits) {
    final since = [
      for (final (at, act) in _told)
        if (at > answer.asked) act,
      ...waits,
    ];
    final json = _copy(answer.json);
    if (since.isEmpty) return json;
    final asked = Uri.parse(name);
    for (final act in since) {
      _Done(this, asked, act, since).to(json);
    }
    return json;
  }

  /// Nobody can write in what's remembered.
  static Object? _copy(Object? json) => switch (json) {
    final Map<dynamic, dynamic> map => <String, Object?>{
      for (final MapEntry(:key, :value) in map.entries) '$key': _copy(value),
    },
    final List<dynamic> list => <Object?>[for (final one in list) _copy(one)],
    _ => json,
  };

  /// Something that was in one of the answers.
  Json? _find(bool Function(Json) fits) {
    Json? look(Object? json) {
      if (json is List) {
        for (final one in json) {
          if (look(one) case final found?) return found;
        }
      } else if (json is Map) {
        final map = json.cast<String, Object?>();
        if (fits(map)) return map;
        for (final one in json.values) {
          if (one is Map || one is List) {
            if (look(one) case final found?) return found;
          }
        }
      }
      return null;
    }

    for (final answer in _said.values.toList().reversed) {
      if (look(answer.json) case final found?) return _copy(found) as Json?;
    }
    return null;
  }

  /// What the creation with this id is called, as far as it was seen.
  String? nameOfCard(String id) => _find((one) => _isCard(one, id))?['name'] as String?;
}

bool _isCard(Json one, String id) => one['id'] == id && one.containsKey('collect_count');

/// One thing that was done, to one answer. It may know of it already: nothing counts twice.
class _Done {
  _Done(this.answers, this.asked, this.act, this._since) : on = act.method != 'DELETE';

  final Answers answers;
  final Iterable<KeptAct> _since;

  /// What the answer is to.
  final Uri asked;
  final KeptAct act;
  final bool on;

  bool _isAbout(String path) => asked.path == '${ErrandRules.root}$path';

  void to(Object? json) {
    final body = act.body;
    switch (ErrandRules.way(act.path)) {
      case ['feed', 'authors', final handle, 'follow']:
        _all(json, (one) {
          if (one.containsKey('is_following') && _whose(one) == handle) {
            _turn(one, 'is_following', 'follower_count');
            if (on && one.containsKey('live_bell')) one['live_bell'] = false;
          }
        });
        if (on && _isAbout('feed/authors/suggested/')) {
          _drop(json, (one) => one['handle'] == handle);
        }
      case ['feed', 'authors', final handle, 'bell']:
        _all(json, (one) {
          if (one['handle'] == handle && one.containsKey('live_bell')) one['live_bell'] = on;
        });
      case ['feed', 'authors', final handle, 'block']:
        _block(json, handle);
      case ['feed', 'authors', ...]:
        break; // a report changes nothing of what I see
      case ['feed', 'tags', final name, _]:
        _all(json, (one) {
          if (one['name'] == name && one.containsKey('following')) {
            _turn(one, 'following', 'followers');
          }
        });
        if (_isAbout('feed/tags/') && asked.queryParameters['mine'] == 'true' && json is List) {
          _onlyIf(json, on, (one) => one['name'] == name, () {
            if ((asked.queryParameters['q'] ?? '').isNotEmpty) return null;
            return answers._find((one) => one['name'] == name && one.containsKey('following'))
              ?..['following'] = true;
          });
        }
      case ['feed', 'drawer', final id, 'wish']:
        _all(json, (one) {
          if (one['id'] == id && one.containsKey('wished')) one['wished'] = on;
        });
      case ['feed', 'drawer', final id, 'report']:
        _drop(json, (one) => one['id'] == id);
      case ['collection', 'items', 'drawer']:
        _arrange(json);
      case ['feed', 'comments', final id, ...final what]:
        _toComment(json, id, what.firstOrNull);
      case ['feed', final id, 'like']:
        _toCard(json, id, (one) => _turn(one, 'liked', 'like_count'));
      case ['feed', final id, 'collect']:
        _toCard(json, id, (one) => _turn(one, 'collected', 'collect_count'));
        if (_isAbout('feed/collected/') && !asked.queryParameters.containsKey('cursor')) {
          if ((json as Json?)?['results'] case final List<Object?> cards) {
            _onlyIf(cards, on, (one) => _isCard(one, id), () {
              if (asked.queryParameters.containsKey('show')) return null;
              return answers._find((one) => _isCard(one, id))?..['collected'] = true;
            });
          }
        }
      case ['feed', final id, 'stickers', final name]:
        _toCard(json, id, (one) => _stick(one['stickers']! as List, name));
      case ['feed', final id, 'hide' || 'report']:
        _drop(json, (one) => _isCard(one, id) || one['creation_id'] == id || _shows(one, id));
      case ['feed', final id, 'comments', 'who']:
        _toCard(json, id, (one) => one['who_comments'] = body['who_comments']);
      case ['feed', final id, 'comments']:
        _say(json, id);
      case ['users', 'me', 'profile', 'avatar']:
        _toMe(json, {'avatar': body['avatar'] ?? KeptRules.addressOf('${act.id}-0', small: true)});
      case ['users', 'me', 'profile']:
        _toMe(json, body);
      case ['notifications', 'read']:
        _read(json, body);
      case ['notifications', 'settings'] when _isAbout('notifications/settings/'):
        (json as Json?)?.addAll(body);
      case ['notifications', 'writing'] when _isAbout('notifications/writing/'):
        if (json is! Json) return;
        for (final name in const ['enabled', 'time', 'days', 'unless_written']) {
          json[name] = body[name];
        }
        json['next_at'] = null; // the server tells
      case ['live', 'planned'] when _isAbout('live/planned/') && json is List:
        _plan(json, body);
      case ['live', 'planned', final id]:
        _drop(json, (one) => one['id'] == id);
      case ['live', 'planned', final id, 'remind']:
        _all(json, (one) {
          if (one['id'] == id && one.containsKey('reminded')) _turn(one, 'reminded', 'waiting');
        });
      case ['live', final id, 'report']:
        _drop(json, (one) => one['id'] == id || one['live_session_id'] == id);
      case ['live', _, 'updates', final id]:
        _drop(json, (one) => one['id'] == id);
      case ['live', final id, final how && ('finish' || 'cancel')]:
        _end(json, id, finished: how == 'finish', visibility: body['visibility']);
      case ['live', final id]:
        _all(json, (one) {
          if (one['id'] == id && one.containsKey('is_live')) {
            for (final MapEntry(:key, :value) in body.entries) {
              if (one.containsKey(key)) one[key] = value;
            }
          } else if (one['live_session_id'] == id && body['status'] != null) {
            if (one.containsKey('live_status')) one['live_status'] = body['status'];
          }
        });
      case ['people', 'guests', final item] when _isAbout('people/guests/$item/'):
        if (json is Json) _choose(json, body);
      case ['people', 'circles'] when _isAbout('people/circles/') && json is List:
        _onlyIf(json, true, (one) => one['id'] == body['id'], () {
          final circle = <String, Object?>{'id': body['id'], 'count': 0, 'people': <Object?>[]};
          _regroup(circle, body);
          return circle;
        });
        _byName(json);
      case ['people', 'circles', final id]:
        if (!on && _isAbout('people/circles/') && json is List) {
          json.removeWhere((one) => (one! as Json)['id'] == id);
        }
        _all(json, (one) {
          if (on && one['id'] == id && one.containsKey('people')) _regroup(one, body);
        });
        if (_isAbout('people/circles/') && json is List) _byName(json);
      case ['journal', 'made', final id, 'report']:
        _drop(json, (one) => one['id'] == id);
      case ['journal', 'made']:
        _show(json, body);
    }
  }

  // ---------------------------------------------------------------------- how it's done ----

  /// Every map in it, from the outside in.
  void _all(Object? json, void Function(Json) change) {
    if (json is List) {
      for (final one in json) {
        _all(one, change);
      }
    } else if (json is Json) {
      change(json);
      for (final one in json.values.toList()) {
        if (one is Map || one is List) _all(one, change);
      }
    }
  }

  /// Out of every list.
  void _drop(Object? json, bool Function(Json) gone) {
    if (json is List) {
      json.removeWhere((one) => one is Json && gone(one));
      for (final one in json) {
        _drop(one, gone);
      }
    } else if (json is Json) {
      for (final one in json.values) {
        if (one is Map || one is List) _drop(one, gone);
      }
    }
  }

  /// As the server lists groups.
  static void _byName(List<Object?> circles) {
    String name(Object? one) => '${(one! as Json)['name']}'.toLowerCase();
    circles.sort((one, other) => name(one).compareTo(name(other)));
  }

  /// Somebody as they were seen last.
  Json _person(Object? handle) =>
      answers._find((one) => one['handle'] == handle && one.containsKey('avatar')) ??
      {'handle': handle, 'name': '$handle', 'avatar': null};

  void _choose(Json guests, Json body) {
    final (asking, letIn) = (
      guests['asking']! as List<Object?>,
      guests['let_in']! as List<Object?>,
    );
    bool isOne(Object? one, Object? handle) => (one! as Json)['handle'] == handle;
    final more = {
      if (body['add_all'] == true)
        for (final one in asking) (one! as Json)['handle'],
      ...body['add'] as List? ?? const [],
    };
    for (final handle in more) {
      final asked = asking.where((one) => isOne(one, handle)).firstOrNull;
      if (asked != null) {
        asking.remove(asked);
        _count(guests, 'asking_count', -1);
      }
      if (letIn.any((one) => isOne(one, handle))) continue;
      letIn.insert(0, asked ?? _person(handle));
      _count(guests, 'let_in_count', 1);
    }
    for (final handle in body['take_off'] as List? ?? const []) {
      for (final (list, count) in [(asking, 'asking_count'), (letIn, 'let_in_count')]) {
        final before = list.length;
        list.removeWhere((one) => isOne(one, handle));
        if (list.length < before) _count(guests, count, -1);
      }
    }
  }

  void _regroup(Json circle, Json body) {
    final people = circle['people']! as List<Object?>;
    if (body['name'] case final name?) circle['name'] = name;
    bool isOne(Object? one, Object? handle) => (one! as Json)['handle'] == handle;
    for (final handle in body['take_off'] as List? ?? const []) {
      final before = people.length;
      people.removeWhere((one) => isOne(one, handle));
      if (people.length < before) _count(circle, 'count', -1);
    }
    for (final handle in body['add'] as List? ?? const []) {
      if (people.any((one) => isOne(one, handle))) continue;
      people.add({'is_following': false, 'follows_me': false, ..._person(handle)});
      _count(circle, 'count', 1);
    }
  }

  void _toCard(Object? json, String id, void Function(Json) change) => _all(json, (one) {
    if (_isCard(one, id)) change(one);
  });

  void _turn(Json one, String flag, String count) {
    if (one[flag] == on) return;
    one[flag] = on;
    if (one.containsKey(count)) _count(one, count, on ? 1 : -1);
  }

  static void _count(Json one, String count, int by) =>
      one[count] = math.max(0, (one[count] as int? ?? 0) + by);

  /// In [list] at its top, or not in it.
  static void _onlyIf(
    List<Object?> list,
    bool there,
    bool Function(Json) isIt,
    Json? Function() make,
  ) {
    if (!there) return list.removeWhere((one) => isIt(one! as Json));
    if (list.any((one) => isIt(one! as Json))) return;
    if (make() case final one?) list.insert(0, one);
  }

  /// Whose it is, or who it is.
  static Object? _whose(Json one) => switch (one) {
    {'author': {'handle': final handle}} || {'actor': {'handle': final handle}} => handle,
    _ => one['handle'],
  };

  static bool _shows(Json one, String id) => switch (one) {
    {'creation': {'id': final shown}} => shown == id,
    _ => false,
  };

  void _stick(List<Object?> stickers, String name) {
    final at = stickers.indexWhere((one) => (one! as Json)['sticker'] == name);
    if (at < 0) {
      if (on) stickers.add({'sticker': name, 'count': 1, 'mine': true});
      return;
    }
    final one = stickers[at]! as Json;
    if (one['mine'] == on) return;
    one['mine'] = on;
    _count(one, 'count', on ? 1 : -1);
    if (one['count'] == 0) stickers.removeAt(at);
  }

  void _block(Object? json, String handle) {
    if (_isAbout('feed/authors/blocked/')) {
      _onlyIf(json! as List, on, (one) => one['handle'] == handle, () {
        final one = answers._find((one) => one['handle'] == handle && one.containsKey('avatar'));
        if (one == null || asked.queryParameters.containsKey('q')) return null;
        return {'handle': handle, 'name': one['name'], 'avatar': one['avatar']};
      });
    } else if (on && !_isAbout('notifications/')) {
      _drop(json, (one) => _whose(one) == handle);
      _all(json, (one) {
        if (one['handle'] == handle && one.containsKey('is_following')) {
          one['is_following'] = one['live_bell'] = false;
        }
      });
    }
  }

  // ------------------------------------------------------------------------ comments ----

  /// One that waits is shown by the conversation itself; here it only counts.
  void _say(Object? json, String item) {
    final parent = act.body['parent_id'];
    if (parent == null) {
      _toCard(json, item, (one) => _count(one, 'comment_count', 1));
    } else {
      _all(json, (one) {
        if (one['id'] == parent && one.containsKey('reply_count')) _count(one, 'reply_count', 1);
      });
    }
    final said = act.errand?.more['said'];
    if (said is! Json || !_isAbout('feed/$item/comments/') || json is! Json) return;
    final asks = asked.queryParameters, rows = json['results']! as List;
    if (asks['parent'] != parent || asks['hidden'] == 'true') return;
    if (parent == null ? asks.containsKey('cursor') : json['next'] != null) return;
    if (rows.any((one) => (one as Json)['id'] == said['id'])) return;
    rows.insert(parent == null ? 0 : rows.length, Answers._copy(said));
  }

  void _toComment(Object? json, String id, String? what) {
    bool isIt(Json one) => one['id'] == id && one.containsKey('reply_count');
    void toIt(void Function(Json) change) => _all(json, (one) {
      if (isIt(one)) change(one);
    });
    switch (what) {
      case 'like':
        toIt((one) => _turn(one, 'liked', 'like_count'));
      case 'pin':
        if (on) {
          _all(json, (one) {
            if (one.containsKey('pinned')) one['pinned'] = false;
          });
        }
        toIt((one) => one['pinned'] = on);
      case 'hide':
        toIt((one) => one['hidden'] = on);
        final hiddenOnes = asked.queryParameters['hidden'] == 'true';
        if (hiddenOnes != on) _leave(json, id, isIt);
        _lessOf(json, on ? -1 : 1);
      case 'report':
        _leave(json, id, isIt);
        _lessOf(json, -1);
      case null when act.method == 'PATCH':
        toIt((one) {
          one['text'] = act.body['text'];
          one['edited_at'] = act.at.toUtc().toIso8601String();
        });
      case null:
        // Its place stays for what was said under it.
        var stays = false;
        toIt((one) {
          if (one['reply_count'] == 0) return;
          stays = true;
          one.addAll({'deleted': true, 'text': '', 'photos': <Object?>[], 'pinned': false});
          one.addAll({'liked': false, 'like_count': 0, 'editable_until': null});
        });
        if (!stays) _leave(json, id, isIt);
        _lessOf(json, -1);
    }
  }

  /// It's no longer among the others, nor counted by what it was said to.
  void _leave(Object? json, String id, bool Function(Json) isIt) {
    Object? parent;
    _all(json, (one) {
      if (isIt(one)) parent = one['parent_id'];
    });
    _drop(json, isIt);
    if (parent == null) return;
    _all(json, (one) {
      if (one['id'] == parent && one.containsKey('reply_count')) _count(one, 'reply_count', -1);
    });
  }

  /// The bubble under a creation counts what's said about it, not the answers to that.
  void _lessOf(Object? json, int by) {
    if (act.errand?.more case {'item': final String item, 'top': true}) {
      _toCard(json, item, (one) => _count(one, 'comment_count', by));
    }
  }

  // ----------------------------------------------------------------------- about me ----

  /// What I show of my things, and which of it comes first.
  void _arrange(Object? json) {
    final more = act.errand?.more ?? const {}, me = answers._me;
    if (me == null || json is! Json) return;
    final things = ((more['things'] as Map?) ?? const {}).cast<String, Json>();
    List<String> those(String name) => ((more[name] as List?) ?? const []).cast<String>();
    final (shown, gone) = (those('shown'), those('gone'));
    List<Object?> tagsOf(String id) => (things[id]?['tags'] as List?) ?? const [];
    if (_isAbout('feed/drawer/')) {
      if (asked.queryParameters['author'] != me) return;
      final rows = json['results']! as List<Object?>, tag = asked.queryParameters['tag'];
      rows.removeWhere((one) => gone.contains((one! as Json)['id']));
      if (asked.queryParameters.containsKey('cursor')) return;
      final here = {for (final one in rows) (one! as Json)['id']};
      rows.insertAll(0, [
        for (final id in shown)
          if (!here.contains(id) && (tag == null || tagsOf(id).contains(tag)))
            Answers._copy(things[id]),
      ]);
    } else if (_isAbout('feed/authors/$me/')) {
      _count(json, 'drawer', shown.length - gone.length);
      final (tags, first) = (
        (json['drawer_tags'] as List? ?? const []).cast<Json>().toList(),
        (json['favorites'] as List? ?? const []).cast<Json>().toList(),
      );
      for (final (ids, by) in [(shown, 1), (gone, -1)]) {
        for (final tag in ids.expand(tagsOf)) {
          final its = tags.where((one) => one['name'] == tag).firstOrNull;
          its == null
              ? tags.add({'name': tag, 'count': math.max(0, by)})
              : _count(its, 'count', by);
        }
      }
      json['drawer_tags'] = [
        for (final one in tags)
          if (one['count'] != 0) one,
      ];
      final known = {for (final one in first) one['id']: one};
      json['favorites'] = [
        for (final id in (act.body['favorites'] as List?) ?? known.keys)
          if (!gone.contains(id)) ?known[id] ?? Answers._copy(things[id]),
      ];
    }
  }

  void _toMe(Object? json, Json body) {
    final before = act.errand?.more['was'] ?? answers._me;
    final now = {
      for (final name in const ['handle', 'name', 'bio', 'web_page', 'who_comments', 'avatar'])
        if (body.containsKey(name)) name: body[name],
    };
    if (_isAbout('users/me/profile/')) {
      final me = json! as Json;
      if ((me['web_url'], now['handle']) case (final String url, final String handle)) {
        me['web_url'] = url.replaceFirst('@${me['handle']}', '@$handle');
      }
      me.addAll(now);
    } else if (_isAbout('users/me/')) {
      if (now['name'] case final name?) (json! as Json)['name'] = name;
    } else if (before != null) {
      _all(json, (one) {
        if (one['handle'] != before || !one.containsKey('avatar')) return;
        for (final MapEntry(:key, :value) in now.entries) {
          if (one.containsKey(key)) one[key] = value;
        }
      });
    }
  }

  void _read(Object? json, Json body) {
    final ids = body['ids'] as List?, module = body['module'];
    if (_isAbout('notifications/unread-count/')) {
      final all = json! as Json, rows = all['modules']! as List;
      if (ids == null) {
        if (module == null) {
          rows.clear();
          all['count'] = 0;
        } else {
          final its = rows.where((row) => (row as Json)['module'] == module);
          _count(all, 'count', -its.fold(0, (sum, row) => sum + ((row as Json)['count']! as int)));
          rows.removeWhere((row) => (row as Json)['module'] == module);
        }
        return;
      }
      // Those that were read already don't count.
      for (final id in ids) {
        final one = answers._find((one) => one['id'] == id && one.containsKey('read'));
        if (one?['read'] == true) continue;
        _count(all, 'count', -1);
        for (final row in rows.cast<Json>()) {
          if (row['module'] == one?['module']) _count(row, 'count', -1);
        }
      }
      rows.removeWhere((row) => (row as Json)['count'] == 0);
    } else if (_isAbout('notifications/')) {
      bool isRead(Json one) =>
          ids?.contains(one['id']) ?? (module == null || one['module'] == module);
      _all(json, (one) {
        if (one.containsKey('read') && isRead(one)) one['read'] = true;
      });
      if (asked.queryParameters['unread'] == 'true') _drop(json, (one) => one['read'] == true);
    }
  }

  // --------------------------------------------------------------------------- live ----

  void _plan(List<Object?> planned, Json body) {
    final module = asked.queryParameters['module'];
    if (module != null && module != body['module']) return;
    if (planned.any((one) => (one! as Json)['id'] == body['id'])) return;
    planned
      ..add({
        'id': body['id'],
        'author': answers.me(_since),
        'module': body['module'],
        'name': body['name'],
        'starts_at': body['starts_at'],
        'mine': true,
        'waiting': 0,
        'reminded': false,
      })
      ..sort((a, b) => _starts(a).compareTo(_starts(b)));
  }

  static DateTime _starts(Object? one) => DateTime.parse((one! as Json)['starts_at']! as String);

  void _end(Object? json, String id, {required bool finished, Object? visibility}) {
    if (asked.queryParameters['state'] == 'now') return _drop(json, (one) => one['id'] == id);
    _all(json, (one) {
      if (one['id'] == id && one.containsKey('is_live')) {
        one.addAll({'is_live': false, 'finished': finished, 'watching': 0});
        one['ended_at'] = act.at.toUtc().toIso8601String();
        if (visibility != null) one['visibility'] = visibility;
      } else if (one['live_session_id'] == id && one.containsKey('is_live')) {
        one['is_live'] = false;
      }
    });
  }

  // --------------------------------------------------------------------- made by myself ----

  void _show(Object? json, Json body) {
    final key = body['key'], usable = body['usable'];
    final things = json is Json ? json['things'] : null;
    if (things is! List) return;
    final whose = asked.queryParameters['handle'];
    if (_isAbout('journal/made/') && whose != null && whose != answers._me) return;
    if (usable == null) return things.removeWhere((one) => (one! as Json)['key'] == key);
    var known = false;
    for (final one in things.cast<Json>()) {
      if (one['key'] != key) continue;
      one['usable'] = usable;
      known = true;
    }
    if (!known && _isAbout('journal/made/shown/')) {
      things.insert(0, {'id': '', 'key': key, 'usable': usable, 'times': 0});
    }
  }
}
