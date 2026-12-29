import Flutter
import UIKit

/// What only the phone knows: in which time zone it is; and its own page about our notifications.
/// The same channel as on Android.
final class Phone {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/phone", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "zone":
        result(TimeZone.current.identifier)
      case "notifications":
        guard let page = URL(string: Phone.notifications) else { return result(nil) }
        UIApplication.shared.open(page) { _ in result(nil) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static var notifications: String {
    if #available(iOS 16.0, *) { return UIApplication.openNotificationSettingsURLString }
    return UIApplication.openSettingsURLString
  }
}
