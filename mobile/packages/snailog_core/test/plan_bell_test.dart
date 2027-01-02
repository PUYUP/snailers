import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/features/canvas/plan_rings.dart';

/// Android as the bells see it: a list of what to ring at, and how exactly each was asked for.
class _Android {
  _Android(WidgetTester tester) {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    for (final name in ['dexterous.com/flutter/local_notifications', 'snailog/phone']) {
      final line = MethodChannel(name);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(line, _asked);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(line, null));
    }
  }

  bool onTheMinute = true;
  final list = <int, Map<Object?, Object?>>{};
  final ways = <int, String>{};
  final set = <int>[];
  int again = 0;

  /// This one it refuses.
  int? not;

  Future<Object?> _asked(MethodCall call) async {
    final about = call.arguments;
    switch (call.method) {
      case 'canScheduleExactNotifications':
        return onTheMinute;
      case 'pendingNotificationRequests':
        return [...list.values];
      case 'cancel':
        list.remove((about as Map)['id']);
      case 'zonedSchedule':
        about as Map;
        final id = about['id'] as int;
        if (id == not) throw PlatformException(code: 'no');
        set.add(id);
        ways[id] = (about['platformSpecifics'] as Map)['scheduleMode'] as String;
        list[id] = {
          for (final part in const ['id', 'title', 'body', 'payload']) part: about[part],
        };
      case 'bells':
        again++;
    }
    return null;
  }
}

/// What the phone itself is told about the bells of the planner.
void main() {
  final soon = DateTime.now().add(const Duration(hours: 2));
  PlanRing ring(int id, [DateTime? at]) => PlanRing(id, at ?? soon, 'Dentist', '10:00', 'page');

  testWidgets('allowed to, it rings like the alarm of a clock', (tester) async {
    final android = _Android(tester);
    final bell = PlanBell();
    await bell.set([ring(1)]);
    expect(android.ways, {1: 'alarmClock'});
    // Asked again with nothing new, nothing is told again.
    await bell.set([ring(1)]);
    expect(android.set, [1]);
    await bell.set(const []);
    expect(android.list, isEmpty);
  });

  testWidgets('once it may ring on the minute, what was set before does as well', (tester) async {
    final android = _Android(tester)..onTheMinute = false;
    final bell = PlanBell();
    await bell.set([ring(1)]);
    expect(android.ways, {1: 'inexactAllowWhileIdle'});
    android.onTheMinute = true;
    await bell.set([ring(1)]);
    expect(android.ways, {1: 'alarmClock'});
  });

  testWidgets('one that’s late still rings, unless they signed out', (tester) async {
    final android = _Android(tester);
    String payload(Duration ago) =>
        PlanRing(0, DateTime.now().subtract(ago), '', '', 'page').payload;
    void has(int id, Duration ago) =>
        android.list[id] = {'id': id, 'title': 'Dentist', 'body': '', 'payload': payload(ago)};
    has(1, const Duration(minutes: 1));
    has(2, const Duration(days: 3));
    has(3, const Duration(minutes: -30)); // to come, but taken off the page
    await PlanBell().set(const []);
    expect(android.list.keys, [1]);
    await PlanBell().set(const [], signedOut: true);
    expect(android.list, isEmpty);
  });

  testWidgets('each time the app starts, Android hears once of those it may have forgotten', (
    tester,
  ) async {
    final android = _Android(tester);
    final first = PlanBell();
    await first.set([ring(1)]);
    expect(android.again, 0); // it was only just told
    await first.set([ring(1), ring(2)]);
    expect(android.again, 0);
    final next = PlanBell(const Phone());
    await next.set([ring(1), ring(2)]);
    await next.set([ring(1), ring(2)]);
    expect(android.again, 1);
    expect(android.set, [1, 2]);
  });

  testWidgets('one that can’t be set doesn’t keep the others from ringing', (tester) async {
    final android = _Android(tester)..not = 1;
    await PlanBell().set([ring(1), ring(2), ring(3, DateTime(2020)), ring(4)]);
    expect(android.list.keys, [2, 4]);
  });

  testWidgets('a page that comes back next year has no clock at the top until its week', (
    tester,
  ) async {
    final android = _Android(tester);
    final bell = PlanBell();
    PlanRing back(Duration ahead) =>
        PlanRing(7, DateTime.now().add(ahead), 'A year ago on this page', 'Hi', 'back/r');
    await bell.set([back(const Duration(days: 365))]);
    expect(android.ways, {7: 'exactAllowWhileIdle'});
    await bell.set([back(const Duration(days: 3))]);
    expect(android.ways, {7: 'alarmClock'});
    // What's planned for then rings like a clock all the same.
    await bell.set([ring(1, DateTime.now().add(const Duration(days: 300)))]);
    expect(android.ways[1], 'alarmClock');
  });
}
