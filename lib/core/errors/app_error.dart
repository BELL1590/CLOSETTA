/// アプリ共通のエラー型
class AppError implements Exception {
  final String message;
  final String? code;

  const AppError(this.message, {this.code});

  @override
  String toString() => 'AppError($code): $message';
}

/// Free/Premium 利用上限に達したことを表すエラー（UIで Paywall を表示）
class LimitReachedError extends AppError {
  final bool isPremium;

  const LimitReachedError(super.message, {this.isPremium = false, String? code})
      : super(code: code ?? 'LIMIT_REACHED');
}

/// AIクレジット残高不足（Phase 5.30）。LimitReachedError を継承するので
/// 既存の「上限到達 → Paywall 誘導」ハンドリングにそのまま乗る。
/// code は 'INSUFFICIENT_CREDIT' で区別する。
class InsufficientCreditError extends LimitReachedError {
  const InsufficientCreditError(
      [super.message = 'AIクレジットが不足しています'])
      : super(code: 'INSUFFICIENT_CREDIT');
}

/// 認証が必要なことを表すエラー
class AuthRequiredError extends AppError {
  const AuthRequiredError([super.message = '認証が必要です'])
      : super(code: 'AUTH_REQUIRED');
}

/// 人間向けにエラーメッセージを整える
String humanizeError(Object e) {
  if (e is AppError) return e.message;
  final msg = e.toString();
  if (msg.contains('Invalid login')) return 'メールアドレスかパスワードが違います';
  if (msg.contains('already registered')) return 'このメールアドレスは登録済みです';
  if (msg.contains('SocketException') || msg.contains('Failed host')) {
    return 'ネットワークに接続できませんでした';
  }
  return '処理に失敗しました。時間をおいて再度お試しください';
}
