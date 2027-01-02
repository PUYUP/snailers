import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/core/storage/token_storage.dart';
import 'package:snailog_core/src/features/comments/application/conversation.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';
import 'package:snailog_core/src/features/kept/errand.dart';
import 'package:snailog_core/src/features/kept/errand_echo.dart';
import 'package:snailog_core/src/features/kept/errand_rules.dart';
import 'package:snailog_core/src/features/kept/kept_collection.dart';
import 'package:snailog_core/src/features/kept/kept_rules.dart' show Json;
import 'package:snailog_core/src/features/kept/kept_store.dart';
import 'package:snailog_core/src/features/kept/what_waits.dart';
import 'package:snailog_core/src/features/live/application/live_outbox.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/application/live_waiting.dart';
import 'package:snailog_core/src/features/live/application/outbox_store.dart';
import 'package:snailog_core/src/features/modules/hobbies.dart';
import 'package:snailog_core/src/features/notifications/application/notifications_providers.dart';
import 'package:snailog_core/src/features/people/people_providers.dart';

import 'support/fake_feed.dart';
import 'support/fake_people.dart';
import 'support/fake_server.dart';
import 'support/hobbies.dart';

class _Tokens extends Mock implements TokenStorage {}

class _Phone extends Phone {
  @override
  Future<bool> isMetered() async => true;

  @override
  Future<String> zone() async => 'Asia/Jakarta';
}

class _Uploader implements PhotoUploader {
  _Uploader(this.server);

  final FakeServer server;
  int sent = 0;

  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async =>
      PreparedPhoto(photo: file, thumbnail: file, aspectRatio: 0.75);

  @override
  Future<String> send(PreparedPhoto photo, {void Function(double)? onProgress}) async =>
      server.unreachable ? throw FakeServer.noConnection() : 'photo-${++sent}';
}

const _item = '01900000-0000-7000-8000-0000000000b1';
const _other = '01900000-0000-7000-8000-0000000000b2';
const _live = '01900000-0000-7000-8000-0000000000d1';
const _said = '01900000-0000-7000-8000-0000000000e1';
const _me = Author(handle: 'ana', name: 'Ana', avatar: null);

/// What the server knows besides the collection; only as much as is done with it here.
class _Rest {
  final cards = {
    _item: feedItemJson(id: _item, likeCount: 4),
    _other: feedItemJson(id: _other, name: 'Another'),
  };
  final profile = <String, Object?>{
    'handle': 'ana',
    'name': 'Ana',
    'bio': '',
    'avatar': null,
    'web_page': false,
    'web_url': null,
    'who_comments': 'everyone',
  };
  final settings = <String, Object?>{
    for (final name in const [
      'live',
      'discover',
      'published',
      'comments',
      'reactions',
      'followers',
      'reminders',
    ])
      name: true,
  };
  Json writing = {
    'enabled': false,
    'time': '20:00',
    'days': [1, 2, 3, 4, 5, 6, 7],
    'unless_written': false,
    'next_at': null,
  };
  final following = <String>{};
  final comments = <String, Json>{};
  final planned = <Json>[];
  final moments = <Json>[];
  final covers = <(String, String)>[];
  bool isLive = true, published = false;

  /// Who it was finished for, if that was said.
  Object? finishedFor;

  Json comment(String id, String text, {bool mine = false, String? parent, String at = ''}) => {
    'id': id,
    'item_id': _item,
    'parent_id': parent,
    'author': mine ? _me.toJson() : {'handle': 'budi', 'name': 'Budi', 'avatar': null},
    'by_maker': !mine,
    'mine': mine,
    'text': text,
    'mentions': <String>[],
    'photos': <Object?>[],
    'created_at': at.isEmpty ? DateTime.now().toUtc().toIso8601String() : at,
    'edited_at': null,
    'editable_until': null,
    'deleted': false,
    'hidden': false,
    'pinned': false,
    'like_count': 0,
    'liked': false,
    'reply_count': 0,
  };

  Json get session => {
    'id': _live,
    'author': _me.toJson(),
    'creation_id': _item,
    'module': 'journaling',
    'name': 'Tuesday page',
    'sensitive': false,
    'status': '',
    'started_at': DateTime.now().toUtc().toIso8601String(),
    'ended_at': isLive ? null : DateTime.now().toUtc().toIso8601String(),
    'finished': published,
    'is_live': isLive,
    'pack': '',
    'watching': 3,
    'mine': true,
    'cover': null,
    'photos': <String>[],
    'material_photos': <String>[],
    'materials_used': 0,
    'timeline': moments,
    'is_following': false,
    'live_bell': false,
    'share_url': null,
    'asking': 0,
    'visibility': 'public',
  };

  (int, Object?)? says(String method, String path, Json body) {
    switch ((method, ErrandRules.way(path))) {
      case (_, ['collection', ...]):
        return null;
      case ('GET', ['feed', 'authors', final who]):
        return (
          200,
          {
            'handle': who,
            'name': who,
            'avatar': null,
            'bio': '',
            'creations': 0,
            'pages': 0,
            'made': 0,
            'follower_count': following.contains(who) ? 11 : 10,
            'following_count': 0,
            'is_following': following.contains(who),
            'live_bell': false,
            'drawer': 0,
            'drawer_tags': <Object?>[],
            'favorites': <Object?>[],
            'web_url': null,
          },
        );
      case (_, ['feed', 'authors', final who, 'follow']):
        method == 'POST' ? following.add(who) : following.remove(who);
        return (204, null);
      case (_, ['feed', final id, 'like']):
        final card = cards[id]!, on = method == 'POST';
        if (card['liked'] != on) {
          card['liked'] = on;
          card['like_count'] = (card['like_count']! as int) + (on ? 1 : -1);
        }
        return on ? (200, card) : (204, null);
      case ('GET', ['feed']):
        return (
          200,
          {
            'next': null,
            'previous': null,
            'results': [...cards.values],
          },
        );
      case ('GET', ['feed', final id, 'comments']):
        return (
          200,
          {
            'next': null,
            'previous': null,
            'hidden_count': 0,
            'replies': <Object?>[],
            'results': [
              for (final one in comments.values)
                if (id == _item) one,
            ],
          },
        );
      case ('POST', ['feed', _, 'comments']):
        final id = '${body['id']}';
        return (201, comments[id] = comment(id, '${body['text']}', mine: true));
      case ('PATCH', ['feed', 'comments', final id]):
        return (200, comments[id]!..['text'] = body['text']);
      case ('DELETE', ['feed', 'comments', final id]):
        return comments.remove(id) == null ? (404, null) : (204, null);
      case ('GET', ['feed', final id]) when cards.containsKey(id):
        return (200, cards[id]);
      case ('GET', ['users', 'me', 'profile']):
        return (200, profile);
      case ('PATCH', ['users', 'me', 'profile']):
        if (body['handle'] == 'taken') {
          return (
            400,
            {
              'handle': ['Somebody has this one.'],
            },
          );
        }
        return (200, profile..addAll(body));
      case ('POST', ['users', 'me', 'profile', 'avatar']):
        return (200, profile..['avatar'] = 'https://server/face#${body['photo']}');
      case ('GET', ['notifications', 'settings']):
        return (200, settings);
      case ('PATCH', ['notifications', 'settings']):
        return (200, settings..addAll(body));
      case ('GET', ['notifications', 'writing']):
        return (200, writing);
      case ('PUT', ['notifications', 'writing']):
        writing = {
          for (final name in writing.keys) name: body[name],
          'next_at': '2026-12-30T13:00:00Z',
        };
        return (200, writing);
      case ('GET', ['live', 'planned']):
        return (200, planned);
      case ('POST', ['live', 'planned']):
        planned.add({
          ...body,
          'author': _me.toJson(),
          'mine': true,
          'waiting': 0,
          'reminded': false,
        });
        return (201, planned.last);
      case ('DELETE', ['live', 'planned', final id]):
        planned.removeWhere((one) => one['id'] == id);
        return (204, null);
      case ('GET', ['live', 'mine']):
        return (200, [if (isLive) session]);
      case ('GET', ['live', _]):
        return (200, session);
      case ('POST', ['live', _, 'updates']):
        if (!isLive) return (400, {'detail': 'It’s over.'});
        moments.add({
          'id': body['client_id'],
          'kind': 'update',
          'at': body['taken_at'],
          'note': body['note'] ?? '',
          'image': null,
          'thumbnail': null,
          'aspect_ratio': null,
          'video_ms': null,
          'video_heard': false,
          'video_going': false,
          'video_parts': <int>[],
          'material_name': null,
          'material_kind': null,
          'part_name': null,
          'quantity': null,
        });
        return (201, session);
      case ('POST', ['live', _, 'cover']):
        covers.add((body['moment']! as String, body['photo']! as String));
        return (200, session);
      case ('POST', ['live', _, 'finish']):
        isLive = false;
        finishedFor = body['visibility'];
        published = true;
        return (200, session);
      default:
        return (404, {'detail': 'Not found: $method $path'});
    }
  }
}

/// All that's done without a connection besides the collection: kept, shown as done, and told
/// once it's back.
void main() {
  late FakeServer server;
  late _Rest rest;
  late MemoryKept store;
  late MemoryOutboxStore moments;
  late ProviderContainer app;

  ProviderContainer opened({String account = '7'}) {
    final claims = base64Url.encode(utf8.encode(jsonEncode({'sub': account})));
    final tokens = _Tokens();
    when(tokens.read).thenAnswer((_) async => AuthTokens(access: 'a.$claims.c', refresh: 'r'));
    final app = ProviderContainer(
      retry: neverByItself,
      overrides: [
        hobbyProvider.overrideWithValue(journalApp),
        apiDioProvider.overrideWithValue(server.dio),
        tokenStorageProvider.overrideWithValue(tokens),
        photoUploaderProvider.overrideWithValue(_Uploader(server)),
        openKeptProvider.overrideWithValue((_) async => store),
        outboxStoreProvider.overrideWithValue(moments),
        phoneProvider.overrideWithValue(_Phone()),
        pictureFromNetProvider.overrideWithValue((_) async => Uint8List(1)),
      ],
    );
    addTearDown(app.dispose);
    app.listen(errandEchoProvider, (_, _) {});
    return app;
  }

  setUp(() {
    rest = _Rest();
    server = FakeServer()..says = rest.says;
    store = MemoryKept();
    moments = MemoryOutboxStore();
    app = opened();
  });

  KeptCollection kept() => app.read(keptProvider.notifier);
  KeptNow now() => app.read(keptProvider);
  FeedActions feed() => app.read(feedActionsProvider);
  FeedClient feedApi() => app.read(feedApiProvider);

  /// Signed in, with what the app looks at when it's opened.
  Future<void> ready() async {
    await kept().start();
    await kept().now();
    await app.read(snailogApiProvider).users.usersMeProfileRetrieve();
    server.forgetAsked();
  }

  void lose() => server.unreachable = true;

  Future<void> back() async {
    server.unreachable = false;
    await kept().now();
  }

  /// The app was closed and is opened again.
  Future<void> again() async {
    app.dispose();
    app = opened();
    await kept().start();
  }

  List<String> written() => [
    for (final what in server.asked)
      if (!what.startsWith('GET')) what.replaceFirst(ErrandRules.root, ''),
  ];

  List<String> waiting() => [
    for (final act in now().acts) '${act.errand!.about}: ${act.errand!.what}',
  ];

  Future<FeedItem> card([String id = _item]) => feedApi().feedRetrieve(id: id);

  group('who something is for', () {
    late PeopleThere there;

    setUp(() {
      there = PeopleThere(server);
      server.says = (method, path, body) =>
          there.says(method, path, body) ?? rest.says(method, path, body);
      there
        ..asking.addAll(['tomo', 'klara', 'mei'])
        ..letIn.add('sari');
    });

    PeopleActions people() => app.read(peopleActionsProvider);
    List<Author> who(List<String> handles) => [
      for (final one in handles) Author(handle: one, name: one, avatar: null),
    ];

    /// Let in, and asking.
    Future<(String, String)> guests() async {
      app.invalidate(guestsProvider);
      final now = await app.read(guestsProvider(_item).future);
      expect(now.askingCount, now.asking.length);
      return (handlesOf(now.letIn).join(' '), handlesOf(now.asking).join(' '));
    }

    Future<List<(String, int, String)>> groups() async {
      app.invalidate(circlesProvider);
      return [
        for (final one in await app.read(circlesProvider.future))
          (one.name, one.count, [for (final person in one.people) ?person.handle].join(' ')),
      ];
    }

    test('let in and taken off without a connection: seen so, and told as one', () async {
      await ready();
      await guests();
      lose();
      await people().choose(_item, name: 'Our evening', add: who(['tomo']));
      await people().choose(_item, name: 'Our evening', add: who(['budi']));
      await people().choose(_item, name: 'Our evening', takeOff: who(['klara', 'sari']));
      expect(await guests(), ('budi tomo', 'mei'));
      expect(waiting(), ['Our evening: Chosen people']);

      await again();
      expect(waiting(), ['Our evening: Chosen people']);
      server.forgetAsked();
      await back();
      expect(written(), ['PATCH people/guests/$_item/']);
      expect(there.letIn, unorderedEquals(['budi', 'tomo']));
      expect(there.out, unorderedEquals(['klara', 'sari']));
      expect(now().acts, isEmpty);
      expect(await guests(), anyOf(('budi tomo', 'mei'), ('tomo budi', 'mei')));
    });

    test('everyone who asks, and then one of them not after all', () async {
      await ready();
      await guests();
      lose();
      await people().choose(_item, everyone: true);
      expect((await guests()).$2, isEmpty);
      await people().choose(_item, takeOff: who(['mei']));
      expect((await guests()).$1.split(' '), unorderedEquals(['tomo', 'klara', 'sari']));
      await back();
      expect(there.letIn, unorderedEquals(['tomo', 'klara', 'sari']));
      expect(there.out, ['mei']);
    });

    test('a group made, changed and deleted without a connection', () async {
      there.circles.add(there.circle('g0', 'Old club', ['sari']));
      await ready();
      expect(await groups(), [('Old club', 1, 'sari')]);
      lose();
      await people().newCircle('Saturday', who(['sari', 'budi']));
      expect(await groups(), [('Old club', 1, 'sari'), ('Saturday', 2, 'sari budi')]);
      final made = (await app.read(circlesProvider.future)).last;
      await people().changeCircle(made, name: 'Sunday', add: who(['tomo']), takeOff: who(['sari']));
      expect((await groups()).last, ('Sunday', 2, 'budi tomo'));
      await people().forgetCircle((await app.read(circlesProvider.future)).first);
      expect(await groups(), [('Sunday', 2, 'budi tomo')]);

      await again();
      await back();
      expect(there.circles.single['name'], 'Sunday');
      expect(there.circles.single['count'], 2);
      expect(there.circles.single['id'], made.id);
      expect(now().acts, isEmpty);
    });

    test('made and deleted before anybody heard of it: nothing to tell', () async {
      await ready();
      await groups();
      lose();
      await people().newCircle('Saturday', who(['sari']));
      await people().forgetCircle((await app.read(circlesProvider.future)).single);
      expect(await groups(), isEmpty);
      server.forgetAsked();
      await back();
      expect(written(), isEmpty);
      expect(there.circles, isEmpty);
    });

    test('asked to come in, and not any more', () async {
      there.door = there.shut();
      await ready();
      lose();
      await people().ask('l1', whose: 'Sari', on: true);
      expect(waiting(), ['Sari: Ask to come in']);
      await back();
      expect(there.door!['state'], 'asking');
      lose();
      await people().ask('l1', whose: 'Sari', on: false);
      await back();
      expect(there.door!['state'], 'shut');
    });

    test('the last word about somebody counts', () {
      Map<String, Object?> both(Json before, Json after) => ErrandRules.chosen(before, after);
      expect(
        both(
          {
            'add': ['a', 'b'],
            'take_off': ['c'],
          },
          {
            'add': ['c', 'd'],
            'take_off': ['a'],
          },
        ),
        {
          'add': ['b', 'c', 'd'],
          'take_off': ['a'],
        },
      );
      expect(both({'add_all': true}, {'add_all': false, 'name': 'x'}), {
        'add_all': true,
        'name': 'x',
      });
    });
  });

  group('what’s shared', () {
    test('liked without a connection: shown so, kept, and told once', () async {
      await ready();
      final item = await card();
      lose();
      expect(await feed().like(item, on: true), isNull);
      final after = await card();
      expect((after.liked, after.likeCount), (true, 5));
      expect(waiting(), ['Tuesday night: Like']);
      expect(app.read(whatWaitsProvider).waiting, 1);
      expect(app.read(whatWaitsProvider).offline, isTrue);

      await again();
      expect(waiting(), ['Tuesday night: Like']);
      server.forgetAsked();
      await back();
      expect(written(), ['POST feed/$_item/like/']);
      expect(now().acts, isEmpty);
      expect(app.read(whatWaitsProvider).isQuiet, isTrue);
      final there = await card();
      expect((there.liked, there.likeCount), (true, 5));
    });

    test('taken back before anybody heard of it: nothing to tell', () async {
      await ready();
      final item = await card();
      lose();
      await feed().like(item, on: true);
      await feed().like(item, on: false);
      expect(now().acts, isEmpty);
      expect((await card()).likeCount, 4);
      server.forgetAsked();
      await back();
      expect(written(), isEmpty);
    });

    test('the server heard it and the answer got lost: taking it back is told too', () async {
      await ready();
      final item = await card();
      server.losesAnswers = true;
      await feed().like(item, on: true);
      server.losesAnswers = false;
      lose();
      expect(rest.cards[_item]!['liked'], isTrue);
      await feed().like(item, on: false);
      expect(waiting(), ['Tuesday night: Taken back: Like']);
      await back();
      expect(rest.cards[_item]!['liked'], isFalse);
      expect(rest.cards[_item]!['like_count'], 4);
    });

    test('followed: their page knows it', () async {
      await ready();
      await feedApi().feedAuthorsRetrieve(handle: 'budi');
      lose();
      await feed().follow('budi', on: true);
      final page = await feedApi().feedAuthorsRetrieve(handle: 'budi');
      expect((page.isFollowing, page.followerCount), (true, 11));
      expect(waiting(), ['@budi: Follow']);
      await back();
      expect(rest.following, {'budi'});
      expect((await feedApi().feedAuthorsRetrieve(handle: 'budi')).followerCount, 11);
    });

    test('hundreds of them go one after the other, in order', () async {
      for (var n = 0; n < 300; n++) {
        final id = '01900000-0000-7000-8000-${'$n'.padLeft(12, '0')}';
        rest.cards[id] = feedItemJson(id: id, name: 'Page $n');
      }
      await ready();
      final items = [for (final json in rest.cards.values.skip(2)) FeedItem.fromJson(json)];
      lose();
      for (final item in items) {
        await feed().like(item, on: true);
      }
      expect(app.read(whatWaitsProvider).waiting, 300);
      server.forgetAsked();
      await back();
      expect(written(), [for (final item in items) 'POST feed/${item.id}/like/']);
      expect(now().acts, isEmpty);
    });

    test('what the server doesn’t take is said, and can be let go', () async {
      await ready();
      final item = await card();
      lose();
      await feed().like(item, on: true);
      server.says = (method, path, body) => path.endsWith('/like/')
          ? (403, {'detail': 'This isn’t for you.'})
          : rest.says(method, path, body);
      await back();
      expect(now().refused.single.refused, 'This isn’t for you.');
      expect(app.read(whatWaitsProvider).refused, 1);
      expect((await card()).liked, isFalse);
      await kept().letGo(now().refused.single);
      expect(app.read(whatWaitsProvider).isQuiet, isTrue);
    });
  });

  group('about me', () {
    test('a face, a name and a @handle, seen at once', () async {
      await ready();
      lose();
      await feed().setAvatar(XFile.fromData(Uint8List.fromList([1, 2, 3])));
      await feed().updateProfile(const PatchedProfileRequest(name: 'Anna'));
      await feed().updateProfile(const PatchedProfileRequest(handle: 'anna', bio: 'Washi'));
      final me = await app.read(snailogApiProvider).users.usersMeProfileRetrieve();
      expect((me.handle, me.name, me.bio), ('anna', 'Anna', 'Washi'));
      expect(me.avatar, startsWith('https://phone/'));
      final face = kept().picture(me.avatar!);
      expect(face, isNotNull);
      expect(
        await kept().photoOf(me.avatar!.split('#').last.replaceFirst('_thumb', ''), small: true),
        [1, 2, 3],
      );
      await back();
      expect((rest.profile['handle'], rest.profile['name']), ('anna', 'Anna'));
      expect(rest.profile['bio'], 'Washi');
      expect(rest.profile['avatar'], isNotNull);
      expect(now().acts, isEmpty);
    });

    test('somebody else has the @handle: the rest is saved all the same', () async {
      await ready();
      lose();
      await feed().updateProfile(const PatchedProfileRequest(handle: 'taken', name: 'Anna'));
      await back();
      expect((rest.profile['handle'], rest.profile['name']), ('ana', 'Anna'));
      expect(now().refused.single.refused, contains('Somebody has this one.'));
      final me = await app.read(snailogApiProvider).users.usersMeProfileRetrieve();
      expect(me.handle, 'ana');
    });

    test('what rings: every switch, told as one', () async {
      await ready();
      app.listen(notificationSettingsProvider, (_, _) {});
      await app.read(notificationSettingsProvider.future);
      lose();
      final switches = app.read(notificationSettingsProvider.notifier);
      await switches.change(const PatchedNotificationSettingsRequest(live: false));
      await switches.change(const PatchedNotificationSettingsRequest(comments: false));
      expect(app.read(notificationSettingsProvider).value!.live, isFalse);
      expect(now().acts, hasLength(1));
      await again();
      app.listen(notificationSettingsProvider, (_, _) {});
      final kept = await app.read(notificationSettingsProvider.future);
      expect((kept.live, kept.comments, kept.reactions), (false, false, true));
      server.forgetAsked();
      await back();
      expect(written(), ['PATCH notifications/settings/']);
      expect((rest.settings['live'], rest.settings['comments']), (false, false));
    });

    test('time to write: it rings from when the server knows', () async {
      await ready();
      app.listen(writingReminderProvider, (_, _) {});
      await app.read(writingReminderProvider.future);
      lose();
      final mine = app.read(writingReminderProvider.notifier);
      await mine.choose(enabled: true, time: '07:30');
      await mine.choose(days: [6, 7]);
      expect(now().acts, hasLength(1));
      final chosen = app.read(writingReminderProvider).value!;
      expect((chosen.enabled, chosen.time, chosen.nextAt), (true, '07:30', null));
      await back();
      expect(rest.writing['time'], '07:30');
      expect(rest.writing['days'], [6, 7]);
      expect((await app.read(writingReminderProvider.future)).nextAt, isNotNull);
    });
  });

  group('comments', () {
    Conversation talk() => app.read(conversationProvider(_item).notifier);
    Talk said() => app.read(conversationProvider(_item));

    setUp(() => rest.comments[_said] = rest.comment(_said, 'Where is it from?'));

    test('said without a connection: there, also after the app was closed, and told', () async {
      await ready();
      app.listen(conversationProvider(_item), (_, _) {});
      await talk().begin();
      await card();
      lose();
      final photo = PreparedPhoto(
        photo: Uint8List.fromList([9]),
        thumbnail: Uint8List.fromList([8]),
        aspectRatio: 0.75,
      );
      expect(await talk().say(text: 'So pretty', me: _me, photos: [photo]), isNull);
      final id = said().sending.keys.single;
      expect(said().sending[id]!.kept, isTrue);
      expect((await card()).commentCount, 1);
      expect(waiting(), ['So pretty: Comment']);

      await again();
      app.listen(conversationProvider(_item), (_, _) {});
      final mine = said().comments[id]!;
      expect(
        (mine.text, mine.author.handle, mine.photos.single.aspectRatio),
        ('So pretty', 'ana', 0.75),
      );
      server.forgetAsked();
      await back();
      expect(written(), ['POST feed/$_item/comments/']);
      expect(rest.comments[id]!['text'], 'So pretty');
      expect(said().sending, isEmpty);
      expect(said().comments[id]!.text, 'So pretty');
    });

    test('taken back before it was told: it never was', () async {
      await ready();
      app.listen(conversationProvider(_item), (_, _) {});
      await talk().begin();
      await card();
      lose();
      await talk().say(text: 'Oops', me: _me);
      final id = said().sending.keys.single;
      await talk().takeBack(id);
      expect(now().acts, isEmpty);
      expect(said().comments.containsKey(id), isFalse);
      expect((await card()).commentCount, 0);
      server.forgetAsked();
      await back();
      expect(written(), isEmpty);
    });

    test('an answer to what waits goes after it', () async {
      await ready();
      app.listen(conversationProvider(_item), (_, _) {});
      await talk().begin();
      await card();
      lose();
      await talk().say(text: 'First', me: _me);
      final id = said().sending.keys.single;
      await talk().say(text: 'Second', me: _me, parent: id);
      server.forgetAsked();
      await back();
      expect(
        [
          for (final (at, what) in server.asked.indexed)
            if (what.startsWith('POST')) server.bodies[at]['text'],
        ],
        ['First', 'Second'],
      );
      expect(now().acts, isEmpty);
    });

    test('liked and changed', () async {
      rest.comments[_other] = rest.comment(_other, 'Mine', mine: true);
      await ready();
      app.listen(conversationProvider(_item), (_, _) {});
      await talk().begin();
      await card();
      lose();
      await talk().change(_other, 'Mine, but better');
      await talk().change(_other, 'Mine, but best');
      expect(said().comments[_other]!.text, 'Mine, but best');
      expect(waiting(), ['Mine, but best: Comment changed']);
      server.forgetAsked();
      await back();
      expect(written(), ['PATCH feed/comments/$_other/']);
      expect(server.bodies[server.asked.indexWhere((what) => what.startsWith('PATCH'))], {
        'occurred_at': isA<String>(),
        'text': 'Mine, but best',
      });
      expect(rest.comments[_other]!['text'], 'Mine, but best');
    });
  });

  group('live', () {
    LiveActions live() => app.read(liveActionsProvider);
    LiveOutbox outbox() => app.read(liveOutboxProvider.notifier);

    test('photos and notes wait, are on the timeline, and count', () async {
      await ready();
      final session = await app.read(liveApiProvider).liveRetrieve(id: _live);
      lose();
      await live().addUpdate(_live, note: 'Gluing');
      await live().addUpdate(_live, photo: XFile.fromData(Uint8List.fromList([1]), name: 'a.jpg'));
      expect(app.read(whatWaitsProvider).waiting, 2);
      expect(app.read(whatWaitsProvider).offline, isTrue);
      final shown = withWhatWaits(
        session,
        moments: app.read(liveOutboxProvider).waiting,
        acts: now().acts,
      );
      expect([for (final entry in shown.timeline) entry.note], ['Gluing', '']);
      expect(shown.timeline.last.image, startsWith('https://phone/'));
      // Taken back before the server had it.
      await live().removeUpdate(_live, shown.timeline.first.id);
      expect(app.read(whatWaitsProvider).waiting, 1);
      server.unreachable = false;
      await outbox().send();
      expect(rest.moments, hasLength(1));
      expect(app.read(whatWaitsProvider).waiting, 0);
    });

    test('finished without a connection: after the last photo, by itself', () async {
      await ready();
      await app.read(liveApiProvider).liveRetrieve(id: _live);
      lose();
      await live().addUpdate(_live, note: 'The last one');
      expect(await live().finish(_live), isNull);
      expect(app.read(whatWaitsProvider).waiting, 2);
      final shown = await app.read(liveApiProvider).liveRetrieve(id: _live);
      expect((shown.isLive, shown.finished), (false, true));
      server
        ..unreachable = false
        ..forgetAsked();
      await kept().now();
      await outbox().send();
      await kept().now();
      expect(written(), ['POST live/$_live/updates/', 'POST live/$_live/finish/']);
      expect(rest.published, isTrue);
      expect(app.read(whatWaitsProvider).waiting, 0);
    });

    test('finished for others than who could watch, without a connection', () async {
      await ready();
      final session = await app.read(liveApiProvider).liveRetrieve(id: _live);
      expect(session.visibility, isNot(VisibilityEnum.private));
      lose();
      expect(await live().finish(_live, visibility: VisibilityEnum.private), isNull);
      final shown = await app.read(liveApiProvider).liveRetrieve(id: _live);
      expect((shown.finished, shown.visibility), (true, VisibilityEnum.private));
      await back();
      expect((rest.published, rest.finishedFor), (true, 'private'));
      expect(app.read(whatWaitsProvider).waiting, 0);
    });

    test('another cover out of a video: its picture is kept, and sent later', () async {
      await ready();
      await app.read(liveApiProvider).liveRetrieve(id: _live);
      lose();
      await live().cover(_live, moment: 'v1', picture: Uint8List.fromList([1, 2, 3]));
      expect(rest.covers, isEmpty);
      expect(app.read(whatWaitsProvider).waiting, 1);
      final act = now().acts.single;
      expect((act.errand?.kind, act.body['moment']), (ErrandKind.cover, 'v1'));
      await back();
      expect(rest.covers, [('v1', 'photo-1')]);
      expect(app.read(whatWaitsProvider).waiting, 0);

      await live().cover(_live, moment: 'v1', picture: Uint8List.fromList([4]));
      expect(rest.covers.last, ('v1', 'photo-2'));
      expect(now().acts, isEmpty);
    });

    test('finished over a slow connection, without waiting for it', () async {
      await ready();
      await app.read(liveApiProvider).liveRetrieve(id: _live);
      final (slow, enough) = (Completer<void>(), Completer<void>());
      server
        ..forgetAsked()
        ..wait = slow.future;
      unawaited(live().addUpdate(_live, note: 'The last one'));
      await pumpEventQueue();
      LiveSessionDetail? ended;
      var over = false;
      unawaited(
        live().finish(_live, later: enough.future).then((session) {
          ended = session;
          over = true;
        }),
      );
      await pumpEventQueue();
      expect(over, isFalse);
      enough.complete();
      await pumpEventQueue();
      expect((over, ended), (true, null));
      expect(rest.published, isFalse);
      server.wait = null;
      slow.complete();
      await outbox().send();
      await kept().now();
      expect(written(), ['POST live/$_live/updates/', 'POST live/$_live/finish/']);
      expect(rest.published, isTrue);
      expect(app.read(whatWaitsProvider).waiting, 0);
    });

    test('planned, and called off again', () async {
      await ready();
      await app.read(liveApiProvider).livePlannedList();
      lose();
      await live().plan(
        PlannedLiveRequest(
          id: _other,
          module: ModuleEnum.journaling,
          name: 'Friday',
          startsAt: DateTime.now().add(const Duration(days: 2)),
        ),
      );
      final planned = (await app.read(liveApiProvider).livePlannedList()).single;
      expect((planned.name, planned.mine, planned.author.handle), ('Friday', true, 'ana'));
      expect(waiting(), ['Friday: Planned live']);
      await live().callOff(planned);
      expect(now().acts, isEmpty);
      expect(await app.read(liveApiProvider).livePlannedList(), isEmpty);
    });

    test('signed out: it waits for them, and nobody else sends it', () async {
      await ready();
      lose();
      await live().addUpdate(_live, note: 'Mine');
      await outbox().signedOut();
      await kept().signedOut();
      expect(app.read(whatWaitsProvider).waiting, 0);

      app.dispose();
      server.unreachable = false;
      app = opened(account: '8');
      await outbox().resume();
      expect(rest.moments, isEmpty);

      app.dispose();
      app = opened();
      await outbox().resume();
      expect(rest.moments.single['note'], 'Mine');
      expect(await moments.load(), isEmpty);
    });

    test('nobody was there to be told that it wasn’t taken: it stays, with why', () async {
      await ready();
      lose();
      await live().addUpdate(_live, note: 'Late');
      rest.isLive = false;
      server.unreachable = false;
      await outbox().send();
      final refused = app.read(liveOutboxProvider).refused.single;
      expect(refused.refused, 'It’s over.');
      expect(app.read(whatWaitsProvider).refused, 1);
      app.dispose();
      app = opened();
      await outbox().resume();
      expect(app.read(liveOutboxProvider).refused.single.refused, 'It’s over.');
      await outbox().takeBack(refused.id);
      expect(await moments.load(), isEmpty);
    });
  });

  group('the rules', () {
    KeptAct act(int number, String method, String path, [Json body = const {}]) => KeptAct(
      number: number,
      id: 'act-$number',
      at: DateTime.utc(2026, 12, 29, 10, number),
      method: method,
      path: '${ErrandRules.root}$path',
      body: body,
      errand: const Errand(ErrandKind.like),
    );

    test('what can wait, and what can’t', () {
      bool fits(String method, String path) => ErrandRules.fits(method, '${ErrandRules.root}$path');
      expect(fits('POST', 'feed/$_item/like/'), isTrue);
      expect(fits('POST', 'live/planned/'), isTrue);
      expect(fits('POST', 'live/$_live/finish/'), isTrue);
      expect(fits('POST', 'live/'), isFalse);
      expect(fits('POST', 'live/$_live/video/'), isFalse);
      expect(fits('POST', 'live/$_live/stickers/'), isFalse);
      expect(fits('POST', 'journal/made/$_item/take/'), isFalse);
      expect(fits('POST', 'users/me/delete/'), isFalse);
    });

    test('a sticker is one, another is another', () {
      final joined = ErrandRules.join(act(3, 'DELETE', 'feed/$_item/stickers/heart/'), [
        act(1, 'POST', 'feed/$_item/stickers/heart/'),
        act(2, 'POST', 'feed/$_item/stickers/star/'),
      ], unheard: (_) => true);
      expect(joined.gone, {1});
      expect(joined.act, isNull);
    });

    test('the last word about something made by oneself counts', () {
      final joined = ErrandRules.join(
        act(3, 'PUT', 'journal/made/', {'key': 'a', 'usable': true}),
        [
          act(1, 'PUT', 'journal/made/', {'key': 'a', 'usable': false}),
          act(2, 'PUT', 'journal/made/', {'key': 'b', 'usable': true}),
        ],
        unheard: (_) => true,
      );
      expect(joined.gone, {1});
      expect(joined.act!.number, 3);
    });

    test('read: all of them are told together', () {
      final joined = ErrandRules.join(
        act(2, 'POST', 'notifications/read/', {
          'ids': ['b', 'c'],
        }),
        [
          act(1, 'POST', 'notifications/read/', {
            'ids': ['a', 'b'],
          }),
        ],
        unheard: (_) => true,
      );
      expect(joined.gone, {1});
      expect(joined.act!.body['ids'], ['a', 'b', 'c']);
    });

    test('an errand is written down and read again as it was', () {
      const errand = Errand(ErrandKind.follow, on: false, about: '@budi', more: {'a': 1});
      final read = Errand.fromJson(jsonDecode(jsonEncode(errand.toJson())))!;
      expect(
        (read.kind, read.on, read.about, read.what),
        (ErrandKind.follow, false, '@budi', 'Taken back: Follow'),
      );
      expect(read.more, {'a': 1});
      // From a version that knows more than this one.
      expect(Errand.fromJson({'kind': 'dance'}), isNull);
      for (final kind in ErrandKind.values) {
        expect(kind.look.$2, isNotEmpty);
      }
    });
  });
}
