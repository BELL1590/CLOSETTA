/// Push 通知サービス抽象（Phase PROD-4 §7）。
///
/// - 実体は FCM（Android）/ FCM経由APNs（iOS）の [FcmPushService]
/// - mock / Firebase 未設定 / 未対応プラットフォームでは [NoopPushService]
///   に退避し、アプリをクラッシュさせない（通知なしで全機能が動く）
///
/// FCM Token・APNs Token・user_id をログへ出さないこと。
library;

/// OS 通知権限の状態。
enum PushPermissionStatus {
  /// 許可済み（provisional 含む）
  granted,

  /// 拒否（端末設定からのみ変更可能）
  denied,

  /// 未決定（権限ダイアログをまだ出していない）
  notDetermined,

  /// この環境では通知を利用できない（mock / Firebase 未設定）
  unavailable,
}

abstract class PushService {
  const PushService();

  /// この環境で Push を利用できるか（Firebase 構成済みか）。
  bool get isAvailable;

  /// Firebase 初期化・通知チャンネル作成・受信リスナー登録（1回だけ）。
  ///
  /// [onOpenRoute] は「通知タップで開くべき route（allowlist 検証済み）」を
  /// 受け取るコールバック。foreground 受信では自動遷移しない（§20）。
  Future<void> initialize({required void Function(String route) onOpenRoute});

  /// OS の通知権限を要求する（iOS: alert/badge/sound、Android 13+: 明示要求）。
  /// オンボーディング完了後や設定ONなど、文脈のあるタイミングでのみ呼ぶ（§6）。
  Future<PushPermissionStatus> requestPermission();

  /// 現在の通知権限状態（prompt は出さない）。
  Future<PushPermissionStatus> permissionStatus();

  /// FCM 登録 Token を取得する（未許可・未初期化・失敗時は null）。
  /// iOS では APNs Token 準備前は取得できないことがある（内部で待機）。
  Future<String?> getToken();

  /// Token 更新の通知（onTokenRefresh）。更新後の Token を流す。
  Stream<String> get onTokenRefresh;

  /// アプリが terminated 状態から通知タップで起動された場合の route
  /// （allowlist 検証済み）。ルーター準備後に1回だけ処理する（§20）。
  Future<String?> takeInitialRoute();

  /// logout / account switch 時の後始末（端末側 Token 破棄・保留 Deep Link 破棄）。
  Future<void> clearLocalState();
}

/// mock / Firebase 未設定環境用の安全な Noop 実装。
class NoopPushService extends PushService {
  const NoopPushService();

  @override
  bool get isAvailable => false;

  @override
  Future<void> initialize(
      {required void Function(String route) onOpenRoute}) async {}

  @override
  Future<PushPermissionStatus> requestPermission() async =>
      PushPermissionStatus.unavailable;

  @override
  Future<PushPermissionStatus> permissionStatus() async =>
      PushPermissionStatus.unavailable;

  @override
  Future<String?> getToken() async => null;

  @override
  Stream<String> get onTokenRefresh => const Stream.empty();

  @override
  Future<String?> takeInitialRoute() async => null;

  @override
  Future<void> clearLocalState() async {}
}
