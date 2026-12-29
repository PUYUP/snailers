// End-to-end smoke test of the *generated* client against a running backend.
//
//   make up && make dev      # in another terminal
//   make smoke
//
// Signs up a throwaway user, reads the verification code from Mailpit, verifies,
// calls the domain API with the JWT, rotates the refresh token, walks through the
// whole collection (items, purchases, photos, usage, sharing) and deletes the account.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_api/auth.dart' as auth;

Future<void> main() async {
  final baseUrl =
      Platform.environment['API_BASE_URL'] ?? 'http://localhost:8000';
  final mailpit =
      Platform.environment['MAILPIT_URL'] ?? 'http://localhost:8025';
  final email = 'smoke+${DateTime.now().millisecondsSinceEpoch}@example.com';
  final dio = Dio(BaseOptions(baseUrl: baseUrl));
  final authApi = auth.AuthApi(dio);

  step('signup $email');
  final signup = await authApi.authenticationAccount.postAuthSignup(
    body: auth.Signup(
      email: auth.Email(email),
      password: auth.Password('Sn4il-stamp-pw!'),
    ),
  );
  final sessionToken = switch (signup) {
    auth.PostAuthSignup401(:final value) => value.meta.sessionToken!,
    final other => fail('expected pending verify_email flow, got $other'),
  };

  step('fetch verification code from Mailpit');
  final code = await _latestCode(Dio(BaseOptions(baseUrl: mailpit)), email);

  step('verify email with code $code');
  final verified = await authApi.authenticationAccount.postAuthEmailVerify(
    body: auth.VerifyEmail(key: code),
    options: Options(headers: {'X-Session-Token': sessionToken}),
  );
  final meta = switch (verified) {
    auth.PostAuthEmailVerify200(:final value) => value.meta,
    final other => fail('verification failed: $other'),
  };

  step('GET /api/v1/users/me/ with the access token');
  final api = SnailogApiV1(
    Dio(
      BaseOptions(
        baseUrl: baseUrl,
        headers: {'Authorization': 'Bearer ${meta.accessToken}'},
      ),
    ),
  );
  final me = await api.users.usersMeRetrieve();
  if (me.email != email) fail('unexpected user ${me.email}');

  step('PATCH name');
  final patched = await api.users.usersMePartialUpdate(
    body: PatchedUserRequest(name: 'Smoke'),
  );
  if (patched.name != 'Smoke') fail('name not updated');

  step('refresh token rotation');
  final refreshed = await authApi.tokens.postTokensRefresh(
    body: auth.PostTokensRefreshRequest(
      refreshToken: auth.RefreshToken(meta.refreshToken!),
    ),
  );
  if (refreshed is! auth.PostTokensRefresh200)
    fail('refresh failed: $refreshed');
  if (refreshed.value.data.refreshToken?.value == meta.refreshToken)
    fail('refresh not rotated');

  try {
    await _collection(api, authApi, baseUrl, email);
  } on DioException catch (error) {
    final request = error.requestOptions;
    fail(
      '${request.method} ${request.path} → ${error.response?.statusCode}: ${error.response?.data}',
    );
  }

  stdout.writeln('\n✓ generated client and backend agree on every call');
}

Future<void> _collection(
  SnailogApiV1 api,
  auth.AuthApi authApi,
  String baseUrl,
  String email,
) async {
  final c = api.collection;
  final anonymous = Dio(
    BaseOptions(baseUrl: baseUrl, validateStatus: (_) => true),
  );

  step('collection: sticker sheet with two designs, bought in rupiah');
  final sheet = await c.collectionItemsCreate(
    body: const ItemCreateRequest(
      kind: KindEnum.consumable,
      name: 'Smoke stickers',
      unit: 'sheet',
      tags: ['#Smoke', 'cat'],
      parts: [
        ItemPartInputRequest(name: 'Cat', perUnit: 1),
        ItemPartInputRequest(name: 'Dog', perUnit: 2),
      ],
    ),
  );
  await c.collectionItemsLotsCreate(
    id: sheet.id,
    body: const LotCreateRequest(
      units: 3,
      unitPrice: '15000',
      currency: 'IDR',
      place: 'Toko A',
    ),
  );
  var detail = await c.collectionItemsRetrieve(id: sheet.id);
  final stock = {for (final p in detail.parts) p.name: p.quantity};
  if (stock['Cat'] != 3 || stock['Dog'] != 6) fail('unexpected stock $stock');
  final cat = detail.parts.firstWhere((p) => p.name == 'Cat');

  step('collection: photo straight to the storage, then behind a signed URL');
  final photo = await c.collectionItemsPhotosCreate(
    id: sheet.id,
    body: PhotoCreateRequest(
      photo: await _upload(api, anonymous),
      caption: 'front',
    ),
  );
  final image = await anonymous.get<List<int>>(
    photo.thumbnail,
    options: Options(responseType: ResponseType.bytes),
  );
  if (image.statusCode != 200 ||
      image.headers.value('content-type') != 'image/jpeg') {
    fail('signed thumbnail not served: ${image.statusCode} ${image.headers}');
  }
  // What's behind the `#` is only its name; the signature comes before that.
  final signed = photo.thumbnail.split('#').first;
  final tampered = await anonymous.get<Object?>(
    '${signed.substring(0, signed.length - 4)}xx/',
  );
  if (tampered.statusCode != 404)
    fail('tampered media URL answered ${tampered.statusCode}');

  step('collection: use 2 cats in a journal, take them back, use a dog');
  final journal = await c.collectionItemsCreate(
    body: const ItemCreateRequest(
      kind: KindEnum.creation,
      name: 'Smoke journal',
    ),
  );
  final usage = await c.collectionUsagesCreate(
    body: UsageCreateRequest(
      creation: journal.id,
      material: sheet.id,
      part: cat.id,
      quantity: 2,
    ),
  );
  if (usage.lots.single.quantity != 2 || usage.reversedAt != null)
    fail('usage not traced');
  final reversed = await c.collectionUsagesReverseCreate(
    id: usage.id,
    body: const UsageReverseRequest(note: 'peeled off'),
  );
  if (reversed.reversedAt == null || reversed.reversalNote != 'peeled off')
    fail('not reversed');
  await c.collectionUsagesCreate(
    body: UsageCreateRequest(
      creation: journal.id,
      material: sheet.id,
      part: detail.parts.firstWhere((p) => p.name == 'Dog').id,
      quantity: 1,
    ),
  );

  step('collection: a creation made with materials in one go (all or nothing)');
  final card = await c.collectionItemsCreate(
    body: ItemCreateRequest(
      kind: KindEnum.creation,
      name: 'Smoke card',
      materials: [
        MaterialInputRequest(material: sheet.id, part: cat.id, quantity: 1),
      ],
    ),
  );
  final cardMaterials = await c.collectionItemsMaterialsList(id: card.id);
  if (cardMaterials.results.single.quantity != 1)
    fail('card materials not recorded');
  final before = (await c.collectionItemsList(pageSize: 100)).results.length;
  await _expectStatus(
    400,
    () => c.collectionItemsCreate(
      body: ItemCreateRequest(
        kind: KindEnum.creation,
        name: 'Too greedy',
        materials: [
          MaterialInputRequest(material: sheet.id, part: cat.id, quantity: 99),
        ],
      ),
    ),
  );
  if ((await c.collectionItemsList(pageSize: 100)).results.length != before) {
    fail('a failed creation was half-saved');
  }

  step('collection: a pen used up can no longer be used');
  final pen = await c.collectionItemsCreate(
    body: const ItemCreateRequest(kind: KindEnum.durable, name: 'Smoke pen'),
  );
  await c.collectionUsagesCreate(
    body: UsageCreateRequest(creation: journal.id, material: pen.id),
  );
  await c.collectionItemsPartialUpdate(
    id: pen.id,
    body: const PatchedItemUpdateRequest(status: StatusEnum.usedUp),
  );
  await _expectStatus(
    400,
    () => c.collectionUsagesCreate(
      body: UsageCreateRequest(creation: journal.id, material: pen.id),
    ),
  );

  step('collection: a design added later gets units from past purchases');
  final bird = await c.collectionItemsPartsCreate(
    id: sheet.id,
    body: const PartCreateRequest(name: 'Bird', perUnit: 1),
  );
  if (bird.quantity != 3) fail('bird stock ${bird.quantity}');
  detail = await c.collectionItemsRetrieve(id: sheet.id);
  final now = {for (final p in detail.parts) p.name: p.quantity};
  if (now['Cat'] != 2 || now['Dog'] != 5 || now['Bird'] != 3)
    fail('unexpected stock $now');

  step('collection: history, tags');
  final history = await c.collectionItemsHistoryList(id: sheet.id);
  final types = history.results.map((e) => e.type.toJson()).toSet();
  for (final type in [
    'created',
    'acquired',
    'photo_added',
    'used',
    'usage_reversed',
    'part_added',
  ]) {
    if (!types.contains(type)) fail('history lacks $type: $types');
  }
  final tags = await c.collectionTagsList();
  if (!tags.any((t) => t.name == 'smoke'))
    fail('tags ${tags.map((t) => t.name)}');

  step(
    'collection: a copy for the phone, and what was used without a connection',
  );
  final copy = <String, ItemDetail>{};
  String? place;
  Future<void> pull() async {
    for (var more = true; more;) {
      final part = await c.collectionCopyRetrieve(after: place);
      copy.addAll({for (final item in part.items) item.id: item});
      place = part.next;
      more = part.more;
    }
  }

  int left() =>
      copy[sheet.id]!.parts.firstWhere((p) => p.id == bird.id).quantity;
  await pull();
  if (left() != 3 || copy[journal.id]?.name != 'Smoke journal')
    fail('unexpected copy ${copy.values.map((item) => item.name)}');
  final late = UsageCreateRequest(
    id:
        '01900000-0000-7000-8000-'
        '${DateTime.now().millisecondsSinceEpoch.toRadixString(16).padLeft(12, '0')}',
    creation: card.id,
    material: sheet.id,
    part: bird.id,
    quantity: 5, // more than the phone's other half knew of
    occurredAt: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
    late2: true,
  );
  await c.collectionUsagesCreate(body: late);
  await _expectStatus(409, () => c.collectionUsagesCreate(body: late));
  copy.clear();
  await pull();
  if (left() != 0) fail('${left()} birds left');
  final [fresh] = await c.collectionPhotosList(ids: photo.id);
  if (fresh.id != photo.id || !fresh.thumbnail.contains('#'))
    fail('no lasting name on ${fresh.thumbnail}');

  step('sharing: link-only journal hides its private sticker sheet');
  final shared = await c.collectionItemsPartialUpdate(
    id: journal.id,
    body: const PatchedItemUpdateRequest(visibility: VisibilityEnum.unlisted),
  );
  final link = shared.shareUrl ?? fail('no share link');
  final public = await api.public.publicItemsRetrieve(id: journal.id);
  // The dog sticker and the pen are both private: listed as a count only.
  if (public.materials.isNotEmpty || public.hiddenMaterials != 2) {
    fail('private materials shown: ${public.materials.map((m) => m.name)}');
  }
  final page = await anonymous.get<String>(
    link,
    options: Options(responseType: ResponseType.plain),
  );
  if (page.statusCode != 200 ||
      !page.data!.contains('Smoke journal') ||
      page.data!.contains('Smoke stickers')) {
    fail('share page wrong (${page.statusCode})');
  }
  await _expectStatus(404, () => api.public.publicItemsRetrieve(id: sheet.id));

  step('profile: pick a handle; the email never shows');
  final handle = 'smoke${DateTime.now().millisecondsSinceEpoch % 100000000}';
  final profile = await api.users.usersMeProfilePartialUpdate(
    body: PatchedProfileRequest(handle: handle, bio: 'smoke test'),
  );
  if (profile.handle != handle) fail('handle not saved: ${profile.handle}');

  step('feed: a public creation shows up; like and collect it');
  final publicPage = await c.collectionItemsCreate(
    body: const ItemCreateRequest(
      kind: KindEnum.creation,
      name: 'Smoke public page',
      visibility: VisibilityEnum.public,
    ),
  );
  final feed = await api.feed.feedList(author: handle);
  if (feed.results.map((i) => i.id).single != publicPage.id)
    fail('feed: ${feed.results.map((i) => i.name)}');
  if (feed.results.single.author.handle != handle) fail('author not shown');
  final liked = await api.feed.feedLikeCreate(id: publicPage.id);
  final collected = await api.feed.feedCollectCreate(id: publicPage.id);
  if (!liked.liked || !collected.collected) fail('reactions not saved');
  if ((await api.feed.feedCollectedList()).results.single.id != publicPage.id)
    fail('collected list');

  step('feed: and take back what was given');
  await api.feed.feedStickersCreate(
    id: publicPage.id,
    sticker: FeedStickersCreateSticker.soCozy,
  );
  await api.feed.feedStickersDestroy(
    id: publicPage.id,
    sticker: FeedStickersDestroySticker.soCozy,
  );
  await api.feed.feedLikeDestroy(id: publicPage.id);
  await api.feed.feedCollectDestroy(id: publicPage.id);
  final plain = await api.feed.feedRetrieve(id: publicPage.id);
  if (plain.liked || plain.collected || plain.stickers.isNotEmpty)
    fail('reactions not taken back');
  await api.feed.feedTagsFollowCreate(name: 'smoke');
  await api.feed.feedTagsFollowDestroy(name: 'smoke');
  if ((await api.feed.feedTagsRetrieve(name: 'smoke')).following)
    fail('still following the hashtag');
  // Nobody else is here: there's nothing to undo, but the answer is the same.
  await api.feed.feedAuthorsFollowDestroy(handle: handle);
  await api.feed.feedAuthorsBlockDestroy(handle: handle);

  step('comments: say something with a photo, answer it, like, pin and edit');
  final said = await api.comments.feedCommentsCreate(
    item: publicPage.id,
    body: NewCommentRequest(
      text: 'So good, @$handle! #smoke',
      photos: [await _upload(api, anonymous)],
    ),
  );
  if (said.photos.length != 1 || said.mentions.single != handle)
    fail('comment: ${said.toJson()}');
  final answer = await api.comments.feedCommentsCreate(
    item: publicPage.id,
    body: NewCommentRequest(text: 'Thanks', parentId: said.id),
  );
  if (!(await api.comments.feedCommentsLikeCreate(id: said.id)).liked)
    fail('comment not liked');
  if ((await api.comments.feedCommentsLikeDestroy(id: said.id)).likeCount != 0)
    fail('comment still liked');
  if (!(await api.comments.feedCommentsPinCreate(id: said.id)).pinned)
    fail('comment not pinned');
  if ((await api.comments.feedCommentsPinDestroy(id: said.id)).pinned)
    fail('comment still pinned');
  final better = await api.comments.feedCommentsPartialUpdate(
    id: answer.id,
    body: const PatchedChangeCommentRequest(text: 'Thank you!'),
  );
  if (better.text != 'Thank you!' || better.editedAt == null)
    fail('comment not changed');
  final talk = await api.comments.feedCommentsList(item: publicPage.id);
  if (talk.results.single.id != said.id || talk.replies.single.id != answer.id)
    fail('conversation: ${talk.toJson()}');
  final thread = await api.comments.feedCommentsRetrieve(id: answer.id);
  if (thread.above.single.id != said.id) fail('thread: ${thread.toJson()}');
  final people = await api.comments.feedCommentsPeopleList(item: publicPage.id);
  if (people.any((one) => one.handle == null)) fail('people: $people');
  final who = await api.comments.feedCommentsWhoUpdate(
    item: publicPage.id,
    body: const WhoCommentsRequest(whoComments: WhoCommentsEnum.nobody),
  );
  if (who.whoComments != WhoCommentsEnum.nobody)
    fail('who comments: ${who.toJson()}');
  // Those right under it: the answer counts for what it answers.
  if ((await api.feed.feedRetrieve(id: publicPage.id)).commentCount != 1)
    fail('comments not counted');
  await api.comments.feedCommentsDestroy(id: answer.id);
  await api.comments.feedCommentsDestroy(id: said.id);

  step('notifications: when it is time to write');
  final writing = await api.notifications.notificationsWritingUpdate(
    body: const ChooseWritingReminderRequest(
      enabled: true,
      time: '20:30',
      days: [1, 5],
      zone: 'Asia/Jakarta',
      utcOffset: 420,
    ),
  );
  if (writing.nextAt == null || writing.unlessWritten)
    fail('reminder: ${writing.toJson()}');

  step('live: start, status, note + photo, finish publishes to the feed');
  final session = await api.live.liveCreate(
    body: const StartRequest(
      name: 'Smoke live page',
      visibility: VisibilityEnum.public,
      sensitive: false,
    ),
  );
  if (!session.isLive || !session.mine) fail('session not live');
  if ((await api.live.liveList()).every((s) => s.id != session.id))
    fail('not listed under Live');
  await api.live.livePartialUpdate(
    id: session.id,
    body: const PatchedChangeRequest(status: 'cutting'),
  );
  await api.live.liveUpdatesCreate(
    id: session.id,
    body: UpdateRequest(
      note: 'first layer',
      photo: await _upload(api, anonymous),
    ),
  );
  final slip = await api.live.liveUpdatesCreate(
    id: session.id,
    body: const UpdateRequest(note: 'oops'),
  );
  await api.live.liveUpdatesDestroy(
    id: session.id,
    updateId: slip.timeline.last.id,
  );
  final timeline = (await api.live.liveRetrieve(id: session.id)).timeline;
  if (timeline.any((one) => one.note == 'oops')) fail('slip not taken back');
  final planned = await api.live.livePlannedCreate(
    body: PlannedLiveRequest(
      name: 'Smoke later',
      startsAt: DateTime.now().add(const Duration(days: 1)),
    ),
  );
  await api.live.livePlannedDestroy(id: planned.id);
  final draftFeed = await api.feed.feedList(author: handle);
  if (draftFeed.results.any((i) => i.id == session.creationId))
    fail('draft already in the feed');
  final finished = await api.live.liveFinishCreate(id: session.id);
  if (finished.isLive || !finished.finished) fail('not finished');
  final published = await api.feed.feedList(author: handle);
  final liveCard = published.results.firstWhere(
    (i) => i.id == session.creationId,
    orElse: () => fail('finished creation not in the feed'),
  );
  if (liveCard.photos.length != 1)
    fail('timeline photo did not become the cover');

  step('account: wrong password refused, then everything erased');
  await _expectStatus(
    400,
    () => api.users.usersMeDeleteCreate(
      body: const DeleteAccountRequest(password: 'nope'),
    ),
  );
  await api.users.usersMeDeleteCreate(
    body: const DeleteAccountRequest(password: 'Sn4il-stamp-pw!'),
  );
  final login = await authApi.authenticationAccount.postAuthLogin(
    body: auth.Login(
      email: auth.Email(email),
      password: auth.Password('Sn4il-stamp-pw!'),
    ),
  );
  if (login is! auth.PostAuthLogin400)
    fail('deleted account can still sign in: $login');
  final gone = await anonymous.get<Object?>(link);
  if (gone.statusCode != 404)
    fail('share page of a deleted account answered ${gone.statusCode}');
}

/// A 2x2 PNG with transparency.
const _jpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAA0JCgsKCA0LCgsODg0PEyAVExISEyccHhcgLikxMC4pLSwzOko+MzZGNywtQFdBRkxOUlNSMj5aYVpQYEpRUk//2wBDAQ4ODhMREyYVFSZPNS01T09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0//wAARCAAIAAwDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDoqKKK+XPXP//Z';

/// Puts a photo and its thumbnail in the storage, as the app does.
Future<String> _upload(SnailogApiV1 api, Dio anonymous) async {
  final bytes = base64Decode(_jpeg);
  final upload = await api.uploads.uploadsCreate(
    body: UploadCreateRequest(size: bytes.length, thumbnailSize: bytes.length),
  );
  for (final url in [upload.photoUrl, upload.thumbnailUrl]) {
    final answer = await anonymous.put<Object?>(
      url,
      data: bytes,
      options: Options(contentType: 'image/jpeg'),
    );
    if (answer.statusCode != 200)
      fail('storage refused: ${answer.statusCode} ${answer.data}');
  }
  return upload.photo;
}

Future<void> _expectStatus(int status, Future<Object?> Function() call) async {
  try {
    await call();
  } on DioException catch (error) {
    if (error.response?.statusCode == status) return;
    fail(
      'expected $status, got ${error.response?.statusCode}: ${error.response?.data}',
    );
  }
  fail('expected $status, got a success');
}

Future<String> _latestCode(Dio mailpit, String email) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    final list = await mailpit.get<Map<String, dynamic>>(
      '/api/v1/search',
      queryParameters: {'query': 'to:"$email"'},
    );
    final messages = (list.data!['messages'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    if (messages.isNotEmpty) {
      final message = await mailpit.get<Map<String, dynamic>>(
        '/api/v1/message/${messages.first['ID']}',
      );
      final match = RegExp(
        r'^\s*([A-Z0-9]{4}-[A-Z0-9]{4})\s*$',
        multiLine: true,
      ).firstMatch(message.data!['Text'] as String);
      if (match != null) return match.group(1)!;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  fail('no verification email for $email');
}

void step(String message) => stdout.writeln('→ $message');

Never fail(String message) {
  stderr.writeln('✗ $message');
  exit(1);
}
