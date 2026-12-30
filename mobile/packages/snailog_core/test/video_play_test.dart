import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:snailog_api/api_v1.dart' show TimelineEntry;
import 'package:snailog_core/src/features/live/application/lasted.dart';
import 'package:snailog_core/src/features/live/application/span.dart';
import 'package:snailog_core/src/features/live/presentation/live_timeline.dart';
import 'package:snailog_core/src/features/sound/course.dart';
import 'package:snailog_core/src/features/sound/replay.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/video/film.dart';
import 'package:snailog_core/src/features/video/video_piece.dart';
import 'package:snailog_core/src/theme/app_theme.dart';

// ignore: depend_on_referenced_packages, it comes with video_player
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_sound.dart';
import 'support/fake_video.dart';
import 'support/shots.dart';

final about = aboutLive('a');

VideoPiece video(String id, int began, int ms, {bool heard = true, String take = 't'}) =>
    VideoPiece(id: id, about: about, take: take, began: began, ms: ms, heard: heard);
FilmPiece film(String id, int began, int ms, {bool heard = true, String take = 't'}) =>
    FilmPiece(video(id, began, ms, heard: heard, take: take));
SoundPiece sound(String id, int began, int ms) =>
    SoundPiece(id: id, about: about, began: began, ms: ms, levels: Uint8List(0));

void main() {
  test('where a video was cut nobody paused it, and a pause is known', () {
    final take = VideoTake([
      video('1', 5000, 300000),
      video('2', 305800, 60000), // it went on in a new piece
      video('3', 600000, 10000),
    ]);
    expect(take.parts, [0, 360800, 595000, 10000]);
    expect(spansOf([(began: 9000, ended: null), (began: 0, ended: 8000)]), [
      (began: 0, ended: null),
    ]);
  });

  test('beside the sound of another phone a silent video only follows', () {
    final silent = film('v', 0, 60000, heard: false);
    List<(int, int)> left(List<SoundPiece> sounds) => [
      for (final piece in besides([silent], sounds)) (piece.began, piece.ended),
    ];
    expect(left([]), [(0, 60000)]);
    expect(left([sound('s', 0, 60000)]), isEmpty);
    expect(left([sound('s', 10000, 20000), sound('r', 40000, 90000)]), [
      (0, 10000),
      (30000, 40000),
    ]);
    // With a sound of its own it's always the one that's heard.
    expect(besides([film('v', 0, 60000)], [sound('s', 0, 60000)]), hasLength(1));
  });

  group('played in order', () {
    late FakePlayers players;
    late FakeVoice voice;
    setUp(() {
      players = VideoPlayerPlatform.instance = FakePlayers();
      voice = FakeVoice();
    });

    (Replay, FilmScreen) open(
      WidgetTester tester,
      List<SoundPiece> sounds,
      List<FilmPiece> films, {
      List<int> steps = const [],
    }) {
      final screen = FilmScreen(films, voice: voice, file: (id) async => File('/$id.mp4'));
      final replay = Replay(
        Course(pieces: [...sounds, ...besides(films, sounds)], steps: steps),
        voice: screen,
        address: (_) async => Uri(),
        on: tester,
      );
      void follow() => screen.follow(replay);
      replay.addListener(follow);
      replay.position.addListener(follow);
      return (replay, screen);
    }

    Future<void> settle(WidgetTester tester, [int times = 12]) async {
      for (var i = 0; i < times; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets('sound, then the video with its own sound, then sound again', (tester) async {
      final (replay, screen) = open(
        tester,
        [sound('s', 0, 5000), sound('r', 70000, 5000)],
        [film('v', 6000, 60000)],
        steps: [6000],
      );
      replay.play();
      await settle(tester);
      expect(voice.playing!.id, 's');
      expect(screen.shown, isNull);
      voice
        ..at = 5000
        ..isOver = true;
      await settle(tester, 80);
      expect(voice.playing, isNull);
      expect((players.playing, players.volumes['v']), ('v', 1));
      expect(screen.shown!.id, 'v');
      expect(screen.picture, isNotNull);
      expect(replay.heard, Heard.asItWas);

      // It goes by the video, and waits with it.
      players.isAt('v', const Duration(seconds: 20));
      await settle(tester);
      expect(replay.time.millisecondsSinceEpoch, closeTo(26000, 50));
      replay.pause();
      await settle(tester);
      expect(players.playing, isNull);
      expect(screen.shown!.id, 'v');
      replay.play();
      await settle(tester);
      expect(players.playing, 'v');
      replay.go(2);
      await settle(tester);
      expect(players.speeds['v'], 2);

      players.ends('v');
      voice.isOver = false;
      await settle(tester, 80);
      expect(screen.shown, isNull);
      expect(players.playing, isNull);
      expect(voice.playing!.id, 'r');
      replay.dispose();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await settle(tester);
      expect(players.open, isEmpty);
    });

    testWidgets('silent beside the sound of another phone: they go together', (tester) async {
      final (replay, screen) = open(
        tester,
        [sound('s', 0, 60000)],
        [film('v', 10000, 30000, heard: false)],
      );
      replay
        ..seek(15000)
        ..play();
      await settle(tester, 20);
      expect(voice.playing, (id: 's', from: 15000, speed: 1.0));
      expect((players.playing, players.volumes['v']), ('v', 0));
      expect(players.whereIs('v')!.inMilliseconds, closeTo(5000, 400));
      expect(replay.heard, Heard.asItWas);
      // A finger goes ahead, and the picture with it.
      replay.seek(30000, holds: true);
      await settle(tester);
      expect(players.playing, isNull);
      expect(players.whereIs('v'), const Duration(seconds: 20));
      replay.seek(50000);
      await settle(tester);
      expect(screen.shown, isNull);
      expect(players.playing, isNull);
      replay.dispose();
      await settle(tester);
    });

    testWidgets('a silent one by itself says so; too fast to hear, the picture jumps along', (
      tester,
    ) async {
      final (replay, _) = open(tester, [], [film('v', 0, 60000, heard: false)]);
      replay.play();
      await settle(tester);
      expect((replay.heard, players.playing), (Heard.silent, 'v'));
      replay.go(8);
      await settle(tester, 125); // two seconds: sixteen of it
      expect(replay.at, greaterThan(14000));
      expect(players.whereIs('v')!.inMilliseconds, greaterThan(replay.at - 7000));
      replay.dispose();
      await settle(tester);
    });
  });

  group('on the timeline', () {
    final start = DateTime(2026, 12, 30, 10);
    TimelineEntry entry(String id, int minutes, {int? videoMs, List<int> parts = const []}) =>
        TimelineEntry.fromJson({
          'id': id,
          'kind': 'update',
          'at': start.add(Duration(minutes: minutes)).toIso8601String(),
          'note': videoMs == null ? 'words' : '',
          'image': null,
          'thumbnail': null,
          'aspect_ratio': null,
          'video_ms': videoMs,
          'video_heard': false,
          'video_going': false,
          'video_parts': parts,
          'material_name': null,
          'material_kind': null,
          'part_name': null,
          'quantity': null,
        });
    int at(num minutes) => start.millisecondsSinceEpoch + (minutes * 60000).round();
    Span span(num from, num? to) => (began: at(from), ended: to == null ? null : at(to));

    final picked = <int>[];
    final times = <(String?, int)>[];
    Future<void> pump(
      WidgetTester tester,
      List<TimelineEntry> entries,
      Lasted lasted, {
      int selected = 0,
      DateTime? from,
      bool only = false,
    }) async {
      picked.clear();
      times.clear();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 600, // twenty to a minute
                height: 150,
                child: LiveTimeline(
                  start: from ?? start,
                  entries: entries,
                  selected: selected,
                  lasted: lasted,
                  onSelect: only ? null : picked.add,
                  onTime: only ? null : (video, time) => times.add((video, time)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a video is as long as it took, with its pause; what came meanwhile is on it', (
      tester,
    ) async {
      await loadLetters();
      final entries = [entry('v', 10, videoMs: 1), entry('n', 14), entry('m', 23)];
      await pump(
        tester,
        entries,
        Lasted(
          videos: {
            'v': [span(10, 16), span(19, 21)],
          },
          sounds: [span(0, 9), span(21.5, 40)],
        ),
      );
      await shot(tester, 'timeline-bands');
      final left = tester.getTopLeft(find.byType(LiveTimeline)).dx;
      final top = tester.getTopLeft(find.byType(LiveTimeline)).dy;
      Offset on(double minutes, {double y = 60}) =>
          Offset(left + 300 + (minutes - 10) * 20, top + y);
      final band = tester.getRect(find.byKey(const ValueKey(0)));
      expect(band.left, on(10).dx - 11);
      expect(band.right, on(21).dx);

      await tester.tapAt(on(10));
      expect(picked, [0]);
      expect(times, isEmpty);
      await tester.tapAt(on(12.5));
      expect(times.removeLast(), ('v', at(12.5)));
      await tester.tapAt(on(17)); // paused: what came after it
      expect(times.removeLast(), ('v', at(19)));
      picked.clear();
      await tester.tapAt(on(14, y: 22)); // the note has a row of its own
      expect(picked, [1]);
      expect(times, isEmpty);
      await tester.tapAt(on(8));
      expect(times.removeLast(), (null, at(8)));
      await tester.tapAt(on(21.2)); // nothing was heard yet
      expect(times.removeLast(), (null, at(21.5)));
    });

    testWidgets('a short one is a marker like the others', (tester) async {
      await pump(
        tester,
        [entry('v', 10, videoMs: 1)],
        Lasted(
          videos: {
            'v': [span(10, 10.5)],
          },
        ),
      );
      expect(tester.getSize(find.byKey(const ValueKey(0))).width, 22);
      expect(find.byKey(const Key('sound-band')), findsNothing);
    });

    testWidgets('in the middle of a long one it’s still told what it is', (tester) async {
      await pump(
        tester,
        [entry('v', 0, videoMs: 1), entry('n', 60)],
        selected: 1,
        Lasted(
          videos: {
            'v': [span(0, 120)],
          },
        ),
      );
      final box = tester.getRect(find.byType(LiveTimeline));
      expect(tester.getCenter(find.byIcon(Icons.videocam_outlined)).dx, closeTo(box.left + 11, 1));
      // No wider than it has to be.
      expect(tester.getSize(find.byKey(const ValueKey(0))).width, 680);
    });

    testWidgets('no moment covers it, and with two phones neither covers the other', (
      tester,
    ) async {
      await loadLetters();
      final entries = [entry('n', 9), entry('v', 10, videoMs: 1), entry('m', 11)];
      final videos = {
        'v': [span(10, 12)],
      };
      Rect of(Finder what) => tester.getRect(what);
      final (video, sound) = (find.byKey(const ValueKey(1)), find.byKey(const Key('sound-band')));
      await pump(tester, entries, Lasted(videos: videos, sounds: [span(6, 10)]), selected: 2);
      await shot(tester, 'timeline-turns');
      expect(of(video).top, greaterThanOrEqualTo(of(find.byKey(const ValueKey(2))).bottom - 1));
      expect(of(video).top, of(sound).top);
      await pump(tester, entries, Lasted(videos: videos, sounds: [span(6, 14)]), selected: 2);
      await shot(tester, 'timeline-together');
      // What's drawn is six lower than what can be touched.
      expect(of(sound).top + 6, greaterThanOrEqualTo(of(video).bottom - 6));
    });

    testWidgets('what’s still recorded grows, with its end in sight', (tester) async {
      final from = DateTime.now().subtract(const Duration(minutes: 50));
      final began = DateTime.now().subtract(const Duration(minutes: 20)).millisecondsSinceEpoch;
      final lasted = Lasted(sounds: [(began: began, ended: null)]);
      expect(lasted.grows, isTrue);
      await pump(tester, [], lasted, from: from, only: true);
      final box = tester.getRect(find.byType(LiveTimeline));
      expect(tester.getRect(find.byKey(const Key('sound-band'))).right, lessThan(box.right));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpWidget(const SizedBox()); // and no longer than it's shown
    });
  });
}
