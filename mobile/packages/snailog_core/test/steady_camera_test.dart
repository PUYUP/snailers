// What the package has for its own tests is what's needed here.
// ignore_for_file: invalid_use_of_visible_for_testing_member, implementation_imports
import 'dart:async';

import 'package:async/async.dart';
import 'package:camera_android_camerax/camera_android_camerax.dart';
import 'package:camera_android_camerax/src/camerax_library.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snailog_core/src/features/video/steady_camera.dart';

class _Going extends Mock implements Recording {}

class _Provider extends Mock implements ProcessCameraProvider {}

class _Recorder extends Mock implements VideoCapture {}

class _Done extends Mock implements VideoRecordEventFinalize {
  _Done({this.error = 0});

  @override
  final int error;

  @override
  bool get hasError => error != 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Provider provider;
  late _Recorder recorder;
  late _Going going;

  SteadyCamera recording(VideoRecordEventFinalize end) {
    provider = _Provider();
    recorder = _Recorder();
    going = _Going();
    when(going.close).thenAnswer((_) async {});
    when(() => provider.unbind(any())).thenAnswer((_) async {});
    return SteadyCamera()
      ..processCameraProvider = provider
      ..videoCapture = recorder
      ..recording = going
      ..videoOutputPath = '/piece.mp4'
      ..videoRecordingEventStreamQueue = StreamQueue(Stream.value(end));
  }

  test('a piece that is done leaves the recorder on the camera', () async {
    final camera = recording(_Done());
    final told = camera.cameraEventStreamController.stream.first;
    final file = await camera.stopVideoRecording(1);
    expect(file.path, '/piece.mp4');
    expect(camera.recording, isNull);
    expect(await told, isA<VideoRecordedEvent>());
    verify(going.close).called(1);
    verifyNever(() => provider.unbind(any()));
  });

  test('after a fault the next piece begins with a fresh recorder', () async {
    final camera = recording(_Done(error: 4));
    await expectLater(camera.stopVideoRecording(1), throwsA(isA<CameraException>()));
    expect(camera.recording, isNull);
    verify(() => provider.unbind([recorder])).called(1);
  });

  test('nothing to stop is said, not waited for', () async {
    await expectLater(SteadyCamera().stopVideoRecording(1), throwsA(isA<CameraException>()));
  });

  test("it only takes the place of the package's own", () {
    final before = CameraPlatform.instance;
    addTearDown(() => CameraPlatform.instance = before);
    SteadyCamera.use();
    expect(CameraPlatform.instance, same(before), reason: 'not on Android');
    CameraPlatform.instance = AndroidCameraCameraX();
    SteadyCamera.use();
    final steady = CameraPlatform.instance;
    expect(steady, isA<SteadyCamera>());
    SteadyCamera.use();
    expect(CameraPlatform.instance, same(steady), reason: 'once');
  });
}
