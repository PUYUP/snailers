import AVFoundation
import Flutter
import UIKit

/// Puts pictures one after the other into an mp4 (H.264, no sound), on the phone itself. The
/// same channel as on Android: "start", "frame" or "again", then "finish"; or "cancel".
final class Film {
  private let channel: FlutterMethodChannel
  private let work = DispatchQueue(label: "snailog.film", qos: .userInitiated)
  private var reel: Reel?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/film", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      self.work.async {
        let answer: Any?
        do {
          answer = try self.done(call) ? nil : FlutterMethodNotImplemented
        } catch {
          self.drop()
          answer = FlutterError(code: "failed", message: error.localizedDescription, details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    }
  }

  private func done(_ call: FlutterMethodCall) throws -> Bool {
    let asked = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      drop()
      guard
        let path = asked["path"] as? String,
        let width = asked["width"] as? Int, let height = asked["height"] as? Int,
        let rate = asked["rate"] as? Int, let bits = asked["bits"] as? Int
      else { throw Reel.Wrong.notStarted }
      reel = try Reel(path: path, width: width, height: height, rate: rate, bits: bits)
      awake(true)
    case "frame":
      guard let reel, let pixels = (asked["pixels"] as? FlutterStandardTypedData)?.data
      else { throw Reel.Wrong.notStarted }
      try reel.add(pixels)
    case "again":
      guard let reel else { throw Reel.Wrong.notStarted }
      try reel.again()
    case "finish":
      guard let reel else { throw Reel.Wrong.notStarted }
      try reel.finish()
      self.reel = nil
      awake(false)
    case "cancel":
      drop()
    default:
      return false
    }
    return true
  }

  private func drop() {
    guard let old = reel else { return }
    reel = nil
    old.cancel()
    awake(false)
  }

  /// The screen going dark would stop the drawing.
  private func awake(_ on: Bool) {
    DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = on }
  }
}

private final class Reel {
  enum Wrong: Error { case notStarted, notWritten }

  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private let width: Int
  private let height: Int
  private let rate: Int
  private var last: CVPixelBuffer?
  private var count = 0

  init(path: String, width: Int, height: Int, rate: Int, bits: Int) throws {
    (self.width, self.height, self.rate) = (width, height, rate)
    let file = URL(fileURLWithPath: path)
    // It doesn't write over one that's there.
    try? FileManager.default.removeItem(at: file)
    writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
    input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: [
          AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
          AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
          AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bits],
      ])
    input.expectsMediaDataInRealTime = false
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? Wrong.notStarted }
    writer.startSession(atSourceTime: .zero)
  }

  func add(_ pixels: Data) throws {
    guard pixels.count == width * height * 4, let pool = adaptor.pixelBufferPool
    else { throw writer.error ?? Wrong.notWritten }
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    guard let buffer = made else { throw Wrong.notWritten }
    CVPixelBufferLockBaseAddress(buffer, [])
    if let base = CVPixelBufferGetBaseAddress(buffer) {
      let line = CVPixelBufferGetBytesPerRow(buffer)
      let to = base.assumingMemoryBound(to: UInt8.self)
      pixels.withUnsafeBytes { (from: UnsafeRawBufferPointer) in
        for y in 0..<height {
          for x in 0..<width {
            let (a, b) = ((y * width + x) * 4, y * line + x * 4)
            to[b] = from[a + 2]
            to[b + 1] = from[a + 1]
            to[b + 2] = from[a]
            to[b + 3] = 255
          }
        }
      }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    last = buffer
    try again()
  }

  func again() throws {
    guard let last else { throw Wrong.notStarted }
    var waited = 0
    while !input.isReadyForMoreMediaData {
      waited += 1
      guard writer.status == .writing, waited < 1000 else { throw writer.error ?? Wrong.notWritten }
      Thread.sleep(forTimeInterval: 0.005)
    }
    let at = CMTime(value: CMTimeValue(count), timescale: CMTimeScale(rate))
    guard adaptor.append(last, withPresentationTime: at) else {
      throw writer.error ?? Wrong.notWritten
    }
    count += 1
  }

  func finish() throws {
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(count), timescale: CMTimeScale(rate)))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { throw writer.error ?? Wrong.notWritten }
  }

  func cancel() {
    if writer.status == .writing { writer.cancelWriting() }
  }
}
