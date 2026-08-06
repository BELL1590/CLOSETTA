import '../data/models/release_policy.dart';

/// ストアを開くための固定設定（Phase OPS-7 §13）。
///
/// **DB や公開 Snapshot から Store URL を受け取らない。**
/// サーバー側が汚染されても、アプリが任意の URL を開かないようにするため、
/// 遷移先はこのファイルの固定値だけに限定する。
///
/// - WebView は使わない（ストアアプリ / OS ブラウザで開く）
/// - 未設定・起動失敗のときは **強制ロックしない**。
///   FAQ・問い合わせ・法務・サービス状況への導線を残す
class StoreLinks {
  const StoreLinks._();

  /// Android の applicationId（`android/app/build.gradle.kts` と同じ値）。
  static const String androidApplicationId = 'jp.closetta.app';

  /// iOS の Bundle ID（`ios/Runner.xcodeproj` と同じ値）。
  static const String iosBundleId = 'jp.closetta.app';

  /// App Store の数値 ID。
  ///
  /// **App Store Connect で採番されるまでは空**にしておく。
  /// 空のときは iOS のストア遷移を出さず、FAQ・問い合わせを案内する。
  static const String appStoreId = '';

  /// Android: Play ストアアプリを直接開く（未インストールなら失敗する）。
  static const String _androidMarketUri =
      'market://details?id=$androidApplicationId';

  /// Android: OS ブラウザ用のフォールバック。
  static const String _androidWebUrl =
      'https://play.google.com/store/apps/details?id=$androidApplicationId';

  /// iOS: App Store アプリを直接開く。
  static String get _iosMarketUri =>
      appStoreId.isEmpty ? '' : 'itms-apps://apps.apple.com/app/id$appStoreId';

  /// iOS: OS ブラウザ用のフォールバック。
  static String get _iosWebUrl =>
      appStoreId.isEmpty ? '' : 'https://apps.apple.com/jp/app/id$appStoreId';

  /// ストアを開く候補（先頭から順に試す）。設定が無ければ空。
  static List<String> candidatesFor(AppPlatform? platform) {
    switch (platform) {
      case AppPlatform.android:
        return const [_androidMarketUri, _androidWebUrl];
      case AppPlatform.ios:
        if (appStoreId.isEmpty) return const [];
        return [_iosMarketUri, _iosWebUrl];
      case null:
        return const [];
    }
  }

  /// ストア導線を出せるか（出せないときは FAQ・問い合わせを案内する）。
  static bool isConfiguredFor(AppPlatform? platform) =>
      candidatesFor(platform).isNotEmpty;
}
