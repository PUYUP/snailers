import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/app_config.dart';
import '../../core/network/api_errors.dart';
import '../../core/network/api_providers.dart';
import '../../core/network/once_more.dart';
import '../../core/network/photo_upload.dart';
import '../../core/phone.dart';
import '../../core/uuid.dart';
import '../../i18n/tr.dart';
import '../canvas/journal_sync.dart' show accountOf;
import '../collection/application/collection_providers.dart' show refreshCollection;
import '../live/application/live_outbox.dart' show liveOutboxProvider;
import 'answers.dart';
import 'errand.dart';
import 'errand_gate.dart';
import 'errand_rules.dart';
import 'kept_pictures.dart';
import 'kept_rules.dart';
import 'kept_stats.dart';
import 'kept_store.dart';
import 'kept_transport.dart' show Asking;
import '../../core/network/line.dart';
import '../../core/json.dart';

/// [runSnailog] gives the device's own. Without one every question goes to the server.
final openKeptProvider = Provider<OpenKept?>((_) => null);

/// Gets a picture from the net.
final pictureFromNetProvider = Provider<Future<Uint8List> Function(String url)>((ref) {
  final net = Dio(
    BaseOptions(
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
      responseType: ResponseType.bytes,
    ),
  )..httpClientAdapter = sharedLine;
  return (url) async => (await net.get<List<int>>(url)).data! as Uint8List;
});

/// How it is with the collection right now.
@immutable
class KeptNow {
  const KeptNow({
    this.offline = false,
    this.sending = false,
    this.whole = false,
    this.acts = const [],
    this.stock,
    this.fetching = false,
  });

  /// The server can't be reached: what's shown is what the phone keeps.
  final bool offline;

  /// What was done without a connection is on its way.
  final bool sending;

  /// There's a copy to go on with when the connection goes.
  final bool whole;

  /// What the server has yet to hear, in the order it was done in; also what it didn't take.
  final List<KeptAct> acts;

  /// How much of it is here; null until somebody wanted to know ([KeptCollection.count]).
  final KeptStock? stock;

  /// Small pictures are coming in.
  final bool fetching;

  int get waiting => acts.where((act) => act.waiting).length;

  Iterable<KeptAct> get refused => acts.where((act) => act.refused != null);

  /// Whether there's something to say about it.
  bool get isQuiet => !offline && acts.isEmpty;

  /// Whether something about this item waits to be sent.
  bool waitsFor(String item) => acts.any((act) => act.waiting && act.items.containsKey(item));

  KeptNow but({
    bool? offline,
    bool? sending,
    bool? whole,
    List<KeptAct>? acts,
    KeptStock? stock,
    bool? fetching,
  }) => KeptNow(
    offline: offline ?? this.offline,
    sending: sending ?? this.sending,
    whole: whole ?? this.whole,
    acts: acts ?? this.acts,
    stock: stock ?? this.stock,
    fetching: fetching ?? this.fetching,
  );
}

/// What became of something that isn't about the collection ([KeptCollection.errand]).
enum HeardHow { told, refused, letGo }

typedef Heard = ({KeptAct act, HeardHow how, Object? answer});

/// The collection goes on without a connection. While there is one the server answers, and a
/// copy follows it here. When it's gone the copy answers, and what's done is done to the copy
/// ([KeptRules]) and told to the server later, one after the other.
///
/// Until everything is told the copy keeps answering: the server doesn't know all of it yet.
///
/// All the rest that can be done ([ErrandRules]) waits in the same line, and what the server said
/// before ([Answers]) is shown with that done to it.
class KeptCollection extends Notifier<KeptNow> {
  static const _path = '/api/v1/collection/';

  /// A moment after a change, for the next ones to come along.
  static const _soon = Duration(milliseconds: 1500);

  /// After the first page is there: it matters more.
  static const _first = Duration(seconds: 4);
  static const _fresh = Duration(minutes: 1);

  /// Who waits longer than this for a page has no connection to speak of.
  @visibleForTesting
  static var patience = const Duration(seconds: 8);

  /// What the server falls over this often is put aside, for the others to go on.
  static const _mostTries = 5;

  KeptStore? _store;
  Future<void>? _opening;

  /// Whatever was begun for an account that isn't here any more ends by itself.
  int _turn = 0;

  KeptMark? _mark;
  KeptRows? _rows;
  KeptRules? _rules;
  List<KeptAct> _acts = const [];

  /// What the server said about everything else.
  Answers _known = Answers();

  /// Those the server can't know of: nobody tried to tell it.
  final _unheard = <int>{};

  /// The one it's being told right now.
  int? _telling;

  /// Those that wait for something else than a connection.
  final _held = <int>{};
  final _heard = StreamController<Heard>.broadcast(sync: true);

  Timer? _next;
  DateTime _tried = DateTime(0), _done = DateTime(0);
  int _failed = 0;
  bool _again = false, _away = false;

  /// The last answer came later than anybody waits for one.
  bool _slow = false;
  Future<void>? _running;

  Dio get _server => ref.read(apiDioProvider);

  /// What the server says to what it's told later, and what becomes of that.
  Stream<Heard> get heard => _heard.stream;

  /// Whether it's kept at all on this device.
  bool get isOn => ref.read(openKeptProvider) != null;

  /// Whether what's done now can wait here for a connection.
  Future<bool> keeps() async {
    await _opening;
    return _store != null;
  }

  @override
  KeptNow build() {
    ref.onDispose(_close);
    return const KeptNow();
  }

  // ----------------------------------------------------------------- coming and going ----

  /// Someone is signed in, or came back to the app.
  Future<void> start() async {
    final open = ref.read(openKeptProvider);
    if (open == null) return;
    _away = false;
    if (_store == null) await (_opening ??= _open(open, ++_turn));
    if (_store == null || _away) return;
    if (_acts.any((act) => act.refused == null) || state.offline) {
      _in(Duration.zero);
    } else if (DateTime.now().difference(_done) > _fresh) {
      _in(_first);
    }
  }

  Future<void> _open(OpenKept open, int turn) async {
    KeptStore? store;
    try {
      final account = await accountOf(ref.read(tokenStorageProvider));
      final opened = account == null ? null : await open(account);
      if (opened != null) {
        final (mark, acts) = (await opened.mark(), await opened.acts());
        final mine = await opened.note(_mine);
        // A phone that needs room may have thrown them away.
        final some = mark == null || !mark.pictures || (await opened.pictures.names()).isNotEmpty;
        if (turn != _turn || !ref.mounted) return;
        _store = store = opened;
        _mark = some ? mark : mark.withPictures(all: false);
        _acts = acts;
        if (mine != null) _known.remember(mine);
        _show();
      }
    } on Object catch (error) {
      debugPrint('kept: $error');
    } finally {
      // Another time, then.
      if (store == null && turn == _turn) _opening = null;
    }
  }

  /// The app isn't looked at any more.
  void pause() {
    _away = true;
    _next?.cancel();
  }

  /// Signed out. What the server has yet to hear stays for when they're back; without that
  /// nothing of theirs does.
  Future<void> signedOut({bool forGood = false}) async {
    final store = _store, waits = _acts.any((act) => !act.sent);
    _close();
    if (ref.mounted) state = const KeptNow();
    if (store == null || (waits && !forGood)) return;
    try {
      await store.clear();
    } on Object catch (error) {
      debugPrint('kept: $error');
    }
  }

  void _close() {
    _turn++;
    _next?.cancel();
    _next = null;
    _store = null;
    _opening = null;
    _mark = null;
    _rows = null;
    _rules = null;
    _acts = const [];
    _known = Answers();
    _unheard.clear();
    _held.clear();
    _telling = null;
    _failed = 0;
    _done = _tried = DateTime(0);
  }

  void _show({bool? offline, bool? sending}) {
    if (!ref.mounted) return;
    state = state.but(
      offline: offline,
      sending: sending,
      whole: _mark != null,
      acts: [
        for (final act in _acts)
          if (!act.sent) act,
      ],
    );
  }

  // ----------------------------------------------------------------------- asking ----

  /// Of the collection. What else there is to tell has nothing to do with the copy.
  bool get _waits => _acts.any((act) => act.waiting && act.isOfCollection);

  bool get _anyWaits => _acts.any((act) => act.waiting);

  Iterable<KeptAct> get _errands => [
    for (final act in _acts)
      if (act.waiting && !act.isOfCollection) act,
  ];

  /// Those that change what the server said about everything else.
  Iterable<KeptAct> get _since => [
    for (final act in _acts)
      if (act.waiting && act.errand != null) act,
  ];

  /// The copy knows better than the server, or is all there is.
  bool get _answers => _mark != null && (state.offline || _waits);

  /// What's asked for: by the server, or from here when it can't be reached. [ask] asks it.
  Future<Response<dynamic>> read(
    String path,
    Json query,
    Future<Response<dynamic>> Function() ask,
  ) async {
    await _opening;
    if (_answers) {
      if (state.offline) _knock();
      final said = await _look(path, query);
      if (said.status == 200) return _response(path, said);
      // Something this phone hasn't heard of yet.
      if (state.offline) throw _noConnection(path);
      return ask();
    }
    if (_mark == null) return ask();
    try {
      return await patiently(ask());
    } on DioException catch (error) {
      if (_mark == null || !mayPass(error)) rethrow;
      lost();
      final said = await _look(path, query);
      if (said.status != 200) rethrow;
      return _response(path, said);
    }
  }

  /// With something else to show nobody waits for long.
  static Future<T> patiently<T>(Future<T> asked) => asked.timeout(
    patience,
    onTimeout: () {
      asked.ignore();
      throw DioException.connectionTimeout(timeout: patience, requestOptions: RequestOptions());
    },
  );

  Future<Said> _look(String path, Json query) async {
    final rules = await _load();
    return rules.read(path, query, now: _now, happened: _store!.happened);
  }

  static Response<dynamic> _response(String path, Said said) => Response<dynamic>(
    // As it comes over the line: nobody can write in what's kept.
    data: said.body == null ? null : copyOfJson(said.body),
    statusCode: said.status,
    requestOptions: RequestOptions(path: path),
  );

  static DioException _noConnection(String path) => DioException.connectionError(
    requestOptions: RequestOptions(path: path),
    reason: 'It isn’t on this phone.',
  );

  /// By the clock of the server, as far as it's known.
  DateTime get _now => DateTime.now().toUtc().add(_mark?.ahead ?? Duration.zero);

  /// What the copy says to this, whether there's a connection or not; null when it can't say.
  Future<Object?> look(String path, Json query) async {
    await _opening;
    if (_mark == null) return null;
    if (state.offline) _knock();
    final said = await _look(path, query);
    return said.status == 200 ? said.body : null;
  }

  /// What "My stats" says by the copy, whether there's a connection or not; null without one.
  Future<Json?> addUp(
    Json query, {
    required bool everything,
    Iterable<PageTime> pages = const [],
  }) async {
    await _opening;
    if (_mark == null) return null;
    return statsOf(await _load(), query, now: _now, everything: everything, pages: pages);
  }

  /// The server can't be asked, or doesn't know yet of all that was done here.
  bool get knowsBetter => _answers;

  /// What's asked of the server besides the collection: as it says it now, or said it last when
  /// it can't be reached. What was done here since is done to it either way.
  Future<Response<dynamic>> asked(
    String path,
    Json query,
    Future<Response<dynamic>> Function() ask,
  ) async {
    await _opening;
    if (_store == null) return ask();
    final name = Answers.nameOf(path, query), turn = _turn;
    Response<dynamic>? before() => switch (_known.of(name, _since)) {
      null => null,
      final json => Response<dynamic>(
        data: json,
        statusCode: 200,
        requestOptions: RequestOptions(path: path),
      ),
    };
    final known = before();
    if (known != null && state.offline) {
      _knock();
      return known;
    }
    final at = _known.asks();
    try {
      // Who has nothing to look at meanwhile waits as long as it takes.
      final answer = await (known == null ? ask() : patiently(ask()));
      if (turn != _turn) return answer;
      if (state.offline) _knock(); // there's a connection after all
      answer.data = _known.take(name, answer.data, at, _since);
      if (_known.isMine(name)) _keepMine();
      return answer;
    } on DioException catch (error) {
      if (turn != _turn || !mayPass(error)) rethrow;
      lost();
      return before() ?? (throw error);
    }
  }

  static const _mine = 'mine';
  bool _keeping = false, _keepAgain = false;

  /// For when the app is opened without a connection.
  void _keepMine() {
    _keepAgain = _keeping;
    if (_keeping) return;
    _keeping = true;
    unawaited(
      remember(_mine, _known.mine()).whenComplete(() {
        _keeping = false;
        if (_keepAgain) _keepMine();
      }),
    );
  }

  /// Something of this account to show when the server can't be reached.
  Future<void> remember(String name, Json what) async {
    try {
      await _store?.writeNote(name, what);
    } on Object catch (error) {
      debugPrint('kept: $error');
    }
  }

  Future<Json?> remembered(String name) async {
    await _opening;
    return _store?.note(name);
  }

  // ------------------------------------------------------------------------ doing ----

  /// Something that's done: by the server, or here when it can't be reached. [tell] tells it,
  /// with what it's given and under this name.
  Future<Response<dynamic>> write(
    String method,
    String path,
    Json body,
    Future<Response<dynamic>> Function(Json body, String? name) tell, {
    String? name,
  }) async {
    await _opening;
    // Without a copy it can only be tried, and tried again as it is.
    if (_mark == null) return tell(body, name);
    final named = KeptRules.withIds(method, path, body), called = name ?? newUuid();
    return _wherever(method, path, named, called, () => patiently(tell(named, called)));
  }

  /// Something that's done and isn't about the collection. [tell] tells the server; when it can't
  /// be reached that waits, and this gives null: it's as good as done. What the server says
  /// later: [heard].
  ///
  /// With [photos] the request comes after sending those, so it has to be given ([request]).
  /// [waits]: something else has to get there first ([errandGateProvider]).
  Future<T?> errand<T>(
    Errand what,
    Future<T> Function() tell, {
    ({String method, String path, Json body})? request,
    List<PreparedPhoto> photos = const [],
    bool waits = false,
  }) async {
    await _opening;
    if (_store == null) return tell();
    // What's done with the same thing goes behind what waits already.
    bool mustWait(String path, Json body) {
      if (waits || state.offline) return true;
      final about = ErrandRules.about(path, body);
      return _errands.any((act) => ErrandRules.about(act.path, act.body).any(about.contains));
    }

    final asking = Asking(mustWait);
    if (request == null || !mustWait(request.path, request.body)) {
      try {
        final answer = await asking.during(tell);
        if (asking.told case (:final method, :final path, :final body, :final name)) {
          _known.told(_act(method, path, body, name, errand: what), asking.answer);
          _keepMine();
          if (what.kind == ErrandKind.wish) changed();
        }
        return answer;
      } on DioException catch (error) {
        if (!mayPass(error) || (asking.told ?? request) == null) rethrow;
        if (asking.wentOut || asking.told == null) lost();
        if (OnceMore.neverLeft(error)) asking.wentOut = false;
      }
    }
    final (method, path, body, name) = switch ((request, asking.told)) {
      (final given?, final told) => (given.method, given.path, given.body, told?.name ?? newUuid()),
      (_, final told) => (told!.method, told.path, told.body, told.name),
    };
    for (final part in ErrandRules.apart(path, body)) {
      await _wait(
        _act(method, path, part, name, errand: what, photos: photos),
        photos: photos,
        wentOut: asking.wentOut,
      );
    }
    return null;
  }

  /// It waits with the others, or takes the place of one of them ([ErrandRules.join]).
  Future<void> _wait(
    KeptAct act, {
    required List<PreparedPhoto> photos,
    required bool wentOut,
  }) async {
    final store = _store;
    if (store == null) return;
    final (:gone, :changed, act: left) = ErrandRules.join(act, [
      for (final one in _acts)
        if (!one.isOfCollection && !one.sent && one.number != _telling) one,
    ], unheard: (one) => _unheard.contains(one.number));
    final before = _acts;
    if (!wentOut) _unheard.add(act.number);
    _acts = [
      for (final one in _acts)
        if (!gone.contains(one.number))
          changed.where((other) => other.number == one.number).firstOrNull ?? one,
      ?left,
    ];
    try {
      if (left != null) {
        await store.keep(left, photos: [for (final one in photos) (one.photo, one.thumbnail)]);
      }
      for (final one in changed) {
        await store.keep(one);
      }
    } on Object catch (error) {
      debugPrint('kept: $error');
      _acts = before; // then it didn't happen
      throw const NotKept();
    }
    for (final one in before) {
      if (gone.contains(one.number)) await store.forget(one);
    }
    _show();
    state.offline ? _knock() : _in(Duration.zero);
  }

  /// The same with a photo, which goes its own way to the storage.
  Future<Response<dynamic>> addPhoto(String item, PreparedPhoto photo, {String? caption}) async {
    await _opening;
    final path = '${_path}items/$item/photos/', called = newUuid();
    final body = KeptRules.withIds('POST', path, {'caption': ?caption});
    return _wherever(
      'POST',
      path,
      body,
      called,
      () => _tellPhoto(path, body, photo, called),
      photo: photo,
    );
  }

  /// Done by the server ([there]), or here.
  Future<Response<dynamic>> _wherever(
    String method,
    String path,
    Json body,
    String called,
    Future<Response<dynamic>> Function() there, {
    PreparedPhoto? photo,
  }) async {
    final here = _answers;
    if (here) {
      if (await _keep(method, path, body, called, photo: photo) case final done?) return done;
      // About something this phone hasn't heard of yet: only the server knows it.
      if (state.offline) throw _noConnection(path);
    }
    try {
      final answer = await there();
      await _note(method, path, body, called, photo: photo);
      return answer;
    } on DioException catch (error) {
      if (_mark == null || !mayPass(error)) rethrow;
      lost();
      if (here) rethrow;
      if (await _keep(method, path, body, called, photo: photo) case final done?) return done;
      rethrow;
    }
  }

  Future<Response<dynamic>> _tellPhoto(
    String path,
    Json body,
    PreparedPhoto photo,
    String called,
  ) async {
    final answer = await _tell('POST', path, {
      ...body,
      'photo': await ref.read(photoUploaderProvider).send(photo),
    }, called);
    // It came from here: no need to get it again.
    if (answer.data case {'image': final String big, 'thumbnail': final String small}) {
      final pictures = _store?.pictures;
      for (final (url, bytes) in [(big, photo.photo), (small, photo.thumbnail)]) {
        if (KeptPictures.nameOf(url) case final name?) await pictures?.put(name, bytes);
      }
    }
    return answer;
  }

  Future<Response<dynamic>> _tell(String method, String path, Json body, String called) =>
      _server.request<dynamic>(
        path,
        data: method == 'DELETE' ? null : jsonEncode(body),
        options: Options(
          method: method,
          contentType: Headers.jsonContentType,
          headers: {if (method == 'POST') OnceMore.name: called},
        ),
      );

  /// The server did it. The copy hears so in a moment; what's done until then may be about it,
  /// also when the connection goes right now.
  Future<void> _note(
    String method,
    String path,
    Json body,
    String called, {
    PreparedPhoto? photo,
  }) async {
    final store = _store;
    if (store == null) return;
    final act = _act(method, path, body, called, photos: [?photo]).but(sent: true);
    _acts = [..._acts, act];
    _rules = null;
    try {
      await store.keep(act, photos: [if (photo != null) (photo.photo, photo.thumbnail)]);
    } on Object catch (error) {
      debugPrint('kept: $error'); // the server has it, that's what counts
    }
    changed();
  }

  KeptAct _act(
    String method,
    String path,
    Json body,
    String called, {
    List<PreparedPhoto> photos = const [],
    Errand? errand,
  }) {
    final at = _now;
    return KeptAct(
      number: math.max((_acts.lastOrNull?.number ?? 0) + 1, at.microsecondsSinceEpoch),
      id: called,
      at: at,
      method: method,
      path: path,
      body: body,
      errand: errand,
      photos: [for (final photo in photos) photo.aspectRatio],
    );
  }

  /// Done here, and written down for the server before anybody is told that it worked. Null when
  /// it's about something that isn't here.
  Future<Response<dynamic>?> _keep(
    String method,
    String path,
    Json body,
    String called, {
    PreparedPhoto? photo,
  }) async {
    final rules = await _load(), store = _store!;
    final plain = _act(method, path, body, called, photos: [?photo]);
    final said = rules.write(
      method,
      path,
      body,
      now: plain.at,
      aspectRatio: photo?.aspectRatio ?? 1,
    );
    if (said.status == 404) return null;
    if (!said.worked) {
      final answer = _response(path, said);
      throw DioException.badResponse(
        statusCode: said.status,
        requestOptions: answer.requestOptions,
        response: answer,
      );
    }
    final event = rules.lately.firstOrNull;
    final errand = path == '${_path}items/drawer/' ? _drawer(body, rules) : null;
    if (event == null && errand == null) return _response(path, said); // it was like that already
    final act = plain.but(
      items: {for (final id in rules.touched) id: '${rules.item(id)?['name'] ?? ''}'},
      event: errand != null || event == null ? null : {...event, 'thumbnail': null},
      errand: errand,
    );
    _acts = [..._acts, act];
    try {
      await store.keep(act, photos: [if (photo != null) (photo.photo, photo.thumbnail)]);
    } on Object catch (error) {
      debugPrint('kept: $error');
      // Then it didn't happen.
      _acts = [
        for (final other in _acts)
          if (other.number != act.number) other,
      ];
      _rules = null;
      throw const NotKept();
    }
    _show();
    state.offline ? _knock() : _in(Duration.zero);
    return _response(path, said);
  }

  /// What others see of my things from now on, with what my page needs to show it so.
  static Errand _drawer(Json body, KeptRules rules) {
    List<String> those(String name) => ((body[name] as List?) ?? const []).cast<String>();
    final names = [
      for (final id in {...those('add'), ...those('remove'), ...those('favorites')})
        '${rules.item(id)?['name'] ?? ''}',
    ];
    return Errand(
      ErrandKind.drawer,
      about: [names.take(3).join(', '), if (names.length > 3) '+${names.length - 3}'].join(' '),
      more: {
        'things': {
          for (final id in {...those('add'), ...those('remove'), ...those('favorites')})
            if (rules.item(id) case final it?)
              id: {
                'id': id,
                'name': it['name'],
                'kind': it['kind'],
                'sensitive': it['sensitive'],
                'thumbnail': it['cover_photo'],
                'tags': it['tags'],
              },
        },
        // Those that were different before.
        'shown': [
          for (final id in those('add'))
            if (rules.touched.contains(id)) id,
        ],
        'gone': [
          for (final id in those('remove'))
            if (rules.touched.contains(id)) id,
        ],
      },
    );
  }

  // --------------------------------------------------------------- what's kept here ----

  Future<void> _last = Future.value();

  /// One at a time: files are read and written in between.
  Future<T> _alone<T>(Future<T> Function() what) {
    final done = _last.then((_) => what());
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  Future<KeptRules> _load() async {
    if (_rules case final rules?) return rules;
    return _alone(() async {
      if (_rules case final rules?) return rules;
      final store = _store;
      if (store == null) throw _noConnection(_path);
      final rows = _rows ??= await store.rows();
      return _rules = _replayed(rows);
    });
  }

  /// The copy, with what the server has yet to hear.
  KeptRules _replayed(KeptRows rows) {
    final rules = KeptRules(items: rows.items, usages: rows.usages);
    for (final act in _acts) {
      if (act.refused != null || !act.isOfCollection) continue;
      rules.write(
        act.method,
        act.path,
        act.body,
        now: act.at,
        aspectRatio: act.photos.firstOrNull ?? 1,
      );
    }
    return rules;
  }

  // -------------------------------------------------------------------- the server ----

  /// Something changed on the server: the copy follows in a moment.
  void changed() {
    if (_store != null) _in(_soon);
  }

  /// Tries it right now.
  Future<void> now() async {
    if (_running case final running?) {
      await running;
      if (!state.offline && !_anyWaits) return;
    }
    if (_store != null) await _run();
  }

  /// Before something that only the server can do: what was done here comes first.
  Future<void> told() async {
    if (_anyWaits) await now();
  }

  /// Somebody looks at what's here: maybe the connection is back.
  void _knock() {
    if (DateTime.now().difference(_tried) > const Duration(seconds: 5)) unawaited(_run());
  }

  /// Somebody couldn't reach the server.
  void lost() {
    if (_store == null || state.offline) return;
    _failed = math.max(_failed, 1);
    _show(offline: true);
    _in(const Duration(seconds: 3));
  }

  void _in(Duration time) {
    _next?.cancel();
    if (_away) return;
    _next = Timer(time, () => unawaited(_run()));
  }

  /// Tells the server what it has yet to hear, and hears what changed there.
  Future<void> _run() async {
    if (_store == null) return;
    if (_running != null) {
      _again = true;
      return;
    }
    await (_running = _talk());
  }

  Future<void> _talk() async {
    final turn = _turn;
    _next?.cancel();
    _again = false;
    _tried = DateTime.now();
    var worked = false;
    try {
      final waited = _anyWaits;
      await _send(turn);
      await _pull(turn);
      if (turn != _turn || !ref.mounted) return;
      worked = true;
      // It may have been lost since this began.
      final was = state.offline;
      // It was told and heard, but pages would still take forever: the copy goes on answering.
      final slow = was && _slow;
      _failed = slow ? _failed + 1 : 0;
      _done = DateTime.now();
      if (!_waits && !slow) {
        _rows = null;
        _rules = null;
      }
      _show(offline: slow, sending: false);
      if (was || waited) refreshCollection(ref);
      if (!slow && !(_mark?.pictures ?? true)) unawaited(getPictures());
    } on Object catch (error) {
      if (turn != _turn || !ref.mounted) return;
      _failed++;
      if (error is! DioException) debugPrint('kept: $error');
      // An answer, whatever it says, means that there's a connection.
      _show(offline: error is! DioException ? null : mayPass(error), sending: false);
    } finally {
      _running = null;
      if (ref.mounted && _store != null) {
        final held = _errands.every((act) => _held.contains(act.number));
        if (turn != _turn || (worked && (_again || _waits || !held))) {
          _in(_soon);
        } else if (worked && _errands.isNotEmpty) {
          _in(const Duration(seconds: 15));
        } else if (!worked || state.offline) {
          // Without a connection it's looked for every minute; what else went wrong won't be
          // different so soon.
          final wait = 3 << math.min(_failed, 7);
          _in(Duration(seconds: math.min(state.offline ? 60 : 300, wait)));
        }
      }
    }
  }

  Future<void> _send(int turn) async {
    _held.clear();
    while (turn == _turn) {
      final act = _acts.where((act) => act.waiting && !_held.contains(act.number)).firstOrNull;
      if (act == null) return;
      _show(sending: true);
      Object? answer;
      try {
        if (!act.isOfCollection) {
          if (!await _mayGo(act)) continue;
          if (turn != _turn) return;
          _telling = act.number;
          _unheard.remove(act.number);
          answer = await _tellErrand(act, turn);
        } else {
          final photo = act.photos.isEmpty ? null : await _store!.photo(act);
          if (turn != _turn) return;
          final body = {'occurred_at': _at(act), ...act.body, 'late': true};
          if (photo != null) {
            final (big, small) = photo;
            await _tellPhoto(act.path, body, PreparedPhoto(photo: big, thumbnail: small), act.id);
          } else if (act.photos.isEmpty) {
            await _tell(act.method, act.path, body, act.id);
          }
        }
      } on DioException catch (error) {
        if (turn != _turn) return;
        final status = error.response?.statusCode;
        if (!_isThere(act, status)) {
          final broke = status != null && status >= 500 && !mayPass(error);
          if (broke && act.tries + 1 < _mostTries) await _become(act.but(tries: act.tries + 1));
          if (status == null ||
              const {401, 408, 429}.contains(status) ||
              (status >= 500 && act.tries + 1 < _mostTries) ||
              mayPass(error)) {
            rethrow;
          }
          await _refuse(act, describeApiError(error));
          continue;
        }
      } finally {
        _telling = null;
      }
      if (turn != _turn) return;
      if (act.isOfCollection) {
        if (act.errand != null) _known.told(act);
        await _become(act.but(sent: true));
      } else {
        await _over(act, answer);
      }
    }
  }

  static String _at(KeptAct act) => act.at.toUtc().toIso8601String();

  /// Whether its turn is now. Otherwise what's about the same thing waits with it.
  Future<bool> _mayGo(KeptAct act) async {
    final about = ErrandRules.about(act.path, act.body);
    final behind = _errands.any(
      (one) =>
          _held.contains(one.number) && ErrandRules.about(one.path, one.body).any(about.contains),
    );
    if (behind || !await ref.read(errandGateProvider)(act)) {
      _held.add(act.number);
      return false;
    }
    // It may have been taken back meanwhile.
    return _acts.contains(act);
  }

  Future<Object?> _tellErrand(KeptAct act, int turn) async {
    final sent = <String>[];
    for (var at = 0; at < act.photos.length; at++) {
      final photo = await _store!.photo(act, at);
      if (turn != _turn) return null;
      if (photo == null) continue; // the phone lost it
      final (big, small) = photo;
      final ready = PreparedPhoto(photo: big, thumbnail: small);
      sent.add(await ref.read(photoUploaderProvider).send(ready));
    }
    final answer = await _tell(act.method, act.path, {
      if (ErrandRules.isTimed(act)) 'occurred_at': _at(act),
      ...act.body,
      if (sent.isNotEmpty)
        if (const {ErrandKind.face, ErrandKind.cover}.contains(act.errand!.kind))
          'photo': sent.first
        else
          'photos': sent,
    }, act.id);
    return answer.data;
  }

  /// The server heard of it: what it said before knows of it from now on.
  Future<void> _over(KeptAct act, Object? answer) async {
    _acts = [
      for (final other in _acts)
        if (other.number != act.number) other,
    ];
    _known.told(act, answer);
    _heard.add((act: act, how: HeardHow.told, answer: answer));
    _show();
    await _store?.forget(act);
    _keepMine();
  }

  /// It was done before, and only the answer got lost; or what it was about is gone.
  static bool _isThere(KeptAct act, int? status) => act.isOfCollection
      ? status == 409 || (status == 404 && act.path.startsWith('${_path}photos/'))
      : ErrandRules.isThere(act, status);

  Future<void> _become(KeptAct act) async {
    _acts = [for (final other in _acts) other.number == act.number ? act : other];
    await _store?.keep(act);
    _show();
  }

  /// The server doesn't take it, nor what was done with it since.
  Future<void> _refuse(KeptAct act, String why) async {
    final about = {..._made(act)};
    Future<void> refuse(KeptAct act, String why) async {
      final after = act.but(refused: () => why);
      await _become(after);
      if (act.errand != null) _heard.add((act: after, how: HeardHow.refused, answer: null));
    }

    await refuse(act, why);
    for (final later in _acts.toList()) {
      if (later.number <= act.number || !later.waiting) continue;
      if (!about.any(jsonEncode([later.path, later.body]).contains)) continue;
      about.addAll(_made(later));
      await refuse(later, tr('It belongs to something that couldn’t be saved.'));
    }
    _rules = null;
  }

  /// The names of what it adds.
  static Iterable<String> _made(KeptAct act) sync* {
    if (act.method != 'POST') return;
    for (final one in [
      act.body,
      act.body['purchase'],
      ...?act.body['parts'] as List?,
      ...?act.body['materials'] as List?,
    ]) {
      if (one is! Map) continue;
      for (final name in [one['id'], one['part_id']]) {
        if (name is String) yield name;
      }
    }
  }

  /// Those that go with it: what was done with something it adds.
  List<KeptAct> _with(KeptAct act) {
    final about = {..._made(act)};
    final those = [act];
    for (final later in _acts) {
      if (later.number <= act.number || later.refused == null) continue;
      if (!about.any(jsonEncode([later.path, later.body]).contains)) continue;
      about.addAll(_made(later));
      those.add(later);
    }
    return those;
  }

  /// Tells the server once more what it didn't take.
  Future<void> tryAgain(KeptAct act) async {
    for (final one in _with(act)) {
      await _become(one.but(tries: 0, refused: () => null));
    }
    _rules = null;
    await _run();
  }

  /// Then it didn't happen.
  Future<void> letGo(KeptAct act) async {
    final those = _with(act), gone = {for (final one in those) one.number};
    _acts = [
      for (final one in _acts)
        if (!gone.contains(one.number)) one,
    ];
    _rules = null;
    _show();
    for (final one in those) {
      await _store?.forget(one);
      if (one.errand != null) _heard.add((act: one, how: HeardHow.letGo, answer: null));
    }
  }

  Future<void> _pull(int turn) async {
    final told = {
      for (final act in _acts)
        if (act.sent) act.number,
    };
    final coming = _mark == null;
    var after = (_mark ?? await _store!.coming())?.after ?? '';
    for (var more = true; more;) {
      final Response<dynamic> answer;
      final clock = Stopwatch()..start();
      try {
        answer = await _server.request<dynamic>(
          '${_path}copy/',
          queryParameters: {if (after.isNotEmpty) 'after': after},
          options: Options(method: 'GET'),
        );
      } on DioException catch (error) {
        if (error.response?.statusCode != 400 || after.isEmpty || turn != _turn) rethrow;
        // It doesn't know this place any more: a new copy, from the beginning.
        await _store!.renew();
        _mark = null;
        return _pull(turn);
      }
      if (turn != _turn) return;
      _slow = clock.elapsed > patience;
      final json = answer.data as Json;
      final part = KeptPart.fromJson(json);
      after = json['next']! as String;
      more = json['more']! as bool;
      final mark = KeptMark(
        after: after,
        ahead: _aheadOf(answer.headers),
        pictures: (_mark?.pictures ?? false) && await _hasPicturesOf(part.items),
      );
      await _alone(() async {
        if (turn != _turn) return;
        await _store!.add(part, mark, coming: coming);
        if (coming) return;
        _mark = mark;
        if (_rows case final rows?) {
          rows.items.addAll({for (final row in part.items) '${row['id']}': row});
          rows.usages.addAll({for (final row in part.usages) '${row['id']}': row});
          _rules = null;
        }
      });
      if (turn != _turn) return;
    }
    await _alone(() async {
      if (coming) {
        await _store!.arrived();
        _mark = await _store!.mark();
        _rows = null;
      }
      // What the server was told is in the copy now.
      for (final act in _acts) {
        if (told.contains(act.number)) await _store!.forget(act);
      }
      _acts = [
        for (final act in _acts)
          if (!told.contains(act.number)) act,
      ];
      _rules = null;
    });
  }

  Future<bool> _hasPicturesOf(List<Json> items) async =>
      missingPictures(items, await _store!.pictures.names()).missing.isEmpty;

  static Duration _aheadOf(Headers headers) {
    final date = headers.value('date');
    if (date == null) return Duration.zero;
    try {
      final ahead = _httpDate(date).difference(DateTime.now().toUtc());
      // A clock that's a little off does no harm, and one that's right shouldn't look wrong
      // because the answer took a moment.
      return ahead.abs() < const Duration(minutes: 1) ? Duration.zero : ahead;
    } on Object {
      return Duration.zero;
    }
  }

  /// `Tue, 29 Dec 2026 03:00:00 GMT`
  static DateTime _httpDate(String date) {
    const months = 'JanFebMarAprMayJunJulAugSepOctNovDec';
    final [_, day, month, year, time, ...] = date.split(' ');
    final [hour, minute, second] = [for (final part in time.split(':')) int.parse(part)];
    return DateTime.utc(
      int.parse(year),
      months.indexOf(month) ~/ 3 + 1,
      int.parse(day),
      hour,
      minute,
      second,
    );
  }

  // ---------------------------------------------------------------------- pictures ----

  /// What a picture with a lasting name is read with; null for any other.
  KeptPicture? picture(String url) =>
      KeptPictures.anyNameOf(url) != null && (isOn || url.startsWith(KeptRules.phone))
      ? KeptPicture(url, _read)
      : null;

  /// Asked for at the same time, in several sizes: fetched once.
  final _coming = <String, Future<Uint8List>>{};

  Future<(Uint8List, bool)> _read(String url) async {
    await _opening;
    final name = KeptPictures.anyNameOf(url)!, pictures = _store?.pictures;
    if (url.startsWith(KeptRules.phone)) {
      final small = KeptPictures.isSmall(name);
      final id = small ? name.substring(0, name.length - '_thumb'.length) : name;
      return ((await photoOf(id, small: small)) ?? (throw StateError('No photo $name')), true);
    }
    if (await pictures?.read(name) case final here?) return (here, true);
    try {
      final bytes = await (_coming[name] ??= ref.read(pictureFromNetProvider)(url).whenComplete(() {
        // Not `=> remove`: that's this one itself, and it would wait for its own end.
        unawaited(_coming.remove(name));
      }));
      final elsewhere = KeptPictures.nameOf(url) == null;
      if (pictures != null) unawaited(pictures.put(name, bytes, elsewhere: elsewhere));
      return (bytes, true);
    } on Object {
      // Not so sharp, but better than nothing.
      final small = await pictures?.read('${name}_thumb');
      if (small == null) rethrow;
      return (small, false);
    }
  }

  /// A photo that only this phone has.
  Future<Uint8List?> photoOf(String id, {required bool small}) async {
    for (final act in _acts) {
      for (var at = 0; at < act.photos.length; at++) {
        if ((act.isOfCollection ? act.body['id'] : photoNameOf(act, at)) != id) continue;
        final photo = await _store?.photo(act, at);
        return small ? photo?.$2 : photo?.$1;
      }
    }
    // One of a live session goes a way of its own.
    return ref.read(liveOutboxProvider.notifier).photoOf(id);
  }

  /// What a photo of an errand is called while only this phone has it: [KeptRules.addressOf].
  static String photoNameOf(KeptAct act, int at) => '${act.id}-$at';

  /// How much there is, with what was added here and the server has yet to hear.
  Future<({List<String> missing, Map<String, int> kinds, int pictures})> _counted() async {
    if (_acts.every((act) => act.refused != null || !act.isOfCollection)) {
      return _alone(_store!.missing);
    }
    final rules = await _load();
    return missingPictures(rules.items, await _store!.pictures.names());
  }

  /// Of how many things of each kind the server has yet to hear something.
  Future<Map<String, int>> _unsent() async {
    final ids = {
      for (final act in _acts)
        if (act.waiting && act.isOfCollection) ...act.items.keys,
    };
    if (ids.isEmpty) return const {};
    final rules = await _load(), kinds = <String, int>{};
    for (final id in ids) {
      if (rules.item(id) case final item?) {
        kinds.update(KeptStock.kindOf(item), (count) => count + 1, ifAbsent: () => 1);
      }
    }
    return kinds;
  }

  /// Finds out how much is on this phone.
  Future<void> count() async {
    await _opening;
    if (_mark == null) return;
    final turn = _turn;
    final (:missing, :kinds, :pictures) = await _counted();
    final waiting = await _unsent();
    if (turn != _turn || !ref.mounted) return;
    state = state.but(
      stock: KeptStock(
        kinds: kinds,
        waiting: waiting,
        pictures: pictures,
        here: pictures - missing.length,
        bytes: _store!.pictures.size,
        full: _store!.pictures.isFull,
      ),
    );
  }

  static const _atOnce = 50; // photos the server gives addresses of

  /// Brings the small pictures here that aren't yet, the covers first, so that everything can be
  /// looked at without a connection. By itself only where it costs nothing: not by mobile data,
  /// unless that's what somebody [asked] for.
  Future<void> getPictures({bool asked = false}) async {
    final store = _store, turn = _turn;
    if (store == null || _mark == null || state.fetching || store.pictures.isFull) return;
    if (!asked && await ref.read(phoneProvider).isMetered()) return;
    if (turn != _turn || !ref.mounted || state.fetching) return;
    state = state.but(fetching: true);
    try {
      final (:missing, :kinds, :pictures) = await _counted();
      if (turn != _turn || !ref.mounted) return;
      final here = store.pictures;
      var got = pictures - missing.length, lost = 0;
      void tell() => state = state.but(
        stock: KeptStock(
          kinds: kinds,
          waiting: state.stock?.waiting ?? const {},
          pictures: pictures,
          here: got,
          bytes: here.size,
          full: here.isFull,
        ),
      );
      tell();
      bool goesOn() => turn == _turn && ref.mounted && !_away && !here.isFull;
      for (var at = 0; at < missing.length; at += _atOnce) {
        if (!goesOn()) return;
        final ids = missing.skip(at).take(_atOnce);
        final answer = await _server.request<dynamic>(
          '${_path}photos/',
          queryParameters: {'ids': ids.join(',')},
          options: Options(method: 'GET'),
        );
        final urls = {
          for (final photo in (answer.data as List).cast<Json>())
            '${photo['id']}': '${photo['thumbnail']}',
        };
        final next = ids.iterator;
        Future<void> some() async {
          while (goesOn() && next.moveNext()) {
            final url = urls[next.current] ?? '', name = KeptPictures.nameOf(url);
            if (name == null) {
              lost++; // taken away since
              continue;
            }
            try {
              await here.put(name, await ref.read(pictureFromNetProvider)(url));
              got++;
            } on DioException catch (error) {
              if (error.response == null) rethrow;
              lost++; // it isn't there: nothing to wait for
            }
            if (goesOn() && got % 5 == 0) tell();
          }
        }

        await Future.wait([some(), some()]);
        if (goesOn()) tell();
      }
      if (!goesOn() || got + lost < pictures) return;
      final mark = _mark = _mark!.withPictures();
      await _alone(() => store.add(const KeptPart([], [], []), mark));
    } on Object catch (error) {
      if (error is! DioException) debugPrint('kept: $error'); // else: the next time
    } finally {
      if (turn == _turn && ref.mounted) state = state.but(fetching: false);
    }
  }
}

final keptProvider = NotifierProvider<KeptCollection, KeptNow>(KeptCollection.new);
