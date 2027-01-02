import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snailog_core/src/core/network/api_providers.dart';
import 'package:snailog_core/src/core/phone.dart';
import 'package:snailog_core/src/core/storage/preferences.dart';
import 'package:snailog_core/src/features/live/application/live_providers.dart';
import 'package:snailog_core/src/features/live/presentation/moment_video.dart';
import 'package:snailog_core/src/features/sound/sound_piece.dart';
import 'package:snailog_core/src/features/video/cloud/video_cloud.dart';
import 'package:snailog_core/src/features/video/footage.dart';
import 'package:snailog_core/src/features/video/video_cover_page.dart';
import 'package:snailog_core/src/features/video/video_menu.dart';
import 'package:snailog_core/src/features/video/video_piece.dart';
import 'package:snailog_core/src/features/video/video_store.dart';
import 'package:snailog_core/src/features/video/video_watch_page.dart';
import 'package:snailog_core/src/features/video/videos_page.dart';
import 'package:snailog_core/src/theme/app_theme.dart';
import 'package:snailog_api/api_v1.dart' show TimelineEntry;

// ignore: depend_on_referenced_packages, it comes with video_player
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video.dart';
import 'support/fake_videos.dart';
import 'support/shots.dart';

class _Phone extends Phone {
  int? free = 30000000000;

  @override
  Future<PhoneState> state() async => PhoneState(free: free);
}

class _Actions extends Fake implements LiveActions {
  final covers = <(String, String, int)>[];
  final removed = <String>[];
  Object? wrong;

  @override
  Future<void> cover(String id, {required String moment, required Uint8List picture}) async {
    if (wrong case final wrong?) throw wrong;
    covers.add((id, moment, picture.length));
  }

  @override
  Future<void> removeVideo(VideoTake video) async => removed.add(video.id);
}

class _Footage extends Footage {
  _Footage(this.picture);

  final Uint8List picture;
  final stills = <(String, int, bool)>[];
  final joined = <(List<String>, String)>[];

  /// Made when it's asked for: an error doesn't leave the zone of its completer.
  late Completer<bool> joining;
  ValueChanged<int>? tell;

  @override
  Future<void> still(
    File video,
    File to, {
    int at = 0,
    int side = 480,
    bool exact = false,
    bool light = false,
  }) async {
    stills.add((video.path.split('/').last, at, exact));
    await to.writeAsBytes(picture);
  }

  @override
  Future<bool> join(
    List<File> pieces, {
    required String name,
    required File to,
    ValueChanged<int>? onProgress,
  }) {
    joined.add(([for (final piece in pieces) piece.path.split('/').last], name));
    tell = onProgress;
    joining = Completer();
    return joining.future;
  }

  @override
  Future<void> stop() async => joining.completeError(const FootageStopped());
}

/// What's known of [pieces], with files that are there but empty.
class _Store extends VideoStore {
  _Store(this.folder, this.pieces) : super(() async => folder);

  final Directory folder;
  final List<VideoPiece> pieces;

  @override
  Future<List<VideoPiece>> load() async => [...pieces];
}

const _hour = 3600000;

void main() {
  late Directory folder;
  late _Phone phone;
  late StillVideoCloud cloud;
  late _Actions actions;
  late _Footage footage;
  late VideoPlayerPlatform before;
  late Uint8List picture;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFE9C9A0), BlendMode.src)
      ..drawCircle(const Offset(40, 60), 26, Paint()..color = const Color(0xFFB5653A));
    canvas.save();
    final drawn = recorder.endRecording().toImageSync(80, 120);
    picture = (await drawn.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  });

  setUp(() {
    folder = Directory.systemTemp.createTempSync('videos');
    phone = _Phone();
    actions = _Actions();
    footage = _Footage(picture);
    before = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = FakePlayers(lasts: const Duration(minutes: 5));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => folder.path,
    );
  });
  tearDown(() {
    VideoPlayerPlatform.instance = before;
    folder.deleteSync(recursive: true);
  });

  VideoPiece piece(
    String id, {
    String take = '',
    String title = 'Tuesday page',
    DateTime? at,
    int ms = 300000,
    CloudPlace cloud = CloudPlace.none,
    bool here = true,
  }) => VideoPiece(
    id: id,
    about: aboutLive('s'),
    take: take,
    title: title,
    began: (at ?? DateTime(2026, 12, 29, 19)).millisecondsSinceEpoch,
    ms: ms,
    heard: true,
    bytes: 45000000,
    cloud: cloud,
    here: here,
  );

  Future<void> open(
    WidgetTester tester,
    Widget home,
    List<VideoPiece> pieces, {
    bool plan = false,
    bool onSale = false,
    VideoCloudNow now = const VideoCloudNow(),
  }) async {
    cloud = StillVideoCloud(now);
    await tester.runAsync(loadLetters);
    tester.view
      // The letters of a test are wider and take more lines.
      ..physicalSize = Size(1080, shots.isEmpty ? 4800 : 2400)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    for (final piece in pieces) {
      if (piece.here) File('${folder.path}/${piece.id}.mp4').createSync();
    }
    SharedPreferences.setMockInitialValues({
      'pro': jsonEncode({
        'on_sale': true,
        'member': plan,
        'customer': 'c',
        'until': null,
        'renews': plan,
        'trial': false,
        'plan': '',
        'store': '',
        'sound': plan,
        'sound_on_sale': onSale,
      }),
    });
    SharedPreferences.resetStatic();
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStorageProvider.overrideWithValue(NoTokens()),
          preferencesProvider.overrideWithValue(preferences),
          phoneProvider.overrideWithValue(phone),
          footageProvider.overrideWithValue(footage),
          liveActionsProvider.overrideWithValue(actions),
          videoCloudProvider.overrideWith(() => cloud),
          videoStoreProvider.overrideWith((_) async => _Store(folder, pieces)),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: home),
      ),
    );
  }

  Future<void> settle(WidgetTester tester, [int times = 14]) async {
    for (var i = 0; i < times; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('hundreds of videos: found by a word or a day, and only those in view are built', (
    tester,
  ) async {
    await open(tester, const VideosPage(), [
      for (var i = 0; i < 400; i++)
        piece(
          '$i',
          title: i == 7 ? 'Bandung trip' : 'Page $i',
          at: DateTime(2026, 1, 1, 9).add(Duration(hours: 12 * i)),
        ),
    ]);
    await settle(tester);
    expect(find.text('Page 399'), findsOneWidget);
    expect(tester.widgetList(find.byType(VideoMenu)).length, lessThan(20));
    expect(find.text('Videos: 400 · 33 h 20 m · 18.0 GB on this phone'), findsOneWidget);
    // Nobody can have a cloud yet: then it isn't spoken of.
    expect(find.textContaining('cloud'), findsNothing);
    await tester.enterText(find.byType(TextField), 'bandung');
    await settle(tester);
    expect(find.text('Bandung trip'), findsOneWidget);
    expect(find.textContaining('Videos: 1 ·'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nowhere');
    await settle(tester);
    expect(find.text('Nothing matches'), findsOneWidget);
  });

  final some = [
    piece('1', take: 'a', title: 'Washi around the harbour', cloud: CloudPlace.kept),
    piece('2', take: 'b', title: 'Old letters', cloud: CloudPlace.kept, here: false),
    piece('3', take: 'c', title: 'Coffee and stamps', cloud: CloudPlace.wanted),
    piece('4', take: 'd', title: 'The first page', cloud: CloudPlace.never),
  ];

  testWidgets('with the plan it says where each of them is, and makes room', (tester) async {
    await open(
      tester,
      const VideosPage(),
      some,
      plan: true,
      onSale: true,
      now: const VideoCloudNow(usedMs: 13 * _hour, sending: (take: 'c', part: 0.42)),
    );
    await settle(tester);
    expect(find.text('13 of 100 hours in the cloud'), findsOneWidget);
    expect(find.text('On this phone and in the cloud'), findsOneWidget);
    expect(find.text('On its way to the cloud: 42%'), findsOneWidget);
    expect(find.text('Only on this phone'), findsOneWidget);
    await shot(tester, 'videos-cloud');
    await tester.tap(find.widgetWithText(ChoiceChip, 'In the cloud'));
    await settle(tester);
    expect(find.byType(VideoMenu), findsNWidgets(2));
    await tester.tap(find.text('Free up 45 MB on this phone'));
    await settle(tester);
    await shot(tester, 'videos-room');
    await tester.tap(find.text('Only from this phone'));
    await settle(tester);
    // A busy disk takes a moment.
    for (var i = 0; i < 40 && File('${folder.path}/1.mp4').existsSync(); i++) {
      await settle(tester);
    }
    expect(File('${folder.path}/1.mp4').existsSync(), isFalse);
    expect(find.text('Free up 45 MB on this phone'), findsNothing);
  });

  testWidgets('without the plan it says what it’s good for', (tester) async {
    await open(tester, const VideosPage(), [some.last], onSale: true);
    await settle(tester);
    expect(find.text('Your videos are only on this phone'), findsOneWidget);
    expect(find.text('See PRO + Recording'), findsOneWidget);
    await shot(tester, 'videos-offer');
  });

  group('to the gallery', () {
    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await shot(tester, 'video-menu');
      await tester.tap(find.text('Save to the gallery'));
      await settle(tester);
    }

    final two = [piece('1', take: 'a'), piece('2', take: 'a', at: DateTime(2026, 12, 29, 19, 5))];

    testWidgets('its pieces go there as one file, and it says how far that is', (tester) async {
      await open(tester, const VideosPage(), two);
      await settle(tester);
      await save(tester);
      expect(footage.joined.single.$1, ['1.mp4', '2.mp4']);
      expect(footage.joined.single.$2, 'snailog 2026-12-29 19.00');
      footage.tell!(35);
      await settle(tester);
      expect(find.text('Saving the video… 35%'), findsOneWidget);
      await shot(tester, 'video-saving');
      footage.joining.complete(true);
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('It’s in your gallery now, in the folder snailog.'), findsOneWidget);
    });

    testWidgets('stopped halfway, nothing more is said', (tester) async {
      await open(tester, const VideosPage(), two);
      await settle(tester);
      await save(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('without room for it nothing is begun', (tester) async {
      phone.free = 250000000;
      await open(tester, const VideosPage(), two);
      await settle(tester);
      await save(tester);
      expect(footage.joined, isEmpty);
      expect(find.text('There’s not enough room on this phone for that.'), findsOneWidget);
    });
  });

  group('the cover', () {
    final take = VideoTake([
      piece('1', take: 'a'),
      piece('2', take: 'a', at: DateTime(2026, 12, 29, 19, 5)),
    ]);

    Widget from() => Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.push(context, VideoCoverPage.route(take)),
        child: const Text('go'),
      ),
    );

    testWidgets('any moment of the video, to the second', (tester) async {
      await open(tester, Scaffold(body: from()), take.pieces);
      await tester.tap(find.text('go'));
      await settle(tester);
      // Near the end is the result.
      expect(find.text('9:55'), findsOneWidget);
      await tester.tap(find.text('−10 s'));
      await settle(tester);
      await tester.tap(find.text('+1 s'));
      await settle(tester);
      expect(find.text('9:46'), findsOneWidget);
      await shot(tester, 'video-cover');
      await tester.tap(find.text('Make it the cover'));
      await settle(tester, 24);
      expect(footage.stills.first, ('2.mp4', 286000, true));
      expect(actions.covers, [('s', 'a', picture.length)]);
      expect(find.byType(VideoCoverPage), findsNothing);
      expect(find.text('This is the cover now'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('what goes wrong is said, and it can be done again', (tester) async {
      actions.wrong = StateError('no');
      await open(tester, Scaffold(body: from()), take.pieces);
      await tester.tap(find.text('go'));
      await settle(tester);
      await tester.tap(find.text('Make it the cover'));
      await settle(tester, 24);
      expect(find.text('That didn’t work. Try again in a moment.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is chosen from the video itself, once others can see it', (tester) async {
      Widget moment({required bool published}) => Scaffold(
        body: VideoMoment(
          entry: TimelineEntry.fromJson({
            'id': 'a',
            'kind': 'video',
            'at': '2026-12-29T12:00:00Z',
            'note': '',
            'image': null,
            'thumbnail': null,
            'aspect_ratio': null,
            'video_ms': 600000,
            'video_heard': true,
            'video_going': false,
            'video_parts': const <int>[],
            'material_name': null,
            'material_kind': null,
            'part_name': null,
            'quantity': null,
          }),
          about: aboutLive('s'),
          mine: true,
          published: published,
          onPlay: () {},
        ),
      );
      await open(tester, moment(published: true), take.pieces);
      await settle(tester);
      await tester.tap(find.byTooltip('More'));
      await settle(tester);
      await shot(tester, 'video-moment-menu');
      await tester.tap(find.text('Choose the cover'));
      await settle(tester);
      expect(find.byType(VideoCoverPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('deleted from here, from the cloud, or everywhere', (tester) async {
    await open(tester, const VideosPage(), [some.first], plan: true, onSale: true);
    await settle(tester);
    await tester.tap(find.byTooltip('More'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(find.text('Only from the cloud'), findsOneWidget);
    await shot(tester, 'video-delete');
    await tester.tap(find.text('Everywhere'));
    await settle(tester);
    expect((cloud.takenOut.single, actions.removed.single), ('a', 'a'));
  });

  testWidgets('it’s played from there', (tester) async {
    await open(tester, const VideosPage(), [some.first]);
    await settle(tester);
    await tester.tap(find.text('Washi around the harbour'));
    await settle(tester);
    expect(find.byType(VideoWatchPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
}
