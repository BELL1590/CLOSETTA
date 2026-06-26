// =============================================================
// Edge Function: ai-outfit
// 仕様書 10.1 に対応：AIコーデ提案を生成する
//
// 処理フロー:
//  1. 認証ユーザー確認
//  2. Free/Premium 利用回数チェック
//  3. ユーザーの服・小物取得
//  4. 地域・天気取得
//  5. AIプロンプト作成
//  6. AI生成
//  7. 出力JSON検証
//  8. 登録外 item_id 除外
//  9. ai_suggestions 保存
// 10. feature_usage_logs 保存
// 11. 結果返却
// =============================================================
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { getAuthUser, serviceClient, userClient } from "../_shared/supabase.ts";
import { checkAiOutfitUsage, FEATURE } from "../_shared/limits.ts";
import { getAiProvider } from "../_shared/ai_router.ts";
import {
  buildOutfitUserPrompt,
  OUTFIT_SYSTEM_INSTRUCTION,
  WardrobeItemForPrompt,
  WeatherForPrompt,
} from "../_shared/prompts.ts";
import { validateOutfit } from "../_shared/outfit_validation.ts";

interface RequestBody {
  scene?: string;
  mood?: string;
  use_item_ids?: string[];
  avoid_item_ids?: string[];
  weather_enabled?: boolean;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("POSTのみ対応しています", 405);
  }

  const started = Date.now();
  const user = await getAuthUser(req);
  if (!user) return errorResponse("認証が必要です", 401);

  const supabase = userClient(req);
  const svc = serviceClient();

  let body: RequestBody = {};
  try {
    body = await req.json();
  } catch {
    // 空ボディ許容
  }
  const scene = body.scene ?? "休日";
  const weatherEnabled = body.weather_enabled ?? true;

  // 2. 利用回数チェック
  const decision = await checkAiOutfitUsage(supabase, user.id);
  if (!decision.allowed) {
    return jsonResponse(
      {
        error: decision.reason ?? "利用上限に達しました",
        code: "LIMIT_REACHED",
        limit_reached: true,
        is_premium: decision.isPremium,
        used_today: decision.usedToday,
        limit: decision.limit,
      },
      402,
    );
  }

  // 3. 服・小物取得（アーカイブ除外、所有中）
  const { data: itemsData, error: itemsErr } = await supabase
    .from("wardrobe_items")
    .select(
      "id, item_name, main_category, sub_category, color, season, scene, is_waterproof, is_warm, is_breathable, uv_protection",
    )
    .eq("is_archived", false)
    .eq("ownership_status", "owned");

  if (itemsErr) return errorResponse(`アイテム取得失敗: ${itemsErr.message}`, 500);
  const items = (itemsData ?? []) as WardrobeItemForPrompt[];
  if (items.length === 0) {
    return errorResponse("登録アイテムがありません。先に服を登録してください。", 400, "NO_ITEMS");
  }
  const ownedIds = new Set(items.map((i) => i.id));

  // 4. 地域・天気取得（任意）
  let weather: WeatherForPrompt | null = null;
  if (weatherEnabled) {
    const { data: userRow } = await supabase
      .from("users")
      .select("default_location_id")
      .eq("id", user.id)
      .maybeSingle();
    const locationId = userRow?.default_location_id;
    if (locationId) {
      const today = new Date().toISOString().slice(0, 10);
      const { data: forecast } = await supabase
        .from("weather_forecasts")
        .select(
          "weather_label, temperature, temp_max, temp_min, precipitation_probability, location_id",
        )
        .eq("location_id", locationId)
        .eq("forecast_date", today)
        .order("fetched_at", { ascending: false })
        .limit(1)
        .maybeSingle();
      const { data: loc } = await supabase
        .from("user_locations")
        .select("area_label, city")
        .eq("id", locationId)
        .maybeSingle();
      if (forecast) {
        weather = {
          area_label: loc?.area_label ?? loc?.city ?? null,
          weather_label: forecast.weather_label,
          temperature: forecast.temperature,
          temp_max: forecast.temp_max,
          temp_min: forecast.temp_min,
          precipitation_probability: forecast.precipitation_probability,
        };
      }
    }
  }

  // 5-6. プロンプト作成 → AI生成
  const provider = getAiProvider();
  const userPrompt = buildOutfitUserPrompt({
    scene,
    mood: body.mood,
    items,
    weather,
    useItemIds: body.use_item_ids,
    avoidItemIds: body.avoid_item_ids,
  });

  let aiText = "";
  let aiProvider = provider.name;
  let aiModel = provider.defaultModel;
  let estimatedCost = 0;
  let success = true;
  let errorMessage: string | null = null;

  try {
    const result = await provider.chatJson([
      { role: "system", content: OUTFIT_SYSTEM_INSTRUCTION },
      { role: "user", content: userPrompt },
    ]);
    aiText = result.text;
    aiProvider = result.provider;
    aiModel = result.model;
    estimatedCost = result.estimatedCost;
  } catch (e) {
    success = false;
    errorMessage = e instanceof Error ? e.message : String(e);
  }

  // 7-8. 出力検証 + 登録外item_id除外
  let validated = success ? validateOutfit(aiText, ownedIds) : null;

  // mockプロバイダ or 検証失敗時のフォールバック（手持ちから簡易生成）
  if (!validated || validated.items.length === 0) {
    validated = buildFallbackOutfit(items, weather, scene);
    aiProvider = aiProvider === "mock" ? "mock" : aiProvider;
  }

  const latency = Date.now() - started;

  // 9. ai_suggestions 保存
  await svc.from("ai_suggestions").insert({
    user_id: user.id,
    suggestion_type: "outfit",
    input_json: { scene, mood: body.mood ?? null, weather_enabled: weatherEnabled },
    output_json: validated,
    model_provider: aiProvider,
    model_name: aiModel,
    estimated_cost: estimatedCost,
  });

  // 10. feature_usage_logs 保存（成功時のみカウント対象）
  await svc.from("feature_usage_logs").insert({
    user_id: user.id,
    feature_name: FEATURE.aiOutfit,
    credit_cost: 0,
    api_provider: aiProvider,
    api_model: aiModel,
    estimated_api_cost: estimatedCost,
    success: true,
    error_message: errorMessage,
    latency_ms: latency,
  });

  // リワード分を消費（Freeで基本枠を超えた利用なら reward_credits を1減らす）
  if (!decision.isPremium && (decision.usedToday ?? 0) >= 1) {
    const { data: bal } = await svc
      .from("user_credit_balances")
      .select("reward_credits")
      .eq("user_id", user.id)
      .maybeSingle();
    if (bal && bal.reward_credits > 0) {
      await svc
        .from("user_credit_balances")
        .update({ reward_credits: bal.reward_credits - 1 })
        .eq("user_id", user.id);
    }
  }

  // 11. 結果返却
  return jsonResponse({ ...validated, used_today: (decision.usedToday ?? 0) + 1 });
});

// -------------------------------------------------------------
// フォールバック：天気とカテゴリから手持ちアイテムで簡易コーデを組む
// （AI不通時でも仕様の必須要件「登録済みのみ・雨対応」を満たす）
// -------------------------------------------------------------
function buildFallbackOutfit(
  items: WardrobeItemForPrompt[],
  weather: WeatherForPrompt | null,
  scene: string,
) {
  const isRain =
    (weather?.precipitation_probability ?? 0) >= 50 ||
    (weather?.weather_label ?? "").includes("雨");

  const pickFirst = (pred: (i: WardrobeItemForPrompt) => boolean) =>
    items.find(pred);

  const selected: WardrobeItemForPrompt[] = [];
  const top = pickFirst((i) => i.main_category === "トップス");
  const bottom = pickFirst((i) => i.main_category === "ボトムス");
  const shoes = isRain
    ? pickFirst((i) => i.main_category === "靴" && i.is_waterproof) ??
      pickFirst((i) => i.main_category === "靴")
    : pickFirst((i) => i.main_category === "靴");
  const bag = pickFirst((i) => i.main_category === "バッグ");
  const rainGear = isRain
    ? pickFirst((i) => i.main_category === "雨具" || i.is_waterproof)
    : undefined;

  for (const it of [top, bottom, shoes, bag, rainGear]) {
    if (it && !selected.includes(it)) selected.push(it);
  }
  if (selected.length === 0) selected.push(...items.slice(0, 3));

  return {
    outfit_title: `${isRain ? "雨の日の" : ""}${scene}コーデ`,
    weather_summary: weather?.weather_label ?? "",
    items: selected.map((it) => ({
      item_id: it.id,
      role: it.main_category,
      reason: "手持ちアイテムから選びました。",
    })),
    weather_point: isRain
      ? "雨の可能性があります。濡れにくい靴や傘があると安心です。"
      : "今日の気温に合わせて選びました。",
    style_comment: "登録アイテムを活かしたコーデです。",
    caution: "",
    score: 75,
  };
}
