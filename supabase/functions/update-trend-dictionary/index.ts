// =============================================================
// Edge Function: update-trend-dictionary（Trend Auto Update MVP・Phase 5.35）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//    **Verify JWT: OFF**（アプリユーザーは呼ばない。Cron / 管理者手動のみ）。
//    認証は x-trend-update-token ヘッダー === TREND_UPDATE_ADMIN_TOKEN。
//
// 流れ（AI検索 → 構造化 の2段階。Grounding と structured output を併用しない）:
//  Step 1: research  … Google Search Grounding 付きで調査メモを取得
//  Step 2: normalize … Grounding なしで responseMimeType + responseSchema により JSON 化
//  Step 3: sanitize  … 0018 の制約に合わせて検証・score丸め・重複排除
//  Step 4: save      … status='candidate' で upsert（既存 active は壊さない）
//  実行履歴は trend_update_runs に保存。dryRun=true は DB のトレンドを書かない。
//
// ログ禁止: APIキー / TREND_UPDATE_ADMIN_TOKEN / JWT / service_role /
//          research全文 / URL大量出力 / 個人情報
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-trend-update-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

// ---- 0018 trend_keywords の制約と同じ許可値（違う値は絶対に入れない）----
const TREND_TYPES = [
  "style", "item", "color", "material", "silhouette",
  "scene", "pattern", "brand_context", "other",
];
const SEASONS = ["spring", "summer", "autumn", "winter", "all"];
const GENDERS = ["all", "women", "men", "unisex"];

// Model は Phase OPS-6 で Runtime Config（DB）から解決する。
// Env には API バージョンだけ残す（API キーは Edge Secret のまま）。
function geminiApiVersion(): string {
  return Deno.env.get("GEMINI_API_VERSION") ?? "v1beta";
}

function geminiUrl(model: string, apiKey: string): string {
  const ver = geminiApiVersion();
  const path = model.startsWith("models/") ? model : `models/${model}`;
  return `https://generativelanguage.googleapis.com/${ver}/${path}` +
    `:generateContent?key=${apiKey}`;
}

// =============================================================
// AI Gateway 共通ブロック（Phase OPS-6）
//
// ※ Dashboard 単一ファイル Deploy 前提のため、ai-image-tagging /
//    update-trend-dictionary / ai-provider-health にも同一仕様の実装がある。
//    仕様変更時は 4 ファイルを同期すること。
//
// 保存しないもの: Prompt / 画像 / AI 出力 / User ID / Item ID / API Key / JWT。
// =============================================================
const AI_FEATURE_KEY = "trend_dictionary_update";

interface AiModelRef {
  provider: string;
  model: string;
  capabilities: string[];
}

interface AiRuntimeConfig {
  featureKey: string;
  mode: "enabled" | "mock" | "disabled";
  primary: AiModelRef | null;
  fallback: {
    enabled: boolean;
    provider: string | null;
    model: string | null;
    capabilities: string[];
  };
  timeoutMs: number;
  maxProviderAttempts: number;
  routeVersion: number | null;
}

function capabilityList(raw: unknown): string[] {
  return Array.isArray(raw) ? raw.map((c) => String(c)) : [];
}

// Fallback 対象の失敗コード（§8）。
// 401 / 403 / Auth / 入力 Validation / Credit / DB Error は対象外。
const FALLBACK_ELIGIBLE_CODES = new Set([
  "provider_429",
  "provider_5xx",
  "provider_timeout",
  "model_not_found",
  "empty_response",
  "invalid_response",
]);

// Attempt 単位の失敗。errorCode は Request Log の許可書式に合わせる。
class AiAttemptError extends Error {
  readonly errorCode: string;
  constructor(errorCode: string) {
    super(errorCode);
    this.errorCode = errorCode;
  }

  get fallbackEligible(): boolean {
    return FALLBACK_ELIGIBLE_CODES.has(this.errorCode);
  }
}

function providerErrorCode(status: number): string {
  if (status === 401) return "provider_401";
  if (status === 403) return "provider_403";
  if (status === 404) return "model_not_found";
  if (status === 429) return "provider_429";
  if (status >= 500) return "provider_5xx";
  return "provider_4xx";
}

// Runtime Config を取得する。失敗時は null（Env へ Fallback しない）。
// deno-lint-ignore no-explicit-any
async function loadAiRuntimeConfig(
  service: any,
  featureKey: string,
): Promise<AiRuntimeConfig | null> {
  try {
    const { data, error } = await service.rpc("get_ai_runtime_config", {
      p_feature_key: featureKey,
    });
    if (error || !data) {
      console.error(`[ai-gateway] runtime config unavailable ` +
        `feature=${featureKey} reason=${error?.code ?? "empty"}`);
      return null;
    }
    const raw = data as Record<string, unknown>;
    const mode = String(raw.mode ?? "");
    if (mode !== "enabled" && mode !== "mock" && mode !== "disabled") {
      console.error(`[ai-gateway] unknown mode feature=${featureKey}`);
      return null;
    }
    const primaryRaw = (raw.primary ?? null) as Record<string, unknown> | null;
    const fallbackRaw = (raw.fallback ?? {}) as Record<string, unknown>;
    const attempts = Number(raw.maxProviderAttempts ?? 1);
    return {
      featureKey: String(raw.featureKey ?? featureKey),
      mode,
      primary: primaryRaw
        ? {
          provider: String(primaryRaw.provider ?? ""),
          model: String(primaryRaw.model ?? ""),
          capabilities: capabilityList(primaryRaw.capabilities),
        }
        : null,
      fallback: {
        enabled: fallbackRaw.enabled === true,
        provider: fallbackRaw.provider == null
          ? null
          : String(fallbackRaw.provider),
        model: fallbackRaw.model == null ? null : String(fallbackRaw.model),
        capabilities: capabilityList(fallbackRaw.capabilities),
      },
      timeoutMs: Math.min(60000, Math.max(3000, Number(raw.timeoutMs ?? 15000))),
      // Provider Call は最大 2 回（§8）。
      maxProviderAttempts: Math.min(2, Math.max(1, attempts)),
      routeVersion: raw.routeVersion == null ? null : Number(raw.routeVersion),
    };
  } catch (e) {
    console.error(`[ai-gateway] runtime config error feature=${featureKey} ` +
      `reason=${e instanceof Error ? e.name : "unknown"}`);
    return null;
  }
}

// Primary → Fallback の Attempt 計画（合計 2 回まで）。
// requiredCapability を指定すると、その Capability を持たない Model は外す
// （image_tagging の image_input など）。
function planAiAttempts(
  runtime: AiRuntimeConfig,
  requiredCapability?: string,
): { model: AiModelRef; isFallback: boolean }[] {
  const usable = (m: AiModelRef): boolean =>
    m.model.length > 0 &&
    (!requiredCapability || m.capabilities.includes(requiredCapability));

  const plan: { model: AiModelRef; isFallback: boolean }[] = [];
  if (runtime.primary && usable(runtime.primary)) {
    plan.push({ model: runtime.primary, isFallback: false });
  }
  if (
    plan.length > 0 &&
    runtime.maxProviderAttempts >= 2 &&
    runtime.fallback.enabled &&
    runtime.fallback.provider &&
    runtime.fallback.model &&
    runtime.fallback.model !== runtime.primary?.model
  ) {
    const fallbackModel: AiModelRef = {
      provider: runtime.fallback.provider,
      model: runtime.fallback.model,
      capabilities: runtime.fallback.capabilities,
    };
    if (usable(fallbackModel)) {
      plan.push({ model: fallbackModel, isFallback: true });
    }
  }
  return plan.slice(0, 2);
}

// Request ID を平文で保存しないため SHA-256 hex に変換する。
async function aiRequestHash(
  featureKey: string,
  requestId: string,
): Promise<string> {
  const bytes = new TextEncoder().encode(`${featureKey}:${requestId}`);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

// 安全な Request Log。Prompt / 画像 / 出力 / User ID / Item ID は渡さない。
async function logAiRequest(params: {
  // deno-lint-ignore no-explicit-any
  service: any;
  hash: string;
  featureKey: string;
  routeVersion: number | null;
  mode: string;
  model: AiModelRef | null;
  attemptNo: number;
  isFallback: boolean;
  outcome: string;
  errorCode: string | null;
  latencyMs: number | null;
  inputTokens: number | null;
  outputTokens: number | null;
  creditConsumed: boolean;
  creditRefunded: boolean;
}): Promise<void> {
  try {
    const { error } = await params.service.rpc("record_ai_request_log", {
      p_request_hash: params.hash,
      p_feature_key: params.featureKey,
      p_route_version: params.routeVersion,
      p_mode: params.mode,
      p_provider_key: params.model?.provider ?? null,
      p_model_key: params.model?.model ?? null,
      p_attempt_no: params.attemptNo,
      p_is_fallback: params.isFallback,
      p_outcome: params.outcome,
      p_error_code: params.errorCode,
      p_latency_ms: params.latencyMs,
      p_input_tokens: params.inputTokens,
      p_output_tokens: params.outputTokens,
      p_credit_consumed: params.creditConsumed,
      p_credit_refunded: params.creditRefunded,
    });
    if (error) {
      console.error(`[ai-gateway] request log failed ` +
        `feature=${params.featureKey} reason=${error.code ?? "unknown"}`);
    }
  } catch (_) {
    // ログ失敗で本体処理を止めない。
  }
}

// Gemini 応答から Token 使用量を取り出す（無ければ null のまま保存しない）。
function usageTokens(
  data: Record<string, unknown> | null,
): { input: number | null; output: number | null } {
  const usage = (data?.usageMetadata ?? null) as Record<string, unknown> | null;
  if (!usage) return { input: null, output: null };
  const input = Number(usage.promptTokenCount);
  const output = Number(usage.candidatesTokenCount);
  return {
    input: Number.isFinite(input) ? input : null,
    output: Number.isFinite(output) ? output : null,
  };
}

// 固定文言（Flutter 側と一致させる。Provider / Model / HTTP Status は出さない）。
const AI_TEMPORARILY_UNAVAILABLE = {
  success: false,
  code: "AI_TEMPORARILY_UNAVAILABLE",
  message: "AI機能を一時的に利用できません。しばらくしてからもう一度お試しください。",
};

// Gemini 応答テキストから JSON を取り出す（ai-image-tagging 等と同一仕様）。
function extractJson(raw: string): Record<string, unknown> | null {
  let text = raw.trim();
  text = text.replace(/```json/gi, "```");
  if (text.includes("```")) {
    const inner = text.split("```").find((p) => p.includes("{"));
    if (inner !== undefined) text = inner.trim();
  }
  const tryParse = (s: string): Record<string, unknown> | null => {
    try {
      const v = JSON.parse(s);
      return (v !== null && typeof v === "object" && !Array.isArray(v))
        ? v as Record<string, unknown>
        : null;
    } catch (_) {
      return null;
    }
  };
  const direct = tryParse(text);
  if (direct) return direct;
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start >= 0 && end > start) return tryParse(text.slice(start, end + 1));
  return null;
}

// ---- 候補の検証・正規化（Phase 5.34B 制約に厳格に合わせる）----
interface TrendCandidate {
  keyword: string;
  normalizedKeyword: string;
  trendType: string;
  season: string;
  targetGender: string;
  score: number;
  evidenceCount: number;
  evidenceSummary: string | null;
  sourceUrls: string[];
  sourceQuery: string | null;
}

function normalizeKey(s: string): string {
  return s.toLowerCase().trim()
    .replace(/[^a-z0-9_]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 64);
}

// MVP では 50〜90 に丸める（0〜100 制約内に収める）
function clampScore(n: unknown): number {
  const v = typeof n === "number" && Number.isFinite(n) ? Math.round(n) : 50;
  return Math.max(50, Math.min(90, v));
}

function sanitizeCandidates(raw: unknown, limit: number): TrendCandidate[] {
  if (!Array.isArray(raw)) return [];
  const out: TrendCandidate[] = [];
  const seen = new Set<string>();
  for (const item of raw) {
    if (!item || typeof item !== "object") continue;
    const c = item as Record<string, unknown>;
    const keyword = String(c.keyword ?? "").trim().slice(0, 60);
    const normalizedKeyword = normalizeKey(String(c.normalizedKeyword ?? ""));
    if (!keyword || !normalizedKeyword) continue;
    // 0018 の制約に無い値は除外（勝手に別値へ丸めない）
    const trendType = String(c.trendType ?? "");
    if (!TREND_TYPES.includes(trendType)) continue;
    const season = String(c.season ?? "");
    if (!SEASONS.includes(season)) continue;
    const targetGender = String(c.targetGender ?? "all");
    if (!GENDERS.includes(targetGender)) continue;
    // unique (normalized_keyword, trend_type, season, target_gender) で重複排除
    const dupKey = `${normalizedKeyword}|${trendType}|${season}|${targetGender}`;
    if (seen.has(dupKey)) continue;
    seen.add(dupKey);
    const sourceUrls = Array.isArray(c.sourceUrls)
      ? (c.sourceUrls as unknown[]).filter((u): u is string =>
        typeof u === "string" && /^https?:\/\//.test(u)).slice(0, 5)
      : [];
    const evidenceCount =
      (typeof c.evidenceCount === "number" && c.evidenceCount >= 0)
        ? Math.round(c.evidenceCount)
        : 0;
    out.push({
      keyword,
      normalizedKeyword,
      trendType,
      season,
      targetGender,
      score: clampScore(c.score),
      evidenceCount,
      evidenceSummary: c.evidenceSummary == null
        ? null
        : String(c.evidenceSummary).slice(0, 300),
      sourceUrls,
      sourceQuery: c.sourceQuery == null
        ? null
        : String(c.sourceQuery).slice(0, 200),
    });
    if (out.length >= limit) break;
  }
  return out;
}

function seasonFromMonth(month: number): string {
  if (month >= 3 && month <= 5) return "spring";
  if (month >= 6 && month <= 8) return "summer";
  if (month >= 9 && month <= 11) return "autumn";
  return "winter";
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POSTのみ対応しています" }, 405);

  // ---- 認証：x-trend-update-token === TREND_UPDATE_ADMIN_TOKEN ----
  // アプリユーザーは呼ばない（Cron / 管理者手動のみ）。secret 未設定は fail-closed。
  const adminToken = Deno.env.get("TREND_UPDATE_ADMIN_TOKEN") ?? "";
  const givenToken = req.headers.get("x-trend-update-token") ?? "";
  if (!adminToken || !givenToken || givenToken !== adminToken) {
    return json(
      { success: false, code: "UNAUTHORIZED", message: "Unauthorized" },
      401,
    );
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const geminiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const service = createClient(supabaseUrl, serviceKey);

  // ---- 入力（省略時は現在年月・現在季節・limit 20）----
  let body: Record<string, unknown> = {};
  try {
    body = await req.json() as Record<string, unknown>;
  } catch (_) { /* 全て既定値 */ }
  const dryRun = body.dryRun === true;
  const mode = dryRun ? "dry_run" : "candidate_only";
  const locale = typeof body.locale === "string" ? body.locale : "ja-JP";
  const targetRegion =
    typeof body.targetRegion === "string" ? body.targetRegion : "Japan";
  const now = new Date();
  const defaultPeriod = `${now.getUTCFullYear()}-` +
    `${String(now.getUTCMonth() + 1).padStart(2, "0")}`;
  const period =
    (typeof body.period === "string" && /^\d{4}-\d{2}$/.test(body.period))
      ? body.period
      : defaultPeriod;
  const season = (typeof body.season === "string" && SEASONS.includes(body.season))
    ? body.season
    : seasonFromMonth(now.getUTCMonth() + 1);
  const limit = (typeof body.limit === "number" && body.limit >= 1)
    ? Math.min(Math.round(body.limit), 50)
    : 20;

  const requestId = crypto.randomUUID();
  const t0 = performance.now();
  console.log(`[trend-auto-update] requestId=${requestId} start ` +
    `period=${period} locale=${locale} mode=${mode} dryRun=${dryRun}`);

  // ---- Runtime Config（★ Provider 呼び出しより前）----
  // 取得できないときは Env へ無条件 Fallback せず一時停止エラーを返す（§6）。
  const runtime = await loadAiRuntimeConfig(service, AI_FEATURE_KEY);
  if (!runtime) {
    return json(AI_TEMPORARILY_UNAVAILABLE, 503);
  }
  const aiHash = await aiRequestHash(AI_FEATURE_KEY, requestId);

  // ---- disabled 判定（Provider を呼ばない・辞書へ一切書かない）----
  // 既存の trend_keywords は削除も status 変更もしない。
  if (runtime.mode === "disabled") {
    await logAiRequest({
      service,
      hash: aiHash,
      featureKey: AI_FEATURE_KEY,
      routeVersion: runtime.routeVersion,
      mode: runtime.mode,
      model: null,
      attemptNo: 1,
      isFallback: false,
      outcome: "disabled",
      errorCode: "feature_disabled",
      latencyMs: null,
      inputTokens: null,
      outputTokens: null,
      creditConsumed: false,
      creditRefunded: false,
    });
    await service.from("trend_update_runs").insert({
      source: "gemini_google_search",
      locale,
      target_region: targetRegion,
      period_yyyymm: period,
      mode: dryRun ? "dry_run" : "candidate_only",
      status: "blocked",
      error_message: "ai_feature_disabled",
      finished_at: new Date().toISOString(),
    });
    console.log(`[trend-auto-update] requestId=${requestId} blocked ` +
      `reason=ai_feature_disabled`);
    return json({
      success: false,
      code: "AI_TEMPORARILY_UNAVAILABLE",
      message: "AI機能を一時的に利用できません。しばらくしてからもう一度お試しください。",
      status: "blocked",
    }, 503);
  }

  // ---- Model 解決（research は grounding Capability 必須）----
  // research: Primary（grounding 必須）
  // normalize: Fallback があればそれを使い、無ければ Primary
  // Provider Call は research 1 回 + normalize 1 回 = 合計 2 回まで。
  const researchAttempts = planAiAttempts(runtime, "grounding");
  if (researchAttempts.length === 0) {
    await logAiRequest({
      service,
      hash: aiHash,
      featureKey: AI_FEATURE_KEY,
      routeVersion: runtime.routeVersion,
      mode: runtime.mode,
      model: null,
      attemptNo: 1,
      isFallback: false,
      outcome: "validation_error",
      errorCode: "model_missing_grounding",
      latencyMs: null,
      inputTokens: null,
      outputTokens: null,
      creditConsumed: false,
      creditRefunded: false,
    });
    await service.from("trend_update_runs").insert({
      source: "gemini_google_search",
      locale,
      target_region: targetRegion,
      period_yyyymm: period,
      mode: dryRun ? "dry_run" : "candidate_only",
      status: "skipped",
      error_message: "model_missing_grounding",
      finished_at: new Date().toISOString(),
    });
    console.error(`[trend-auto-update] requestId=${requestId} skipped ` +
      `reason=model_missing_grounding`);
    return json(AI_TEMPORARILY_UNAVAILABLE, 503);
  }
  const researchModelRef = researchAttempts[0].model;
  const normalizeAttempts = planAiAttempts(runtime);
  const normalizeModelRef = normalizeAttempts.length > 1
    ? normalizeAttempts[1].model
    : researchModelRef;

  // API キーは Edge Secret が正本。未設定なら Provider を呼ばない。
  if (!geminiKey) {
    await service.from("trend_update_runs").insert({
      source: "gemini_google_search",
      locale,
      target_region: targetRegion,
      period_yyyymm: period,
      mode: dryRun ? "dry_run" : "candidate_only",
      status: "skipped",
      error_message: "gemini_api_key_missing",
      finished_at: new Date().toISOString(),
    });
    return json({
      success: false,
      code: "TREND_RESEARCH_FAILED",
      message: "トレンド候補の取得に失敗しました",
    }, 502);
  }

  // ---- 実行履歴 run を作成（dryRun も status='dry_run' で履歴を残す）----
  const { data: runRow, error: runErr } = await service
    .from("trend_update_runs")
    .insert({
      source: "gemini_google_search",
      locale,
      target_region: targetRegion,
      period_yyyymm: period,
      mode: dryRun ? "dry_run" : "candidate_only",
      status: "running",
      model_research: researchModelRef.model,
      model_normalize: normalizeModelRef.model,
    })
    .select("id")
    .single();
  if (runErr || !runRow) {
    console.error(`[trend-auto-update] requestId=${requestId} failed ` +
      `step=run_insert error=${runErr?.message ?? "unknown"}`);
    return json({ success: false, code: "INTERNAL_ERROR" }, 500);
  }
  const runId = runRow.id as string;

  const failRun = async (step: string, code: string, message: string) => {
    console.error(`[trend-auto-update] requestId=${requestId} failed ` +
      `step=${step} error=${message.slice(0, 200)}`);
    await service.from("trend_update_runs").update({
      status: "failed",
      error_message: `${step}: ${message}`.slice(0, 500),
      finished_at: new Date().toISOString(),
    }).eq("id", runId);
    return json({ success: false, code, message: code === "TREND_RESEARCH_FAILED"
      ? "トレンド候補の取得に失敗しました"
      : "トレンド候補の整形に失敗しました" }, 502);
  };

  // ---- Step 1: research（Google Search Grounding・自由テキスト）----
  // Provider Call 1 回目。Grounding は Capability で強制済み。
  let researchText = "";
  {
    const model = researchModelRef.model;
    const sw = performance.now();
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), runtime.timeoutMs);
    try {
      const res = await fetch(geminiUrl(model, geminiKey), {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        signal: controller.signal,
        body: JSON.stringify({
          contents: [{
            role: "user",
            parts: [{
              text:
                "あなたは日本の一般消費者向けファッションアプリのトレンド調査担当です。\n" +
                `対象: ${targetRegion} / ${locale} / ${period} / ${season}\n\n` +
                "最新の公開情報をもとに、CLOSETTAの服タグ辞書に使える" +
                "トレンド候補を調査してください。\n\n" +
                "対象カテゴリ: color / material / silhouette / style / item / " +
                "pattern / scene\n\n" +
                "ルール:\n" +
                "- ブランド名・ショップ名・芸能人名は原則採用しない\n" +
                "- 購入誘導ではなく、服の属性・雰囲気・素材・色・形に正規化する\n" +
                "- 日本の一般ユーザーが登録服に使いやすい語にする\n" +
                "- 体型・体重・性的・医療・政治・差別的な語は除外する\n" +
                "- ランウェイだけで一般消費者に落ちていないものは低評価にする\n" +
                "- できるだけ複数ソースで共通するものを優先する\n\n" +
                "出力は調査メモでよい。JSONでなくてよい。候補ごとに、根拠、" +
                "見かけた文脈、信頼度、可能なら参照URLを含める。",
            }],
          }],
          // 検索付き生成（structured output とは併用しない・2段階方針）
          tools: [{ googleSearch: {} }],
          generationConfig: { temperature: 0.4, maxOutputTokens: 2048 },
        }),
      });
      if (!res.ok) {
        const code = providerErrorCode(res.status);
        await logAiRequest({
          service,
          hash: aiHash,
          featureKey: AI_FEATURE_KEY,
          routeVersion: runtime.routeVersion,
          mode: runtime.mode,
          model: researchModelRef,
          attemptNo: 1,
          isFallback: false,
          outcome: "provider_error",
          errorCode: code,
          latencyMs: Math.round(performance.now() - sw),
          inputTokens: null,
          outputTokens: null,
          creditConsumed: false,
          creditRefunded: false,
        });
        return await failRun("research", "TREND_RESEARCH_FAILED", code);
      }
      const data = await res.json();
      const tokens = usageTokens(data as Record<string, unknown>);
      const parts: unknown[] = data?.candidates?.[0]?.content?.parts ?? [];
      researchText = parts
        .map((p) => String((p as Record<string, unknown>).text ?? ""))
        .join("\n").trim();
      await logAiRequest({
        service,
        hash: aiHash,
        featureKey: AI_FEATURE_KEY,
        routeVersion: runtime.routeVersion,
        mode: runtime.mode,
        model: researchModelRef,
        attemptNo: 1,
        isFallback: false,
        outcome: researchText ? "success" : "invalid_response",
        errorCode: researchText ? null : "empty_response",
        latencyMs: Math.round(performance.now() - sw),
        inputTokens: tokens.input,
        outputTokens: tokens.output,
        creditConsumed: false,
        creditRefunded: false,
      });
      if (!researchText) {
        return await failRun("research", "TREND_RESEARCH_FAILED",
          "empty_response");
      }
    } catch (e) {
      const code = (e instanceof DOMException && e.name === "AbortError")
        ? "provider_timeout"
        : "provider_5xx";
      await logAiRequest({
        service,
        hash: aiHash,
        featureKey: AI_FEATURE_KEY,
        routeVersion: runtime.routeVersion,
        mode: runtime.mode,
        model: researchModelRef,
        attemptNo: 1,
        isFallback: false,
        outcome: code === "provider_timeout" ? "timeout" : "provider_error",
        errorCode: code,
        latencyMs: Math.round(performance.now() - sw),
        inputTokens: null,
        outputTokens: null,
        creditConsumed: false,
        creditRefunded: false,
      });
      return await failRun("research", "TREND_RESEARCH_FAILED", code);
    } finally {
      clearTimeout(timer);
    }
    console.log(`[trend-auto-update] requestId=${requestId} ` +
      `research_ms=${Math.round(performance.now() - sw)} model=${model}`);
  }

  // ---- Step 2: normalize（Grounding なし・responseSchema で厳格JSON）----
  // Provider Call 2 回目（合計 2 回で打ち止め）。
  let candidates: TrendCandidate[] = [];
  {
    const model = normalizeModelRef.model;
    const sw = performance.now();
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), runtime.timeoutMs);
    try {
      const res = await fetch(geminiUrl(model, geminiKey), {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        signal: controller.signal,
        body: JSON.stringify({
          systemInstruction: {
            parts: [{
              text: "あなたはファッショントレンドの調査メモを、服アプリの" +
                "タグ辞書candidateへ正規化する担当です。JSONのみ返す。" +
                "Markdown、説明文、コードブロックは禁止。" +
                "ブランド名・芸能人名・購入誘導語は除外する。",
            }],
          },
          contents: [{
            role: "user",
            parts: [{
              text: "次の調査メモを candidates JSON に正規化してください。\n" +
                `- trendType は ${JSON.stringify(TREND_TYPES)} のいずれか\n` +
                `- season は ${JSON.stringify(SEASONS)} のいずれか\n` +
                `- targetGender は ${JSON.stringify(GENDERS)} のいずれか\n` +
                "- normalizedKeyword は英小文字・数字・アンダースコアのみ\n" +
                "- score は 50〜90\n" +
                `- 最大 ${limit} 件\n\n` +
                "調査メモ:\n" + researchText.slice(0, 8000),
            }],
          }],
          generationConfig: {
            temperature: 0.2,
            maxOutputTokens: 4096,
            responseMimeType: "application/json",
            responseSchema: {
              type: "OBJECT",
              properties: {
                candidates: {
                  type: "ARRAY",
                  items: {
                    type: "OBJECT",
                    properties: {
                      keyword: { type: "STRING" },
                      normalizedKeyword: { type: "STRING" },
                      trendType: { type: "STRING", enum: TREND_TYPES },
                      season: { type: "STRING", enum: SEASONS },
                      targetGender: { type: "STRING", enum: GENDERS },
                      score: { type: "NUMBER" },
                      evidenceCount: { type: "NUMBER" },
                      evidenceSummary: { type: "STRING", nullable: true },
                      sourceUrls: {
                        type: "ARRAY",
                        items: { type: "STRING" },
                      },
                      sourceQuery: { type: "STRING", nullable: true },
                    },
                    required: [
                      "keyword", "normalizedKeyword", "trendType",
                      "season", "targetGender", "score",
                    ],
                  },
                },
                warnings: { type: "ARRAY", items: { type: "STRING" } },
              },
              required: ["candidates"],
            },
          },
        }),
      });
      if (!res.ok) {
        const code = providerErrorCode(res.status);
        await logAiRequest({
          service,
          hash: aiHash,
          featureKey: AI_FEATURE_KEY,
          routeVersion: runtime.routeVersion,
          mode: runtime.mode,
          model: normalizeModelRef,
          attemptNo: 2,
          isFallback: normalizeModelRef.model !== researchModelRef.model,
          outcome: "provider_error",
          errorCode: code,
          latencyMs: Math.round(performance.now() - sw),
          inputTokens: null,
          outputTokens: null,
          creditConsumed: false,
          creditRefunded: false,
        });
        return await failRun("normalize", "TREND_NORMALIZE_FAILED", code);
      }
      const data = await res.json();
      const tokens = usageTokens(data as Record<string, unknown>);
      const text: string =
        data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
      const parsed = extractJson(text);
      await logAiRequest({
        service,
        hash: aiHash,
        featureKey: AI_FEATURE_KEY,
        routeVersion: runtime.routeVersion,
        mode: runtime.mode,
        model: normalizeModelRef,
        attemptNo: 2,
        isFallback: normalizeModelRef.model !== researchModelRef.model,
        outcome: parsed ? "success" : "invalid_response",
        errorCode: parsed ? null : "invalid_response",
        latencyMs: Math.round(performance.now() - sw),
        inputTokens: tokens.input,
        outputTokens: tokens.output,
        creditConsumed: false,
        creditRefunded: false,
      });
      if (!parsed) {
        return await failRun("normalize", "TREND_NORMALIZE_FAILED",
          "invalid_response");
      }
      candidates = sanitizeCandidates(parsed.candidates, limit);
    } catch (e) {
      const code = (e instanceof DOMException && e.name === "AbortError")
        ? "provider_timeout"
        : "provider_5xx";
      await logAiRequest({
        service,
        hash: aiHash,
        featureKey: AI_FEATURE_KEY,
        routeVersion: runtime.routeVersion,
        mode: runtime.mode,
        model: normalizeModelRef,
        attemptNo: 2,
        isFallback: normalizeModelRef.model !== researchModelRef.model,
        outcome: code === "provider_timeout" ? "timeout" : "provider_error",
        errorCode: code,
        latencyMs: Math.round(performance.now() - sw),
        inputTokens: null,
        outputTokens: null,
        creditConsumed: false,
        creditRefunded: false,
      });
      return await failRun("normalize", "TREND_NORMALIZE_FAILED", code);
    } finally {
      clearTimeout(timer);
    }
    const preview = candidates.slice(0, 3).map((c) => c.keyword).join(", ");
    console.log(`[trend-auto-update] requestId=${requestId} ` +
      `normalize_ms=${Math.round(performance.now() - sw)} model=${model} ` +
      `candidates=${candidates.length} candidatePreview=${preview}`);
  }

  // ---- Step 3: 保存（dryRun は書かない）----
  // ★ Provider 失敗時はここへ来ない（failRun で return 済み）。
  //   このコードは trend_keywords を delete しない。既存 active も落とさない。
  let inserted = 0, updated = 0, skipped = 0;
  const dbSw = performance.now();
  if (!dryRun && candidates.length > 0) {
    // 既存行を normalized_keyword でまとめて取得（複合キーは JS 側で照合）
    const keys = candidates.map((c) => c.normalizedKeyword);
    const { data: existingRows, error: exErr } = await service
      .from("trend_keywords")
      // supabase-js は select() が単一の文字列リテラルのときだけ
      // 行の型を推論できる（連結すると GenericStringError になる）。
      .select(
        "id, normalized_keyword, trend_type, season, target_gender, status, score",
      )
      .in("normalized_keyword", keys);
    if (exErr) {
      return await failRun("db_select", "TREND_NORMALIZE_FAILED", exErr.message);
    }
    const existing = (existingRows ?? []) as Record<string, unknown>[];
    const findExisting = (c: TrendCandidate) =>
      existing.find((r) =>
        r.normalized_keyword === c.normalizedKeyword &&
        r.trend_type === c.trendType &&
        r.season === c.season &&
        r.target_gender === c.targetGender
      );

    const nowIso = new Date().toISOString();
    for (const c of candidates) {
      const meta = {
        source: "auto",
        source_kind: "gemini_google_search",
        source_query: c.sourceQuery,
        source_urls: c.sourceUrls,
        evidence_summary: c.evidenceSummary,
        evidence_count: c.evidenceCount,
        last_seen_at: nowIso,
        auto_batch_id: runId,
      };
      const ex = findExisting(c);
      if (!ex) {
        // 新規 → 必ず candidate（自動で active にしない）
        const { error } = await service.from("trend_keywords").insert({
          keyword: c.keyword,
          normalized_keyword: c.normalizedKeyword,
          label_ja: c.keyword,
          trend_type: c.trendType,
          season: c.season,
          target_gender: c.targetGender,
          score: c.score,
          status: "candidate",
          ...meta,
        });
        if (error) skipped++;
        else inserted++;
        continue;
      }
      const status = String(ex.status);
      if (status === "candidate") {
        // 既存 candidate → メタと score を更新（status 維持）
        const { error } = await service.from("trend_keywords")
          .update({ score: c.score, ...meta }).eq("id", ex.id);
        if (error) skipped++;
        else updated++;
      } else if (status === "active") {
        // 既存 active → status は active のまま。score は大きい方を採用
        const newScore = Math.max(Number(ex.score ?? 0), c.score);
        const { error } = await service.from("trend_keywords")
          .update({ score: newScore, ...meta }).eq("id", ex.id);
        if (error) skipped++;
        else updated++;
      } else {
        // expired / rejected → 原則戻さない。明確な再流行のみ candidate へ
        if (c.score >= 85 && c.evidenceCount >= 3) {
          const { error } = await service.from("trend_keywords")
            .update({ status: "candidate", score: c.score, ...meta })
            .eq("id", ex.id);
          if (error) skipped++;
          else updated++;
        } else {
          skipped++;
        }
      }
    }
  }
  console.log(`[trend-auto-update] requestId=${requestId} ` +
    `db_ms=${Math.round(performance.now() - dbSw)} ` +
    `inserted=${inserted} updated=${updated} skipped=${skipped}`);

  // ---- Step 4: run 履歴を確定 ----
  await service.from("trend_update_runs").update({
    status: dryRun ? "dry_run" : "success",
    candidate_count: candidates.length,
    inserted_count: inserted,
    updated_count: updated,
    skipped_count: skipped,
    summary: {
      preview: candidates.slice(0, 10).map((c) => c.keyword),
      season,
    },
    finished_at: new Date().toISOString(),
  }).eq("id", runId);

  console.log(`[trend-auto-update] requestId=${requestId} success ` +
    `total_ms=${Math.round(performance.now() - t0)}`);

  return json({
    success: true,
    runId,
    period,
    candidateCount: candidates.length,
    insertedCount: inserted,
    updatedCount: updated,
    skippedCount: skipped,
    dryRun,
    ...(dryRun ? { candidates } : {}),
  });
});
