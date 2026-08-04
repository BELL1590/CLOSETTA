// =============================================================
// Edge Function: submit-faq-feedback（FAQ 評価の送信・Phase OPS-2）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF でよい。
//    未認証でも FAQ の評価を送れるようにするため。
//
// 方針:
//  - クライアントから user_id を受け取らない。認証済みなら JWT から取り出す
//  - 未認証は installation_id で重複防止・Rate Limit
//  - reason_code は allowlist のみ。自由記述は受け取らない・保存しない
//  - 公開中の記事だけ評価できる（RPC 側で検証）
//  - 同一 installation × 同一 article × 同一 UTC 日は 1 件（DB の unique index）
//  - メール・Token・本文はログにもレスポンスにも出さない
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

const REASON_CODES = new Set([
  "not_solved",
  "outdated",
  "unclear",
  "wrong_platform",
  "other",
]);
const PLATFORMS = new Set(["android", "ios"]);
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const APP_VERSION_RE = /^[0-9A-Za-z._+-]{1,20}$/;

// 簡易 Rate Limit（インスタンス内メモリ・1分に 10 回）。
const RATE_WINDOW_MS = 60_000;
const RATE_LIMIT = 10;
const rateBuckets = new Map<string, number[]>();

function rateLimited(key: string): boolean {
  const now = Date.now();
  const hits = (rateBuckets.get(key) ?? []).filter(
    (t) => now - t < RATE_WINDOW_MS,
  );
  hits.push(now);
  rateBuckets.set(key, hits);
  if (rateBuckets.size > 5000) rateBuckets.clear();
  return hits.length > RATE_LIMIT;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }

  const articleId = String(payload.articleId ?? "");
  const installationId = String(payload.installationId ?? "");
  if (!UUID_RE.test(articleId) || !UUID_RE.test(installationId)) {
    return json({ error: "invalid request", code: "FAQ_BAD_REQUEST" }, 400);
  }
  if (typeof payload.helpful !== "boolean") {
    return json({ error: "invalid request", code: "FAQ_BAD_REQUEST" }, 400);
  }
  const helpful = payload.helpful;

  // 「解決しなかった」のときだけ理由を受け取る。allowlist 外は 400。
  let reasonCode: string | null = null;
  if (!helpful && payload.reasonCode !== null &&
      payload.reasonCode !== undefined && payload.reasonCode !== "") {
    const raw = String(payload.reasonCode);
    if (!REASON_CODES.has(raw)) {
      return json({ error: "invalid reason", code: "FAQ_BAD_REQUEST" }, 400);
    }
    reasonCode = raw;
  }

  let platform: string | null = null;
  if (payload.platform !== null && payload.platform !== undefined) {
    const raw = String(payload.platform);
    if (raw !== "" && !PLATFORMS.has(raw)) {
      return json({ error: "invalid platform", code: "FAQ_BAD_REQUEST" }, 400);
    }
    platform = raw === "" ? null : raw;
  }

  let appVersion: string | null = null;
  if (payload.appVersion !== null && payload.appVersion !== undefined) {
    const raw = String(payload.appVersion);
    if (raw !== "" && !APP_VERSION_RE.test(raw)) {
      return json({ error: "invalid version", code: "FAQ_BAD_REQUEST" }, 400);
    }
    appVersion = raw === "" ? null : raw;
  }

  let snapshotVersion: number | null = null;
  if (typeof payload.snapshotVersion === "number" &&
      Number.isFinite(payload.snapshotVersion)) {
    snapshotVersion = Math.trunc(payload.snapshotVersion);
  }

  if (rateLimited(installationId)) {
    return json({ error: "too many requests", code: "FAQ_RATE_LIMITED" }, 429);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";

  // 認証済みなら JWT から user_id を取る（クライアント指定は受け付けない）。
  let userId: string | null = null;
  const authHeader = req.headers.get("Authorization");
  if (authHeader) {
    try {
      const authClient = createClient(
        supabaseUrl,
        Deno.env.get("SUPABASE_ANON_KEY") ?? "",
        {
          global: { headers: { Authorization: authHeader } },
          auth: { persistSession: false },
        },
      );
      const { data } = await authClient.auth.getUser();
      userId = data?.user?.id ?? null;
    } catch {
      userId = null; // 認証失敗でも匿名として受け付ける。
    }
  }

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("record_faq_feedback", {
    p_article_id: articleId,
    p_user_id: userId,
    p_installation_id: installationId,
    p_snapshot_version: snapshotVersion,
    p_helpful: helpful,
    p_reason_code: reasonCode,
    p_platform: platform,
    p_app_version: appVersion,
  });
  if (error) {
    // 未公開記事・その他は理由を返さない（内部構造を漏らさない）。
    console.warn("[faq-feedback]", JSON.stringify({ outcome: "rejected" }));
    return json({ error: "failed", code: "FAQ_FEEDBACK_FAILED" }, 400);
  }

  return json({
    success: true,
    recorded: data?.recorded === true,
    duplicate: data?.duplicate === true,
  });
});
