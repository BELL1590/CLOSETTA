/// Ops のエラー表示。
///
/// 画面には **固定文言 + 短いコード**だけを出す。
/// SQL 文・スタックトレース・PostgREST の details / hint・JWT・メールを
/// 画面にもコンソールにも出さない（THREAT_MODEL R11）。

export type OpsErrorCode =
  | 'OPS_AUTH_FAILED'
  | 'OPS_FORBIDDEN'
  | 'OPS_MFA_REQUIRED'
  | 'OPS_NOT_CONFIGURED'
  | 'OPS_NETWORK'
  | 'OPS_UNEXPECTED';

const MESSAGES: Record<OpsErrorCode, string> = {
  OPS_AUTH_FAILED: 'ログインできませんでした。入力内容を確認してください。',
  OPS_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_MFA_REQUIRED: '二要素認証が必要です。',
  OPS_NOT_CONFIGURED: '接続設定が未完了です。管理者に連絡してください。',
  OPS_NETWORK: '通信に失敗しました。時間をおいて再度お試しください。',
  OPS_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export function opsErrorMessage(code: OpsErrorCode): string {
  return MESSAGES[code];
}

/// PostgREST / Supabase の例外を、外へ出してよいコードへ落とす。
/// 例外オブジェクトの本文は返さない。
export function toOpsErrorCode(error: unknown): OpsErrorCode {
  if (error === null || typeof error !== 'object') return 'OPS_UNEXPECTED';
  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;

  // insufficient_privilege（security definer が raise する 42501）
  if (code === '42501' || status === 401 || status === 403) return 'OPS_FORBIDDEN';
  if (code === 'PGRST301') return 'OPS_AUTH_FAILED';
  if (code === 'ECONNREFUSED' || code === 'ETIMEDOUT') return 'OPS_NETWORK';
  if (
    'message' in error &&
    typeof (error as { message?: unknown }).message === 'string' &&
    /failed to fetch|networkerror/i.test((error as { message: string }).message)
  ) {
    return 'OPS_NETWORK';
  }
  return 'OPS_UNEXPECTED';
}
