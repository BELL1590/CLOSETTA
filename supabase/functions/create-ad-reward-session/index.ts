// =============================================================
// Edge Function: create-ad-reward-session（リワードSSVセッション発行・PROD-3）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - 本人は Authorization ヘッダの JWT から特定（body の user_id は受けない）
//  - reward_type は allowlist（'ai_credit' のみ）。Reward 量はサーバー決定（+1）
//  - セッションは短時間有効（10分）・1回限り・opaque UUID
//  - custom_data には session ID のみ（user_id・メールは載せない）
//  - 発行の乱発を防ぐ簡易 rate limit（1日20セッションまで）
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

const REWARD_TYPE_ALLOWLIST = new Set(["ai_credit"]);
const SESSION_TTL_MS = 10 * 60 * 1000; // 10分
const DAILY_SESSION_CAP = 20;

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
  const rewardType = String(body.reward_type ?? "ai_credit");
  if (!REWARD_TYPE_ALLOWLIST.has(rewardType)) {
    return json({ error: "不正な reward type です" }, 400);
  }

  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // 簡易 rate limit（サーバー時刻基準・端末時刻を信用しない）
  const since = new Date();
  since.setUTCHours(0, 0, 0, 0);
  const { count } = await admin
    .from("ad_reward_sessions")
    .select("id", { count: "exact", head: true })
    .eq("user_id", user.id)
    .gte("created_at", since.toISOString());
  if ((count ?? 0) >= DAILY_SESSION_CAP) {
    console.warn("[ad-session]", JSON.stringify({
      requestId,
      outcome: "rate_limited",
    }));
    return json({ error: "本日の上限に達しました" }, 429);
  }

  const expiresAt = new Date(Date.now() + SESSION_TTL_MS).toISOString();
  const { data, error } = await admin
    .from("ad_reward_sessions")
    .insert({
      user_id: user.id,
      reward_type: rewardType,
      reward_amount: 1, // サーバー決定（クライアント指定不可）
      expires_at: expiresAt,
    })
    .select("id")
    .single();
  if (error || !data) {
    console.error("[ad-session]", JSON.stringify({
      requestId,
      outcome: "db_error",
    }));
    return json({ error: "セッションを作成できませんでした" }, 500);
  }

  console.info("[ad-session]", JSON.stringify({
    requestId,
    outcome: "ok",
  }));
  return json({ session_id: data.id, expires_at: expiresAt });
});
