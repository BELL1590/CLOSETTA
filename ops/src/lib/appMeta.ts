/// リポジトリ側の事実をまとめた定数。
///
/// Dashboard / System 画面に「モックの数字」を出さないための単一ソース。
/// 値がリポジトリの実態とずれていないことは `tests/appMeta.test.ts` が
/// `pubspec.yaml` と `supabase/migrations/` を直接読んで検証する。

/// Flutter アプリの最新バージョン（`pubspec.yaml` の version の左辺）。
export const FLUTTER_APP_VERSION = '1.0.0';

/// 適用済み migration の最新番号（`supabase/migrations/` の最大連番）。
export const LATEST_MIGRATION_NUMBER = '0039';

/// 最新 migration のファイル名。
export const LATEST_MIGRATION_FILE =
  '0039_harden_public_table_privileges.sql';

/// Ops のビルドバージョン（package.json と揃える）。
export const OPS_VERSION = '0.1.0';

/// 後続 Phase の実装状態。System 画面で「未実装」を明示するために使う。
export type FeatureStatus = 'available' | 'not_implemented';

export type OpsFeature = {
  key: string;
  label: string;
  status: FeatureStatus;
  phase: string;
};

export const OPS_FEATURES: readonly OpsFeature[] = [
  { key: 'dashboard', label: 'ダッシュボード', status: 'available', phase: 'OPS-1' },
  { key: 'audit', label: '監査ログ', status: 'available', phase: 'OPS-1' },
  { key: 'system', label: 'システム状態', status: 'available', phase: 'OPS-1' },
  { key: 'faq', label: 'FAQ管理', status: 'available', phase: 'OPS-2' },
  { key: 'tickets', label: '問い合わせ管理', status: 'available', phase: 'OPS-3' },
  {
    key: 'notifications',
    label: '通知センター',
    status: 'available',
    phase: 'OPS-NOTIFY',
  },
  { key: 'incidents', label: '障害・メンテナンス', status: 'available', phase: 'OPS-4' },
  { key: 'billing', label: '課金・返金', status: 'available', phase: 'OPS-5' },
  { key: 'ai', label: 'AI Gateway', status: 'available', phase: 'OPS-6' },
  { key: 'releases', label: 'リリース管理', status: 'available', phase: 'OPS-7' },
  { key: 'settings', label: '管理者設定', status: 'available', phase: 'OPS-8' },
] as const;

/// 外部コンソール作業のため、コードでは完了扱いにできない項目。
/// Dashboard に常時表示して「未確認のまま忘れる」ことを防ぐ。
export const EXTERNAL_SETUP_ITEMS: readonly string[] = [
  'Cloudflare Access（Ops ドメインの保護）',
  'Ops のホスティング先と CSP / セキュリティヘッダ',
  '本番 Supabase への migration 0028〜0038 適用',
  '管理者アカウントへの TOTP 登録',
  'admin_users への本番管理者行の投入と Role 割当',
  'Break-glass アカウントの運用開始',
  'Edge Function の本番デプロイ（通知系3 + 管理API2 + FAQ系3 + 問い合わせ系8 + '
    + '障害系2 + 課金系1 + AI系5 + リリース系1 + 管理者系7関数）',
  'FCM / APNs 本番設定と Cron（send-notification-jobs / publish-scheduled-faq / '
    + 'process-support-ticket-notifications）の稼働',
  'SUPPORT_NOTIFICATION_CRON_TOKEN の設定',
  'INCIDENT_CRON_TOKEN の設定と予定メンテナンス Cron の稼働',
  '実端末でのサービス状況（Remote Status）取得確認',
  'RevenueCat Dashboard の Webhook / Entitlement 設定',
  'Sandbox 購入・復元の実機確認',
  'ストア返金手続きの運用開始（自動返金は未実装）',
  '実端末での Push 受信確認（support_reply を含む）',
  'Guest 問い合わせへのメール通知（未実装・後続 Phase）',
  'AI_OPS_CRON_TOKEN の設定と maintain-ai-ops-data の Cron 稼働',
  'AI Model の Health 実行と稼働可への昇格（未検証のままでは切り替えられない）',
  'AI Model の単価登録（未登録の間は推定コストを計算できない）',
  '実 AI ルーティング切り替えの動作確認（Gemini 実 API 未実施）',
  'App Store Connect の App 登録と App Store ID の採番（未採番のため iOS の'
    + 'ストア導線は非表示）',
  'Google Play Console の内部テスト／製品版トラックの設定',
  'ストアへの実提出・審査・段階配信（Ops からは行わない）',
  '実端末での必須更新・任意更新の表示確認',
  'Supabase Auth の SMTP 設定（招待メールの実送信は未確認）',
  '管理者招待メールの実送信と受諾フローの確認（本番未実施）',
  'Auth Ban（ban_duration）による実ログイン禁止の動作確認（本番未実施）',
  'MFA Factor 削除による実 MFA 復旧の動作確認（本番未実施）',
  '初回オーナー 2 人目の投入（Bootstrap Owner Runbook・Ops からは行わない）',
  '四半期アクセスレビューの運用開始',
] as const;
