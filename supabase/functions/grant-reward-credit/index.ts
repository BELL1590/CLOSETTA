// =============================================================
// Edge Function: grant-reward-credit（リワード広告のクレジット付与）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//
// 方針（Phase 5.28）:
//  - Platform 側で Verify JWT を ON にする
//  - 対象ユーザーは JWT（Authorization ヘッダ）から特定する。
//    body の user_id は受け取らない（他人への付与・自己申告を禁止）
//  - 付与量はサーバー固定（+1・24時間期限・1日3回まで）
//  - 実処理は RPC public.grant_reward_credit（service_role のみ実行可）で
//    atomic に行い、idempotency_key で二重付与を防ぐ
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

  // 2) 入力（idempotency_key のみ。amount 等は受け取らない）
  let body: { idempotency_key?: string; source?: string } = {};
  try {
    body = await req.json();
  } catch (_) {
    // body なしは下の検証で 400
  }
  const idempotencyKey = (body.idempotency_key ?? "").trim();
  if (!idempotencyKey || idempotencyKey.length > 128) {
    return json({ error: "idempotency_key が必要です", code: "VALIDATION_ERROR" }, 400);
  }
  // source はホワイトリスト（現状 reward_ad のみ）
  const source = body.source === "reward_ad" ? "reward_ad" : "reward_ad";

  // 3) service_role で RPC（atomic・冪等・1日3回）
  const service = createClient(supabaseUrl, serviceKey);
  const { data, error } = await service.rpc("grant_reward_credit", {
    p_user_id: userId,
    p_idempotency_key: idempotencyKey,
    p_source: source,
  });

  if (error) {
    const message = error.message ?? "";
    if (message.includes("REWARD_DAILY_LIMIT")) {
      return json(
        {
          error: "本日のリワード上限（3回）に達しました",
          code: "LIMIT_REACHED",
          limit_reached: true,
        },
        402,
      );
    }
    console.error("grant_reward_credit failed:", message);
    return json({ error: "付与に失敗しました" }, 500);
  }

  return json({ success: true, ...((data as Record<string, unknown>) ?? {}) });
});
