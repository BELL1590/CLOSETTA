import '../../../core/router/route_names.dart';

/// Push 通知 Deep Link の allowlist 検証（Phase PROD-4 §21）。
///
/// 通知 payload の `route` は信用せず、必ずここを通してから遷移する。
/// - 許可: Home / WearLog / Closet / Settings（実際の RouteNames を使用）
///   Closet・Settings は管理者テスト通知の遷移先プリセット用（一般の安全な画面）。
/// - 許可: 問い合わせ履歴（Phase OPS-3.1）。**固定 Route のみ**で、
///   Ticket ID 付きの Deep Link は作らない（受付番号を Push へ載せない）。
/// - 禁止: 任意URL・外部URL・WebView・管理者画面・Feature Flag OFF 画面
const Set<String> kPushRouteAllowlist = {
  RouteNames.home,
  RouteNames.wearLog,
  RouteNames.closet,
  RouteNames.settings,
  RouteNames.supportTickets,
};

/// 配信する通知種類。未知の type は表示・遷移とも無視する。
///
/// - `admin_test` は CLOSETTA Ops のテスト送信（本番FCM経路の疎通確認）。
/// - `admin_broadcast` は CLOSETTA Ops からの運営お知らせ一斉配信
///   （Phase OPS-MIGRATE-ADMIN で追加）。これが無いと Foreground 受信と
///   cold start のタップで一斉配信が無視されていた。
/// - `support_reply` は問い合わせへの運営返信（Phase OPS-3.1）。
///   payload に受付番号・件名・返信本文を含めない。
///
/// **type を増やしても遷移先は広がらない。** route は必ず
/// [kPushRouteAllowlist] で別途検証する。
const Set<String> kPushTypeAllowlist = {
  'daily_outfit_reminder',
  'wear_log_reminder',
  'admin_test',
  'admin_broadcast',
  'support_reply',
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
