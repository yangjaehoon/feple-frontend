import UIKit
import Flutter
import GoogleMaps
import firebase_messaging

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let apiKey = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String, !apiKey.isEmpty {
      GMSServices.provideAPIKey(apiKey)
    }
    // 플러그인은 이 메서드가 끝난 뒤에 등록된다. 알림 수신 객체는 그 전에 정해져 있어야, 꺼진 앱을
    // 푸시를 눌러 열 때 그 알림이 전달된다.
    FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // UIScene 방식에서는 didFinishLaunching 시점에 화면(window)과 Flutter 엔진이 아직 없다.
  // 엔진이 필요한 등록은 모두 여기서 한다.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    setUpBadgeChannel(messenger: engineBridge.applicationRegistrar.messenger())
  }

  // 앱 아이콘 배지 카운트 설정. flutter_local_notifications는 화면에 알림을
  // 띄우지 않고 배지 숫자만 조용히 갱신하는 API가 없어(호출하면 알림이 실제로
  // 전달됨) UIApplication API를 직접 호출하는 네이티브 채널을 둔다.
  private func setUpBadgeChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.dobino.feple/badge",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "setBadgeCount",
            let args = call.arguments as? [String: Any],
            let count = args["count"] as? Int
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.applicationIconBadgeNumber = count
      result(nil)
    }
  }
}

/// 앱이 꺼진 상태에서 홈 화면 바로가기로 열렸을 때, 선택한 바로가기를 한 번 더 전달한다.
///
/// firebase_messaging 16.x는 장면 연결 이벤트를 처리했는지 알려주는 반환값이 빠져 있어, Flutter가
/// "이미 처리됨"으로 보고 바로가기를 quick_actions에 넘기지 않을 수 있다. 정상 전달돼 두 번 가도
/// 같은 탭으로 이동할 뿐이다. firebase_messaging 17 이상(수정됨)으로 올리면 이 클래스를 지우고
/// Info.plist의 UISceneDelegateClassName을 FlutterSceneDelegate로 되돌린다.
@objc(SceneDelegate)
class SceneDelegate: FlutterSceneDelegate {
  private var launchShortcut: UIApplicationShortcutItem?

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    launchShortcut = connectionOptions.shortcutItem
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    guard let shortcut = launchShortcut, let windowScene = scene as? UIWindowScene else { return }
    launchShortcut = nil
    super.windowScene(windowScene, performActionFor: shortcut, completionHandler: { _ in })
  }
}
