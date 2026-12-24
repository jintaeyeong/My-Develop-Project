import Flutter
import UIKit
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // 알림 버튼을 앱 밖에서 눌렀을 때도 저장소를 쓸 수 있게 한다.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let privacy = FlutterMethodChannel(
      name: "meditory/privacy",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    privacy.setMethodCallHandler { call, result in
      switch call.method {
      case "uptime":
        // 폰을 켠 뒤 흐른 시간(잠든 시간 포함). 폰 시계를 바꿔도 달라지지 않는다.
        result(Int(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1_000_000))
      case "setPrivate":
        // 앱 잠금이 켜져 있으면 앱 전환 화면의 미리보기를 가린다(SceneDelegate).
        AppDelegate.hidesInSwitcher = call.arguments as? Bool ?? false
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  static var hidesInSwitcher = false
}
