// =============================================================
// Edge Function: ai-image-tagging（AI画像タグ付けMVP・Phase 5.32）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。Verify JWT: ON。
//
// 服の画像から登録候補（カテゴリ/サブカテゴリ/色/季節/シーン/名前/メモ）を
// Gemini Vision で推定する「登録補助AI」。
//  - AIクレジットは消費しない（consume/refund は使わない）
//  - 利用記録は feature_usage_logs（feature_name=image_tagging・監査/費用用）
//  - 上限: Free 30 / Premium 1000。判定は「現在の登録アイテム数」で行う
//    （累計利用回数では判定しない。削除で枠が空けば再利用できる）
//  - mode=edit（本人所有の既存アイテム再解析）は上限判定をスキップする。
//    所有確認は Edge 側で必須（他人/未存在/アーカイブ済みは 403 で拒否）。
//  - 自動保存しない（候補を返すだけ。反映はユーザー確認後に Flutter 側）
//  - APIキー・base64画像・signed URL はログに出さない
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

const FEATURE = "image_tagging";
const FREE_LIMIT = 30; // クローゼット登録上限と同数
const PREMIUM_LIMIT = 1000;
const MAX_IMAGE_BYTES = 1024 * 1024; // decode 後 1MB
const ALLOWED_MIME = ["image/jpeg", "image/png", "image/webp"];

// ---- Gemini エンドポイント設定（Phase OPS-6 で Model は Runtime Config から）----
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
const AI_FEATURE_KEY = "image_tagging";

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

// ---- Taxonomy（Flutter 側 WardrobeTaxonomy / AppConstants と揃える）----
const CATEGORIES = [
  "トップス", "ボトムス", "ワンピース", "アウター", "靴",
  "バッグ", "小物", "雨具", "防寒具", "その他",
];
// カテゴリ別サブカテゴリ（Flutter 側 wardrobe_taxonomy.dart の DB 保存値と同一。
// AI にはこの一覧から選ばせ、一覧外はサーバー側で null に正規化する）。
const SUB_CATEGORIES: Record<string, string[]> = {
  "トップス": ["Tシャツ", "カットソー", "シャツ", "ブラウス", "ニット",
    "カーディガン", "スウェット", "パーカー", "キャミソール", "タンクトップ",
    "ベスト", "その他トップス"],
  "ボトムス": ["デニム", "パンツ", "スラックス", "ショートパンツ", "スカート",
    "ロングスカート", "レギンス", "その他ボトムス"],
  "ワンピース": ["ワンピース", "シャツワンピース", "ニットワンピース",
    "キャミワンピース", "ジャンパースカート", "ドレス", "その他ワンピース"],
  "アウター": ["ジャケット", "コート", "トレンチコート", "ダウン", "ブルゾン",
    "カーディガン", "ジレ", "その他アウター"],
  "靴": ["スニーカー", "パンプス", "サンダル", "ブーツ", "ローファー",
    "フラットシューズ", "ヒール", "その他シューズ"],
  "バッグ": ["ハンドバッグ", "ショルダーバッグ", "トートバッグ", "リュック",
    "クラッチバッグ", "ミニバッグ", "その他バッグ"],
  "小物": ["帽子", "マフラー", "ストール", "ベルト", "財布", "時計", "メガネ",
    "サングラス", "アクセサリー", "ヘアアクセサリー", "その他小物"],
  "雨具": ["折りたたみ傘", "レインコート", "レインシューズ", "その他雨具"],
  "防寒具": ["マフラー", "手袋", "ニット帽", "ヒートインナー", "その他防寒具"],
  "その他": ["その他"],
};

// AI が返した subCategory を taxonomy の DB 保存値へ正規化する。
// 一覧外は部分一致で救済（例: ニットセーター → ニット）し、無理なら null。
function normalizeSubCategory(category: string, sub: unknown): string | null {
  if (sub == null) return null;
  const value = String(sub).trim().slice(0, 40);
  if (!value) return null;
  const allowed = SUB_CATEGORIES[category] ?? [];
  if (allowed.includes(value)) return value;
  const hit = allowed.find((s) =>
    !s.startsWith("その他") && (value.includes(s) || s.includes(value)));
  if (hit) return hit;
  console.log(
    `[ai-image-tagging] subCategory rejected category=${category} subCategory=${value}`,
  );
  return null;
}
const COLORS = [
  "白", "黒", "グレー", "ベージュ", "ブラウン", "ネイビー", "ブルー",
  "レッド", "ピンク", "グリーン", "イエロー", "オレンジ", "パープル",
  "シルバー", "ゴールド", "その他",
];
const SEASONS = ["春", "夏", "秋", "冬", "オールシーズン"];
// アプリの登録フォームのシーン選択肢（AppConstants.scenes）
const SCENES = ["通勤", "通学", "休日", "デート", "旅行", "面接", "イベント"];

// 表記ゆれの一次正規化
const COLOR_ALIASES: Record<string, string> = {
  "ホワイト": "白", "ブラック": "黒", "灰色": "グレー", "紺": "ネイビー",
  "青": "ブルー", "赤": "レッド", "桃色": "ピンク", "緑": "グリーン",
  "黄色": "イエロー", "紫": "パープル", "茶色": "ブラウン", "茶": "ブラウン",
};
const SCENE_ALIASES: Record<string, string> = {
  "仕事": "通勤", "ビジネス": "通勤", "オフィス": "通勤",
  "普段着": "休日", "おでかけ": "休日", "カジュアル": "休日",
  "フォーマル": "面接", "学校": "通学",
};

function normList(
  raw: unknown, allowed: string[], aliases: Record<string, string>,
): string[] {
  if (!Array.isArray(raw)) return [];
  const out: string[] = [];
  for (const v of raw) {
    const s = String(v).trim();
    const mapped = aliases[s] ?? s;
    if (allowed.includes(mapped) && !out.includes(mapped)) out.push(mapped);
  }
  return out;
}

const SYSTEM_INSTRUCTION =
  "あなたはCLOSETTAの服登録補助AIです。ユーザーが選んだ服の画像を見て、" +
  "クローゼット登録に使う候補をJSONで返します。ルール: JSONのみ返す／" +
  "Markdown、説明文、コードブロックは禁止／キーは必ずダブルクォート付き／" +
  "分からない項目は空配列またはnull／" +
  "ブランド名を断定しない／価格を推定しない／購入先を提案しない／" +
  "人物・体型・年齢・性別を推測しない／画像内の服そのものだけを対象にする／" +
  "背景や人物について説明しない。";

// Gemini の返却形式を固定する responseSchema（responseMimeType と併用）。
// trendTags は active トレンドがある場合のみ enum 付きで追加する
// （Gemini schema は空 enum を受け付けないため 0 件時は項目ごと省略）。
function buildResponseSchema(trendLabels: string[]) {
  const properties: Record<string, unknown> = {
    name: { type: "STRING", nullable: true },
    category: { type: "STRING", enum: CATEGORIES },
    subCategory: { type: "STRING", nullable: true },
    colors: { type: "ARRAY", items: { type: "STRING", enum: COLORS } },
    seasons: { type: "ARRAY", items: { type: "STRING", enum: SEASONS } },
    scenes: { type: "ARRAY", items: { type: "STRING", enum: SCENES } },
    memo: { type: "STRING", nullable: true },
    confidence: {
      type: "OBJECT",
      properties: {
        category: { type: "NUMBER" },
        subCategory: { type: "NUMBER" },
        color: { type: "NUMBER" },
        season: { type: "NUMBER" },
        scene: { type: "NUMBER" },
      },
    },
    warnings: { type: "ARRAY", items: { type: "STRING" } },
  };
  if (trendLabels.length > 0) {
    properties.trendTags = {
      type: "ARRAY",
      items: { type: "STRING", enum: trendLabels },
    };
  }
  return { type: "OBJECT", properties, required: ["category"] };
}

// ---- トレンド辞書（Phase 5.34B）----
// trend_keywords から active なトレンドを取得する。
// 失敗しても AI 機能は止めない（ログのみ・空配列で続行）。
// ※ ai-outfit にも同一仕様の実装がある（単一ファイル方針のため重複。要同期）。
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

// トレンド候補のプロンプト節を組み立てる（0件なら空文字）。
function buildTrendPromptSection(trends: TrendKeyword[]): string {
  if (trends.length === 0) return "";
  const lines = trends.map((t) =>
    `- ${t.labelJa} | type=${t.trendType} | season=${t.season} | score=${t.score}`
  ).join("\n");
  return "\n現在のトレンド候補:\n" + lines + "\n" +
    "ルール:\n" +
    "- 画像から明確に判断できる場合のみ trendTags に含める。\n" +
    "- 無理にトレンドタグを付けない。該当しなければ空配列でよい。\n" +
    "- trendTags は上記候補の名称のみ使用する。\n" +
    "- 候補にないトレンド名は返さない。\n";
}

// ---- Gemini 応答テキストから JSON を取り出す（Phase 5.33・耐性処理）----
// コードフェンス（```json / ```）除去 → trim → 直接 parse →
// 失敗したら最初の { から最後の } までを抽出して再 parse。失敗は null。
// ※ Flutter 側 lib/core/utils/ai_json_extractor.dart が同一仕様の
//    リファレンス実装（テスト対象）。変更時は両方を同期させること。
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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POSTのみ対応しています" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // ---- 段階別パフォーマンス計測（Phase 5.33）----
  // ※ 画像base64 / JWT / APIキー / service_role / 個人情報は出力しない。
  const t0 = performance.now();
  const mark = () => performance.now();
  const r = (ms: number) => Math.round(ms);
  let authMs = 0, planMs = 0, countMs = 0, insertMs = 0;
  let geminiMs = 0, parseMs = 0;
  // 段階別の内訳を1行で出す（requestId 単位・秘密情報なし）。
  const logPerf = (model: string, outcome: string) => {
    console.log(
      `[perf][ai-image-tagging] requestId=${requestId} mode=${mode} ` +
        `model=${model} outcome=${outcome} auth_ms=${r(authMs)} ` +
        `plan_usage_ms=${r(planMs + countMs)} usage_count_ms=${r(countMs)} ` +
        `usage_insert_ms=${r(insertMs)} gemini_ms=${r(geminiMs)} ` +
        `parse_ms=${r(parseMs)} total_ms=${r(performance.now() - t0)}`,
    );
  };

  // 1) JWT から本人を特定
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);

  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const authStart = mark();
  const { data: userData, error: userError } =
    await authClient.auth.getUser(jwt);
  authMs = mark() - authStart;
  const userId = userData?.user?.id;
  if (userError || !userId) {
    return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);
  }

  let body: {
    requestId?: string;
    imageBase64?: string;
    mimeType?: string;
    mode?: string;
    itemId?: string;
    context?: { source?: string };
  } = {};
  try {
    body = await req.json();
  } catch (_) { /* 下で 400 */ }
  const requestId = (body.requestId ?? "").trim();

  const service = createClient(supabaseUrl, serviceKey);

  // 2) Runtime Config（★ 画像を Provider へ送るより前）
  //    取得できないときは Env へ無条件 Fallback せず一時停止エラーを返す。
  const runtime = await loadAiRuntimeConfig(service, AI_FEATURE_KEY);
  if (!runtime) {
    return json(AI_TEMPORARILY_UNAVAILABLE, 503);
  }
  const aiHash = await aiRequestHash(
    AI_FEATURE_KEY,
    requestId || crypto.randomUUID(),
  );

  // 2.5) disabled 判定（★ 画像を Provider へ送らない・利用記録もしない）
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
    return json(AI_TEMPORARILY_UNAVAILABLE, 503);
  }

  // 3) 入力検証（画像・キーはログに出さない）
  if (!requestId || requestId.length > 128) {
    return json(
      { success: false, code: "INVALID_REQUEST", error: "requestId が必要です" },
      400,
    );
  }
  // 新規登録 / 編集の区別（後方互換: 未指定は create / null）。
  const mode = body.mode === "edit" ? "edit" : "create";
  const itemId =
    typeof body.itemId === "string" && body.itemId.trim().length > 0
      ? body.itemId.trim().slice(0, 64)
      : null;
  const mimeType = (body.mimeType ?? "").trim().toLowerCase();
  if (!ALLOWED_MIME.includes(mimeType)) {
    return json({
      success: false,
      code: "UNSUPPORTED_IMAGE_TYPE",
      message: "対応していない画像形式です（jpeg/png/webp）",
    }, 415);
  }
  const imageBase64 = (body.imageBase64 ?? "").trim();
  if (!imageBase64) {
    return json(
      { success: false, code: "INVALID_REQUEST", error: "imageBase64 が必要です" },
      400,
    );
  }
  // base64 長からデコード後サイズを概算（padding 誤差は許容）
  const approxBytes = Math.floor(imageBase64.length * 3 / 4);
  if (approxBytes > MAX_IMAGE_BYTES) {
    return json({
      success: false,
      code: "IMAGE_TOO_LARGE",
      message: "画像が大きすぎます（1MB以下にしてください）",
    }, 413);
  }
  const source =
    (body.context?.source ?? "wardrobe_item_form").toString().slice(0, 64);

  // 4) plan と「現在の登録アイテム数」で上限判定（Hotfix）。
  //    累計利用回数（feature_usage_logs）ではなく wardrobe_items の現在件数で判定するため、
  //    アイテムを削除して枠が空けば AI 入力補助を再度使える。
  const planStart = mark();
  const { data: userRow } = await service
    .from("users").select("plan").eq("id", userId).maybeSingle();
  planMs = mark() - planStart;
  const plan = (userRow?.plan as string) ?? "free";
  const limit = plan === "premium" ? PREMIUM_LIMIT : FREE_LIMIT;

  // mode=edit は「本人所有の既存アイテムの再解析」なので、上限判定をスキップする。
  // ただし所有確認は必ず Edge 側で行う（他人/存在しない/アーカイブ済みは拒否）。
  let editAllowed = false;
  if (mode === "edit") {
    if (!itemId) {
      return json({
        success: false,
        code: "IMAGE_TAGGING_ITEM_NOT_OWNED",
        message: "このアイテムを編集できません。",
      }, 403);
    }
    const { data: ownRow, error: ownErr } = await service
      .from("wardrobe_items")
      .select("id")
      .eq("id", itemId)
      .eq("user_id", userId)
      .eq("is_archived", false)
      .maybeSingle();
    if (ownErr) {
      console.error("[ai-image-tagging] ownership check failed:", ownErr.message);
      return json({ success: false, code: "INTERNAL_ERROR" }, 500);
    }
    if (!ownRow) {
      return json({
        success: false,
        code: "IMAGE_TAGGING_ITEM_NOT_OWNED",
        message: "このアイテムを編集できません。",
      }, 403);
    }
    editAllowed = true;
  }

  // 現在の登録アイテム数（アーカイブ済みは除外＝アプリの登録枠と同じ数え方）。
  // create 時のみ上限判定（edit で本人所有が確認できた場合はスキップ）。
  const countStart = mark();
  const { count, error: countErr } = await service
    .from("wardrobe_items")
    .select("*", { count: "exact", head: true })
    .eq("user_id", userId)
    .eq("is_archived", false);
  countMs = mark() - countStart;
  if (countErr) {
    console.error("[ai-image-tagging] item count failed:", countErr.message);
    return json({ success: false, code: "INTERNAL_ERROR" }, 500);
  }
  const used = count ?? 0;
  if (!editAllowed && used >= limit) {
    return json({
      success: false,
      code: "IMAGE_TAGGING_ITEM_LIMIT_REACHED",
      message:
        "登録できるアイテム数の上限に達しています。不要なアイテムを削除すると再度使えます。",
      usage: { used, limit },
    }, 402);
  }

  // 5) AI API 呼び出し「開始時」に利用記録（失敗でも費用が発生しうるため）
  const insertStart = mark();
  const { error: logErr } = await service.from("feature_usage_logs").insert({
    user_id: userId,
    feature_name: FEATURE,
    credit_cost: 0, // クレジット非消費
    credit_source: source,
    success: true,
  });
  insertMs = mark() - insertStart;
  if (logErr) {
    console.error("[ai-image-tagging] usage log failed:", logErr.message);
    return json({ success: false, code: "INTERNAL_ERROR" }, 500);
  }
  const usedNow = used + 1;

  // 5.5) active トレンド取得（Phase 5.34B・失敗しても本体は止めない）
  const trends = await fetchActiveTrendKeywords({
    supabaseAdmin: service,
    feature: FEATURE,
  });
  const trendLabels = trends.map((t) => t.labelJa);

  // 6) Provider 呼び出し（Model は Runtime Config。Primary → 必要時 Fallback）
  //    image_tagging は image_input Capability を持つ Model のみ使う。
  const endpoint = geminiEndpointConfig();
  const promptText = "この服の登録候補を次のJSONのみで返してください。" +
    "JSONのみ。Markdown、説明文、コードブロックは禁止。" +
    "キーは必ずダブルクォート付き。 " +
    `{"name":string|null,"category":${JSON.stringify(CATEGORIES)}のいずれか,` +
    `"subCategory":categoryに対応する次の一覧から必ず選ぶ（該当なしはnull）` +
    `${JSON.stringify(SUB_CATEGORIES)},` +
    `"colors":${JSON.stringify(COLORS)}から選ぶ配列,` +
    `"seasons":${JSON.stringify(SEASONS)}から選ぶ配列,` +
    `"scenes":${JSON.stringify(SCENES)}から選ぶ配列,` +
    '"memo":string|null,"trendTags":string[],' +
    '"confidence":{"category":number,"subCategory":number,' +
    '"color":number,"season":number,"scene":number},"warnings":string[]}' +
    buildTrendPromptSection(trends);

  let ai: Record<string, unknown>;
  let usedModelKey = "-";

  // mock モード、または API キー未設定なら画像を Provider へ送らない。
  if (runtime.mode === "mock" || !endpoint.apiKey) {
    ai = {
      name: "アイテム",
      category: "トップス",
      colors: ["白"],
      seasons: ["オールシーズン"],
      scenes: ["休日"],
      memo: "（モック候補）内容を確認して修正してください",
      confidence: { category: 0.5 },
      warnings: ["現在はモック候補です。内容を確認して修正してください"],
    };
    usedModelKey = "mock";
    await logAiRequest({
      service,
      hash: aiHash,
      featureKey: AI_FEATURE_KEY,
      routeVersion: runtime.routeVersion,
      mode: "mock",
      model: null,
      attemptNo: 1,
      isFallback: false,
      outcome: "mock_success",
      errorCode: null,
      latencyMs: null,
      inputTokens: null,
      outputTokens: null,
      creditConsumed: false,
      creditRefunded: false,
    });
  } else {
    const plan2 = planAiAttempts(runtime, "image_input");
    if (plan2.length === 0) {
      // image_input を持つ Model が無い Route では画像を送らない。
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
        errorCode: "model_missing_image_input",
        latencyMs: null,
        inputTokens: null,
        outputTokens: null,
        creditConsumed: false,
        creditRefunded: false,
      });
      logPerf("-", "route_unavailable");
      return json(AI_TEMPORARILY_UNAVAILABLE, 503);
    }

    let resolved: Record<string, unknown> | null = null;
    let lastError: AiAttemptError = new AiAttemptError("provider_error");

    for (let i = 0; i < plan2.length; i++) {
      const attempt = plan2[i];
      const attemptNo = i + 1;
      usedModelKey = attempt.model.model;
      const geminiStart = mark();
      try {
        const { json: parsed, tokens, parseMs: pm } = await callGeminiTagging({
          endpoint,
          model: attempt.model,
          timeoutMs: runtime.timeoutMs,
          mimeType,
          imageBase64,
          promptText,
          trendLabels,
          requestId,
        });
        geminiMs = mark() - geminiStart;
        parseMs = pm;
        resolved = parsed;
        await logAiRequest({
          service,
          hash: aiHash,
          featureKey: AI_FEATURE_KEY,
          routeVersion: runtime.routeVersion,
          mode: runtime.mode,
          model: attempt.model,
          attemptNo,
          isFallback: attempt.isFallback,
          outcome: attempt.isFallback ? "fallback_success" : "success",
          errorCode: null,
          latencyMs: Math.round(geminiMs),
          inputTokens: tokens.input,
          outputTokens: tokens.output,
          creditConsumed: false,
          creditRefunded: false,
        });
        break;
      } catch (e) {
        geminiMs = mark() - geminiStart;
        lastError = e instanceof AiAttemptError
          ? e
          : new AiAttemptError("internal_error");
        await logAiRequest({
          service,
          hash: aiHash,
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
          latencyMs: Math.round(geminiMs),
          inputTokens: null,
          outputTokens: null,
          creditConsumed: false,
          creditRefunded: false,
        });
        // 401 / 403 などは Fallback せず即終了する（§8）。
        if (!lastError.fallbackEligible) break;
      }
    }

    if (!resolved) {
      logPerf(usedModelKey, lastError.errorCode);
      if (lastError.errorCode === "provider_timeout") {
        return json({
          success: false,
          code: "AI_TIMEOUT",
          message: "AI処理に時間がかかっています。もう一度お試しください。",
        }, 504);
      }
      if (lastError.errorCode === "invalid_response" ||
        lastError.errorCode === "empty_response") {
        return json({
          success: false,
          code: "AI_INVALID_RESPONSE",
          message: "画像の解析に失敗しました",
        }, 422);
      }
      return json({
        success: false,
        code: "AI_PROVIDER_ERROR",
        message: "AI処理を完了できませんでした。時間をおいて再度お試しください。",
      }, 502);
    }
    ai = resolved;
  }

  // 7) taxonomy へ一次正規化（Flutter 側でも最終防御する）
  const rawCategory = String(ai.category ?? "").trim();
  const category = CATEGORIES.includes(rawCategory) ? rawCategory : "その他";
  const colors = normList(ai.colors, COLORS, COLOR_ALIASES);
  const seasons = normList(ai.seasons, SEASONS, {});
  const scenes = normList(ai.scenes, SCENES, SCENE_ALIASES);
  const conf = (ai.confidence && typeof ai.confidence === "object")
    ? ai.confidence as Record<string, unknown>
    : {};
  const warnings = Array.isArray(ai.warnings)
    ? ai.warnings.map((w) => String(w)).slice(0, 5)
    : [];
  // trendTags は active トレンドの名称のみ許可（未知・AI創作タグは除外）
  const trendTags = Array.isArray(ai.trendTags)
    ? ai.trendTags.map((t) => String(t))
      .filter((t) => trendLabels.includes(t))
      .slice(0, 5)
    : [];

  console.log(`[ai-image-tagging] requestId=${requestId} mode=${mode} ` +
    `itemId=${itemId ?? "-"} ok ` +
    `category=${category} trendTags=${trendTags.length}`);
  logPerf(usedModelKey, "success");

  return json({
    success: true,
    requestId,
    candidate: {
      name: ai.name == null ? null : String(ai.name).slice(0, 60),
      category,
      subCategory: normalizeSubCategory(category, ai.subCategory),
      colors,
      seasons,
      scenes,
      memo: ai.memo == null ? null : String(ai.memo).slice(0, 200),
      trendTags,
    },
    confidence: conf,
    warnings,
    usage: { used: usedNow, limit },
  });
});

// ---- Provider 呼び出し（Gemini Vision。Model は Runtime Config から渡される） ----
// 画像 base64 / API キー / signed URL / AI 出力本文はログへ出さない。
async function callGeminiTagging(params: {
  endpoint: { apiKey: string; apiVersion: string };
  model: AiModelRef;
  timeoutMs: number;
  mimeType: string;
  imageBase64: string;
  promptText: string;
  trendLabels: string[];
  // 失敗ログを requestId で追えるようにするためだけに受け取る。
  requestId: string;
}): Promise<{
  json: Record<string, unknown>;
  tokens: { input: number | null; output: number | null };
  parseMs: number;
}> {
  const { endpoint, model, timeoutMs } = params;
  const modelPath = model.model.startsWith("models/")
    ? model.model
    : `models/${model.model}`;
  console.log(`[ai-provider] provider=${model.provider} model=${model.model} ` +
    `apiVersion=${endpoint.apiVersion} feature=image_tagging`);

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  let res: Response;
  try {
    res = await fetch(
      `https://generativelanguage.googleapis.com/${endpoint.apiVersion}/` +
        `${modelPath}:generateContent?key=${endpoint.apiKey}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        signal: controller.signal,
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: SYSTEM_INSTRUCTION }] },
          contents: [{
            role: "user",
            parts: [
              {
                inlineData: {
                  mimeType: params.mimeType,
                  data: params.imageBase64,
                },
              },
              { text: params.promptText },
            ],
          }],
          generationConfig: {
            temperature: 0.2,
            // 途中打ち切りによる Unterminated JSON を防ぐため余裕を持たせる
            maxOutputTokens: 512,
            responseMimeType: "application/json",
            responseSchema: buildResponseSchema(params.trendLabels),
          },
        }),
      },
    );
  } catch (e) {
    if (e instanceof DOMException && e.name === "AbortError") {
      throw new AiAttemptError("provider_timeout");
    }
    throw new AiAttemptError("provider_5xx");
  } finally {
    clearTimeout(timer);
  }

  if (!res.ok) {
    console.error(`[ai-image-tagging] provider failed model=${model.model} ` +
      `errorCode=${providerErrorCode(res.status)}`);
    throw new AiAttemptError(providerErrorCode(res.status));
  }
  const data = await res.json() as Record<string, unknown>;
  const tokens = usageTokens(data);
  // deno-lint-ignore no-explicit-any
  const text: string =
    (data as any)?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
  if (!text) throw new AiAttemptError("empty_response");

  const parseStart = performance.now();
  const parsed = extractJson(text);
  const parseMs = performance.now() - parseStart;
  if (!parsed) {
    // 画像 base64・API キー・AI 出力本文は出さない（長さのみ）。
    console.error(
      `[ai-image-tagging] parse failed requestId=${params.requestId} ` +
        `model=${model.model} responseLength=${text.length}`,
    );
    throw new AiAttemptError("invalid_response");
  }
  return { json: parsed, tokens, parseMs };
}
