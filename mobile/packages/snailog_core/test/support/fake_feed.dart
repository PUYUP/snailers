import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';

class MockFeedClient extends Mock implements FeedClient {}

class MockActivityClient extends Mock implements ActivityClient {}

/// The part of [rows] that was asked for: by where it begins, and how many.
List<T> askedPart<T>(Iterable<T> rows, Invocation asked) => rows
    .skip(asked.namedArguments[#offset] as int? ?? 0)
    .take(asked.namedArguments[#limit] as int? ?? 1000)
    .toList();

/// A feed API answering with [items] (default: none) for both segments.
MockFeedClient fakeFeed({List<Map<String, Object?>> items = const []}) {
  final api = MockFeedClient();
  PaginatedFeedItemList page() => PaginatedFeedItemList(
    next: null,
    previous: null,
    results: [for (final json in items) FeedItem.fromJson(json)],
  );
  when(
    () => api.feedList(
      cursor: any(named: 'cursor'),
      pageSize: any(named: 'pageSize'),
      author: any(named: 'author'),
      tag: any(named: 'tag'),
      following: any(named: 'following'),
      module: any(named: 'module'),
      show2: any(named: 'show2'),
    ),
  ).thenAnswer((_) async => page());
  when(
    () => api.feedCollectedList(
      cursor: any(named: 'cursor'),
      pageSize: any(named: 'pageSize'),
      show2: any(named: 'show2'),
    ),
  ).thenAnswer((_) async => page());
  when(() => api.feedAuthorsSuggestedList(module: any(named: 'module')))
      .thenAnswer((_) async => []);
  return api;
}

Profile profile({String? handle = 'ana', String name = 'Ana'}) => Profile(
  handle: handle,
  name: name,
  bio: '',
  avatar: null,
  whoComments: WhoCommentsEnum.everyone,
  webPage: false,
  webUrl: handle == null ? null : 'https://snailog.test/journal/@$handle',
);

/// A feed card as the API returns it; override what the test cares about.
Map<String, Object?> feedItemJson({
  String id = '01900000-0000-7000-8000-0000000000b1',
  String name = 'Tuesday night',
  bool sensitive = false,
  Map<String, Object?>? author,
  List<Map<String, Object?>> materials = const [],
  int hiddenMaterials = 0,
  int likeCount = 0,
  int commentCount = 0,
  String whoComments = 'everyone',
  bool canComment = true,
  bool liked = false,
  List<Map<String, Object?>> stickers = const [],
  String kind = 'creation',
  String? liveSessionId,
  List<Map<String, Object?>> photos = const [],
  String? challenge,
  bool hasSound = false,
}) => {
  'id': id,
  'kind': kind,
  'module': 'journaling',
  'name': name,
  'description': 'Cats everywhere',
  'tags': ['kucing'],
  'sensitive': sensitive,
  'published_at': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
  'author': author ?? {'handle': 'budi', 'name': 'Budi', 'avatar': null},
  'photos': photos,
  'photo_count': photos.length,
  'materials': materials,
  'hidden_materials': hiddenMaterials,
  'like_count': likeCount,
  'visibility': 'public',
  'collect_count': 0,
  'comment_count': commentCount,
  'who_comments': whoComments,
  'can_comment': canComment,
  'liked': liked,
  'collected': false,
  'stickers': stickers,
  'share_url': 'https://snail.example/s/1/',
  'has_sound': hasSound,
  'live_session_id': liveSessionId,
  'pack': '',
  'mine': false,
  'challenge': challenge,
};

Map<String, Object?> feedMaterialJson(String name, {String kind = 'consumable'}) => {
  'usage_id': 'use-$name',
  'item_id': null,
  'name': name,
  'kind': kind,
  'part_name': null,
  'quantity': kind == 'durable' ? null : 1,
  'thumbnail': null,
  'share_url': null,
};

/// An activity stream answering with [activities] (default: none).
MockActivityClient fakeActivity({List<Map<String, Object?>> activities = const []}) {
  final api = MockActivityClient();
  when(
    () => api.activityList(
      cursor: any(named: 'cursor'),
      pageSize: any(named: 'pageSize'),
      author: any(named: 'author'),
      module: any(named: 'module'),
      show2: any(named: 'show2'),
      sort: any(named: 'sort'),
    ),
  ).thenAnswer(
    (_) async => PaginatedActivityList(
      next: null,
      previous: null,
      results: [for (final json in activities) Activity.fromJson(json)],
    ),
  );
  return api;
}

/// JSON for one activity as the API returns it.
Map<String, Object?> activityJson({
  String id = '01900000-0000-7000-8000-0000000000c1',
  String type = 'published',
  Map<String, Object?>? creation,
  String? liveSessionId,
  bool isLive = false,
  String liveStatus = '',
  int? liveSeconds,
  List<Map<String, Object?>> shown = const [],
}) => {
  'id': id,
  'type': type,
  'module': 'journaling',
  'actor': {'handle': 'budi', 'name': 'Budi', 'avatar': null},
  'occurred_at': DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
  'creation': creation ?? feedItemJson(),
  'live_session_id': liveSessionId,
  'is_live': isLive,
  'live_status': liveStatus,
  'live_seconds': liveSeconds,
  'live_cover': null,
  'shown': shown,
  'shown_count': shown.length,
};
