import CoreGraphics
import Flutter
import Vision

/// Cuts the things out of a photo, each on its own, without the photo leaving the phone. The
/// same channel as on Android. Before iOS 17 it answers that it can't: a finger does it then.
final class ThingsInPhoto {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/things_in_photo", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "find" else { return result(FlutterMethodNotImplemented) }
      guard
        let asked = call.arguments as? [String: Any],
        let width = asked["width"] as? Int,
        let height = asked["height"] as? Int,
        let pixels = (asked["pixels"] as? FlutterStandardTypedData)?.data,
        width > 0, height > 0, pixels.count == width * height * 4
      else { return result(FlutterError(code: "failed", message: "No photo", details: nil)) }
      guard #available(iOS 17.0, *) else {
        return result(FlutterError(code: "failed", message: "Needs iOS 17", details: nil))
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let answer: Any
        do {
          answer = try ThingsInPhoto.find(pixels, width: width, height: height)
        } catch {
          answer = FlutterError(code: "failed", message: error.localizedDescription, details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    }
  }

  @available(iOS 17.0, *)
  private static func find(_ pixels: Data, width: Int, height: Int) throws -> [[String: Any]] {
    guard
      let provider = CGDataProvider(data: pixels as CFData),
      let photo = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return [] }
    let handler = VNImageRequestHandler(cgImage: photo)
    let request = VNGenerateForegroundInstanceMaskRequest()
    try handler.perform([request])
    guard let found = request.results?.first else { return [] }
    return try found.allInstances.compactMap { instance in
      // As large as the photo, 0 to 1 for how much of a dot belongs to the thing.
      let mask = try found.generateScaledMaskForImage(
        forInstances: IndexSet(integer: instance), from: handler)
      return cut(pixels, width: width, height: height, mask: mask)
    }
  }

  /// The part of the photo under [mask], and where it was.
  private static func cut(_ pixels: Data, width: Int, height: Int, mask: CVPixelBuffer)
    -> [String: Any]?
  {
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard
      CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float,
      CVPixelBufferGetWidth(mask) == width, CVPixelBufferGetHeight(mask) == height,
      let base = CVPixelBufferGetBaseAddress(mask)
    else { return nil }
    let row = CVPixelBufferGetBytesPerRow(mask)
    func part(_ y: Int) -> UnsafePointer<Float> {
      UnsafePointer((base + y * row).assumingMemoryBound(to: Float.self))
    }
    var (left, top, right, bottom) = (width, height, -1, -1)
    for y in 0..<height {
      let line = part(y)
      for x in 0..<width where line[x] > 0.05 {
        left = min(left, x)
        right = max(right, x)
        top = min(top, y)
        bottom = max(bottom, y)
      }
    }
    guard right >= left, bottom >= top else { return nil }
    let (wide, high) = (right - left + 1, bottom - top + 1)
    var out = [UInt8](repeating: 0, count: wide * high * 4)
    pixels.withUnsafeBytes { (photo: UnsafeRawBufferPointer) in
      for y in 0..<high {
        let line = part(top + y)
        for x in 0..<wide {
          let much = min(1, max(0, line[left + x]))
          if much == 0 { continue }
          let from = ((top + y) * width + left + x) * 4
          let to = (y * wide + x) * 4
          for channel in 0..<4 {
            out[to + channel] = UInt8((Float(photo[from + channel]) * much).rounded())
          }
        }
      }
    }
    return [
      "x": left, "y": top, "width": wide, "height": high,
      "pixels": FlutterStandardTypedData(bytes: Data(out)),
    ]
  }
}
