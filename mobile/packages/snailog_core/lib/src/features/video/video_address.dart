import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import 'cloud/video_cloud.dart';
import 'video_store.dart';

/// Where the piece with this id is to be watched: on this phone, or in the cloud.
final videoAddressProvider = Provider<Future<Uri> Function(String id)>(
  (ref) => (id) async {
    final file = await (await ref.read(videoStoreProvider.future)).file(id);
    if (file.existsSync()) return file.uri;
    return await ref.read(videoCloudProvider.notifier).addressOf(id) ??
        (throw StateError('this video is nowhere any more'));
  },
);

/// [mixes]: a sound may be heard with it.
VideoPlayerController playerOf(Uri address, {bool mixes = false}) {
  final how = VideoPlayerOptions(mixWithOthers: mixes);
  return address.isScheme('file')
      ? VideoPlayerController.file(File.fromUri(address), videoPlayerOptions: how)
      : VideoPlayerController.networkUrl(address, videoPlayerOptions: how);
}
