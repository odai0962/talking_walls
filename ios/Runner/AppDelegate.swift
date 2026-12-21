import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // كود الـ AR وتحويل النص لصوت تبع التطبيق نفسه
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "WallsNativePlugin") {
      WallsNativePlugin.register(with: registrar)
    }
  }
}
