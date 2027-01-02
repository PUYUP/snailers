import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:snailog_api/api_v1.dart';

import '../../config/app_config.dart';
import '../../i18n/tr.dart';
import 'api_providers.dart';
import 'line.dart';

/// A photo as it's stored: upright, not bigger than needed, and a JPEG that says nothing
/// about where, when or with what it was taken.
class PreparedPhoto {
  const PreparedPhoto({required this.photo, required this.thumbnail, this.aspectRatio = 1});

  final Uint8List photo;
  final Uint8List thumbnail;

  /// Width / height.
  final double aspectRatio;
}

/// The chosen file isn't a picture this device can open.
class UnreadablePhoto implements Exception {
  const UnreadablePhoto();

  @override
  String toString() => tr('This photo can’t be opened.');
}

const _photoSide = 2400;

/// The longest side of a thumbnail.
const thumbnailSide = 640;

/// Makes [file] ready to send, here on the device. [square] keeps its middle, for avatars.
Future<PreparedPhoto> preparePhoto(Uint8List file, {bool square = false}) async {
  final picture = await _open(file);
  try {
    final photo = await _jpeg(picture, _photoSide, square: square, quality: 88);
    final thumbnail = await _jpeg(picture, thumbnailSide, square: square, quality: 80);
    return PreparedPhoto(
      photo: photo,
      thumbnail: thumbnail,
      aspectRatio: square ? 1 : picture.width / picture.height,
    );
  } finally {
    picture.dispose();
  }
}

/// A JPEG this app made itself, no larger than a thumbnail: it's both, and nothing is drawn anew.
/// For while a video is recorded: [preparePhoto] takes the graphics chip away from the camera, whose
/// picture stood still for a second then. Null when it's larger, or can't be read.
Future<PreparedPhoto?> asItIs(Uint8List file) async {
  try {
    final about = await ui.ImageDescriptor.encoded(await ui.ImmutableBuffer.fromUint8List(file));
    final (width, height) = (about.width, about.height);
    about.dispose();
    if (math.max(width, height) > thumbnailSide) return null;
    return PreparedPhoto(photo: file, thumbnail: file, aspectRatio: width / height);
  } on Object {
    return null;
  }
}

/// The same without a thumbnail. With [seeThrough] it's a PNG that keeps what's empty in it.
Future<Uint8List> cleanPicture(Uint8List file, {bool seeThrough = false}) async {
  final picture = await _open(file);
  try {
    if (!seeThrough) return await _jpeg(picture, _photoSide, square: false, quality: 88);
    final png = await picture.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  } finally {
    picture.dispose();
  }
}

/// [picture] as a JPEG, not longer than [side].
Future<Uint8List> jpegOf(ui.Image picture, int side) =>
    _jpeg(picture, side, square: false, quality: 88);

Future<ui.Image> _open(Uint8List file) async {
  try {
    // Read at the size it's needed: a full camera photo doesn't fit in every phone's
    // memory. It comes out upright, whichever way the phone was held.
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(file),
      getTargetSize: (width, height) {
        final (w, h) = _fit(width, height, _photoSide);
        return ui.TargetImageSize(width: w, height: h);
      },
    );
    final picture = (await codec.getNextFrame()).image;
    codec.dispose();
    return picture;
  } on Object {
    throw const UnreadablePhoto();
  }
}

(int, int) _fit(int width, int height, int side) {
  final scale = math.min(1.0, side / math.max(width, height));
  return (math.max(1, (width * scale).round()), math.max(1, (height * scale).round()));
}

Future<Uint8List> _jpeg(
  ui.Image picture,
  int side, {
  required bool square,
  required int quality,
}) async {
  final all = ui.Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble());
  final from = square
      ? ui.Rect.fromCenter(center: all.center, width: all.shortestSide, height: all.shortestSide)
      : all;
  final (width, height) = _fit(from.width.round(), from.height.round(), side);
  final to = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    // JPEG has no see-through: it would turn black.
    ..drawRect(to, ui.Paint()..color = const ui.Color(0xFFFFFFFF))
    ..drawImageRect(picture, from, to, ui.Paint()..filterQuality = ui.FilterQuality.medium);
  final drawing = recorder.endRecording();
  final drawn = await drawing.toImage(width, height);
  drawing.dispose();
  try {
    final pixels = (await drawn.toByteData())!.buffer;
    return await compute(_encode, (
      pixels: pixels.asUint8List(),
      width: width,
      height: height,
      quality: quality,
    ));
  } finally {
    drawn.dispose();
  }
}

Uint8List _encode(({Uint8List pixels, int width, int height, int quality}) it) => img.encodeJpg(
  img.Image.fromBytes(
    width: it.width,
    height: it.height,
    bytes: it.pixels.buffer,
    bytesOffset: it.pixels.offsetInBytes,
    numChannels: 4,
  ),
  quality: it.quality,
);

/// Brings photos straight to the storage; the server only hands out the addresses.
class PhotoUploader {
  PhotoUploader(this._api, this._storage);

  final UploadsClient _api;

  /// Without our sign-in: the address itself is the key.
  final Dio _storage;

  Future<PreparedPhoto> prepare(Uint8List file, {bool square = false}) =>
      preparePhoto(file, square: square);

  /// Returns what names the photo in the request that uses it.
  /// [onProgress] hears how much of it is there, up to 1.
  Future<String> send(PreparedPhoto photo, {void Function(double sent)? onProgress}) async {
    final upload = await _api.uploadsCreate(
      body: UploadCreateRequest(size: photo.photo.length, thumbnailSize: photo.thumbnail.length),
    );
    final sent = [0, 0], all = photo.photo.length + photo.thumbnail.length;
    void Function(int, int) tell(int which) => (bytes, _) {
      sent[which] = bytes;
      onProgress?.call(all == 0 ? 0 : math.min(1, (sent[0] + sent[1]) / all));
    };
    await Future.wait([
      _put(upload.photoUrl, photo.photo, tell(0)),
      _put(upload.thumbnailUrl, photo.thumbnail, tell(1)),
    ]);
    return upload.photo;
  }

  Future<void> _put(String url, Uint8List bytes, void Function(int, int) onSent) async {
    try {
      await _storage.put<void>(
        url,
        data: bytes,
        options: Options(contentType: 'image/jpeg', responseType: ResponseType.plain),
        onSendProgress: onSent,
      );
    } on DioException catch (error) {
      if (error.response == null) rethrow;
      // An address that ran out, say. It's nothing the photo did wrong: without the
      // response this counts as a connection that failed, so it's tried again.
      debugPrint('Storage said ${error.response!.statusCode}: ${error.response!.data}');
      throw DioException.connectionError(
        requestOptions: error.requestOptions,
        reason: 'The storage said ${error.response!.statusCode}.',
      );
    }
  }
}

final photoUploaderProvider = Provider<PhotoUploader>((ref) {
  final storage = Dio(
    BaseOptions(
      connectTimeout: AppConfig.connectTimeout,
      // A slow connection gets there too.
      sendTimeout: const Duration(minutes: 5),
      receiveTimeout: const Duration(seconds: 30),
    ),
  )..httpClientAdapter = sharedLine;
  return PhotoUploader(ref.watch(snailogApiProvider).uploads, storage);
});
