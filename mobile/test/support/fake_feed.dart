import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';

class MockFeedClient extends Mock implements FeedClient {}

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
      module: any(named: 'module'),
    ),
  ).thenAnswer((_) async => page());
  when(
    () => api.feedCollectedList(
      cursor: any(named: 'cursor'),
      pageSize: any(named: 'pageSize'),
    ),
  ).thenAnswer((_) async => page());
  return api;
}

Profile profile({String? handle = 'ana', String name = 'Ana'}) =>
    Profile(handle: handle, name: name, bio: '', avatar: null);

/// A feed card as the API returns it; override what the test cares about.
Map<String, Object?> feedItemJson({
  String id = '01900000-0000-7000-8000-0000000000b1',
  String name = 'Tuesday night',
  bool sensitive = false,
  Map<String, Object?>? author,
  List<Map<String, Object?>> materials = const [],
  int hiddenMaterials = 0,
  int likeCount = 0,
  bool liked = false,
}) => {
  'id': id,
  'module': 'journaling',
  'name': name,
  'description': 'Cats everywhere',
  'tags': ['kucing'],
  'sensitive': sensitive,
  'published_at': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
  'author': author ?? {'handle': 'budi', 'name': 'Budi', 'avatar': null},
  'photos': <Object>[],
  'materials': materials,
  'hidden_materials': hiddenMaterials,
  'like_count': likeCount,
  'collect_count': 0,
  'liked': liked,
  'collected': false,
  'share_url': 'https://snail.example/s/1/',
};
