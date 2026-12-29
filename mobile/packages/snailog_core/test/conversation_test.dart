import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show TextEditingValue, TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/api_errors.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/comments/application/conversation.dart';
import 'package:snailog_core/src/features/comments/application/draft.dart';
import 'package:snailog_core/src/features/comments/presentation/words.dart';
import 'package:snailog_core/src/features/feed/application/feed_providers.dart';

import 'support/fake_comments.dart';

const item = PretendTalk.item;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(registerCommentFallbacks);

  late PretendTalk talk;
  late ProviderContainer container;
  late PretendUploader uploader;
  late ProviderSubscription<Talk> here;

  Future<void> start(PretendTalk pretend) async {
    SharedPreferences.setMockInitialValues({});
    talk = pretend;
    uploader = PretendUploader();
    container = ProviderContainer(
      retry: neverByItself,
      overrides: [
        commentsApiProvider.overrideWithValue(talk.api),
        photoUploaderProvider.overrideWithValue(uploader),
        preferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
      ],
    );
    addTearDown(container.dispose);
    here = container.listen(conversationProvider(item), (_, _) {});
  }

  Conversation conversation() => container.read(conversationProvider(item).notifier);
  Talk now() => container.read(conversationProvider(item));
  List<String> shown([String? parent]) => [
    for (final one in now().all([...now().under(parent).mine, ...now().under(parent).ids]))
      one.text,
  ];
  int counted() =>
      (container.read(commentsNowProvider)[item] ?? const []).fold(0, (sum, one) => sum + one.$1);

  /// [count] of them, the last one the newest.
  PretendTalk many(int count, {int repliesToFirst = 0}) {
    final talk = PretendTalk();
    for (var n = 1; n <= count; n++) {
      talk.say('citra', 'number $n', likes: 0);
    }
    for (var n = 1; n <= repliesToFirst; n++) {
      talk.say('dewi', 'answer $n', under: 'c1');
    }
    return talk;
  }

  final me = PretendTalk.person('ana');

  group('reading', () {
    test('hundreds of them come a page at a time, each once', () async {
      await start(many(230));
      await conversation().begin();
      expect(shown(), hasLength(20));
      expect(shown().first, 'number 230');
      for (var page = 2; page <= 12; page++) {
        await conversation().more();
      }
      expect(shown(), hasLength(230));
      expect(shown().toSet(), hasLength(230));
      expect(now().under(null).next, isNull);
      // There's nothing more to ask for.
      final asked = talk.asked.length;
      await conversation().more();
      expect(talk.asked, hasLength(asked));
    });

    test('the replies to one: two come along, the others when they’re wanted', () async {
      await start(many(1, repliesToFirst: 130));
      await conversation().begin();
      expect(shown('c1'), ['answer 1', 'answer 2']);
      expect(now().under('c1').besides(now().comments['c1']!.replyCount), 128);
      await conversation().more('c1');
      expect(shown('c1'), hasLength(20));
      expect(shown('c1').take(3), ['answer 1', 'answer 2', 'answer 3']);
      expect(now().under('c1').besides(now().comments['c1']!.replyCount), 110);
      while (now().under('c1').next != null) {
        await conversation().more('c1');
      }
      expect(shown('c1'), hasLength(130));
      expect(now().under('c1').besides(now().comments['c1']!.replyCount), 0);
      expect(shown('c1').last, 'answer 130');
    });

    test('while a page is on its way it isn’t asked for again', () async {
      await start(many(50));
      unawaited(conversation().begin());
      unawaited(conversation().begin());
      unawaited(conversation().more());
      await pumpEventQueue();
      expect(talk.asked, ['list all 0']);
      unawaited(conversation().more());
      await conversation().more();
      await pumpEventQueue();
      expect(talk.asked, ['list all 0', 'list all 20']);
    });

    test('the newest first, or the best; what comes late of the other order is let go', () async {
      final pretend = many(3);
      pretend.said['c1'] = pretend.said['c1']!.but(likeCount: 8);
      await start(pretend);
      await conversation().begin();
      expect(shown(), ['number 1', 'number 3', 'number 2']);
      final recent = conversation().sort(TalkOrder.recent);
      expect(shown(), isEmpty);
      expect(now().under(null).loading, isTrue);
      final top = conversation().sort(TalkOrder.top);
      await Future.wait([recent, top]);
      expect(now().order, TalkOrder.top);
      expect(shown(), ['number 1', 'number 3', 'number 2']);
      await conversation().sort(TalkOrder.recent);
      expect(shown(), ['number 3', 'number 2', 'number 1']);
    });

    test('without a connection what’s there stays, and it can be tried again', () async {
      await start(many(30));
      talk.offline = true;
      await conversation().begin();
      expect(now().under(null).error, isNotNull);
      expect(now().under(null).begun, isFalse);
      talk.offline = false;
      await conversation().begin();
      expect(shown(), hasLength(20));
      talk.offline = true;
      await conversation().more();
      expect(now().under(null).error, isNotNull);
      expect(shown(), hasLength(20));
      // Whoever pulls the page down is told; nothing is lost by it.
      await expectLater(conversation().startOver(), throwsA(anything));
      expect(shown(), hasLength(20));
      expect(now().under(null).loading, isFalse);
      talk.offline = false;
      await conversation().more();
      expect(shown(), hasLength(30));
      expect(now().under(null).error, isNull);
    });

    test('one of them with what it’s a reply to; and one that is gone', () async {
      final pretend = PretendTalk();
      final a = pretend.say('citra', 'a');
      final b = pretend.say('budi', 'b', under: a);
      final c = pretend.say('citra', 'c', under: b);
      await start(pretend);
      await conversation().open(c);
      expect([for (final one in now().above(c)) one.text], ['a', 'b']);
      expect(now().comments[c]?.text, 'c');
      await conversation().open('nowhere');
      expect(isGone(now().threads['nowhere']!.error!), isTrue);
      talk.offline = true;
      await conversation().open(c);
      expect(now().threads[c]!.error, isNotNull);
      expect(now().above(c), hasLength(2), reason: 'what’s known stays');
      talk.offline = false;
      await conversation().open(c);
      expect(now().threads[c]!.error, isNull);
    });
  });

  group('saying something', () {
    test('it’s there at once, counted once it has arrived, and once', () async {
      await start(many(2));
      await conversation().begin();
      talk.slow = Completer();
      final sent = conversation().say(text: '  hello there  ', me: me);
      expect(shown(), ['hello there', 'number 2', 'number 1']);
      expect(now().sending.values.single.error, isNull);
      expect(counted(), 0);
      talk.slow!.complete();
      expect(await sent, isTrue);
      expect(now().sending, isEmpty);
      expect(counted(), 1);
      // Also when the page is read again.
      await conversation().startOver();
      expect(shown(), ['hello there', 'number 2', 'number 1']);
      expect(now().under(null).mine, isEmpty);
    });

    test('a reply is the last one under what it answers, which counts it', () async {
      await start(many(1, repliesToFirst: 2));
      await conversation().begin();
      await conversation().say(text: 'me too', me: me, parent: 'c1');
      expect(shown('c1').toSet(), {'answer 1', 'answer 2', 'me too'});
      expect(now().under('c1').mine, hasLength(1));
      expect(now().comments['c1']!.replyCount, 3);
      expect(counted(), 0, reason: 'the bubble under the creation counts those about it');
    });

    test('without a connection it says so; trying again sends the same one', () async {
      await start(many(1));
      await conversation().begin();
      talk.offline = true;
      expect(await conversation().say(text: 'hello', me: me), isFalse);
      final id = now().sending.keys.single;
      expect(now().sending[id]!.error, isNotNull);
      expect(shown().first, 'hello');
      expect(counted(), 0);
      // Another order doesn't lose it.
      talk.offline = false;
      await conversation().sort(TalkOrder.recent);
      expect(shown().first, 'hello');
      await conversation().tryAgain(id);
      expect(now().sending, isEmpty);
      expect(talk.said[id]?.text, 'hello');
      expect(counted(), 1);
      await conversation().tryAgain(id);
      expect(talk.asked.where((one) => one.startsWith('say')), hasLength(2));
    });

    test('or let go: then it was never there', () async {
      await start(many(1));
      await conversation().begin();
      talk.offline = true;
      await conversation().say(text: 'never mind', me: me, parent: 'c1');
      expect(now().comments['c1']!.replyCount, 1);
      conversation().letGo(now().sending.keys.single);
      expect(now().sending, isEmpty);
      expect(shown('c1'), isEmpty);
      expect(now().comments['c1']!.replyCount, 0);
    });

    test('photos go first, and aren’t sent twice for one that failed', () async {
      await start(many(0));
      await conversation().begin();
      final photos = [
        for (var n = 0; n < 3; n++)
          PreparedPhoto(photo: Uint8List(n + 1), thumbnail: Uint8List(1), aspectRatio: 0.7),
      ];
      talk.offline = true;
      await conversation().say(text: '', me: me, photos: photos);
      final id = now().sending.keys.single;
      expect(now().sending[id]!.photos, hasLength(3));
      expect(uploader.sent, 3);
      talk.offline = false;
      await conversation().tryAgain(id);
      expect(uploader.sent, 3);
      expect(talk.photosOf[id], ['photo-1', 'photo-2', 'photo-3']);
      // Until the storage gives them back they're shown from here.
      expect(now().sent[id], hasLength(3));
      // What the server says no to needs them again: an upload is good for one time.
      talk.refuses = PretendTalk.error(422, {'detail': 'no'});
      await conversation().say(text: 'b', me: me, photos: photos.take(1).toList());
      final other = now().sending.keys.single;
      await conversation().tryAgain(other);
      expect(uploader.sent, 5);
      expect(talk.photosOf[other], ['photo-5']);
    });

    test('it goes on when the page is left', () async {
      await start(many(1));
      await conversation().begin();
      talk.slow = Completer();
      final sent = conversation().say(text: 'on my way', me: me);
      here.close();
      await pumpEventQueue();
      talk.slow!.complete();
      expect(await sent, isTrue);
      expect(counted(), 1);
      // And then it's put away.
      await pumpEventQueue();
      expect(now().comments, isEmpty);
    });

    test('one that failed is in the place to write again after the app was closed', () async {
      await start(many(1));
      talk.offline = true;
      await conversation().say(text: 'don’t lose me', me: me, parent: 'c1');
      final place = (item: item, parent: 'c1');
      // As long as the app is open it's to be seen where it was said.
      final open = container.listen(draftProvider(place), (_, _) {});
      expect(open.read().words.text, isEmpty);
      open.close();
      here.close();
      container.dispose();
      container = ProviderContainer(
        overrides: [
          commentsApiProvider.overrideWithValue(talk.api),
          preferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        ],
      );
      addTearDown(container.dispose);
      container.listen(draftProvider(place), (_, _) {});
      expect(container.read(draftProvider(place)).words.text, 'don’t lose me');
    });
  });

  group('with one of them', () {
    test('hearts: every tap counts, and only the last one matters', () async {
      await start(many(1));
      await conversation().begin();
      final taps = [
        conversation().like('c1', on: true),
        conversation().like('c1', on: false),
        conversation().like('c1', on: true),
      ];
      expect(now().comments['c1']!.liked, isTrue);
      expect(now().comments['c1']!.likeCount, 1);
      // A page that comes meanwhile doesn't know of it yet.
      await conversation().startOver();
      expect(now().comments['c1']!.liked, isTrue);
      await Future.wait(taps);
      expect(talk.asked.where((one) => one.contains('like')), ['like c1', 'unlike c1', 'like c1']);
      expect(talk.said['c1']!.likeCount, 1);
      expect(now().comments['c1']!.likeCount, 1);
      // Twice the same is once.
      await conversation().like('c1', on: true);
      expect(talk.said['c1']!.likeCount, 1);
    });

    test('a heart that can’t be sent is taken back', () async {
      await start(many(1));
      await conversation().begin();
      talk.offline = true;
      final done = conversation().like('c1', on: true);
      expect(now().comments['c1']!.liked, isTrue);
      await expectLater(done, throwsA(anything));
      expect(now().comments['c1']!.liked, isFalse);
      expect(now().comments['c1']!.likeCount, 0);
      talk.offline = false;
      await conversation().like('c1', on: true);
      expect(talk.said['c1']!.liked, isTrue);
    });

    test('changing and deleting mine', () async {
      final pretend = PretendTalk();
      final alone = pretend.say('ana', 'helo');
      final answered = pretend.say('ana', 'who knows?');
      final answer = pretend.say('ana', 'me', under: answered);
      await start(pretend);
      await conversation().begin();
      await conversation().change(alone, ' hello ');
      expect(now().comments[alone]!.text, 'hello');
      expect(now().comments[alone]!.editedAt, isNotNull);
      await conversation().takeBack(alone);
      expect(now().comments, isNot(contains(alone)));
      expect(counted(), -1);
      // One with replies leaves its place to them.
      await conversation().takeBack(answered);
      expect(now().comments[answered]!.deleted, isTrue);
      expect(now().comments[answered]!.text, isEmpty);
      expect(shown(answered), ['me']);
      expect(counted(), -2);
      // Until the last of them goes as well.
      await conversation().takeBack(answer);
      expect(now().under(null).ids, isEmpty);
      expect(now().comments, isEmpty);
    });

    test('as the maker: hiding, showing again and pinning', () async {
      final pretend = PretendTalk(me: 'budi');
      for (var n = 1; n <= 4; n++) {
        pretend.say('citra', 'number $n');
      }
      pretend.say('dewi', 'rude', under: 'c2');
      await start(pretend);
      await conversation().begin();
      await conversation().pin('c1', on: true);
      expect(shown().first, 'number 1');
      await conversation().pin('c3', on: true);
      expect(shown().first, 'number 3');
      expect(
        [
          for (final one in now().comments.values)
            if (one.pinned) one.text,
        ],
        ['number 3'],
      );

      await conversation().hide('c4', on: true);
      expect(shown(), isNot(contains('number 4')));
      expect(now().hiddenCount, 1);
      expect(counted(), -1);
      await conversation().hide('c5', on: true);
      expect(now().comments['c2']!.replyCount, 0);
      expect(shown('c2'), isEmpty);
      expect(counted(), -1, reason: 'it was a reply');

      await conversation().begin(hiddenOnes);
      expect(shown(hiddenOnes), ['rude', 'number 4']);
      await conversation().hide('c4', on: false);
      expect(shown(hiddenOnes), ['rude']);
      expect(shown(), contains('number 4'));
      expect(now().hiddenCount, 1);
      await conversation().hide('c5', on: false);
      expect(shown('c2'), ['rude']);
      expect(counted(), 0);
    });

    test('reporting one, and blocking who wrote it, puts them out of my sight', () async {
      final pretend = PretendTalk();
      final bad = pretend.say('mallory', 'bad');
      pretend.say('mallory', 'worse');
      final good = pretend.say('citra', 'good');
      pretend.say('mallory', 'bad again', under: good);
      await start(pretend);
      await conversation().begin();
      await conversation().report(bad, ReportReasonEnum.spam, 'look');
      expect(shown(), ['good', 'worse']);
      expect(counted(), -1);
      conversation().without('mallory');
      expect(shown(), ['good']);
      expect(shown(good), isEmpty);
      expect(now().comments[good]!.replyCount, 0);
      expect(counted(), -2);
    });
  });

  group('words', () {
    test('people, hashtags and links in a text', () {
      String kinds(String text, {Set<String>? people}) => [
        for (final piece in piecesOf(text, people: people))
          if (piece.kind != PieceKind.words) '${piece.kind.name} ${piece.text}',
      ].join(', ');
      expect(
        kinds('Hi @citra.dewi, see #junkjournal at https://snailog.com/x?a=1. Bye!'),
        'person @citra.dewi, tag #junkjournal, link https://snailog.com/x?a=1',
      );
      // Not an address, not a number, not a word with something in front of it.
      expect(kinds('mail me@here.com #1 a#b x@y'), '');
      expect(kinds('@Budi and @eka', people: {'budi'}), 'person @Budi');
      expect(kinds('#ジャーナル です (www.example.com)'), 'tag #ジャーナル, link www.example.com');
      const all = 'One @budi, two #three (https://a.b/c).';
      expect([for (final piece in piecesOf(all)) piece.text].join(), all);
    });

    test('what’s being typed is completed where the cursor is', () {
      final words = WordsController(text: 'Hi @ci and more');
      addTearDown(words.dispose);
      words.selection = const TextSelection.collapsed(offset: 6);
      expect(words.sought, '@ci');
      words.complete('@citra');
      expect(words.text, 'Hi @citra and more');
      expect(words.selection.baseOffset, 10);
      expect(words.sought, isNull);
      words
        ..text = 'Look'
        ..selection = const TextSelection.collapsed(offset: 4)
        ..begin('#');
      expect(words.text, 'Look #');
      words
        ..value = const TextEditingValue(
          text: 'Look #was',
          selection: TextSelection.collapsed(offset: 9),
        )
        ..complete('#washi');
      expect(words.text, 'Look #washi ');
    });
  });
}
