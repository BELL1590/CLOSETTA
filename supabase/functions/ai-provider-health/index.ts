// =============================================================
// Edge Function: ai-provider-health（AIプロバイダー状態確認）
// Phase 5.31.3 → Phase OPS-6 で AI Gateway 対応に拡張
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。Verify JWT: ON。
//
// 入力（これ以外は受け取らない）:
//   {"featureKey":"ai_outfit","checkType":"metadata"}
//   {"featureKey":"ai_outfit","checkType":"smoke_test"}
//
// 禁止（§11）:
//   - Body で任意 Model を指定させる
//   - Body で API Key を受け取る
//   - Body で任意 Endpoint を指定させる
//   - Body で任意 Prompt を指定させる
//
// Model は **必ず DB（ai_feature_routes / ai_model_catalog）から解決する**。
//
// 権限（DB 側 begin/finish RPC が AAL2 込みで判定する）:
//   metadata   : ai.read または ai.health.run
//   smoke_test : ai.health.run
//
// Smoke Test:
//   - 固定の最小 Prompt / 最小 Output
//   - 応答本文は保存もログ出力もしない
//   - 1 Model 5 分に 1 回 / 管理者 1 時間 30 回（DB 側で判定）
//
// API キー・URL 全体は絶対にログ・レスポンスへ出さない。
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

const FEATURE_KEYS = ["ai_outfit", "image_tagging", "trend_dictionary_update"];
const CHECK_TYPES = ["metadata", "smoke_test"];

// Smoke Test の固定 Prompt（Body から差し替えられない）。
const SMOKE_TEST_PROMPT = 'Return only this JSON: {"ok":true}';
const SMOKE_TEST_MAX_OUTPUT_TOKENS = 32;
const METADATA_TIMEOUT_MS = 10000;
const SMOKE_TEST_TIMEOUT_MS = 15000;

// API バージョンのみ Env（API キーは Edge Secret が正本・DB へ置かない）。
function geminiApiVersion(): string {
  return Deno.env.get("GEMINI_API_VERSION") ?? "v1beta";
}

// Request Log と同じ書式の理由コード（^[a-z][a-z0-9_]{0,39}$）。
function providerReasonCode(status: number): string {
  if (status === 401) return "provider_401";
  if (status === 403) return "provider_403";
  if (status === 404) return "model_not_found";
  if (status === 429) return "provider_429";
  if (status >= 500) return "provider_5xx";
  return "provider_4xx";
}

async function fetchWithTimeout(
  url: string,
  init: RequestInit,
  timeoutMs: number,
): Promise<Response> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...init, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POSTのみ対応しています" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;

  // JWT から本人を特定（Body で user_id / API Key は受け取らない）
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です" }, 401);

  // 呼び出し元 JWT で実行する（auth.uid() が必要。service_role は使わない）。
  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } =
    await authClient.auth.getUser(jwt);
  if (userError || !userData?.user?.id) {
    return json({ error: "認証が必要です" }, 401);
  }

  // ---- 入力（featureKey / checkType のみ）----
  let body: { featureKey?: string; checkType?: string } = {};
  try {
    body = await req.json();
  } catch (_) { /* 下で検証 */ }
  const featureKey = String(body.featureKey ?? "").trim();
  const checkType = String(body.checkType ?? "metadata").trim();
  if (!FEATURE_KEYS.includes(featureKey)) {
    return json({
      success: false,
      code: "VALIDATION_ERROR",
      message: "featureKey が不正です",
    }, 400);
  }
  if (!CHECK_TYPES.includes(checkType)) {
    return json({
      success: false,
      code: "VALIDATION_ERROR",
      message: "checkType が不正です",
    }, 400);
  }

  // ---- Permission / AAL2 / Rate Limit / Model 解決（すべて DB 側）----
  const { data: beginData, error: beginError } = await authClient.rpc(
    "begin_ops_ai_health_check",
    { p_feature_key: featureKey, p_check_type: checkType },
  );
  if (beginError || !beginData) {
    const message = beginError?.message ?? "";
    if (message.includes("OPS_FORBIDDEN")) {
      return json({ success: false, code: "FORBIDDEN" }, 403);
    }
    if (message.includes("OPS_AI_SMOKE_RATE_LIMITED")) {
      return json({
        success: false,
        code: "SMOKE_TEST_RATE_LIMITED",
        message: "Smoke Test の実行間隔が短すぎます。しばらく待って再実行してください。",
      }, 429);
    }
    if (message.includes("OPS_AI_MODEL_NOT_CONFIGURED") ||
      message.includes("OPS_AI_MODEL_NOT_FOUND") ||
      message.includes("OPS_AI_FEATURE_NOT_FOUND")) {
      return json({
        success: false,
        code: "AI_MODEL_NOT_CONFIGURED",
        message: "この機能の Model が設定されていません。",
      }, 409);
    }
    console.error(`[ai-provider-health] begin failed feature=${featureKey} ` +
      `checkType=${checkType} code=${beginError?.code ?? "unknown"}`);
    return json({ success: false, code: "INTERNAL_ERROR" }, 500);
  }

  const resolved = beginData as Record<string, unknown>;
  const provider = String(resolved.provider ?? "");
  const model = String(resolved.model ?? "");
  const modelPath = model.startsWith("models/") ? model : `models/${model}`;
  const apiVersion = geminiApiVersion();
  const apiKey = Deno.env.get("GEMINI_API_KEY") ?? "";

  const finish = async (
    status: "ok" | "failed" | "skipped",
    reasonCode: string | null,
    latencyMs: number | null,
  ) => {
    const { error } = await authClient.rpc("finish_ops_ai_health_check", {
      p_feature_key: featureKey,
      p_provider_key: provider,
      p_model_key: model,
      p_check_type: checkType,
      p_status: status,
      p_reason_code: reasonCode,
      p_latency_ms: latencyMs,
    });
    if (error) {
      console.error(`[ai-provider-health] finish failed ` +
        `feature=${featureKey} code=${error.code ?? "unknown"}`);
    }
  };

  const base = {
    success: true,
    featureKey,
    checkType,
    provider,
    model,
    apiVersion,
    lifecycleStatus: resolved.lifecycleStatus ?? null,
    routeVersion: resolved.routeVersion ?? null,
    checkedAt: new Date().toISOString(),
  };

  // API キー未設定 → Provider を呼ばず skipped
  if (!apiKey) {
    await finish("skipped", "api_key_not_configured", null);
    return json({
      ...base,
      status: "not_configured",
      apiKeyConfigured: false,
      modelFound: false,
      supportsGenerateContent: false,
      smokeTestOk: null,
      reason: "api_key_not_configured",
    });
  }

  // ---- metadata: Models API でモデル存在と generateContent 対応を確認 ----
  // （キーを含む URL はログに出さない）
  let modelFound = false;
  let supportsGenerateContent = false;
  let reason: string | null = null;
  const metadataStart = performance.now();
  try {
    const res = await fetchWithTimeout(
      `https://generativelanguage.googleapis.com/${apiVersion}/` +
        `${modelPath}?key=${apiKey}`,
      { method: "GET" },
      METADATA_TIMEOUT_MS,
    );
    if (res.ok) {
      modelFound = true;
      const info = await res.json();
      const methods: unknown[] = Array.isArray(info?.supportedGenerationMethods)
        ? info.supportedGenerationMethods
        : [];
      supportsGenerateContent = methods.includes("generateContent");
      if (!supportsGenerateContent) reason = "generate_content_unsupported";
    } else {
      reason = providerReasonCode(res.status);
    }
  } catch (e) {
    reason = (e instanceof DOMException && e.name === "AbortError")
      ? "provider_timeout"
      : "models_api_unreachable";
  }
  const metadataMs = Math.round(performance.now() - metadataStart);

  if (checkType === "metadata") {
    const ok = modelFound && supportsGenerateContent;
    await finish(ok ? "ok" : "failed", ok ? null : reason, metadataMs);
    console.log(`[ai-provider-health] feature=${featureKey} ` +
      `provider=${provider} model=${model} checkType=metadata ` +
      `modelFound=${modelFound} generateContent=${supportsGenerateContent} ` +
      `reason=${reason ?? "-"} latencyMs=${metadataMs}`);
    return json({
      ...base,
      status: ok ? "available" : "unavailable",
      apiKeyConfigured: true,
      modelFound,
      supportsGenerateContent,
      smokeTestOk: null,
      latencyMs: metadataMs,
      reason,
    });
  }

  // ---- smoke_test: 固定の最小 Prompt / 最小 Output。応答本文は保存しない ----
  if (!modelFound || !supportsGenerateContent) {
    await finish("skipped", reason ?? "model_unavailable", metadataMs);
    return json({
      ...base,
      status: "unavailable",
      apiKeyConfigured: true,
      modelFound,
      supportsGenerateContent,
      smokeTestOk: false,
      latencyMs: metadataMs,
      reason: reason ?? "model_unavailable",
    });
  }

  let smokeTestOk = false;
  let smokeReason: string | null = null;
  const smokeStart = performance.now();
  try {
    const res = await fetchWithTimeout(
      `https://generativelanguage.googleapis.com/${apiVersion}/` +
        `${modelPath}:generateContent?key=${apiKey}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{ parts: [{ text: SMOKE_TEST_PROMPT }] }],
          generationConfig: {
            temperature: 0,
            maxOutputTokens: SMOKE_TEST_MAX_OUTPUT_TOKENS,
          },
        }),
      },
      SMOKE_TEST_TIMEOUT_MS,
    );
    if (res.ok) {
      const data = await res.json();
      // 応答本文は保存もログ出力もしない（長さだけ見る）。
      const text: string =
        data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
      smokeTestOk = text.length > 0;
      if (!smokeTestOk) smokeReason = "empty_response";
    } else {
      smokeReason = providerReasonCode(res.status);
    }
  } catch (e) {
    smokeReason = (e instanceof DOMException && e.name === "AbortError")
      ? "provider_timeout"
      : "provider_5xx";
  }
  const smokeMs = Math.round(performance.now() - smokeStart);

  await finish(smokeTestOk ? "ok" : "failed", smokeReason, smokeMs);
  console.log(`[ai-provider-health] feature=${featureKey} ` +
    `provider=${provider} model=${model} checkType=smoke_test ` +
    `smokeTestOk=${smokeTestOk} reason=${smokeReason ?? "-"} ` +
    `latencyMs=${smokeMs}`);

  return json({
    ...base,
    status: smokeTestOk ? "available" : "unavailable",
    apiKeyConfigured: true,
    modelFound,
    supportsGenerateContent,
    smokeTestOk,
    latencyMs: smokeMs,
    reason: smokeReason,
  });
});
