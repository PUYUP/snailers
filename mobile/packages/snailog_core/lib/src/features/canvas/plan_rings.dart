/// The phone rings for what's planned, by itself: also without internet, and with the app
/// closed. What's to come is told to the phone ahead, as far as it takes it.
library;

import 'dart:async';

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
import '../notifications/application/notifications_providers.dart' show mayRingProvider;
import 'planner.dart';
import 'shelf.dart';

/// One time the phone rings: [title] is what for, and [page] the day to open.
class PlanRing {
  const PlanRing(this.id, this.at, this.title, this.body, this.page);

  final int id;
  final DateTime at;
  final String title;
  final String body;
  final String page;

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
  final used = <int>{};
  return [
    for (final (at, one) in next.take(most))
      PlanRing(
        _numberOf(one.id, used),
        at,
        one.text.isEmpty ? names[one.planner]! : one.text,
        [
          clockTime(one.begins!),
          if (one.text.isNotEmpty && names[one.planner]!.isNotEmpty) names[one.planner]!,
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
    // Part of what's given along: allowed to ring on the minute, they're all set again.
    String payloadOf(PlanRing one) => '${one.payload} ${exact ? 'clock' : 'about'}';
    final now = DateTime.now();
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
    if (wanted.isNotEmpty) await _add(wanted.values, payloadOf, exact: exact);
    // A phone that closes apps by force forgets what it was to ring at, and doesn't say so.
    if (left && !_toldAgain) await _phone.bells();
    _toldAgain = true;
  }

  Future<void> _add(
    Iterable<PlanRing> rings,
    String Function(PlanRing one) payloadOf, {
    required bool exact,
  }) async {
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'moments',
        tr('Reminders and live'),
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        color: const Color(0xFF84492A),
      ),
      iOS: const DarwinNotificationDetails(),
    );
    for (final one in rings) {
      try {
        await _bell.zonedSchedule(
          id: one.id,
          scheduledDate: TZDateTime.from(one.at, UTC),
          notificationDetails: details,
          // Like the alarm of a clock. Of anything less, some phones (OPPO) make "about then".
          androidScheduleMode: exact
              ? AndroidScheduleMode.alarmClock
              : AndroidScheduleMode.inexactAllowWhileIdle,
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
