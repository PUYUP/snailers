import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var thingsInPhoto: ThingsInPhoto?
  private var film: Film?
  private var footage: Footage?
  private var phone: Phone?
  private var recording: Recording?
  private var handReading: HandReading?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // The bells of the planner, also while the app is open.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    thingsInPhoto = ThingsInPhoto(messenger: engineBridge.applicationRegistrar.messenger())
    film = Film(messenger: engineBridge.applicationRegistrar.messenger())
    footage = Footage(messenger: engineBridge.applicationRegistrar.messenger())
    phone = Phone(messenger: engineBridge.applicationRegistrar.messenger())
    recording = Recording(messenger: engineBridge.applicationRegistrar.messenger())
    handReading = HandReading(messenger: engineBridge.applicationRegistrar.messenger())
  }
}
