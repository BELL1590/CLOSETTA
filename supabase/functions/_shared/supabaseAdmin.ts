// Supabase クライアント生成（user / service role）
import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

/**
 * リクエストの Authorization を引き継いだクライアント。
 * RLS が呼び出しユーザーのコンテキストで効く。
 */
export function userClient(req: Request): SupabaseClient {
  const authHeader = req.headers.get("Authorization") ?? "";
  return createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
}

/**
 * service_role クライアント（RLS をバイパス）。ログ保存・天気保存などに使う。
 * 外部入力を信用せず、user_id を明示指定して書き込むこと。
 * SERVICE_ROLE_KEY 未設定時はエラー。
 */
export function adminClient(): SupabaseClient {
  if (!SERVICE_ROLE_KEY) {
    throw new Error("SUPABASE_SERVICE_ROLE_KEY が未設定です");
  }
  return createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
    auth: { persistSession: false },
  });
}
