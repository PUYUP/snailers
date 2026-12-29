import 'package:mocktail/mocktail.dart';
import 'package:snailog_api/api_v1.dart';

class MockCollectionClient extends Mock implements CollectionClient {}

/// A collection API whose list endpoints answer with [items] (default: none).
MockCollectionClient emptyCollection({List<Map<String, Object?>> items = const []}) {
  final api = MockCollectionClient();
  when(
    () => api.collectionItemsList(
      cursor: any(named: 'cursor'),
      pageSize: any(named: 'pageSize'),
      module: any(named: 'module'),
      kind: any(named: 'kind'),
      inventory: any(named: 'inventory'),
      status: any(named: 'status'),
      wishlist: any(named: 'wishlist'),
      low: any(named: 'low'),
      retired: any(named: 'retired'),
      archived: any(named: 'archived'),
      draft: any(named: 'draft'),
      usable: any(named: 'usable'),
      tag: any(named: 'tag'),
      q: any(named: 'q'),
    ),
  ).thenAnswer(
    (call) async => PaginatedItemList(
      next: null,
      previous: null,
      results: [
        for (final json in items)
          if (call.namedArguments[#low] != true || json['days_left'] != null) Item.fromJson(json),
      ],
    ),
  );
  when(
    () => api.collectionItemsUseList(
      id: any(named: 'id'),
      utcOffset: any(named: 'utcOffset'),
    ),
  ).thenAnswer((_) async => const []);
  when(api.collectionTagsList).thenAnswer((_) async => const []);
  when(
    () => api.collectionItemsCountRetrieve(
      module: any(named: 'module'),
      kind: any(named: 'kind'),
      inventory: any(named: 'inventory'),
      status: any(named: 'status'),
      wishlist: any(named: 'wishlist'),
      low: any(named: 'low'),
      retired: any(named: 'retired'),
      archived: any(named: 'archived'),
      draft: any(named: 'draft'),
      usable: any(named: 'usable'),
      tag: any(named: 'tag'),
      q: any(named: 'q'),
    ),
  ).thenAnswer((_) async => ItemCount(count: items.length));
  return api;
}

/// JSON for an item as the API returns it; override what the test cares about.
Map<String, Object?> itemJson({
  String id = '01900000-0000-7000-8000-000000000001',
  String kind = 'consumable',
  String name = 'Cats & Friends',
  String unit = '',
  String status = 'active',
  List<Map<String, Object?>>? parts,
  List<String> tags = const [],
  Map<String, Object?> extra = const {},
}) => {
  'id': id,
  'module': 'journaling',
  'kind': kind,
  'name': name,
  'description': '',
  'unit': unit,
  'status': status,
  'visibility': 'private',
  'shared_acquisition_fields': <String>[],
  'tags': tags,
  'parts': parts ?? [partJson(quantity: kind == 'creation' ? 1 : 0)],
  'cover_photo': null,
  'cover_aspect_ratio': null,
  'archived': false,
  'share_url': null,
  'sensitive': false,
  'buy_again': false,
  'days_left': null,
  'times_used': 0,
  'live_session_id': null,
  'pack': '',
  'published_at': kind == 'creation' ? '2026-11-19T10:00:00Z' : null,
  'created_at': '2026-11-19T10:00:00Z',
  'updated_at': '2026-11-19T10:00:00Z',
  ...extra,
};

Map<String, Object?> partJson({
  String id = '01900000-0000-7000-8000-0000000000a1',
  String name = '',
  int perUnit = 1,
  int quantity = 0,
}) => {
  'id': id,
  'name': name,
  'per_unit': perUnit,
  'quantity': quantity,
  'is_default': name.isEmpty,
};

Map<String, Object?> detailJson(
  Map<String, Object?> item, {
  List<Map<String, Object?>> lots = const [],
  int timesUsed = 0,
  String? liveSessionId,
}) => {
  ...item,
  'lots': lots,
  'photos': <Object>[],
  'times_used': timesUsed,
  'minutes_spent': 0,
  'live_minutes': 0,
  'live_session_id': liveSessionId,
};
