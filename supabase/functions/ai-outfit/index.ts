// =============================================================
// Edge Function: ai-outfit（AIコーデ提案）
// v1初期はモック出力ファースト。AI_PROVIDER 切替で実AIに差し替え可能。
//
// 処理: CORS → 認証 → 入力検証 → wardrobe取得 → location/weather取得 →
//      利用制限確認 → プロンプト生成 → (実AI or モック) → 出力検証
//      → 登録外item_id除外 → ai_suggestions/feature_usage_logs保存 → 返却
// =============================================================
import { handleCorsPreflight } from "../_shared/cors.ts";
import { errorResponse, limitReached, success, unauthorized } from "../_shared/response.ts";
import { getAuthUser } from "../_shared/auth.ts";
import { adminClient, userClient } from "../_shared/supabaseAdmin.ts";
import { parseJsonBody, asString, asStringArray } from "../_shared/validation.ts";
import {
  buildOutfitUserPrompt,
  callAiJson,
  PromptItem,
  PromptWeather,
  SYSTEM_INSTRUCTION,
} from "../_shared/aiPrompt.ts";
import { OutfitResult, validateOutfit } from "../_shared/aiOutputValidator.ts";
import {
  checkAiOutfitUsage,
  FEATURE,
  logAiSuggestion,
  logFeatureUsage,
} from "../_shared/usageLogger.ts";

Deno.serve(async (req) => {
  const pre = handleCorsPreflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const started = Date.now();
  const user = await getAuthUser(req);
  if (!user) return unauthorized();

  const db = userClient(req);
  const admin = adminClient();
  const body = await parseJsonBody(req);

  const scene = asString(body.scene, "休日");
  const mood = asString(body.mood) || undefined;
  const useItemIds = asStringArray(body.use_item_ids);
  const avoidItemIds = asStringArray(body.avoid_item_ids);
  const weatherEnabled = body.weather_enabled !== false;

  // 利用制限
  const decision = await checkAiOutfitUsage(db, user.id);
  if (!decision.allowed) {
    return limitReached(decision.reason ?? "利用上限に達しました", decision.isPremium, {
      used_today: decision.usedToday,
      limit: decision.limit,
    });
  }

  // wardrobe 取得
  const { data: itemsData, error: itemsErr } = await db
    .from("wardrobe_items")
    .select("id, item_name, main_category, sub_category, color, is_waterproof, is_warm, is_breathable, uv_protection")
    .eq("is_archived", false)
    .eq("ownership_status", "owned");
  if (itemsErr) return errorResponse(`アイテム取得失敗: ${itemsErr.message}`, 500);
  const items = (itemsData ?? []) as PromptItem[];
  if (items.length === 0) {
    return errorResponse("登録アイテムがありません。先に服を登録してください。", 400, "NO_ITEMS");
  }
  const ownedIds = new Set(items.map((i) => i.id));

  // location / weather
  let weather: PromptWeather | null = null;
  if (weatherEnabled) {
    const { data: userRow } = await db
      .from("users").select("default_location_id").eq("id", user.id).maybeSingle();
    const locationId = userRow?.default_location_id;
    if (locationId) {
      const today = new Date().toISOString().slice(0, 10);
      const { data: f } = await db
        .from("weather_forecasts")
        .select("weather_label, temperature, temp_max, temp_min, precipitation_probability")
        .eq("location_id", locationId).eq("forecast_date", today)
        .order("fetched_at", { ascending: false }).limit(1).maybeSingle();
      const { data: loc } = await db
        .from("user_locations").select("area_label, city").eq("id", locationId).maybeSingle();
      if (f) {
        weather = {
          area_label: loc?.area_label ?? loc?.city ?? null,
          weather_label: f.weather_label,
          temperature: f.temperature,
          temp_max: f.temp_max,
          temp_min: f.temp_min,
          precipitation_probability: f.precipitation_probability,
        };
      }
    }
  }

  // プロンプト生成（実AI差し替え時に使用）
  const userPrompt = buildOutfitUserPrompt({
    scene, mood, items, weather, useItemIds, avoidItemIds,
  });

  // 実AI or モック
  let aiProvider = "mock";
  let aiModel = "mock-1";
  let estimatedCost = 0;
  let validated: OutfitResult | null = null;

  try {
    const ai = await callAiJson([
      { role: "system", content: SYSTEM_INSTRUCTION },
      { role: "user", content: userPrompt },
    ]);
    if (ai) {
      aiProvider = ai.provider;
      aiModel = ai.model;
      estimatedCost = ai.estimatedCost;
      validated = validateOutfit(ai.text, ownedIds);
    }
  } catch (_) {
    validated = null; // 失敗時はモックへ
  }

  if (!validated || validated.items.length === 0) {
    validated = buildMockOutfit(items, weather, scene);
  }

  const latency = Date.now() - started;
  await logAiSuggestion(admin, {
    userId: user.id, suggestionType: "outfit",
    input: { scene, mood: mood ?? null, weather_enabled: weatherEnabled },
    output: validated, provider: aiProvider, model: aiModel, estimatedCost,
  });
  await logFeatureUsage(admin, {
    userId: user.id, featureName: FEATURE.aiOutfit,
    apiProvider: aiProvider, apiModel: aiModel,
    estimatedApiCost: estimatedCost, success: true, latencyMs: latency,
  });

  // Freeで基本枠超過分は reward_credits を1消費
  if (!decision.isPremium && (decision.usedToday ?? 0) >= 1) {
    const { data: bal } = await admin
      .from("user_credit_balances").select("reward_credits").eq("user_id", user.id).maybeSingle();
    if (bal && bal.reward_credits > 0) {
      await admin.from("user_credit_balances")
        .update({ reward_credits: bal.reward_credits - 1 }).eq("user_id", user.id);
    }
  }

  return success({ ...validated, used_today: (decision.usedToday ?? 0) + 1 });
});

// 天気とカテゴリから手持ちで簡易コーデを組むモック生成
function buildMockOutfit(
  items: PromptItem[],
  weather: PromptWeather | null,
  scene: string,
): OutfitResult {
  const isRain =
    (weather?.precipitation_probability ?? 0) >= 50 ||
    (weather?.weather_label ?? "").includes("雨");
  const pick = (pred: (i: PromptItem) => boolean) => items.find(pred);

  const selected: PromptItem[] = [];
  const top = pick((i) => i.main_category === "トップス");
  const bottom = pick((i) => i.main_category === "ボトムス");
  const shoes = isRain
    ? pick((i) => i.main_category === "靴" && i.is_waterproof) ?? pick((i) => i.main_category === "靴")
    : pick((i) => i.main_category === "靴");
  const bag = pick((i) => i.main_category === "バッグ");
  const rain = isRain ? pick((i) => i.main_category === "雨具" || i.is_waterproof) : undefined;
  for (const it of [top, bottom, shoes, bag, rain]) {
    if (it && !selected.includes(it)) selected.push(it);
  }
  if (selected.length === 0) selected.push(...items.slice(0, 3));

  return {
    outfit_title: `${isRain ? "雨の日の" : ""}きれいめ${scene}コーデ`,
    weather_summary: weather?.weather_label
      ? `今日は${weather.weather_label}の予報です。`
      : "",
    items: selected.map((it) => ({
      item_id: it.id,
      role: it.main_category,
      reason: "手持ちアイテムから選びました。",
    })),
    weather_point: isRain
      ? "雨予報なので、濡れにくい靴と折りたたみ傘を優先しました。"
      : "今日の気温に合わせて選びました。",
    style_comment: "落ち着いた配色で、通勤にも使いやすい組み合わせです。",
    caution: isRain ? "白い靴や裾の長いボトムスは汚れやすいので避けると安心です。" : "",
    score: 84,
  };
}
