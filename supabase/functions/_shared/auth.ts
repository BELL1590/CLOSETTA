// 認証ヘルパー：Authorization ヘッダの JWT から認証ユーザーを取得
import { userClient } from "./supabaseAdmin.ts";

export interface AuthUser {
  id: string;
  email: string | null;
}

/** 認証ユーザーを取得。未認証なら null。 */
export async function getAuthUser(req: Request): Promise<AuthUser | null> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return null;
  const supabase = userClient(req);
  const { data: { user }, error } = await supabase.auth.getUser();
  if (error || !user) return null;
  return { id: user.id, email: user.email ?? null };
}
