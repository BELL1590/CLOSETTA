// =============================================================
// Edge Function: delete-account（退会・アカウント削除）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//
// 方針（Phase 5.28）:
//  - Platform 側で Verify JWT を ON にする
//  - 削除対象は JWT（Authorization ヘッダ）の本人のみ。
//    body の user_id は受け取らない
//  - 順序: Storage 画像 → public テーブル → auth user（最後）
//  - Storage 削除失敗は続行（ログのみ・DB/auth 削除を優先）
// =============================================================
import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

/** bucket 内の prefix 以下を再帰的に削除する（{uid}/{itemId}/file.jpg 構造）。 */
async function deleteStoragePrefix(
  service: SupabaseClient,
  bucket: string,
  prefix: string,
): Promise<void> {
  const storage = service.storage.from(bucket);
  const { data: entries, error } = await storage.list(prefix, { limit: 1000 });
  if (error || !entries) return;

  const files: string[] = [];
  for (const entry of entries) {
    const path = `${prefix}/${entry.name}`;
    // id が無いものはフォルダ → 1階層潜ってファイルを収集
    if (entry.id === null) {
      const { data: children } = await storage.list(path, { limit: 1000 });
      for (const child of children ?? []) {
        if (child.id !== null) files.push(`${path}/${child.name}`);
      }
    } else {
      files.push(path);
    }
  }
  for (let i = 0; i < files.length; i += 100) {
    await storage.remove(files.slice(i, i + 100));
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return json({ error: "POSTのみ対応しています" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // 1) JWT から本人を特定（body の user_id は使わない）
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です" }, 401);

  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } =
    await authClient.auth.getUser(jwt);
  const userId = userData?.user?.id;
  if (userError || !userId) return json({ error: "認証が必要です" }, 401);

  const service = createClient(supabaseUrl, serviceKey);

  // 2) Storage 画像を削除（失敗しても続行）
  for (const bucket of ["wardrobe-images", "purchase-memo-images"]) {
    try {
      await deleteStoragePrefix(service, bucket, userId);
    } catch (e) {
      console.error(`storage cleanup failed (${bucket}):`, e);
    }
  }

  // 3) public テーブルを削除。
  //    大半は users への FK on delete cascade で消えるが、
  //    cascade でないテーブル（analytics 系）を先に明示削除する。
  try {
    for (const table of ["analytics_events", "ad_events", "weather_cache"]) {
      try {
        await service.from(table).delete().eq("user_id", userId);
      } catch (_) {
        // テーブルが無い環境でも続行
      }
    }
    const { error: usersError } = await service
      .from("users")
      .delete()
      .eq("id", userId);
    if (usersError) throw usersError;
  } catch (e) {
    console.error("db cleanup failed:", e);
    return json({ error: "アカウント削除に失敗しました" }, 500);
  }

  // 4) auth user を最後に削除
  const { error: deleteError } = await service.auth.admin.deleteUser(userId);
  if (deleteError) {
    console.error("auth user delete failed:", deleteError.message);
    return json({ error: "アカウント削除に失敗しました" }, 500);
  }

  return json({ success: true });
});
