import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/phone.dart';
import 'video_recorder.dart';

/// Only for trying it out (`AppConfig.videoTrial`), so in one language: how warm the phone gets
/// while it records. Every look is a line in `video-trial.csv`, which a computer can read.
class VideoTrial extends Notifier<PhoneState?> {
  @override
  PhoneState? build() {
    ref.read(videoRecorderProvider.notifier).onLook = (phone) {
      state = phone;
      unawaited(_write(phone));
    };
    unawaited(ref.read(phoneProvider).state().then((phone) => state = phone));
    return null;
  }

  Future<void> _write(PhoneState phone) async {
    try {
      final folder = Platform.isAndroid
          ? await getExternalStorageDirectory()
          : await getApplicationDocumentsDirectory();
      final now = ref.read(videoRecorderProvider);
      final last = now.done.lastOrNull;
      final gap = now.done.length < 2 ? '' : last!.began - now.done[now.done.length - 2].ended;
      await File('${folder!.path}/video-trial.csv').writeAsString(
        '${DateTime.now().toIso8601String()},${now.phase.name},'
        '${ref.read(videoRecorderProvider.notifier).length.value ~/ 1000},'
        '${phone.heat},${phone.celsius},${phone.battery},${phone.charging},${phone.free},'
        '${now.done.length},${last?.ms},${last?.bytes},${last?.heard},$gap\n',
        mode: FileMode.append,
      );
    } on Object catch (error) {
      debugPrint('Video trial: $error');
    }
  }
}

final videoTrialProvider = NotifierProvider<VideoTrial, PhoneState?>(VideoTrial.new);
