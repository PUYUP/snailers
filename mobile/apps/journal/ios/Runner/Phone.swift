import Flutter
import Network
import UIKit

/// What only the phone knows: in which time zone it is, whether its connection costs something;
/// and its own page about our notifications. The same channel as on Android.
final class Phone {
  private let channel: FlutterMethodChannel
  private let net = NWPathMonitor()

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "snailog/phone", binaryMessenger: messenger)
    net.start(queue: .global(qos: .utility))
    channel.setMethodCallHandler { [net] call, result in
      switch call.method {
      case "metered":
        result(net.currentPath.isExpensive || net.currentPath.isConstrained)
      case "zone":
        result(TimeZone.current.identifier)
      case "state":
        result(Phone.state)
      case "notifications":
        guard let page = URL(string: Phone.notifications) else { return result(nil) }
        UIApplication.shared.open(page) { _ in result(nil) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The same as on Android: `heat` from 0 to 6, and `free` in bytes.
  private static var state: [String: Any] {
    let device = UIDevice.current
    device.isBatteryMonitoringEnabled = true
    var state: [String: Any] = [
      "heat": [
        ProcessInfo.ThermalState.nominal: 0, .fair: 1, .serious: 3, .critical: 4,
      ][ProcessInfo.processInfo.thermalState] ?? 0,
      "charging": device.batteryState == .charging || device.batteryState == .full,
    ]
    if device.batteryLevel >= 0 { state["battery"] = Int((device.batteryLevel * 100).rounded()) }
    let home = URL(fileURLWithPath: NSHomeDirectory())
    if let room = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
      let free = room.volumeAvailableCapacityForImportantUsage
    {
      state["free"] = Int(free)
    }
    return state
  }

  private static var notifications: String {
    if #available(iOS 16.0, *) { return UIApplication.openNotificationSettingsURLString }
    return UIApplication.openSettingsURLString
  }
}
