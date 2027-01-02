/// The phone rings for what's planned and for pages that come back, by itself: also without
/// internet, and with the app closed. What's to come is told to the phone ahead, as far as it
/// takes it.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

import '../../core/phone.dart';
import '../../i18n/dates.dart';
import '../../i18n/tr.dart';
import '../../routing/router.dart';
import '../collection/application/collection_providers.dart' show collectionApiProvider;
import '../kept/kept_collection.dart' show keptProvider;
import '../notifications/application/notifications_providers.dart' show mayRingProvider;
import 'planner.dart';
import 'recall.dart';
import 'recall_art.dart' show imageFrom, smallPage;
import 'shelf.dart';

/// One time the phone rings: [title] is what for, and [page] the day to open.
class PlanRing {
  const PlanRing(this.id, this.at, this.title, this.body, this.page, {this.picture});

  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// For a page that comes back it's which of those that is, after [back].
  final String page;

  /// The file with a small picture to show beside it. It may come later than this was set.
  final String? picture;

  static const back = 'back/';
  bool get isBack => page.startsWith(back);

  /// What's given along: by it, it's seen whether the phone knows this one already.
  String get payload => '$page ${at.millisecondsSinceEpoch ~/ 60000}';

  static String pageOf(String payload) => payload.split(' ').first;

  /// When the one with this [payload] is to ring; null when it doesn't say.
  static DateTime? timeOf(String? payload) {
    final minute = int.tryParse((payload ?? '').split(' ').elementAtOrNull(1) ?? '');
    return minute == null ? null : DateTime.fromMillisecondsSinceEpoch(minute * 60000);
  }

  @override
  bool operator ==(Object other) =>
      other is PlanRing &&
      other.id == id &&
      other.title == title &&
      other.body == body &&
      other.payload == payload;

  @override
  int get hashCode => Object.hash(id, title, body, payload);
}

/// The next times to ring after [now], [most] of them. Whether something is ticked off
/// already makes no difference: who set a bell hears it.
List<PlanRing> ringsOf(Shelf shelf, DateTime now, {int most = 60}) {
  final used = <int>{};
  // First: one a year ahead would never have its turn in a planner that's full.
  final back = _comingBack(shelf, now, used, most ~/ 3);
  return [...back, ..._planned(shelf, now, used, most - back.length)];
}

/// The pages that come back. Of those that do every year the one after the next too: someone
/// may not open the app in between.
List<PlanRing> _comingBack(Shelf shelf, DateTime now, Set<int> used, int most) {
  if (shelf.recalls.isEmpty) return const [];
  final here = {for (final book in shelf.books) ...book.pages};
  final next = <(DateTime, Recall, DateTime)>[];
  for (final one in shelf.recalls.values) {
    if (!here.contains(one.page) && OnPaper.item(one.page) == null) continue;
    var from = now;
    for (var times = 0; times < 2; times++) {
      final day = one.nextAfter(from);
      if (day == null) break;
      next.add((from = one.momentOn(day), one, day));
    }
  }
  next.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.id.compareTo(b.$2.id));
  return [
    for (final (at, one, day) in next.take(most))
      PlanRing(
        _numberOf('${one.id} ${day.year}', used),
        at,
        backTitle(shelf, one, day),
        one.words.isNotEmpty
            ? one.words
            : shelf.nameOf(one.page).isNotEmpty
            ? shelf.nameOf(one.page)
            : tr('Tap to see it again.'),
        '${PlanRing.back}${one.id}',
        picture: shelf.recallFile(one.page).path,
      ),
  ];
}

/// "A year ago on this page": what's said about [one] on [day].
String backTitle(Shelf shelf, Recall one, DateTime day) => switch (agoOn(day, shelf.fromDay(one))) {
  final ago? => tr('{ago} on this page', {'ago': ago}),
  null => tr('Your page is back'),
};

List<PlanRing> _planned(Shelf shelf, DateTime now, Set<int> used, int most) {
  final names = {
    for (final book in shelf.books)
      if (shelf.isPlanner(book)) book.id: book.name,
  };
  if (names.isEmpty) return const [];
  final next = <(DateTime, PlanEntry)>[];
  void add(PlanEntry one) {
    final at = one.rings;
    if (at != null && at.isAfter(now) && names.containsKey(one.planner)) next.add((at, one));
  }

  shelf.plans.entries.values.forEach(add);
  for (final one in shelf.plans.routines.values) {
    if (one.remind == null || one.begins == null) continue;
    // A bell the day before is for the next day.
    var day = dateOf(now);
    for (var found = 0, ahead = 0; found < most && ahead < 400; ahead++, day = dayAfter(day)) {
      if (!one.isOn(day)) continue;
      found++;
      // A day that's another than the rest speaks for itself.
      if (!shelf.plans.entries.containsKey(one.idOn(day))) add(one.on(day));
    }
  }
  next.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.id.compareTo(b.$2.id));
  return [
    for (final (at, one) in next.take(most))
      PlanRing(
        _numberOf(one.id, used),
        at,
        one.isBlank ? names[one.planner]! : one.said,
        [
          clockTime(one.begins!),
          if (!one.isBlank && names[one.planner]!.isNotEmpty) names[one.planner]!,
        ].join(' · '),
        shelf.pageOf(one.planner, one.day),
      ),
  ];
}

/// The phone knows them by a number: the same one every time.
int _numberOf(String id, Set<int> used) {
  var number = 0x811c9dc5;
  for (final unit in id.codeUnits) {
    number = ((number ^ unit) * 0x01000193) & 0xffffffff;
  }
  number &= 0x7fffffff;
  while (!used.add(number)) {
    number = (number + 1) & 0x7fffffff;
  }
  return number;
}

/// The bell of this phone.
class PlanBell {
  PlanBell([this._phone = const Phone()]);

  final Phone _phone;
  final _bell = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Since the app was started, Android was told once more of those it should know.
  bool _toldAgain = false;

  /// As many as an iPhone keeps is 64; Android writes them all down again at each new one.
  int get most => defaultTargetPlatform == TargetPlatform.iOS ? 60 : 120;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _bell.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _bell.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();

  /// [onTap] is told which page a bell was for that's tapped, also if that opened the app.
  Future<void> open(ValueChanged<String> onTap) async {
    if (_ready) return;
    void tapped(NotificationResponse one) {
      if (one.payload case final payload? when payload.isNotEmpty) {
        onTap(PlanRing.pageOf(payload));
      }
    }

    await _bell.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        // That's asked when there's something to ring for.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: tapped,
    );
    _ready = true;
    final first = await _bell.getNotificationAppLaunchDetails();
    if (first != null && first.didNotificationLaunchApp) {
      if (first.notificationResponse case final one?) tapped(one);
    }
  }

  /// The phone rings at these from now on, and at no others. One whose time has come but that
  /// didn't ring yet still does: only when [signedOut] it doesn't.
  Future<void> set(List<PlanRing> rings, {bool signedOut = false}) async {
    final exact = await isExact();
    final now = DateTime.now();
    // Part of what's given along: allowed to ring on the minute, they're all set again.
    String payloadOf(PlanRing one) =>
        '${one.payload} ${!exact
            ? 'about'
            : _isFar(one, now)
            ? 'later'
            : 'clock'}';
    bool isLate(PendingNotificationRequest had) {
      final at = PlanRing.timeOf(had.payload);
      return at != null && !at.isAfter(now) && now.difference(at) < const Duration(days: 1);
    }

    final wanted = {for (final one in rings) one.id: one};
    var left = false;
    for (final had in await _bell.pendingNotificationRequests()) {
      final one = wanted[had.id];
      final stays = one == null
          ? !signedOut && isLate(had)
          : one.title == had.title && one.body == had.body && payloadOf(one) == had.payload;
      if (stays) {
        wanted.remove(had.id);
        left = true;
      } else {
        await _bell.cancel(id: had.id);
      }
    }
    if (wanted.isNotEmpty) await _add(wanted.values, payloadOf, now, exact: exact);
    // A phone that closes apps by force forgets what it was to ring at, and doesn't say so.
    if (left && !_toldAgain) await _phone.bells();
    _toldAgain = true;
  }

  /// A page that comes back next year: like the alarm of a clock it would have the phone show
  /// its little clock at the top until then. In the last week it's set again as one.
  static bool _isFar(PlanRing one, DateTime now) =>
      one.isBack && one.at.difference(now) > const Duration(days: 7);

  Future<NotificationDetails> _detailsOf(PlanRing one) async {
    final picture = one.picture;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'moments',
        tr('Reminders and live'),
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        color: const Color(0xFF84492A),
        // Read when it rings: until then it can still change, or come.
        largeIcon: picture == null ? null : FilePathAndroidBitmap(picture),
        // All of what somebody wrote to themselves.
        styleInformation: one.isBack ? BigTextStyleInformation(one.body) : null,
      ),
      iOS: DarwinNotificationDetails(attachments: [?await _copyOf(picture)]),
    );
  }

  /// An iPhone takes the file away, so it gets one of its own.
  static Future<DarwinNotificationAttachment?> _copyOf(String? picture) async {
    if (picture == null || defaultTargetPlatform != TargetPlatform.iOS) return null;
    try {
      final copy = '${Directory.systemTemp.path}/${freshId()}.png';
      await File(picture).copy(copy);
      return DarwinNotificationAttachment(copy);
    } on FileSystemException {
      return null; // not drawn yet
    }
  }

  Future<void> _add(
    Iterable<PlanRing> rings,
    String Function(PlanRing one) payloadOf,
    DateTime now, {
    required bool exact,
  }) async {
    for (final one in rings) {
      try {
        await _bell.zonedSchedule(
          id: one.id,
          scheduledDate: TZDateTime.from(one.at, UTC),
          notificationDetails: await _detailsOf(one),
          // Like the alarm of a clock. Of anything less, some phones (OPPO) make "about then".
          androidScheduleMode: !exact
              ? AndroidScheduleMode.inexactAllowWhileIdle
              : _isFar(one, now)
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.alarmClock,
          title: one.title,
          body: one.body,
          payload: payloadOf(one),
        );
      } on Object catch (error) {
        debugPrint('The phone doesn’t ring for one of them: $error'); // the others still do
      }
    }
  }

  /// Asks whether it may ring, if the phone wasn't asked before; and whether it may.
  Future<bool> ask() async =>
      await (_android?.requestNotificationsPermission() ??
          _ios?.requestPermissions(alert: true, badge: true, sound: true)) ??
      true;

  /// Whether Android rings on the minute; otherwise it can be a while later.
  Future<bool> isExact() async => await _android?.canScheduleExactNotifications() ?? true;

  /// Opens the phone's own page about that.
  Future<void> askExact() async => _android?.requestExactAlarmsPermission();
}

final planBellProvider = Provider<PlanBell>((ref) => PlanBell(ref.watch(phoneProvider)));

/// Keeps what the phone rings at in step with what's planned.
class PlanRings {
  PlanRings(this._ref);

  final Ref _ref;
  Shelf? _shelf;
  List<PlanRing>? _set;
  bool _busy = false;
  bool _again = false;

  /// [shelf] is there, or something changed on it.
  Future<void> look(Shelf shelf) async {
    _shelf = shelf;
    if (kIsWeb) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        final bell = _ref.read(planBellProvider);
        final now = _shelf == null
            ? const <PlanRing>[]
            : ringsOf(_shelf!, DateTime.now(), most: bell.most);
        if (_shelf case final shelf?) unawaited(_drawBack(shelf));
        if (listEquals(now, _set)) continue;
        await bell.open(_open);
        await bell.set(now, signedOut: _shelf == null);
        _set = now;
      } while (_again);
    } on Object catch (error) {
      debugPrint('The phone doesn’t ring for the planner: $error');
    } finally {
      _busy = false;
    }
  }

  bool _draws = false;

  /// The pages that come back, in small: each as it looks now, once nobody is at it any more.
  Future<void> _drawBack(Shelf shelf) async {
    if (_draws || shelf.recalls.isEmpty) return;
    _draws = true;
    try {
      final books = {
        for (final book in shelf.books)
          for (final page in book.pages) page: book,
      };
      for (final page in {for (final one in shelf.recalls.values) one.page}) {
        if (OnPaper.item(page) case final item?) {
          await _drawPaper(shelf.recallFile(page), item);
          continue;
        }
        final (book, stamp) = (books[page], shelf.changedAt(page));
        if (book == null || stamp == null || shelf.holds(page)) continue;
        final file = shelf.recallFile(page);
        final at = DateTime.fromMillisecondsSinceEpoch(stamp);
        // To the second: not every phone keeps more of it.
        final had = file.existsSync() ? file.lastModifiedSync() : null;
        if (had != null && had.difference(at).abs() < const Duration(seconds: 2)) continue;
        final small = await shelf.thumbs.of(page, book.size);
        if (small == null) continue;
        final codec = await ui.instantiateImageCodec(await small.readAsBytes());
        final image = (await codec.getNextFrame()).image;
        codec.dispose();
        if (await _write(file, image)) await file.setLastModified(at);
      }
    } on Object catch (error) {
      debugPrint('The phone rings without a picture: $error');
    } finally {
      _draws = false;
    }
  }

  static Future<bool> _write(File file, ui.Image image) async {
    final png = await smallPage(image);
    image.dispose();
    if (png == null) return false;
    await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
    return true;
  }

  /// When the photos of those on paper were asked for last.
  final _asked = <String, DateTime>{};
  static const _patience = Duration(minutes: 10);

  /// The first photo of a journal on paper, once. Without internet, or a photo, it's tried
  /// again later. One that's sensitive isn't for whoever sees the phone lying there.
  Future<void> _drawPaper(File file, String item) async {
    final now = DateTime.now();
    if (file.existsSync() || now.difference(_asked[item] ?? DateTime(0)) < _patience) return;
    _asked[item] = now;
    try {
      final made = await _ref.read(collectionApiProvider).collectionItemsRetrieve(id: item);
      final photo = made.photos.firstOrNull?.thumbnail;
      if (photo == null || made.sensitive) return;
      final ImageProvider picture =
          _ref.read(keptProvider.notifier).picture(photo) ?? NetworkImage(photo);
      await _write(file, await imageFrom(picture));
    } on Object catch (error) {
      debugPrint('The phone rings without the photo of $item: $error');
    }
  }

  /// Told again, whatever it knew: it may ring on the minute now.
  Future<void> anew() async {
    _set = null;
    if (_shelf case final shelf?) await look(shelf);
  }

  /// Signed out: it doesn't ring for who was here.
  Future<void> stop() async {
    if (_shelf == null && _set == null) return;
    _shelf = null;
    _set = null;
    if (_busy) {
      _again = true;
      return;
    }
    try {
      await _ref.read(planBellProvider).set(const [], signedOut: true);
    } on Object catch (error) {
      debugPrint('The bells of the planner are still set: $error');
    }
  }

  void _open(String page) {
    if (page.startsWith(PlanRing.back)) {
      final recall = page.substring(PlanRing.back.length);
      unawaited(_ref.read(routerProvider).push(Routes.comesBack(recall)));
      return;
    }
    if (planIn(page) case (final book, final day)?) {
      unawaited(_ref.read(routerProvider).push(Routes.planner(book, day)));
    }
  }
}

final planRingsProvider = Provider<PlanRings>(PlanRings.new);

/// Someone set a bell: the phone is asked whether it may ring, and whether on the minute.
Future<void> askToRing(WidgetRef ref) async {
  final context = ref.context;
  final bell = ref.read(planBellProvider);
  final rings = ref.read(planRingsProvider);
  try {
    if (!await bell.ask()) {
      if (!context.mounted) return;
      ref.invalidate(mayRingProvider);
      return await _tell(
        context,
        Icons.notifications_off_rounded,
        tr('This phone keeps snailog silent: its notifications are turned off.'),
        tr('Open the phone’s settings'),
        ref.read(phoneProvider).notificationSettings,
      );
    }
    if (await bell.isExact()) return;
    final kept = await SharedPreferences.getInstance();
    if (kept.getBool(_askedExact) ?? false) return;
    await kept.setBool(_askedExact, true);
    if (!context.mounted) return;
    await _tell(
      context,
      Icons.alarm_rounded,
      tr('Android can let it ring some minutes late. Allow alarms, and it rings on the minute.'),
      tr('Allow alarms'),
      () async {
        await bell.askExact();
        await rings.anew();
      },
    );
  } on Object catch (error) {
    debugPrint('Not asked whether it may ring for the planner: $error');
  }
}

const _askedExact = 'planner_asked_exact';

Future<void> _tell(
  BuildContext context,
  IconData icon,
  String text,
  String action,
  Future<void> Function() then,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    icon: Icon(icon),
    content: Text(text),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Not now'))),
      FilledButton(
        onPressed: () {
          Navigator.pop(context);
          unawaited(then());
        },
        child: Text(action),
      ),
    ],
  ),
);
