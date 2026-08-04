// =============================================================
// Edge Function: ai-provider-health（AIプロバイダー状態確認・Phase 5.31.3）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。Verify JWT: ON。
//
// 管理画面から、現在の Gemini 設定（GEMINI_API_KEY / GEMINI_MODEL /
// GEMINI_API_VERSION）が使える状態かを確認する。
//  - Models API でモデルの存在と generateContent 対応を確認
//  - runSmokeTest=true のときだけ軽量 generateContent を実行（ボタン押下時のみ）
//  - 管理者（admin_users）以外は 403
//  - さらに has_admin_permission('ai.read') で Permission と AAL2 を強制
//    （Phase OPS-MIGRATE-ADMIN・管理画面は CLOSETTA Ops のみ）
//  - API キーの実値はログ・レスポンスへ絶対に出さない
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

// ai-outfit と同じ読み方（デフォルトも揃える）
function geminiConfig() {
  const apiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-2.0-flash";
  const apiVersion = Deno.env.get("GEMINI_API_VERSION") ?? "v1beta";
  const modelPath = model.startsWith("models/") ? model : `models/${model}`;
  return { apiKey, model, apiVersion, modelPath };
}

function providerReason(status: number): string {
  if (status === 400) return "gemini_bad_request";
  if (status === 401) return "gemini_unauthorized";
  if (status === 403) return "gemini_forbidden";
  if (status === 404) return "gemini_404_model_not_found";
  if (status === 429) return "gemini_rate_limited";
  if (status >= 500) return "gemini_server_error";
  return `gemini_http_${status}`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POSTのみ対応しています" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // JWT から本人を特定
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

  // 管理者確認（一般ユーザーには出さない）
  const service = createClient(supabaseUrl, serviceKey);
  const { data: adminRow, error: adminError } = await service
    .from("admin_users")
    .select("user_id")
    .eq("user_id", userId)
    .maybeSingle();
  if (adminError) return json({ error: "管理者確認に失敗しました" }, 500);
  if (!adminRow) return json({ error: "権限がありません" }, 403);

  // Permission / AAL2 をサーバー側で強制（Phase OPS-MIGRATE-ADMIN）。
  // has_admin_permission は「管理者である / is_active / Role に権限がある /
  // AAL2（TOTP MFA 済み）」をまとめて確認する（0028）。
  // Flutter の AI プロバイダー画面は撤去済みで、この Endpoint は Ops 専用。
  const { data: allowed, error: permError } = await authClient.rpc(
    "has_admin_permission",
    { p_permission_key: "ai.read" },
  );
  if (permError || allowed !== true) {
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // 入力
  let body: { runSmokeTest?: boolean } = {};
  try {
    body = await req.json();
  } catch (_) { /* body なしは runSmokeTest=false 扱い */ }
  const runSmokeTest = body.runSmokeTest === true;

  const cfg = geminiConfig();
  const base = {
    success: true,
    provider: "gemini",
    model: cfg.model,
    apiVersion: cfg.apiVersion,
    smokeTestRequested: runSmokeTest,
    smokeTestOk: null as boolean | null,
    checkedAt: new Date().toISOString(),
  };

  // キー未設定 → mock モード（ai-outfit はモック生成で動く）
  if (!cfg.apiKey) {
    return json({
      ...base,
      mode: "mock",
      configured: false,
      apiKeyConfigured: false,
      modelFound: false,
      supportsGenerateContent: false,
      status: "not_configured",
      reason: "GEMINI_API_KEY is not configured",
    });
  }

  // Models API でモデル存在と generateContent 対応を確認
  // （キーを含む URL はログに出さない）
  let modelFound = false;
  let supportsGenerateContent = false;
  let reason: string | null = null;
  try {
    const res = await fetch(
      `https://generativelanguage.googleapis.com/${cfg.apiVersion}/` +
        `${cfg.modelPath}?key=${cfg.apiKey}`,
    );
    if (res.ok) {
      modelFound = true;
      const info = await res.json();
      const methods: unknown[] = Array.isArray(info?.supportedGenerationMethods)
        ? info.supportedGenerationMethods
        : [];
      supportsGenerateContent = methods.includes("generateContent");
      if (!supportsGenerateContent) reason = "generate_content_not_supported";
    } else {
      reason = providerReason(res.status);
    }
  } catch (e) {
    console.error("[ai-provider-health] models api error:", e);
    reason = "models_api_unreachable";
  }

  // Smoke Test（ボタン押下時のみ・最小プロンプト）
  let smokeTestOk: boolean | null = null;
  if (runSmokeTest && modelFound && supportsGenerateContent) {
    try {
      const res = await fetch(
        `https://generativelanguage.googleapis.com/${cfg.apiVersion}/` +
          `${cfg.modelPath}:generateContent?key=${cfg.apiKey}`,
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            contents: [{ parts: [{ text: 'Return only this JSON: {"ok":true}' }] }],
            generationConfig: { temperature: 0, maxOutputTokens: 32 },
          }),
        },
      );
      if (res.ok) {
        const data = await res.json();
        const text: string =
          data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
        smokeTestOk = text.length > 0;
        if (!smokeTestOk) reason = "smoke_test_empty_response";
      } else {
        smokeTestOk = false;
        reason = providerReason(res.status);
      }
    } catch (e) {
      console.error("[ai-provider-health] smoke test error:", e);
      smokeTestOk = false;
      reason = "smoke_test_unreachable";
    }
  } else if (runSmokeTest) {
    smokeTestOk = false; // モデルが使えない状態では実行しない
  }

  const available = modelFound && supportsGenerateContent &&
    (smokeTestOk !== false);

  console.log(`[ai-provider-health] provider=gemini model=${cfg.model} ` +
    `apiVersion=${cfg.apiVersion} modelFound=${modelFound} ` +
    `generateContent=${supportsGenerateContent} smokeTest=${smokeTestOk} ` +
    `reason=${reason ?? "-"}`);

  return json({
    ...base,
    mode: "gemini",
    configured: true,
    apiKeyConfigured: true,
    modelFound,
    supportsGenerateContent,
    smokeTestOk,
    status: available ? "available" : "unavailable",
    reason,
  });
});
