import Flutter
import UIKit

/// The same channel as `Recording.kt`. An iPhone goes on listening behind another app because of
/// `UIBackgroundModes` in Info.plist, and says so itself with its orange dot; only the battery is
/// asked here.
final class Recording {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/recording", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "on", "off":
        result(nil)
      case "battery":
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        result(level < 0 ? nil : Int((level * 100).rounded()))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
