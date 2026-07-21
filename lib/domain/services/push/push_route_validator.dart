import '../../../core/router/route_names.dart';

/// Push 通知 Deep Link の allowlist 検証（Phase PROD-4 §21）。
///
/// 通知 payload の `route` は信用せず、必ずここを通してから遷移する。
/// - 許可: Home / WearLog / Closet / Settings（実際の RouteNames を使用）
///   Closet・Settings は管理者テスト通知の遷移先プリセット用（一般の安全な画面）。
/// - 禁止: 任意URL・外部URL・WebView・管理者画面・Feature Flag OFF 画面
const Set<String> kPushRouteAllowlist = {
  RouteNames.home,
  RouteNames.wearLog,
  RouteNames.closet,
  RouteNames.settings,
};

/// 配信する通知種類。未知の type は表示・遷移とも無視する。
/// admin_test は管理者テスト通知（本番FCM経路の疎通確認）。
const Set<String> kPushTypeAllowlist = {
  'daily_outfit_reminder',
  'wear_log_reminder',
  'admin_test',
};

/// payload の route を検証し、許可 route のみ返す（それ以外は null）。
String? validatePushRoute(Object? route) {
  if (route is! String) return null;
  final r = route.trim();
  if (kPushRouteAllowlist.contains(r)) return r;
  return null;
}

/// payload の type を検証する。
bool isAllowedPushType(Object? type) =>
    type is String && kPushTypeAllowlist.contains(type);
