import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/application/live_socket.dart';
import 'package:snailog_core/src/features/live/presentation/creation_viewer.dart';
import 'package:snailog_core/src/features/live/presentation/live_session_page.dart';
import 'package:snailog_core/src/features/people/people_providers.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

import 'support/fake_people.dart';
import 'support/fake_server.dart';

class _Quiet extends LiveSocket {
  _Quiet(super.id);

  @override
  int build() => 0;
}

LiveSessionDetail session(int moments, {bool mine = false}) => LiveSessionDetail.fromJson({
  'id': 'l1',
  'author': {'handle': 'budi', 'name': 'Budi', 'avatar': null},
  'creation_id': 'c1',
  'module': 'journaling',
  'name': 'Tuesday page',
  'sensitive': false,
  'status': '',
  'started_at': '2026-12-31T06:00:00Z',
  'ended_at': null,
  'finished': false,
  'is_live': true,
  'pack': '',
  'watching': 3,
  'mine': mine,
  'cover': null,
  'photos': <String>[],
  'material_photos': <String>[],
  'materials_used': 0,
  'timeline': [
    for (var i = 1; i <= moments; i++)
      {
        'id': 'm$i',
        'kind': 'update',
        'at': '2026-12-31T06:0$i:00Z',
        'note': 'moment number $i',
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
      },
  ],
  'is_following': false,
  'live_bell': false,
  'share_url': null,
  'asking': 0,
  'visibility': 'public',
});

/// Who watches sees what's new right away, from the first time on.
void main() {
  testWidgets('the first new moment comes on the stage by itself', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    Future<void> show(int moments) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[liveSocketProvider('l1').overrideWith(() => _Quiet('l1'))],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: CreationViewer(session: session(moments))),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await show(2);
    expect(find.text('moment number 2'), findsWidgets);
    await show(3);
    expect(find.text('moment number 3'), findsWidgets);
    expect(find.text('moment number 2'), findsNothing);
  });

  group('called off while somebody watches', () {
    Future<void> watch(
      WidgetTester tester,
      Future<LiveSessionDetail> Function() answer,
      Future<void> Function(ProviderContainer look) then,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: <Override>[
            liveSocketProvider('l1').overrideWith(() => _Quiet('l1')),
            liveSessionProvider('l1').overrideWith((_) => answer()),
            // No door either: it isn't for some people only.
            peopleApiProvider.overrideWithValue(PeopleThere(FakeServer()).client),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LiveSessionPage(sessionId: 'l1'),
          ),
        ),
      );
      await _while(tester);
      await then(ProviderScope.containerOf(tester.element(find.byType(LiveSessionPage))));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    Never refuse(int? status) {
      final options = RequestOptions();
      throw DioException(
        requestOptions: options,
        type: status == null ? DioExceptionType.connectionError : DioExceptionType.badResponse,
        response: status == null ? null : Response(requestOptions: options, statusCode: status),
      );
    }

    testWidgets('nothing of it stays on their screen, and it isn’t asked for again', (
      tester,
    ) async {
      var (asked, off) = (0, false);
      await watch(
        tester,
        () async {
          asked++;
          return off ? refuse(404) : session(2);
        },
        (look) async {
          expect(find.text('moment number 2'), findsWidgets);
          off = true;
          look.invalidate(liveSessionProvider('l1'));
          await _while(tester);
          expect(find.textContaining('moment number'), findsNothing);
          expect(find.text('Tuesday page'), findsNothing);
          expect(find.text('LIVE'), findsNothing);
          expect(find.text('Not here anymore'), findsOneWidget);
          final before = asked;
          await tester.pump(const Duration(minutes: 5));
          expect(asked, before);
        },
      );
    });

    testWidgets('without a connection what they saw stays', (tester) async {
      var gone = false;
      await watch(tester, () async => gone ? refuse(null) : session(2), (look) async {
        gone = true;
        look.invalidate(liveSessionProvider('l1'));
        await _while(tester);
        expect(find.text('moment number 2'), findsWidgets);
        expect(find.text('Not here anymore'), findsNothing);
      });
    });

    testWidgets('who opens it from a notice reads why it isn’t there', (tester) async {
      await watch(tester, () async => refuse(404), (_) async {
        expect(find.text('Not here anymore'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  });
}

Future<void> _while(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}
