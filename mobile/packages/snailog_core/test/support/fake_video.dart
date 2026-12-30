import 'dart:async';

import 'package:flutter/widgets.dart';

// ignore: depend_on_referenced_packages, it comes with video_player
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Players without a picture, by the name of the file.
class FakePlayers extends VideoPlayerPlatform {
  FakePlayers({this.lasts = const Duration(minutes: 1)});

  /// How long each of them is.
  final Duration lasts;
  final open = <int, String>{};
  final _events = <int, StreamController<VideoEvent>>{};
  final _at = <int, Duration>{};
  int _last = 0;
  String? playing;

  /// How loud and how fast each was set last.
  final volumes = <String, double>{};
  final speeds = <String, double>{};

  /// Where [name] is by now.
  void isAt(String name, Duration at) =>
      _at[open.entries.lastWhere((one) => one.value == name).key] = at;

  Duration? whereIs(String name) => _at[open.entries.lastWhere((one) => one.value == name).key];

  void ends(String name) {
    final id = open.entries.lastWhere((one) => one.value == name).key;
    _at[id] = lasts;
    _events[id]!.add(VideoEvent(eventType: VideoEventType.completed));
  }

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = ++_last;
    open[id] = options.dataSource.uri!.split('/').last.split('.').first;
    _events[id] = StreamController()
      ..add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: lasts,
          size: const Size(720, 1280),
        ),
      );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Future<void> play(int playerId) async => playing = open[playerId];
  @override
  Future<void> pause(int playerId) async {
    if (playing == open[playerId]) playing = null;
  }

  @override
  Future<void> dispose(int playerId) async => open.remove(playerId);
  @override
  Future<void> seekTo(int playerId, Duration position) async => _at[playerId] = position;
  @override
  Future<Duration> getPosition(int playerId) async => _at[playerId] ?? Duration.zero;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async => volumes[open[playerId]!] = volume;
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      speeds[open[playerId]!] = speed;
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox.expand();
}
