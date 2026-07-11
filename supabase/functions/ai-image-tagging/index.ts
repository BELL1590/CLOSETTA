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

// モデル優先順位: GEMINI_IMAGE_TAGGING_MODEL → GEMINI_MODEL → flash-lite
function geminiConfig() {
  const apiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const model = Deno.env.get("GEMINI_IMAGE_TAGGING_MODEL") ??
    Deno.env.get("GEMINI_MODEL") ?? "gemini-2.5-flash-lite";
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

  // 2) 入力検証（画像・キーはログに出さない）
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

  // 3) plan と「現在の登録アイテム数」で上限判定（Hotfix）。
  //    累計利用回数（feature_usage_logs）ではなく wardrobe_items の現在件数で判定するため、
  //    アイテムを削除して枠が空けば AI 入力補助を再度使える。
  const service = createClient(supabaseUrl, serviceKey);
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

  // 4) AI API 呼び出し「開始時」に利用記録（失敗でも費用が発生しうるため）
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

  // 4.5) active トレンド取得（Phase 5.34B・失敗しても本体は止めない）
  const trends = await fetchActiveTrendKeywords({
    supabaseAdmin: service,
    feature: FEATURE,
  });
  const trendLabels = trends.map((t) => t.labelJa);

  // 5) Gemini Vision（キー未設定はモック候補で応答）
  const cfg = geminiConfig();
  let ai: Record<string, unknown>;
  if (!cfg.apiKey) {
    ai = {
      name: "アイテム",
      category: "トップス",
      colors: ["白"],
      seasons: ["オールシーズン"],
      scenes: ["休日"],
      memo: "（モック候補）内容を確認して修正してください",
      confidence: { category: 0.5 },
      warnings: ["GEMINI_API_KEY 未設定のためモック候補です"],
    };
  } else {
    console.log(`[ai-provider] provider=gemini model=${cfg.model} ` +
      `apiVersion=${cfg.apiVersion} feature=${FEATURE}`);
    try {
      // 4) Gemini 呼び出し直前〜直後で gemini_ms を正確に測る
      const geminiStart = mark();
      const res = await fetch(
        `https://generativelanguage.googleapis.com/${cfg.apiVersion}/` +
          `${cfg.modelPath}:generateContent?key=${cfg.apiKey}`,
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: SYSTEM_INSTRUCTION }] },
            contents: [{
              role: "user",
              parts: [
                { inlineData: { mimeType, data: imageBase64 } },
                {
                  text: "この服の登録候補を次のJSONのみで返してください。" +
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
                    buildTrendPromptSection(trends),
                },
              ],
            }],
            generationConfig: {
              temperature: 0.2,
              // 途中打ち切りによる Unterminated JSON を防ぐため余裕を持たせる
              maxOutputTokens: 512,
              responseMimeType: "application/json",
              responseSchema: buildResponseSchema(trendLabels),
            },
          }),
        },
      );
      // 応答ボディ読み取りまで含めて gemini_ms とする
      const data = await res.json();
      geminiMs = mark() - geminiStart;
      if (!res.ok) {
        const reason = providerReason(res.status);
        console.error(`[ai-image-tagging] requestId=${requestId} ` +
          `geminiStatus=${res.status} reason=${reason}`);
        logPerf(cfg.model, "provider_error");
        return json({
          success: false,
          code: "AI_PROVIDER_ERROR",
          message: "AIプロバイダーに接続できませんでした",
          reason,
        }, 502);
      }
      const text: string =
        data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
      // 耐性パース（フェンス除去・{...} 抽出）。失敗時のみ詳細ログ。
      const parseStart = mark();
      const parsed = extractJson(text);
      parseMs = mark() - parseStart;
      if (!parsed) {
        // 画像 base64・API キー・個人情報は出さない
        //（text はモデルの服候補出力のみ。先頭300文字だけプレビュー）
        let parseError = "";
        try {
          JSON.parse(text);
        } catch (pe) {
          parseError = pe instanceof Error ? pe.message : String(pe);
        }
        console.error(`[ai-image-tagging] parse failed ` +
          `requestId=${requestId} model=${cfg.model} ` +
          `responseLength=${text.length} parseError=${parseError} ` +
          `responsePreview=${JSON.stringify(text.slice(0, 300))}`);
        logPerf(cfg.model, "invalid_response");
        return json({
          success: false,
          code: "AI_INVALID_RESPONSE",
          message: "画像の解析に失敗しました",
        }, 422);
      }
      ai = parsed;
    } catch (e) {
      // 通信・応答読み取りの失敗（画像・キーは出さない）
      console.error(`[ai-image-tagging] requestId=${requestId} call ` +
        `error: ${e instanceof Error ? e.message : "unknown"}`);
      logPerf(cfg.model, "call_error");
      return json({
        success: false,
        code: "AI_INVALID_RESPONSE",
        message: "画像の解析に失敗しました",
      }, 422);
    }
  }

  // 6) taxonomy へ一次正規化（Flutter 側でも最終防御する）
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
  logPerf(cfg.model, "success");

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
