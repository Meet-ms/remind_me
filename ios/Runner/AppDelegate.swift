import AVFoundation
import Flutter
import UIKit
import UserNotifications
import flutter_local_notifications
import native_geofence
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // These plugins run Dart in their own engine. They must be set up here
    // (not in didInitializeImplicitFlutterEngine) because a geofence event or
    // background refresh can launch the app without a UI scene.
    NativeGeofencePlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // iOS requires this before launch finishes.
    WorkmanagerPlugin.registerLaunchHandlers()

    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Lets the Settings page check a chosen notification sound.
    FlutterMethodChannel(
      name: "remind_me/sound",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "soundDuration" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any], let path = args["path"] as? String else {
        result(FlutterError(code: "bad_args", message: "path is required", details: nil))
        return
      }
      result(Self.soundDuration(atPath: path))
    }
  }

  /// Length in seconds, or nil if iOS can't play the file as a notification
  /// sound.
  private static func soundDuration(atPath path: String) -> Double? {
    guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)) else {
      return nil
    }
    let supported: [AudioFormatID] = [
      kAudioFormatLinearPCM, kAudioFormatAppleIMA4, kAudioFormatULaw, kAudioFormatALaw,
    ]
    guard supported.contains(file.fileFormat.streamDescription.pointee.mFormatID) else {
      return nil
    }
    return Double(file.length) / file.processingFormat.sampleRate
  }
}
