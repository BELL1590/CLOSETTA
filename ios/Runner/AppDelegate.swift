import Flutter
import UIKit
import FirebaseMessaging

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // APNs 登録成功：APNs Token を FCM へ明示的に関連付ける（PROD-4）。
  // FirebaseAppDelegateProxyEnabled（swizzling）は維持したまま、明示設定を
  // フォールバックとして追加する。TestFlight/Release で通知が届かない原因の
  // 「APNs 環境（sandbox/prod）取り違え」を防ぐため、ビルド構成で type を固定する。
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    #if DEBUG
    let tokenType: MessagingAPNSTokenType = .sandbox
    let environment = "sandbox"
    #else
    // Release / Profile / TestFlight は本番 APNs。
    let tokenType: MessagingAPNSTokenType = .prod
    let environment = "production"
    #endif
    // APNs Token を FCM に明示的に渡す（設定後に FCM Token が再発行される）。
    Messaging.messaging().setAPNSToken(deviceToken, type: tokenType)
    // 安全な診断ログのみ（Token 本体・JWT・メール・user_id は出さない）。
    print("[push][apns] apns_registration_success=true "
      + "apns_token_present=true build_environment=\(environment)")
    // FlutterAppDelegate / Firebase swizzling の既定処理も必ず呼ぶ。
    super.application(
      application,
      didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // APNs 登録失敗：エラー種別のみログ（Token・個人情報は出さない）。
  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    #if DEBUG
    let environment = "sandbox"
    #else
    let environment = "production"
    #endif
    let ns = error as NSError
    print("[push][apns] apns_registration_success=false "
      + "apns_token_present=false build_environment=\(environment) "
      + "error=\(ns.domain)#\(ns.code)")
    super.application(
      application,
      didFailToRegisterForRemoteNotificationsWithError: error)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
