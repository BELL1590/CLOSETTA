import { createClient, type SupabaseClient } from '@supabase/supabase-js';

import { isSupabaseConfigured, opsEnv } from './env';

/// Ops が使う Supabase クライアント。
///
/// **anon key しか使わない。** service_role key はブラウザへ置かない
/// （ADR-003 / THREAT_MODEL R9）。権限は RLS と security definer RPC が決める。
///
/// 設定が無い場合でも throw せず null を返す。System 画面で
/// `configured / unknown` を安全に表示するため。
let client: SupabaseClient | null = null;

export function getSupabase(): SupabaseClient | null {
  if (!isSupabaseConfigured()) return null;
  if (client === null) {
    client = createClient(opsEnv.supabaseUrl, opsEnv.supabaseAnonKey, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        // 管理画面は URL からのセッション復元を使わない。
        detectSessionInUrl: false,
        storageKey: 'closetta-ops-auth',
      },
    });
  }
  return client;
}

/// テストから差し替えるためのリセット（本番コードからは呼ばない）。
export function resetSupabaseForTest(): void {
  client = null;
}
