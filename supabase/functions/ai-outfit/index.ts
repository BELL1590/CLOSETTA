// =============================================================
// Edge Function: ai-outfit（AIコーデ提案MVP・Phase 5.31）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//    Verify JWT: ON。SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY /
//    （任意）GEMINI_API_KEY を Secrets に設定する。AI キーは Flutter に置かない。
//
// 処理フロー（§4-2 / Phase OPS-6 で Runtime Config を前段に追加）:
//  1. CORS/OPTIONS
//  2. JWT から本人特定（body の user_id は受け取らない）
//  3. Runtime Config 取得（get_ai_runtime_config）
//  4. disabled 判定（★Credit 消費・Provider 呼び出しより前）
//  5. requestId 必須（無ければ 400）
//  6. wardrobe_items / weather_cache を本人分だけ取得
//  7. アイテム < 3 なら 400 ITEM_NOT_ENOUGH（クレジット消費しない）
//  8. consume_ai_credit RPC（AI 呼び出し直前に 1 消費・1 リクエスト 1 回だけ）
//  9. 不足なら 402 INSUFFICIENT_CREDIT（AI を呼ばない・返却不要）
// 10. Primary 呼び出し → 出力検証 →（対象エラーのみ）Fallback 1 回
// 11. 全 Attempt 失敗時だけ refund_ai_credit して既存規則で返却
// 12. 安全な Request Log（Prompt / 画像 / 出力 / User ID / Item ID は保存しない）
// 13. 成功 → 結果 + balance_after を返す
//
// Phase OPS-6:
//  - AI Secret は Edge Secret のまま。DB / Ops へは保存しない。
//  - Runtime Config 取得失敗時は Env へ無条件 Fallback せず一時停止エラー。
//  - Provider 呼び出しは Primary + Fallback で最大 2 回。
//  - 401 / 403 では Fallback しない。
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

const MIN_ITEMS = 3;

// ---- Gemini エンドポイント設定（Secret 切り替え・Phase 5.31.3） ----
// Model は Phase OPS-6 で Runtime Config（DB）から解決する。
// GEMINI_API_VERSION のみ Secrets で上書き可能。
// API キーは絶対にログ・レスポンスへ出さない（URL 全体もログしない）。
function geminiEndpointConfig() {
  const apiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const apiVersion = Deno.env.get("GEMINI_API_VERSION") ?? "v1beta";
  return { apiKey, apiVersion };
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
const AI_FEATURE_KEY = "ai_outfit";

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

// ---- トレンド辞書（Phase 5.34B）----
// trend_keywords から active なトレンドを取得する。
// 失敗しても AI 機能は止めない（ログのみ・空配列で続行）。
// ※ ai-image-tagging にも同一仕様の実装がある（単一ファイル方針のため重複。要同期）。
interface TrendKeyword {
  labelJa: string;
  trendType: string;
  season: string;
  score: number;
}

async function fetchActiveTrendKeywords(params: {
  // deno-lint-ignore no-explicit-any
  supabaseAdmin: any;
  feature: string;
  limit?: number;
  season?: string | null;
}): Promise<TrendKeyword[]> {
  const { supabaseAdmin, feature, limit = 20, season = null } = params;
  try {
    const today = new Date().toISOString().slice(0, 10);
    let q = supabaseAdmin
      .from("trend_keywords")
      .select("label_ja, trend_type, season, score")
      .eq("status", "active")
      .lte("valid_from", today)
      .or(`valid_until.is.null,valid_until.gte.${today}`)
      .order("score", { ascending: false })
      .limit(limit);
    if (season) q = q.in("season", [season, "all"]);
    const { data, error } = await q;
    if (error) {
      console.error(`[trend-dictionary] fetch failed feature=${feature} ` +
        `reason=${error.message}`);
      return [];
    }
    const trends = ((data ?? []) as Record<string, unknown>[]).map((row) => ({
      labelJa: String(row.label_ja ?? ""),
      trendType: String(row.trend_type ?? "other"),
      season: String(row.season ?? "all"),
      score: Number(row.score ?? 0),
    })).filter((t) => t.labelJa.length > 0);
    console.log(`[trend-dictionary] feature=${feature} ` +
      `active_count=${trends.length}`);
    return trends;
  } catch (e) {
    console.error(`[trend-dictionary] fetch failed feature=${feature} ` +
      `reason=${e instanceof Error ? e.message : "unknown"}`);
    return [];
  }
}

// Gemini 応答テキストから JSON を取り出す（Phase 5.33・耐性処理）。
// フェンス除去 → trim → 直接 parse → { ... } 抽出で再 parse。失敗は null。
// ※ lib/core/utils/ai_json_extractor.dart（Dart版）と同一仕様。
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
  if (start >= 0 && end > start) {
    return tryParse(text.slice(start, end + 1));
  }
  return null;
}

const SYSTEM_INSTRUCTION =
  "あなたはCLOSETTAのファッションコーディネートAIです。ユーザーが登録した" +
  "クローゼットアイテムだけを使い、今日の天気・気温・季節・シーンに合うコーデを" +
  "提案します。重要ルール: 登録済み itemId 以外は絶対に使わない／存在しない服を" +
  "提案しない／EC商品・購入リンク・ブランド購入提案はしない／医療・体型・年齢・" +
  "性別を決めつけない／過度に断定しない／天気が無い場合は天気を断定しない／" +
  "寒暖差や雨の可能性は注意点に含める。出力は必ず指定 JSON のみ。";

interface OwnedItem {
  id: string;
  item_name: string;
  main_category: string;
  sub_category: string | null;
  color: string | null;
  brand: string | null;
  season: unknown;
  scene: unknown;
  memo: string | null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POSTのみ対応しています" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // 2) JWT から本人特定
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です" }, 401);

  const userScoped = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } =
    await userScoped.auth.getUser(jwt);
  const userId = userData?.user?.id;
  if (userError || !userId) return json({ error: "認証が必要です" }, 401);

  let body: { requestId?: string; scene?: string; note?: string } = {};
  try {
    body = await req.json();
  } catch (_) { /* 下で検証 */ }
  const requestId = (body.requestId ?? "").trim();

  const service = createClient(supabaseUrl, serviceKey);

  // 3) Runtime Config（Credit 消費・Provider 呼び出しより前）
  //    取得できないときは Env へ無条件 Fallback せず一時停止エラーを返す。
  const runtime = await loadAiRuntimeConfig(service, AI_FEATURE_KEY);
  if (!runtime) {
    return json(AI_TEMPORARILY_UNAVAILABLE, 503);
  }
  const hash = await aiRequestHash(
    AI_FEATURE_KEY,
    requestId || crypto.randomUUID(),
  );

  // 4) disabled 判定（★ Credit 消費・Provider 呼び出しより前）
  if (runtime.mode === "disabled") {
    await logAiRequest({
      service,
      hash,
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
    return json(AI_TEMPORARILY_UNAVAILABLE, 503);
  }

  // 5) 入力検証
  if (!requestId || requestId.length > 128) {
    return json(
      { success: false, code: "VALIDATION_ERROR", error: "requestId が必要です" },
      400,
    );
  }
  const scene = (typeof body.scene === "string" && body.scene.trim())
    ? body.scene.trim().slice(0, 40)
    : "普段着";
  const note = (typeof body.note === "string") ? body.note.trim().slice(0, 200) : "";

  // 6) 本人の wardrobe を取得（RLS で本人分のみ）
  const { data: itemsData, error: itemsErr } = await userScoped
    .from("wardrobe_items")
    .select(
      "id, item_name, main_category, sub_category, color, brand, season, scene, memo",
    )
    .eq("is_archived", false)
    .eq("ownership_status", "owned");
  if (itemsErr) {
    return json({ success: false, error: `アイテム取得に失敗しました` }, 500);
  }
  const owned = (itemsData ?? []) as OwnedItem[];

  // 7) アイテム不足（クレジットは消費しない）
  if (owned.length < MIN_ITEMS) {
    return json({
      success: false,
      code: "ITEM_NOT_ENOUGH",
      message: "AIコーデを作るには、もう少しアイテム登録が必要です",
      required: MIN_ITEMS,
      current: owned.length,
    }, 400);
  }
  const ownedIds = new Set(owned.map((i) => i.id));

  // 天気（任意・weather_cache から最新を1件）
  const { data: wx } = await userScoped
    .from("weather_cache")
    .select(
      "prefecture, city, current_temp_c, max_temp_c, min_temp_c, condition_text, daily_chance_of_rain, fetched_at",
    )
    .order("fetched_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  // 8) クレジット消費（AI 呼び出し直前・1 リクエスト 1 回だけ）
  //    ★ Fallback では追加消費しない。
  const { data: consumeData, error: consumeErr } = await service.rpc(
    "consume_ai_credit",
    { p_user_id: userId, p_request_id: requestId, p_feature: "ai_outfit" },
  );
  if (consumeErr) {
    console.error("consume_ai_credit failed:", consumeErr.message);
    return json({ success: false, error: "クレジット処理に失敗しました" }, 500);
  }
  const consume = (consumeData ?? {}) as Record<string, unknown>;
  // 9) 残高不足（AI を呼ばない・返却不要）
  if (consume.ok !== true) {
    await logAiRequest({
      service,
      hash,
      featureKey: AI_FEATURE_KEY,
      routeVersion: runtime.routeVersion,
      mode: runtime.mode,
      model: null,
      attemptNo: 1,
      isFallback: false,
      outcome: "credit_insufficient",
      errorCode: "credit_insufficient",
      latencyMs: null,
      inputTokens: null,
      outputTokens: null,
      creditConsumed: false,
      creditRefunded: false,
    });
    return json({
      success: false,
      code: "INSUFFICIENT_CREDIT",
      message: "AIクレジットが不足しています",
    }, 402);
  }
  const balanceAfter = (consume.balanceAfter as number | null) ?? null;

  // 返却ヘルパ（結果をログに残す。API キー等は出さない）
  const refund = async (reason: string): Promise<boolean> => {
    const { error: refundErr } = await service.rpc("refund_ai_credit", {
      p_user_id: userId,
      p_request_id: requestId,
      p_reason: reason,
    });
    const ok = !refundErr;
    console.log(`[ai-outfit] reason=${reason} ` +
      `refundAttempted=true refundSucceeded=${ok}`);
    return ok;
  };

  // active トレンド取得（Phase 5.34B・失敗しても本体は止めない）
  const trends = await fetchActiveTrendKeywords({
    supabaseAdmin: service,
    feature: "ai_outfit",
  });

  const endpoint = geminiEndpointConfig();
  const userPrompt = buildUserPrompt(owned, wx, scene, note, trends);

  // mock モード、または API キー未設定なら Provider を呼ばない。
  if (runtime.mode === "mock" || !endpoint.apiKey) {
    const mock = validateAndFilter(
      buildMockOutfit(owned, wx, scene),
      ownedIds,
      owned,
    );
    await logAiRequest({
      service,
      hash,
      featureKey: AI_FEATURE_KEY,
      routeVersion: runtime.routeVersion,
      mode: "mock",
      model: null,
      attemptNo: 1,
      isFallback: false,
      outcome: mock ? "mock_success" : "invalid_response",
      errorCode: mock ? null : "invalid_response",
      latencyMs: null,
      inputTokens: null,
      outputTokens: null,
      creditConsumed: true,
      creditRefunded: mock ? false : true,
    });
    if (!mock) {
      await refund("ai_invalid_items");
      return json({
        success: false,
        code: "AI_INVALID_RESPONSE",
        message: "AIコーデの作成に失敗しました",
      }, 422);
    }
    return json({
      success: true,
      request_id: requestId,
      balance_after: balanceAfter,
      already_processed: consume.alreadyProcessed === true,
      ...mock,
    });
  }

  // 10) Primary → 必要時 Fallback（合計最大 2 Attempt）
  const plan = planAiAttempts(runtime);
  if (plan.length === 0) {
    await refund("ai_route_unavailable");
    return json(AI_TEMPORARILY_UNAVAILABLE, 503);
  }

  let lastError: AiAttemptError = new AiAttemptError("provider_error");
  for (let i = 0; i < plan.length; i++) {
    const attempt = plan[i];
    const attemptNo = i + 1;
    const startedAt = Date.now();
    try {
      const { json: aiJson, tokens } = await callGeminiOutfit({
        endpoint,
        model: attempt.model,
        timeoutMs: runtime.timeoutMs,
        userPrompt,
      });
      // 11) 出力検証（登録外 item_id は除外。有効 0 なら Attempt 失敗扱い）
      const result = validateAndFilter(aiJson, ownedIds, owned);
      if (!result) throw new AiAttemptError("invalid_response");

      await logAiRequest({
        service,
        hash,
        featureKey: AI_FEATURE_KEY,
        routeVersion: runtime.routeVersion,
        mode: runtime.mode,
        model: attempt.model,
        attemptNo,
        isFallback: attempt.isFallback,
        outcome: attempt.isFallback ? "fallback_success" : "success",
        errorCode: null,
        latencyMs: Date.now() - startedAt,
        inputTokens: tokens.input,
        outputTokens: tokens.output,
        creditConsumed: true,
        creditRefunded: false,
      });

      // Primary 失敗 → Fallback 成功なら Credit は返却しない。
      return json({
        success: true,
        request_id: requestId,
        balance_after: balanceAfter,
        already_processed: consume.alreadyProcessed === true,
        ...result,
      });
    } catch (e) {
      lastError = e instanceof AiAttemptError
        ? e
        : new AiAttemptError("internal_error");
      const isLast = i === plan.length - 1 || !lastError.fallbackEligible;
      await logAiRequest({
        service,
        hash,
        featureKey: AI_FEATURE_KEY,
        routeVersion: runtime.routeVersion,
        mode: runtime.mode,
        model: attempt.model,
        attemptNo,
        isFallback: attempt.isFallback,
        outcome: attempt.isFallback
          ? "fallback_failed"
          : (lastError.errorCode === "provider_timeout"
            ? "timeout"
            : (lastError.errorCode === "invalid_response"
              ? "invalid_response"
              : "provider_error")),
        errorCode: lastError.errorCode,
        latencyMs: Date.now() - startedAt,
        inputTokens: null,
        outputTokens: null,
        creditConsumed: true,
        creditRefunded: isLast,
      });
      // 401 / 403 などは Fallback せず即終了する（§8）。
      if (!lastError.fallbackEligible) break;
    }
  }

  // 12) 全 Attempt 失敗 → Credit 返却 → 既存規則で返却
  await refund(lastError.errorCode);
  if (lastError.errorCode === "provider_timeout") {
    return json({
      success: false,
      code: "AI_TIMEOUT",
      message: "AI処理に時間がかかっています。もう一度お試しください。",
    }, 504);
  }
  if (lastError.errorCode === "invalid_response") {
    return json({
      success: false,
      code: "AI_INVALID_RESPONSE",
      message: "AIコーデの作成に失敗しました",
    }, 422);
  }
  return json({
    success: false,
    code: "AI_PROVIDER_ERROR",
    message: "AI処理を完了できませんでした。時間をおいて再度お試しください。",
  }, 502);
});

// ---- Provider 呼び出し（Gemini。Model は Runtime Config から渡される） ----
async function callGeminiOutfit(params: {
  endpoint: { apiKey: string; apiVersion: string };
  model: AiModelRef;
  timeoutMs: number;
  userPrompt: string;
}): Promise<{
  json: Record<string, unknown>;
  tokens: { input: number | null; output: number | null };
}> {
  const { endpoint, model, timeoutMs, userPrompt } = params;
  const modelPath = model.model.startsWith("models/")
    ? model.model
    : `models/${model.model}`;
  // キーを含む URL はログに出さない（provider/model/version のみログ可）
  console.log(`[ai-provider] provider=${model.provider} model=${model.model} ` +
    `apiVersion=${endpoint.apiVersion} feature=ai_outfit`);
  const url = `https://generativelanguage.googleapis.com/${endpoint.apiVersion}/` +
    `${modelPath}:generateContent?key=${endpoint.apiKey}`;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  let res: Response;
  try {
    res = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      signal: controller.signal,
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: SYSTEM_INSTRUCTION }] },
        contents: [{ role: "user", parts: [{ text: userPrompt }] }],
        generationConfig: {
          temperature: 0.7,
          responseMimeType: "application/json",
        },
      }),
    });
  } catch (e) {
    if (e instanceof DOMException && e.name === "AbortError") {
      throw new AiAttemptError("provider_timeout");
    }
    throw new AiAttemptError("provider_5xx");
  } finally {
    clearTimeout(timer);
  }

  if (!res.ok) {
    throw new AiAttemptError(providerErrorCode(res.status));
  }
  const data = await res.json() as Record<string, unknown>;
  const tokens = usageTokens(data);
  // deno-lint-ignore no-explicit-any
  const text: string =
    (data as any)?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
  if (!text) throw new AiAttemptError("empty_response");
  const parsed = extractJson(text);
  if (!parsed) {
    // AI 出力本文はログへ保存しない（長さのみ）。
    console.error(`[ai-outfit] parse failed model=${model.model} ` +
      `responseLength=${text.length}`);
    throw new AiAttemptError("invalid_response");
  }
  return { json: parsed, tokens };
}

function buildUserPrompt(
  owned: OwnedItem[],
  wx: Record<string, unknown> | null,
  scene: string,
  note: string,
  trends: TrendKeyword[] = [],
): string {
  const itemLines = owned.map((i) =>
    `- itemId:${i.id} / ${i.item_name} / ${i.main_category}` +
    `${i.sub_category ? "/" + i.sub_category : ""}` +
    `${i.color ? " 色:" + i.color : ""}`
  ).join("\n");
  const wxLine = wx
    ? `天気: ${wx.prefecture ?? ""}${wx.city ?? ""} ${wx.condition_text ?? ""} ` +
      `気温 現在${wx.current_temp_c ?? "?"}℃ / 最高${wx.max_temp_c ?? "?"}℃ / ` +
      `最低${wx.min_temp_c ?? "?"}℃ / 降水${wx.daily_chance_of_rain ?? "?"}%`
    : "天気: 情報なし（季節と手持ちで判断）";
  // トレンド節（Phase 5.34B・0件なら出さない）
  const trendSection = trends.length === 0 ? "" : [
    "",
    "現在のトレンド候補:",
    ...trends.map((t) => `- ${t.labelJa}`),
    "使い方:",
    "- ユーザーの手持ち服に合う場合のみ、自然な提案文に反映する。",
    "- トレンドを優先しすぎず、天気・季節・シーン・ユーザーの所有アイテムを優先する。",
    "- ユーザーが持っていない服の購入誘導はしない。",
  ].join("\n");
  return [
    `シーン: ${scene}`,
    note ? `メモ: ${note}` : "",
    wxLine,
    "登録アイテム（この itemId 以外は使わない）:",
    itemLines,
    trendSection,
    "",
    "次の JSON のみを返してください:",
    '{"title":string,"summary":string,"selectedItemIds":string[],',
    '"items":[{"itemId":string,"role":string,"reason":string}],',
    '"weatherReason":string,"stylingTips":string[],',
    '"alternatives":[{"replaceItemId":string,"alternativeItemId":string,"reason":string}],',
    '"caution":string,"confidence":number}',
  ].filter(Boolean).join("\n");
}

// ---- item_id 検証・登録外除外 → Flutter が読む snake_case へ整形 ----
function validateAndFilter(
  ai: Record<string, unknown>,
  ownedIds: Set<string>,
  owned: OwnedItem[],
): Record<string, unknown> | null {
  const rawItems = Array.isArray(ai.items) ? ai.items : [];
  const items = rawItems
    .filter((x): x is Record<string, unknown> => !!x && typeof x === "object")
    .map((x) => ({
      item_id: String(x.itemId ?? x.item_id ?? ""),
      role: String(x.role ?? ""),
      reason: String(x.reason ?? ""),
    }))
    .filter((x) => ownedIds.has(x.item_id));

  if (items.length === 0) return null; // 登録外だけ → 失敗扱い

  const selectedItemIds = items.map((i) => i.item_id);

  const rawAlts = Array.isArray(ai.alternatives) ? ai.alternatives : [];
  const alternatives = rawAlts
    .filter((x): x is Record<string, unknown> => !!x && typeof x === "object")
    .map((x) => ({
      replace_item_id: String(x.replaceItemId ?? ""),
      alternative_item_id: String(x.alternativeItemId ?? ""),
      reason: String(x.reason ?? ""),
    }))
    // 代替も両方登録済みの item_id のみ許可
    .filter((x) =>
      ownedIds.has(x.replace_item_id) && ownedIds.has(x.alternative_item_id)
    );

  const tips = Array.isArray(ai.stylingTips)
    ? ai.stylingTips.map((t) => String(t)).filter(Boolean)
    : [];
  const confidence = typeof ai.confidence === "number"
    ? Math.max(0, Math.min(1, ai.confidence))
    : 0.8;

  return {
    // 既存 Flutter AiOutfitResult.fromMap が読むキー
    outfit_title: String(ai.title ?? "今日のおすすめコーデ"),
    weather_summary: String(ai.summary ?? ""),
    items,
    weather_point: String(ai.weatherReason ?? ""),
    style_comment: tips.join(" / "),
    caution: String(ai.caution ?? ""),
    score: Math.round(confidence * 100),
    // 追加情報（将来拡張・docs 用）
    selected_item_ids: selectedItemIds,
    styling_tips: tips,
    alternatives,
    confidence,
  };
}

// ---- モック（GEMINI_API_KEY 未設定時・手持ちから簡易コーデ） ----
function buildMockOutfit(
  owned: OwnedItem[],
  wx: Record<string, unknown> | null,
  scene: string,
): Record<string, unknown> {
  const rain = ((wx?.daily_chance_of_rain as number) ?? 0) >= 50 ||
    String(wx?.condition_text ?? "").includes("雨");
  const pick = (pred: (i: OwnedItem) => boolean) => owned.find(pred);
  const selected: OwnedItem[] = [];
  const push = (i?: OwnedItem) => {
    if (i && !selected.includes(i)) selected.push(i);
  };
  push(pick((i) => i.main_category === "トップス"));
  push(pick((i) => i.main_category === "ボトムス"));
  push(pick((i) => i.main_category === "靴"));
  push(pick((i) => i.main_category === "バッグ"));
  if (selected.length < 3) {
    for (const i of owned) push(i);
  }
  const three = selected.slice(0, Math.max(3, selected.length));
  return {
    title: `${rain ? "雨の日の" : ""}${scene}コーデ`,
    summary: wx?.condition_text ? `今日は${wx.condition_text}の予報です。` : "",
    selectedItemIds: three.map((i) => i.id),
    items: three.map((i) => ({
      itemId: i.id,
      role: i.main_category,
      reason: "手持ちアイテムから選びました。",
    })),
    weatherReason: rain
      ? "雨予報なので濡れにくい組み合わせを優先しました。"
      : "今日の気温に合わせて選びました。",
    stylingTips: ["落ち着いた配色でまとめました。"],
    alternatives: [],
    caution: rain ? "裾の長いボトムスは汚れやすいので注意してください。" : "",
    confidence: 0.8,
  };
}
