import AVFoundation
import Flutter
import Photos
import UIKit

/// What's done with the videos people recorded of their journaling: pictures out of them, and one
/// file of all their pieces. The same channel as `Footage.kt`.
final class Footage {
  private let channel: FlutterMethodChannel
  private var joining: AVAssetExportSession?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/footage", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "join" { return self?.join(call, result) ?? result(nil) }
      if call.method == "stop" {
        self?.joining?.cancelExport()
        return result(nil)
      }
      guard call.method == "still", let about = call.arguments as? [String: Any],
        let from = about["from"] as? String, let to = about["to"] as? String,
        let at = about["at"] as? Int, let side = about["side"] as? Int
      else { return result(FlutterMethodNotImplemented) }
      let exact = about["exact"] as? Bool ?? false
      DispatchQueue.global(qos: .userInitiated).async {
        let answer: Any?
        do {
          try Footage.still(from: from, at: at, side: side, exact: exact, to: to)
          answer = nil
        } catch {
          answer = FlutterError(code: "failed", message: error.localizedDescription, details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    }
  }

  /// Puts the pieces behind one another as they are, and into the photos of the phone.
  private func join(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    func fail(_ why: String, code: String = "failed") {
      DispatchQueue.main.async { result(FlutterError(code: code, message: why, details: nil)) }
    }
    guard let about = call.arguments as? [String: Any], let from = about["from"] as? [String],
      let to = about["to"] as? String
    else { return result(FlutterMethodNotImplemented) }
    let whole = AVMutableComposition()
    guard
      let picture = whole.addMutableTrack(
        withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { return fail("No room for the picture") }
    var sound: AVMutableCompositionTrack?
    for path in from {
      let piece = AVURLAsset(url: URL(fileURLWithPath: path))
      // One that can't be read is passed over: the others are still worth keeping.
      guard let seen = piece.tracks(withMediaType: .video).first else { continue }
      let begins = whole.duration
      let all = CMTimeRange(start: .zero, duration: piece.duration)
      guard (try? picture.insertTimeRange(all, of: seen, at: begins)) != nil else { continue }
      if begins == .zero { picture.preferredTransform = seen.preferredTransform }
      if let heard = piece.tracks(withMediaType: .audio).first {
        sound =
          sound
          ?? whole.addMutableTrack(
            withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        try? sound?.insertTimeRange(
          CMTimeRange(start: .zero, duration: min(piece.duration, heard.timeRange.duration)),
          of: heard, at: begins)
      }
    }
    let file = URL(fileURLWithPath: to)
    try? FileManager.default.removeItem(at: file)
    guard whole.duration > .zero,
      let export = AVAssetExportSession(asset: whole, presetName: AVAssetExportPresetPassthrough)
    else { return fail("Nothing of it can be read") }
    export.outputURL = file
    export.outputFileType = .mp4
    joining = export
    let told = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
      self?.channel.invokeMethod("joined", arguments: Int(export.progress * 100))
    }
    export.exportAsynchronously { [weak self] in
      DispatchQueue.main.async {
        told.invalidate()
        self?.joining = nil
      }
      if export.status == .cancelled { return fail("stopped", code: "stopped") }
      guard export.status == .completed else {
        return fail(export.error?.localizedDescription ?? "Not written")
      }
      Footage.intoPhotos(file) { why in
        if let why { return fail(why) }
        DispatchQueue.main.async { result(true) }
      }
    }
  }

  /// Tells why not, or nothing once it's there.
  private static func intoPhotos(_ file: URL, _ done: @escaping (String?) -> Void) {
    func add(_ allowed: Bool) {
      guard allowed else { return done("Not allowed") }
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
      }) { _, error in
        try? FileManager.default.removeItem(at: file)
        done(error?.localizedDescription)
      }
    }
    if #available(iOS 14, *) {
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { add($0 == .authorized || $0 == .limited) }
    } else {
      PHPhotoLibrary.requestAuthorization { add($0 == .authorized) }
    }
  }

  /// How it looked `at` milliseconds, its longest side `side`, as a JPEG. Not `exact`: near it,
  /// which is much faster.
  private static func still(from: String, at: Int, side: Int, exact: Bool, to: String) throws {
    // Not on this phone: from where it's kept.
    let there = from.hasPrefix("http") ? URL(string: from) : nil
    let video = AVURLAsset(url: there ?? URL(fileURLWithPath: from))
    let pictures = AVAssetImageGenerator(asset: video)
    pictures.appliesPreferredTrackTransform = true
    pictures.maximumSize = CGSize(width: side, height: side)
    if exact {
      pictures.requestedTimeToleranceBefore = .zero
      pictures.requestedTimeToleranceAfter = .zero
    }
    let picture = try pictures.copyCGImage(
      at: CMTime(value: CMTimeValue(at), timescale: 1000), actualTime: nil)
    guard let jpeg = UIImage(cgImage: picture).jpegData(compressionQuality: 0.85) else {
      throw CocoaError(.fileWriteUnknown)
    }
    try jpeg.write(to: URL(fileURLWithPath: to), options: .atomic)
  }
}
