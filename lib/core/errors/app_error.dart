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
  const InsufficientCreditError([super.message = 'AIクレジットが不足しています'])
      : super(code: 'INSUFFICIENT_CREDIT');
}

/// 認証が必要なことを表すエラー
class AuthRequiredError extends AppError {
  const AuthRequiredError([super.message = '認証が必要です'])
      : super(code: 'AUTH_REQUIRED');
}

/// AIコーデ生成に必要な登録アイテムが不足（Phase 5.31）。
/// クレジットは消費されていない（AI 呼び出し前に弾かれる）。
class NotEnoughItemsError extends AppError {
  final int required;
  const NotEnoughItemsError(
      [super.message = 'AIコーデを作るには、もう少しアイテム登録が必要です', this.required = 3])
      : super(code: 'ITEM_NOT_ENOUGH');
}

/// AI 応答が不正で有効なコーデを作れなかった（Phase 5.31）。
/// サーバー側でクレジットは返却済み。
class AiInvalidResponseError extends AppError {
  const AiInvalidResponseError([super.message = 'AIコーデの作成に失敗しました'])
      : super(code: 'AI_INVALID_RESPONSE');
}

/// 画像タグ付け補助の利用上限（Phase 5.32 / Hotfix・クレジットとは別枠）。
/// 判定は「現在の登録アイテム数」（Free 30 / Premium 1000）。
/// アイテムを削除して登録枠が空けば再度使える。編集（本人所有）は上限をスキップ。
class ImageTaggingLimitReachedError extends LimitReachedError {
  const ImageTaggingLimitReachedError(
      [super.message = '登録できるアイテム数の上限に達しています。不要なアイテムを削除すると再度使えます。'])
      : super(code: 'IMAGE_TAGGING_ITEM_LIMIT_REACHED');
}

/// 編集対象アイテムを本人が所有していない（他人/未存在/アーカイブ済み）。
/// Edge Function の 403 IMAGE_TAGGING_ITEM_NOT_OWNED に対応（Hotfix）。
class ImageTaggingItemNotOwnedError extends AppError {
  const ImageTaggingItemNotOwnedError([super.message = 'このアイテムを編集できません。'])
      : super(code: 'IMAGE_TAGGING_ITEM_NOT_OWNED');
}

/// 画像が大きすぎる（Phase 5.32・decode後1MB超）。
class ImageTooLargeError extends AppError {
  const ImageTooLargeError([super.message = '画像が大きすぎます（1MB以下にしてください）'])
      : super(code: 'IMAGE_TOO_LARGE');
}

/// 対応していない画像形式（Phase 5.32・jpeg/png/webp のみ）。
class UnsupportedImageTypeError extends AppError {
  const UnsupportedImageTypeError(
      [super.message = '対応していない画像形式です（jpeg/png/webp）'])
      : super(code: 'UNSUPPORTED_IMAGE_TYPE');
}

/// AI 機能の固定文言（Phase OPS-6 §15）。
///
/// Provider 名・Model 名・HTTP ステータス・内部エラーコードは
/// **絶対にユーザーへ表示しない**。ここに定義した文言だけを使う。
class AiUserMessages {
  const AiUserMessages._();

  /// Kill Switch / Runtime Config 取得失敗（AI_TEMPORARILY_UNAVAILABLE）。
  /// クレジットは消費していない。**Paywall へ誘導しない。**
  static const temporarilyUnavailable = 'AI機能を一時的に利用できません。しばらくしてからもう一度お試しください。';

  /// Provider 障害（AI_PROVIDER_ERROR）。
  static const providerError = 'AI処理を完了できませんでした。時間をおいて再度お試しください。';

  /// タイムアウト（AI_TIMEOUT）。
  static const timeout = 'AI処理に時間がかかっています。もう一度お試しください。';
}

/// AI 機能が一時停止中（Phase OPS-6）。
///
/// Kill Switch（mode = disabled）または Runtime Config 取得失敗。
/// **クレジットは消費していない。**
/// `LimitReachedError` を継承しないので Paywall へ誘導されない。
class AiTemporarilyUnavailableError extends AppError {
  const AiTemporarilyUnavailableError(
      [super.message = AiUserMessages.temporarilyUnavailable])
      : super(code: 'AI_TEMPORARILY_UNAVAILABLE');
}

/// AI 処理のタイムアウト（Phase OPS-6）。サーバー側でクレジットは返却済み。
class AiTimeoutError extends AppError {
  const AiTimeoutError([super.message = AiUserMessages.timeout])
      : super(code: 'AI_TIMEOUT');
}

/// AIプロバイダー（Gemini API 等）への接続失敗（Phase 5.31.3）。
/// サーバー側でクレジットは返却済み。
///
/// Phase OPS-6: `reason` は **ログ専用**。Provider / Model / HTTP ステータスを
/// 含みうるため、UI へは絶対に表示しない（表示は message だけ）。
class AiProviderError extends AppError {
  /// 内部診断用の理由コード（例: provider_429）。**UI へ出さない。**
  final String? reason;
  const AiProviderError(
      [super.message = AiUserMessages.providerError, this.reason])
      : super(code: 'AI_PROVIDER_ERROR');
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
