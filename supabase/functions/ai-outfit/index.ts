// =============================================================
// Edge Function: ai-outfit（AIコーデ提案MVP・Phase 5.31）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//    Verify JWT: ON。SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY /
//    （任意）GEMINI_API_KEY を Secrets に設定する。AI キーは Flutter に置かない。
//
// 処理フロー（§4-2）:
//  1. CORS/OPTIONS
//  2. JWT から本人特定（body の user_id は受け取らない）
//  3. requestId 必須（無ければ 400）
//  4. wardrobe_items / weather_cache / users を本人分だけ取得
//  5. アイテム < 3 なら 400 ITEM_NOT_ENOUGH（クレジット消費しない）
//  6. consume_ai_credit RPC（AI 呼び出し直前に 1 消費）
//  7. 不足なら 402 INSUFFICIENT_CREDIT（AI を呼ばない・返却不要）
//  8. AI 生成（GEMINI_API_KEY があれば実 AI、無ければ手持ちからのモック）
//  9. JSON parse → item_id をサーバー側で検証（登録外は除外）
// 10. 有効アイテムが空 → refund_ai_credit → 422 AI_INVALID_RESPONSE
// 11. AI 例外 → refund_ai_credit → 500
// 12. 成功 → 結果 + balance_after を返す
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

// ---- Gemini 設定（Secret 切り替え・Phase 5.31.3） ----
// GEMINI_MODEL / GEMINI_API_VERSION は Secrets で上書き可能。
// API キーは絶対にログ・レスポンスへ出さない（URL 全体もログしない）。
function geminiConfig() {
  const apiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-2.0-flash";
  const apiVersion = Deno.env.get("GEMINI_API_VERSION") ?? "v1beta";
  const modelPath = model.startsWith("models/") ? model : `models/${model}`;
  return { apiKey, model, apiVersion, modelPath };
}

// Gemini API の HTTP エラー（プロバイダー障害）を表す。
// JSON parse / schema / item_id 検証の失敗（AI_INVALID_RESPONSE）と区別する。
class ProviderError extends Error {
  readonly status: number;
  readonly reason: string;
  constructor(status: number) {
    super(`gemini ${status}`);
    this.status = status;
    this.reason = providerReason(status);
  }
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

  // 3) 入力
  let body: { requestId?: string; scene?: string; note?: string } = {};
  try {
    body = await req.json();
  } catch (_) { /* 下で検証 */ }
  const requestId = (body.requestId ?? "").trim();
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

  const service = createClient(supabaseUrl, serviceKey);

  // 4) 本人の wardrobe を取得（RLS で本人分のみ）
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

  // 5) アイテム不足（クレジットは消費しない）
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

  // 6) クレジット消費（AI 呼び出し直前）
  const { data: consumeData, error: consumeErr } = await service.rpc(
    "consume_ai_credit",
    { p_user_id: userId, p_request_id: requestId, p_feature: "ai_outfit" },
  );
  if (consumeErr) {
    console.error("consume_ai_credit failed:", consumeErr.message);
    return json({ success: false, error: "クレジット処理に失敗しました" }, 500);
  }
  const consume = (consumeData ?? {}) as Record<string, unknown>;
  // 7) 残高不足（AI を呼ばない・返却不要）
  if (consume.ok !== true) {
    return json({
      success: false,
      code: "INSUFFICIENT_CREDIT",
      message: "AIクレジットが不足しています",
    }, 402);
  }
  const balanceAfter = (consume.balanceAfter as number | null) ?? null;

  // 8) AI 生成（キーが無ければモック）→ 9) 検証 → 10/11) 失敗なら返却
  // 返却ヘルパ（結果をログに残す。API キー等は出さない）
  const refund = async (reason: string): Promise<boolean> => {
    const { error: refundErr } = await service.rpc("refund_ai_credit", {
      p_user_id: userId,
      p_request_id: requestId,
      p_reason: reason,
    });
    const ok = !refundErr;
    console.log(`[ai-outfit] requestId=${requestId} reason=${reason} ` +
      `refundAttempted=true refundSucceeded=${ok}`);
    return ok;
  };

  // 7.5) active トレンド取得（Phase 5.34B・失敗しても本体は止めない）
  const trends = await fetchActiveTrendKeywords({
    supabaseAdmin: service,
    feature: "ai_outfit",
  });

  let aiJson: Record<string, unknown> | null = null;
  try {
    aiJson = await generateOutfitJson(owned, wx, scene, note, trends);
  } catch (e) {
    if (e instanceof ProviderError) {
      // Gemini API の HTTP エラー → AI_PROVIDER_ERROR（返却する）
      const cfg = geminiConfig();
      console.error(`[ai-provider] requestId=${requestId} provider=gemini ` +
        `model=${cfg.model} apiVersion=${cfg.apiVersion} ` +
        `geminiStatus=${e.status} reason=${e.reason}`);
      await refund(e.reason);
      return json({
        success: false,
        code: "AI_PROVIDER_ERROR",
        message: "AIプロバイダーに接続できませんでした",
        reason: e.reason,
      }, 502);
    }
    // JSON parse 失敗など → AI_INVALID_RESPONSE（返却する）
    console.error(`[ai-outfit] requestId=${requestId} parse error:`, e);
    await refund("ai_invalid_response");
    return json({
      success: false,
      code: "AI_INVALID_RESPONSE",
      message: "AIコーデの作成に失敗しました",
    }, 422);
  }

  // 9) item_id 検証（登録外除外）。有効0なら失敗扱い → 返却
  const result = validateAndFilter(aiJson, ownedIds, owned);
  if (!result) {
    await refund("ai_invalid_items");
    return json({
      success: false,
      code: "AI_INVALID_RESPONSE",
      message: "AIコーデの作成に失敗しました",
    }, 422);
  }

  // 12) 成功
  return json({
    success: true,
    request_id: requestId,
    balance_after: balanceAfter,
    already_processed: consume.alreadyProcessed === true,
    ...result,
  });
});

// ---- AI 呼び出し（Gemini。キーが無ければ手持ちからモック生成） ----
async function generateOutfitJson(
  owned: OwnedItem[],
  wx: Record<string, unknown> | null,
  scene: string,
  note: string,
  trends: TrendKeyword[] = [],
): Promise<Record<string, unknown>> {
  const cfg = geminiConfig();
  if (!cfg.apiKey) return buildMockOutfit(owned, wx, scene);

  // キーを含む URL はログに出さない（provider/model/version のみログ可）
  console.log(`[ai-provider] provider=gemini model=${cfg.model} ` +
    `apiVersion=${cfg.apiVersion} feature=ai_outfit`);
  const userPrompt = buildUserPrompt(owned, wx, scene, note, trends);
  const url = `https://generativelanguage.googleapis.com/${cfg.apiVersion}/` +
    `${cfg.modelPath}:generateContent?key=${cfg.apiKey}`;
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: SYSTEM_INSTRUCTION }] },
      contents: [{ role: "user", parts: [{ text: userPrompt }] }],
      generationConfig: { temperature: 0.7, responseMimeType: "application/json" },
    }),
  });
  if (!res.ok) {
    throw new ProviderError(res.status);
  }
  const data = await res.json();
  const text: string = data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
  const parsed = extractJson(text);
  if (!parsed) {
    // 画像・キー・個人情報は出さない（モデル出力の先頭300文字のみ）
    console.error(`[ai-outfit] parse failed model=${cfg.model} ` +
      `responseLength=${text.length} ` +
      `responsePreview=${JSON.stringify(text.slice(0, 300))}`);
    throw new Error("ai_invalid_json");
  }
  return parsed;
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
