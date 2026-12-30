import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';
import 'package:snailog_core/src/features/comments/application/conversation.dart' show CommentBut;

class MockCommentsClient extends Mock implements CommentsClient {}

/// What the pretend conversation is asked with.
void registerCommentFallbacks() {
  registerFallbackValue(const NewCommentRequest());
  registerFallbackValue(const PatchedChangeCommentRequest());
  registerFallbackValue(const ReportRequest(reason: ReportReasonEnum.spam));
  registerFallbackValue(const WhoCommentsRequest(whoComments: WhoCommentsEnum.everyone));
}

/// Takes any file for a photo, and brings it at once.
class PretendUploader implements PhotoUploader {
  PretendUploader({this.aspectRatio = 1});

  final double aspectRatio;
  int sent = 0;

  /// The storage can't be reached.
  bool offline = false;

  @override
  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) async =>
      PreparedPhoto(photo: file, thumbnail: file, aspectRatio: aspectRatio);

  @override
  Future<String> send(PreparedPhoto photo, {void Function(double)? onProgress}) async {
    if (offline) {
      throw DioException.connectionError(requestOptions: RequestOptions(), reason: 'offline');
    }
    return 'photo-${++sent}';
  }
}

/// What's said about one creation, as the server keeps it: enough of it to test the app without
/// one. The real thing is tested in `backend/tests/test_comments.py`.
class PretendTalk {
  PretendTalk({this.me = 'ana', this.maker = 'budi'}) {
    _answers();
  }

  static const item = '01900000-0000-7000-8000-0000000000b1';

  final String me;
  final String maker;
  final MockCommentsClient api = MockCommentsClient();
  final Map<String, Comment> said = {};
  final Map<String, FeedCommentsListSort?> sorted = {};

  /// What was asked of it, in short.
  final List<String> asked = [];

  /// Nothing gets through.
  bool offline = false;

  /// What it says to the next thing that's said there.
  DioException? refuses;

  /// It takes its time with what's said until this is done.
  Completer<void>? slow;

  /// The photos that came with each comment.
  final Map<String, List<String>> photosOf = {};

  static final _now = DateTime.now().toUtc();

  static Author person(String handle) => Author(
    handle: handle,
    name: '${handle[0].toUpperCase()}${handle.substring(1)}',
    avatar: null,
  );

  /// [who] says something; its id. The first one is the longest ago.
  String say(
    String who,
    String text, {
    String? under,
    int likes = 0,
    int photos = 0,
    List<String> mentions = const [],
    Duration? ago,
    String? id,
  }) {
    final name = id ?? 'c${said.length + 1}';
    said[name] = Comment(
      id: name,
      itemId: item,
      parentId: under,
      author: person(who),
      byMaker: who == maker,
      mine: who == me,
      text: text,
      mentions: mentions,
      photos: [
        for (var n = 0; n < photos; n++)
          CommentPhoto(
            image: 'https://pictures.test/$name-$n.jpg',
            thumbnail: 'https://pictures.test/$name-$n-small.jpg',
            aspectRatio: 0.8,
          ),
      ],
      createdAt: _now.subtract(ago ?? Duration(hours: 40) - Duration(minutes: said.length)),
      editedAt: null,
      editableUntil: who == me ? _now.add(const Duration(minutes: 14)) : null,
      deleted: false,
      hidden: false,
      pinned: false,
      likeCount: likes,
      liked: false,
      replyCount: 0,
    );
    return name;
  }

  static DioException error(int status, [Object? data]) {
    final request = RequestOptions(path: '/');
    return DioException.badResponse(
      statusCode: status,
      requestOptions: request,
      response: Response(requestOptions: request, statusCode: status, data: data),
    );
  }

  void _reach(String what) {
    asked.add(what);
    if (offline) {
      throw DioException.connectionError(
        requestOptions: RequestOptions(path: '/'),
        reason: 'no',
      );
    }
  }

  Comment _there(String id) => said[id] ?? (throw error(404, {'detail': 'Not found.'}));

  Iterable<Comment> _under(String? parent) =>
      said.values.where((one) => one.parentId == parent && !one.hidden);

  Comment _seen(Comment one) => one.but(replyCount: _under(one.id).length);

  PaginatedCommentList _page(List<Comment> all, Map<Symbol, Object?> how) {
    final from = int.parse(how[#cursor] as String? ?? '0');
    final to = from + (how[#pageSize]! as int);
    final page = all.skip(from).take(to - from).map(_seen).toList();
    return PaginatedCommentList(
      next: to < all.length ? 'https://pretend.test/?cursor=$to' : null,
      previous: null,
      results: page,
      replies: [for (final one in page) ..._under(one.id).take(2).map(_seen)],
      hiddenCount: how[#cursor] == null && me == maker
          ? said.values.where((one) => one.hidden).length
          : 0,
    );
  }

  void _answers() {
    when(
      () => api.feedCommentsList(
        item: any(named: 'item'),
        cursor: any(named: 'cursor'),
        hidden: any(named: 'hidden'),
        pageSize: any(named: 'pageSize'),
        parent: any(named: 'parent'),
        sort: any(named: 'sort'),
      ),
    ).thenAnswer((call) async {
      final how = call.namedArguments;
      final parent = how[#parent] as String?;
      _reach('list ${parent ?? (how[#hidden] == true ? 'hidden' : 'all')} ${how[#cursor] ?? 0}');
      if (parent != null) _there(parent);
      if (how[#hidden] == true) {
        return _page(said.values.where((one) => one.hidden).toList().reversed.toList(), how);
      }
      final all = _under(parent).toList();
      if (parent == null) {
        int worth(Comment one) =>
            (one.pinned ? 1 << 20 : 0) + one.likeCount + 2 * _under(one.id).length;
        final recent = how[#sort] == FeedCommentsListSort.recent;
        all.sort((a, b) {
          final better = recent ? 0 : worth(b).compareTo(worth(a));
          return better != 0 ? better : b.createdAt.compareTo(a.createdAt);
        });
      }
      return _page(all, how);
    });
    when(() => api.feedCommentsRetrieve(id: any(named: 'id'))).thenAnswer((call) async {
      final id = call.namedArguments[#id]! as String;
      _reach('one $id');
      final above = <Comment>[];
      for (var one = _there(id); one.parentId != null; one = _there(one.parentId!)) {
        above.insert(0, _seen(_there(one.parentId!)));
      }
      return CommentThread(itemId: item, above: above, comment: _seen(_there(id)));
    });
    when(
      () => api.feedCommentsCreate(
        item: any(named: 'item'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((call) async {
      final body = call.namedArguments[#body]! as NewCommentRequest;
      _reach('say ${body.text}');
      if (slow case final waits?) await waits.future;
      if (refuses case final no?) {
        refuses = null;
        throw no;
      }
      if (body.parentId case final to?) _there(to);
      if (!said.containsKey(body.id)) {
        say(
          me,
          body.text ?? '',
          under: body.parentId,
          id: body.id,
          photos: body.photos?.length ?? 0,
          ago: Duration.zero,
        );
        photosOf[body.id!] = body.photos ?? const [];
      }
      return _seen(said[body.id]!);
    });
    when(
      () => api.feedCommentsPartialUpdate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((call) async {
      final id = call.namedArguments[#id]! as String;
      _reach('change $id');
      final after = _there(id)
          .but(text: (call.namedArguments[#body]! as PatchedChangeCommentRequest).text);
      said[id] = Comment.fromJson({
        ...after.toJson(),
        'edited_at': DateTime.now().toIso8601String(),
      });
      return _seen(said[id]!);
    });
    when(() => api.feedCommentsDestroy(id: any(named: 'id'))).thenAnswer((call) async {
      final id = call.namedArguments[#id]! as String;
      _reach('delete $id');
      final one = _there(id);
      if (_under(id).isEmpty) {
        said.remove(id);
      } else {
        said[id] = one.but(deleted: true, text: '');
      }
    });
    CommentLikes liked(String id, {required bool on}) {
      _reach('${on ? 'like' : 'unlike'} $id');
      final one = _there(id);
      final after = said[id] = one.but(liked: on, likeCount: one.likeCount + (on ? 1 : -1));
      return CommentLikes(likeCount: after.likeCount, liked: on);
    }

    when(() => api.feedCommentsLikeCreate(id: any(named: 'id')))
        .thenAnswer((call) async => liked(call.namedArguments[#id]! as String, on: true));
    when(() => api.feedCommentsLikeDestroy(id: any(named: 'id')))
        .thenAnswer((call) async => liked(call.namedArguments[#id]! as String, on: false));
    Comment hidden(String id, {required bool on}) {
      _reach('${on ? 'hide' : 'show'} $id');
      return _seen(said[id] = _there(id).but(hidden: on, pinned: false));
    }

    when(() => api.feedCommentsHideCreate(id: any(named: 'id')))
        .thenAnswer((call) async => hidden(call.namedArguments[#id]! as String, on: true));
    when(() => api.feedCommentsHideDestroy(id: any(named: 'id')))
        .thenAnswer((call) async => hidden(call.namedArguments[#id]! as String, on: false));
    Comment pinned(String id, {required bool on}) {
      _reach('${on ? 'pin' : 'unpin'} $id');
      said.updateAll((_, one) => one.pinned ? one.but(pinned: false) : one);
      return _seen(said[id] = _there(id).but(pinned: on));
    }

    when(() => api.feedCommentsPinCreate(id: any(named: 'id')))
        .thenAnswer((call) async => pinned(call.namedArguments[#id]! as String, on: true));
    when(() => api.feedCommentsPinDestroy(id: any(named: 'id')))
        .thenAnswer((call) async => pinned(call.namedArguments[#id]! as String, on: false));
    when(
      () => api.feedCommentsReportCreate(
        id: any(named: 'id'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((call) async {
      final id = call.namedArguments[#id]! as String;
      _reach('report $id');
      said.remove(id);
    });
    when(
      () => api.feedCommentsWhoUpdate(
        item: any(named: 'item'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((call) async {
      final body = call.namedArguments[#body]! as WhoCommentsRequest;
      _reach('who ${body.whoComments.toJson()}');
      return WhoComments(whoComments: body.whoComments);
    });
    when(
      () => api.feedCommentsPeopleList(
        item: any(named: 'item'),
        q: any(named: 'q'),
      ),
    ).thenAnswer((call) async {
      final begins = call.namedArguments[#q] as String? ?? '';
      _reach('people $begins');
      return [
        for (final handle in {maker, for (final one in said.values) ?one.author.handle})
          if (handle != me && handle.startsWith(begins)) person(handle),
      ];
    });
  }
}
