// What the package has for its own tests is what's needed here. Its version is fixed in
// pubspec.yaml for that: a newer one is to be read first.
// ignore_for_file: invalid_use_of_visible_for_testing_member, implementation_imports
import 'package:camera_android_camerax/camera_android_camerax.dart';
import 'package:camera_android_camerax/src/camerax_library.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';

/// A long video is made of pieces that follow each other. The package takes its recorder off the
/// camera after each of them and puts it back for the next: the camera starts all over, more than
/// half a second isn't recorded, and the sound of the one before isn't waited for. Its end is
/// lost, or it turns up in the next piece, which can take the whole app down. CameraX needs none
/// of that: a recorder that's done is ready for the next, with the same camera. So here it stays
/// where it is, until the camera itself is closed.
class SteadyCamera extends AndroidCameraCameraX {
  /// In the place of the package's own, before any camera is asked for. Only on Android.
  static void use() {
    final now = CameraPlatform.instance;
    if (now is AndroidCameraCameraX && now is! SteadyCamera) {
      CameraPlatform.instance = SteadyCamera();
    }
  }

  /// As the package does it, but the recorder is only taken off after something went wrong: then
  /// the next piece begins with a fresh one.
  @override
  Future<XFile> stopVideoRecording(int cameraId) async {
    final going = recording;
    if (going == null) {
      throw CameraException('videoRecordingFailed', 'No recording is in progress.');
    }
    await going.close();
    var event = await videoRecordingEventStreamQueue.next;
    while (event is! VideoRecordEventFinalize) {
      event = await videoRecordingEventStreamQueue.next;
    }
    recording = null;
    pendingRecording = null;
    final path = videoOutputPath;
    if (path == null) throw CameraException('INVALID_PATH', 'The recording has no file.');
    if (event.hasError) {
      final recorder = videoCapture;
      if (recorder != null) await processCameraProvider?.unbind([recorder]);
      throw CameraException(
        'videoRecordingFailed',
        'Video recording finalized with error: ${event.error}',
      );
    }
    final file = XFile(path);
    cameraEventStreamController.add(VideoRecordedEvent(cameraId, file, null));
    return file;
  }
}
