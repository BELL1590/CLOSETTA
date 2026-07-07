// =============================================================
// Edge Function: ai-image-tagging（AI画像タグ付けMVP・Phase 5.32）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。Verify JWT: ON。
//
// 服の画像から登録候補（カテゴリ/サブカテゴリ/色/季節/シーン/名前/メモ）を
// Gemini Vision で推定する「登録補助AI」。
//  - AIクレジットは消費しない（consume/refund は使わない）
//  - 利用記録は feature_usage_logs（feature_name=image_tagging）
//  - 上限: Free 30回 / Premium 1000回（登録上限と同数・累計）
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
  "markdown code fenceは禁止／分からない項目は空配列またはnull／" +
  "ブランド名を断定しない／価格を推定しない／購入先を提案しない／" +
  "人物・体型・年齢・性別を推測しない／画像内の服そのものだけを対象にする／" +
  "背景や人物について説明しない。";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POSTのみ対応しています" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // 1) JWT から本人を特定
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);

  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } =
    await authClient.auth.getUser(jwt);
  const userId = userData?.user?.id;
  if (userError || !userId) {
    return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);
  }

  // 2) 入力検証（画像・キーはログに出さない）
  let body: {
    requestId?: string;
    imageBase64?: string;
    mimeType?: string;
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

  // 3) plan と利用回数（累計）で上限判定
  const service = createClient(supabaseUrl, serviceKey);
  const { data: userRow } = await service
    .from("users").select("plan").eq("id", userId).maybeSingle();
  const plan = (userRow?.plan as string) ?? "free";
  const limit = plan === "premium" ? PREMIUM_LIMIT : FREE_LIMIT;

  const { count, error: countErr } = await service
    .from("feature_usage_logs")
    .select("*", { count: "exact", head: true })
    .eq("user_id", userId)
    .eq("feature_name", FEATURE);
  if (countErr) {
    console.error("[ai-image-tagging] usage count failed:", countErr.message);
    return json({ success: false, code: "INTERNAL_ERROR" }, 500);
  }
  const used = count ?? 0;
  if (used >= limit) {
    return json({
      success: false,
      code: "IMAGE_TAGGING_LIMIT_REACHED",
      message: plan === "premium"
        ? "画像入力補助の上限に達しました。手入力での登録は引き続き利用できます。"
        : "無料プランの画像入力補助は30回までです。手入力での登録は引き続き利用できます。",
      usage: { used, limit },
    }, 402);
  }

  // 4) AI API 呼び出し「開始時」に利用記録（失敗でも費用が発生しうるため）
  const started = Date.now();
  const { error: logErr } = await service.from("feature_usage_logs").insert({
    user_id: userId,
    feature_name: FEATURE,
    credit_cost: 0, // クレジット非消費
    credit_source: source,
    success: true,
  });
  if (logErr) {
    console.error("[ai-image-tagging] usage log failed:", logErr.message);
    return json({ success: false, code: "INTERNAL_ERROR" }, 500);
  }
  const usedNow = used + 1;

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
                  text: "この服の登録候補を次のJSONのみで返してください: " +
                    `{"name":string|null,"category":${JSON.stringify(CATEGORIES)}のいずれか,` +
                    `"subCategory":string|null,"colors":${JSON.stringify(COLORS)}から選ぶ配列,` +
                    `"seasons":${JSON.stringify(SEASONS)}から選ぶ配列,` +
                    `"scenes":${JSON.stringify(SCENES)}から選ぶ配列,` +
                    '"memo":string|null,"confidence":{"category":number,"subCategory":number,' +
                    '"color":number,"season":number,"scene":number},"warnings":string[]}',
                },
              ],
            }],
            generationConfig: {
              temperature: 0.2,
              maxOutputTokens: 400,
              responseMimeType: "application/json",
            },
          }),
        },
      );
      if (!res.ok) {
        const reason = providerReason(res.status);
        console.error(`[ai-image-tagging] requestId=${requestId} ` +
          `geminiStatus=${res.status} reason=${reason}`);
        return json({
          success: false,
          code: "AI_PROVIDER_ERROR",
          message: "AIプロバイダーに接続できませんでした",
          reason,
        }, 502);
      }
      const data = await res.json();
      const text: string =
        data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
      ai = JSON.parse(text) as Record<string, unknown>;
    } catch (e) {
      // 画像・キーは出さない（例外種別のみ）
      console.error(`[ai-image-tagging] requestId=${requestId} parse/call ` +
        `error: ${e instanceof Error ? e.message : "unknown"}`);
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

  console.log(`[ai-image-tagging] requestId=${requestId} ok ` +
    `category=${category} latencyMs=${Date.now() - started}`);

  return json({
    success: true,
    requestId,
    candidate: {
      name: ai.name == null ? null : String(ai.name).slice(0, 60),
      category,
      subCategory: ai.subCategory == null
        ? null
        : String(ai.subCategory).slice(0, 40),
      colors,
      seasons,
      scenes,
      memo: ai.memo == null ? null : String(ai.memo).slice(0, 200),
    },
    confidence: conf,
    warnings,
    usage: { used: usedNow, limit },
  });
});
