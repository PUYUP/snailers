import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snailog_api/api_v1.dart';
import 'package:snailog_core/src/core/network/photo_upload.dart';

/// The kinds of blocks before a JPEG's picture data: 0xE1 is where a camera writes the
/// place and time.
Set<int> blocks(Uint8List jpeg) {
  final found = <int>{};
  for (var at = 2; jpeg[at + 1] != 0xDA; at += 2 + (jpeg[at + 2] << 8 | jpeg[at + 3])) {
    found.add(jpeg[at + 1]);
  }
  return found;
}

class _Storage implements HttpClientAdapter {
  _Storage(this.status);

  final int status;
  final put = <String, (int, Object?, Object?)>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? _,
  ) async {
    final bytes = [await for (final part in body!) ...part];
    put['${options.uri}'] = (
      bytes.length,
      options.headers['content-type'],
      options.headers['authorization'],
    );
    return ResponseBody.fromString('', status);
  }

  @override
  void close({bool force = false}) {}
}

class _Uploads implements UploadsClient {
  UploadCreateRequest? asked;

  @override
  Future<Upload> uploadsCreate({
    Map<String, Object?> extra = const {},
    CancelToken? cancelToken,
    Options? options,
    required UploadCreateRequest body,
  }) async {
    asked = body;
    return const Upload(
      photo: 'token',
      photoUrl: 'https://r2.test/a.jpg?key=1',
      thumbnailUrl: 'https://r2.test/a-t.jpg?key=2',
    );
  }
}

void main() {
  testWidgets('a small picture of the app itself goes as it is, both times', (tester) async {
    Uint8List picture(int width, int height) =>
        img.encodeJpg(img.Image(width: width, height: height));
    await tester.runAsync(() async {
      final small = picture(360, 640);
      final ready = (await asItIs(small))!;
      expect(ready.photo, same(small));
      expect(ready.thumbnail, same(small));
      expect(ready.aspectRatio, 360 / 640);
      // The server takes no larger thumbnail, and this is no picture at all.
      expect(await asItIs(picture(480, 720)), isNull);
      expect(await asItIs(Uint8List(88)), isNull);
    });
  });

  testWidgets('a camera photo comes out upright, smaller, and without its place', (tester) async {
    // Held upright: stored lying down, with a note to turn it. Red is its top.
    final camera = img.Image(width: 3000, height: 1500);
    img.fill(camera, color: img.ColorRgb8(0, 0, 255));
    img.fillRect(camera, x1: 0, y1: 0, x2: 700, y2: 1499, color: img.ColorRgb8(255, 0, 0));
    camera.exif.imageIfd.orientation = 6;
    camera.exif.gpsIfd.setGpsLocation(latitude: -6.2, longitude: 106.8);
    final file = img.encodeJpg(camera);
    expect(blocks(file), contains(0xE1));

    final ready = (await tester.runAsync(() => preparePhoto(file)))!;
    for (final (bytes, width, height) in [(ready.photo, 1200, 2400), (ready.thumbnail, 320, 640)]) {
      expect(blocks(bytes).intersection({0xE1, 0xED, 0xFE}), isEmpty);
      final picture = img.decodeJpg(bytes)!;
      expect((picture.width, picture.height), (width, height));
      final top = picture.getPixel(width ~/ 2, 10);
      final bottom = picture.getPixel(width ~/ 2, height - 10);
      expect((top.r > 200, top.b < 60), (true, true));
      expect((bottom.b > 200, bottom.r < 60), (true, true));
    }
  });

  testWidgets('see-through turns white, and an avatar keeps the middle', (tester) async {
    final sticker = img.Image(width: 300, height: 200, numChannels: 4);
    final ready = (await tester.runAsync(
      () => preparePhoto(img.encodePng(sticker), square: true),
    ))!;
    final picture = img.decodeJpg(ready.photo)!;
    expect((picture.width, picture.height), (200, 200)); // never made bigger
    expect(picture.getPixel(100, 100).r, greaterThan(250));
  });

  testWidgets('a file that is no picture says so', (tester) async {
    Object? said;
    await tester.runAsync(() async {
      try {
        await preparePhoto(Uint8List.fromList([1, 2, 3]));
      } on Object catch (error) {
        said = error;
      }
    });
    expect(said, isA<UnreadablePhoto>());
  });

  final photo = PreparedPhoto(photo: Uint8List(50), thumbnail: Uint8List(9));

  test('both files go straight to the storage, without our sign-in', () async {
    final storage = _Storage(200);
    final uploads = _Uploads();
    final token = await PhotoUploader(uploads, Dio()..httpClientAdapter = storage).send(photo);
    expect(token, 'token');
    expect((uploads.asked!.size, uploads.asked!.thumbnailSize), (50, 9));
    expect(storage.put, {
      'https://r2.test/a.jpg?key=1': (50, 'image/jpeg', null),
      'https://r2.test/a-t.jpg?key=2': (9, 'image/jpeg', null),
    });
  });

  test('a storage that says no is a connection to try again, not a bad photo', () async {
    final uploader = PhotoUploader(_Uploads(), Dio()..httpClientAdapter = _Storage(403));
    await expectLater(
      uploader.send(photo),
      throwsA(isA<DioException>().having((e) => e.response, 'response', null)),
    );
  });
}
