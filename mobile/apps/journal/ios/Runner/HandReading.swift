import CoreGraphics
import Flutter
import Vision

/// Reads what was written by hand, on the phone itself. The same channel as on Android; here the
/// system does it, so there's nothing to fetch. It looks at a picture of the ink.
final class HandReading {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/hand", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard let asked = call.arguments as? [String: Any], let tag = asked["tag"] as? String else {
        return result(FlutterMethodNotImplemented)
      }
      switch call.method {
      case "model":
        result(HandReading.language(of: tag) == nil ? "never" : "here")
      case "fetch":
        result(nil)
      case "read":
        guard
          let language = HandReading.language(of: tag),
          let high = asked["high"] as? Double,
          let wide = asked["wide"] as? Double,
          let strokes = asked["strokes"] as? [FlutterStandardTypedData]
        else { return result([String]()) }
        let lines = strokes.map { one in
          one.data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let answer: Any
          do {
            answer = try HandReading.read(lines, wide: wide, high: high, language: language)
          } catch {
            answer = FlutterError(code: "failed", message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { result(answer) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func request() -> VNRecognizeTextRequest {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    return request
  }

  /// What the system calls it, and whether it knows its words. Without them, the letters of those
  /// written like English are still read.
  private static func language(of tag: String) -> (name: String, known: Bool)? {
    let all = (try? request().supportedRecognitionLanguages()) ?? []
    let name = tag.hasPrefix("zh") ? "zh-Hant" : String(tag.prefix(2))
    if let found = all.first(where: { $0 == name || $0.hasPrefix(name + "-") }) {
      return (found, true)
    }
    return ["id", "ms", "pl"].contains(name) ? ("en-US", false) : nil
  }

  private static func read(
    _ strokes: [[Double]], wide: Double, high: Double, language: (name: String, known: Bool)
  ) throws -> [String] {
    guard let picture = picture(of: strokes, wide: wide, high: high) else { return [] }
    let request = request()
    request.recognitionLanguages = [language.name]
    request.usesLanguageCorrection = language.known
    try VNImageRequestHandler(cgImage: picture).perform([request])
    // From left to right: a wide gap makes two of one row.
    let parts = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
    let first = parts.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    guard !first.isEmpty else { return [] }
    let others = parts.count == 1 ? parts[0].topCandidates(5).dropFirst().map(\.string) : []
    return [first] + others
  }

  /// Black on white, with room around it.
  private static func picture(of strokes: [[Double]], wide: Double, high: Double) -> CGImage? {
    let dot = 12.0
    let edge = 3.0
    let size = CGSize(width: (wide + 2 * edge) * dot, height: (high + 2 * edge) * dot)
    guard
      let canvas = CGContext(
        data: nil, width: Int(size.width.rounded(.up)), height: Int(size.height.rounded(.up)),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    canvas.setFillColor(gray: 1, alpha: 1)
    canvas.fill(CGRect(origin: .zero, size: size))
    // Up is down there.
    canvas.translateBy(x: 0, y: size.height)
    canvas.scaleBy(x: dot, y: -dot)
    canvas.translateBy(x: edge, y: edge)
    canvas.setStrokeColor(gray: 0, alpha: 1)
    canvas.setLineWidth(0.45)
    canvas.setLineCap(.round)
    canvas.setLineJoin(.round)
    for one in strokes where one.count >= 2 {
      canvas.move(to: CGPoint(x: one[0], y: one[1]))
      for i in stride(from: 2, to: one.count - 1, by: 2) {
        canvas.addLine(to: CGPoint(x: one[i], y: one[i + 1]))
      }
      // A dot has one point only.
      if one.count < 4 { canvas.addLine(to: CGPoint(x: one[0] + 0.01, y: one[1])) }
      canvas.strokePath()
    }
    return canvas.makeImage()
  }
}
