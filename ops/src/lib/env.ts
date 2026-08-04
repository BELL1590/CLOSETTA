/// Ops の環境変数。
///
/// **Vite は `VITE_` 接頭辞の変数だけをバンドルへ埋め込む。**
/// service_role key / AI キー / Webhook secret / FCM / APNs は
/// この接頭辞を付けず、ブラウザへ一切渡さない（ENVIRONMENTS.md）。

export type AppEnvName = 'local' | 'staging' | 'production' | 'unknown';

function readEnv(key: string): string {
  const value = import.meta.env[key];
  return typeof value === 'string' ? value.trim() : '';
}

function normalizeEnvName(raw: string): AppEnvName {
  if (raw === 'local' || raw === 'staging' || raw === 'production') return raw;
  return 'unknown';
}

export const opsEnv = {
  appEnv: normalizeEnvName(readEnv('VITE_APP_ENV')),
  supabaseUrl: readEnv('VITE_SUPABASE_URL'),
  supabaseAnonKey: readEnv('VITE_SUPABASE_ANON_KEY'),
  apiBaseUrl: readEnv('VITE_OPS_API_BASE_URL'),
  buildSha: readEnv('VITE_BUILD_SHA'),
} as const;

/// Supabase へ接続できる設定が揃っているか。
/// 値そのものは画面にもログにも出さない（有無だけを表示する）。
export function isSupabaseConfigured(): boolean {
  return opsEnv.supabaseUrl.length > 0 && opsEnv.supabaseAnonKey.length > 0;
}

export function appEnvLabel(env: AppEnvName = opsEnv.appEnv): string {
  switch (env) {
    case 'local':
      return 'ローカル';
    case 'staging':
      return 'ステージング';
    case 'production':
      return '本番';
    case 'unknown':
      return '未設定';
  }
}

/// Git commit SHA は先頭 7 文字だけ表示する（無い場合は unknown）。
export function shortBuildSha(sha: string = opsEnv.buildSha): string {
  const trimmed = sha.trim();
  if (trimmed.length === 0) return 'unknown';
  return trimmed.slice(0, 7);
}
