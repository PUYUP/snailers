import AVFoundation
import Flutter
import UIKit

/// Pictures out of the videos people recorded of their journaling. The same channel as `Footage.kt`.
final class Footage {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/footage", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "still", let about = call.arguments as? [String: Any],
        let from = about["from"] as? String, let to = about["to"] as? String,
        let at = about["at"] as? Int, let side = about["side"] as? Int
      else { return result(FlutterMethodNotImplemented) }
      DispatchQueue.global(qos: .userInitiated).async {
        let answer: Any?
        do {
          try Footage.still(from: from, at: at, side: side, to: to)
          answer = nil
        } catch {
          answer = FlutterError(code: "failed", message: error.localizedDescription, details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    }
  }

  /// How it looked `at` milliseconds, its longest side `side`, as a JPEG.
  private static func still(from: String, at: Int, side: Int, to: String) throws {
    let pictures = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: from)))
    pictures.appliesPreferredTrackTransform = true
    pictures.maximumSize = CGSize(width: side, height: side)
    let picture = try pictures.copyCGImage(
      at: CMTime(value: CMTimeValue(at), timescale: 1000), actualTime: nil)
    guard let jpeg = UIImage(cgImage: picture).jpegData(compressionQuality: 0.85) else {
      throw CocoaError(.fileWriteUnknown)
    }
    try jpeg.write(to: URL(fileURLWithPath: to), options: .atomic)
  }
}
