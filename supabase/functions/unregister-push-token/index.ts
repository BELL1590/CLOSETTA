// =============================================================
// Edge Function: unregister-push-token（FCM Token 解除・PROD-4）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - 本人は Authorization ヘッダの JWT から特定（body の user_id は受けない）
//  - JWT 本人 + installation_id の組み合わせのみ無効化（他人の Token は不可）
//  - logout / 通知OFF / account deletion 前の端末側後始末に使う
//  - Token をレスポンス・ログへ出さない
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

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

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "認証が必要です" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const authClient = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    },
  );
  const { data: { user }, error: userError } = await authClient.auth.getUser();
  if (userError || !user) return json({ error: "認証が必要です" }, 401);

  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }
  const installationId = body.installation_id;
  if (typeof installationId !== "string" || !UUID_RE.test(installationId)) {
    return json({ error: "不正な installation_id です" }, 400);
  }

  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // JWT 本人の installation のみ無効化（他人の Token 解除は不可能）
  const { error } = await admin
    .from("device_push_tokens")
    .update({
      invalidated_at: new Date().toISOString(),
      updated_at: new Date().toISOString(),
    })
    .eq("user_id", user.id)
    .eq("installation_id", installationId);
  if (error) {
    console.error("[push-unregister]", JSON.stringify({
      requestId,
      outcome: "db_error",
    }));
    return json({ error: "解除に失敗しました" }, 500);
  }

  console.info("[push-unregister]", JSON.stringify({
    requestId,
    outcome: "ok",
  }));
  return json({ ok: true });
});
