// =============================================================
// Edge Function: ai-diagnosis（クローゼット診断）
// 対応タイプ: simple_closet / color_balance / cost_per_wear
// 統計はサーバー集計。AIコメントは mock-first。
// =============================================================
import { handleCorsPreflight } from "../_shared/cors.ts";
import { errorResponse, limitReached, success, unauthorized } from "../_shared/response.ts";
import { getAuthUser } from "../_shared/auth.ts";
import { adminClient, userClient } from "../_shared/supabaseAdmin.ts";
import { asString, parseJsonBody } from "../_shared/validation.ts";
import {
  checkMonthlyUsage,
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
  const diagnosisType = asString(body.diagnosis_type, "simple_closet");

  const decision = await checkMonthlyUsage(db, user.id, FEATURE.aiDiagnosis);
  if (!decision.allowed) {
    return limitReached(decision.reason ?? "利用上限に達しました", decision.isPremium);
  }

  const { data: itemsData } = await db
    .from("wardrobe_items")
    .select("id, main_category, color, purchase_price")
    .eq("is_archived", false).eq("ownership_status", "owned");
  const items = itemsData ?? [];

  const { data: stats } = await db
    .from("item_wear_stats").select("wardrobe_item_id, wear_count");
  const wearMap = new Map<string, number>(
    (stats ?? []).map((s: { wardrobe_item_id: string; wear_count: number }) => [s.wardrobe_item_id, s.wear_count]),
  );

  const colorCount: Record<string, number> = {};
  const catCount: Record<string, number> = {};
  const underused: string[] = [];
  const badCost: { id: string; costPerWear: number }[] = [];

  for (const it of items) {
    if (it.color) colorCount[it.color] = (colorCount[it.color] ?? 0) + 1;
    catCount[it.main_category] = (catCount[it.main_category] ?? 0) + 1;
    const wc = wearMap.get(it.id) ?? 0;
    if (wc === 0) underused.push(it.id);
    if (it.purchase_price && wc > 0 && it.purchase_price / wc >= 3000) {
      badCost.push({ id: it.id, costPerWear: Math.round(it.purchase_price / wc) });
    }
  }

  const topColors = Object.entries(colorCount).sort((a, b) => b[1] - a[1]).slice(0, 3)
    .map(([color, count]) => ({ color, count }));
  const topCategories = Object.entries(catCount).sort((a, b) => b[1] - a[1]).slice(0, 3)
    .map(([category, count]) => ({ category, count }));

  const output = {
    diagnosis_type: diagnosisType,
    summary: `登録アイテムは${items.length}点です。${topColors.length ? topColors.map((c) => c.color).join("・") + "が多い傾向です。" : ""}`,
    item_count: items.length,
    top_categories: topCategories,
    top_colors: topColors,
    underused_items: underused.slice(0, 20),
    cost_comment: badCost.length
      ? "購入価格に対してまだ着用回数が少ないアイテムがあります。"
      : "全体的にバランスよく着用できています。",
    bad_cost_items: badCost.sort((a, b) => b.costPerWear - a.costPerWear).slice(0, 5),
    advice: "雨の日向きの靴や小物を登録すると、天気連動コーデの精度が上がります。",
  };

  await logAiSuggestion(admin, {
    userId: user.id, suggestionType: "diagnosis",
    input: { diagnosis_type: diagnosisType }, output, provider: "mock", model: "mock-1",
  });
  await logFeatureUsage(admin, {
    userId: user.id, featureName: FEATURE.aiDiagnosis,
    apiProvider: "mock", apiModel: "mock-1", success: true, latencyMs: Date.now() - started,
  });

  return success(output);
});
