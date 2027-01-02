import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'steady_camera.dart';

/// What a camera is opened for: photos, or a video ([film]) with the sound that's there or not.
typedef LensUse = ({bool film, bool heard});

/// An open camera: what it sees, a photo of it, and a video.
abstract interface class Lens {
  /// Decided when it opens.
  LensUse get use;

  /// Upright, as it's shown.
  Size get size;
  Widget view();
  Future<XFile> photo();

  /// Completes once it really records.
  Future<void> film();

  /// The video ends; where it is.
  Future<String> cut();
  Future<void> close();
}

/// The device's cameras (a seam for tests, which have none).
final camerasProvider = Provider<Future<List<CameraDescription>> Function()>(
  (ref) => () {
    SteadyCamera.use();
    return availableCameras();
  },
);

/// Opens the camera on the back.
final openLensProvider = Provider<Future<Lens> Function(LensUse use)>((ref) {
  final all = ref.watch(camerasProvider);
  return (use) async {
    final cameras = await all();
    if (cameras.isEmpty) throw CameraException('none', 'No camera on this device.');
    final back = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    final camera = CameraController(
      back,
      // The package has one setting for both. A video is to be enjoyed, not to be admired: 480p keeps
      // it small and the phone cool. Photos stay as sharp as they were.
      use.film ? ResolutionPreset.medium : ResolutionPreset.high,
      enableAudio: use.heard,
      videoBitrate: _CameraLens.bitrate,
    );
    try {
      await camera.initialize();
    } on Object {
      await camera.dispose();
      rethrow;
    }
    return _CameraLens(camera, use);
  };
});

class _CameraLens implements Lens {
  _CameraLens(this._camera, this.use);

  final CameraController _camera;

  @override
  final LensUse use;

  /// 480p of a table with hands on it: about 400 MB an hour with its sound. Android 12 and later
  /// raise what's asked to 2.7 bits for each pixel of the picture: 720p took 1.1 GB.
  static const bitrate = 850000;

  @override
  Size get size => switch (_camera.value.previewSize) {
    final size? => Size(size.height, size.width),
    null => const Size(1080, 1440),
  };

  @override
  Widget view() => CameraPreview(_camera);

  @override
  Future<XFile> photo() => _camera.takePicture();

  @override
  Future<void> film() => _camera.startVideoRecording();

  @override
  Future<String> cut() async => (await _camera.stopVideoRecording()).path;

  @override
  Future<void> close() => _camera.dispose();
}

class StageCameraNow {
  const StageCameraNow({this.lens, this.failed = false});

  final Lens? lens;

  /// There's none, or it can't be used now.
  final bool failed;
}

/// The camera of who is live. There's one, and it's open as long as somebody looks through it or
/// a video is being recorded, whichever panel is on the stage meanwhile. Another app may want it,
/// and the phone takes it away from one that isn't on the screen: it's given back then, and opened
/// again on return.
class StageCamera extends Notifier<StageCameraNow> {
  final _watched = <Object>{};
  Lens? _open;
  bool _held = false;
  LensUse _use = (film: false, heard: false);
  bool _hidden = false;

  /// Opening and closing are done one after the other.
  Future<void> _doing = Future.value();

  @override
  StageCameraNow build() {
    final seen = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        unawaited(_settle());
      },
      onShow: () {
        _hidden = false;
        unawaited(_settle());
      },
    );
    ref.onDispose(() {
      seen.dispose();
      unawaited(_open?.close());
    });
    return const StageCameraNow();
  }

  bool get _wanted => _held || (_watched.isNotEmpty && !_hidden);

  /// [who] looks through it from now on.
  void watch(Object who) {
    _watched.add(who);
    unawaited(_settle());
  }

  void leave(Object who) {
    _watched.remove(who);
    unawaited(_settle());
  }

  /// A video is recorded with it: it stays open until [release]. Null when there's none.
  Future<Lens?> hold({required bool heard}) async {
    _held = true;
    _use = (film: true, heard: heard);
    await _settle();
    if (state.lens == null) release();
    return state.lens;
  }

  void release() {
    _held = false;
    unawaited(_settle());
  }

  /// What it's for from now on: it opens anew for that. A video that's recorded goes on.
  void turnTo(LensUse use) {
    if (_held || _use == use) return;
    _use = use;
    unawaited(_settle());
  }

  Future<void> _settle() => _doing = _doing.then((_) async {
    if (!ref.mounted) return;
    final lens = state.lens;
    if (lens != null && (!_wanted || lens.use != _use)) {
      state = const StageCameraNow();
      _open = null;
      try {
        await lens.close();
      } on Object catch (error) {
        debugPrint('Live camera: $error');
      }
      if (!_wanted) unawaited(WakelockPlus.disable().catchError((Object _) {}));
    }
    if (!ref.mounted || !_wanted || state.lens != null) return;
    if (state.failed) state = const StageCameraNow();
    try {
      final lens = await ref.read(openLensProvider)(_use);
      if (!ref.mounted) return await lens.close();
      state = StageCameraNow(lens: _open = lens);
      unawaited(WakelockPlus.enable().catchError((Object _) {}));
    } on Object catch (error) {
      debugPrint('Live camera: $error');
      if (ref.mounted) state = const StageCameraNow(failed: true);
    }
  });
}

final stageCameraProvider = NotifierProvider<StageCamera, StageCameraNow>(StageCamera.new);
