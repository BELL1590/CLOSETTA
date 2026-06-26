// =============================================================
// Edge Function: ai-diagnosis
// 仕様書 10.2 に対応：簡易・詳細クローゼット診断を生成する
// 統計はサーバー側で集計し、コメントのみAIで生成する
// =============================================================
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { getAuthUser, serviceClient, userClient } from "../_shared/supabase.ts";
import { checkMonthlyUsage, FEATURE } from "../_shared/limits.ts";
import { getAiProvider } from "../_shared/ai_router.ts";

interface RequestBody {
  diagnosis_type?: string; // simple_closet | detail_closet
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const started = Date.now();
  const user = await getAuthUser(req);
  if (!user) return errorResponse("認証が必要です", 401);

  const supabase = userClient(req);
  const svc = serviceClient();

  let body: RequestBody = {};
  try {
    body = await req.json();
  } catch { /* noop */ }
  const diagnosisType = body.diagnosis_type ?? "simple_closet";

  // 月次制限チェック
  const decision = await checkMonthlyUsage(supabase, user.id, FEATURE.aiDiagnosis);
  if (!decision.allowed) {
    return jsonResponse(
      { error: decision.reason, code: "LIMIT_REACHED", limit_reached: true, is_premium: decision.isPremium },
      402,
    );
  }

  // アイテム取得
  const { data: itemsData } = await supabase
    .from("wardrobe_items")
    .select("id, main_category, color, purchase_price")
    .eq("is_archived", false)
    .eq("ownership_status", "owned");
  const items = itemsData ?? [];

  // 着用統計
  const { data: stats } = await supabase
    .from("item_wear_stats")
    .select("wardrobe_item_id, wear_count");
  const wearMap = new Map<string, number>(
    (stats ?? []).map((s: any) => [s.wardrobe_item_id, s.wear_count]),
  );

  // 集計
  const total = items.length;
  const colorCount: Record<string, number> = {};
  const categoryCount: Record<string, number> = {};
  const neverWorn: string[] = [];
  const badCostItems: { id: string; costPerWear: number }[] = [];

  for (const it of items) {
    if (it.color) colorCount[it.color] = (colorCount[it.color] ?? 0) + 1;
    categoryCount[it.main_category] = (categoryCount[it.main_category] ?? 0) + 1;
    const wc = wearMap.get(it.id) ?? 0;
    if (wc === 0) neverWorn.push(it.id);
    if (it.purchase_price && wc > 0) {
      const cpw = it.purchase_price / wc;
      if (cpw >= 3000) badCostItems.push({ id: it.id, costPerWear: Math.round(cpw) });
    }
  }

  const topColors = Object.entries(colorCount).sort((a, b) => b[1] - a[1]).slice(0, 3);
  const topCategories = Object.entries(categoryCount).sort((a, b) => b[1] - a[1]).slice(0, 3);

  // AIコメント
  const provider = getAiProvider();
  let aiComment = "";
  let aiProvider = provider.name;
  let aiModel = provider.defaultModel;
  try {
    const prompt = `あなたはCLOSETTAのクローゼット診断アシスタントです。やさしく前向きに、体型や容姿に触れず、短くアドバイスしてください。
登録点数:${total}
多い色:${topColors.map((c) => c[0]).join(",")}
多いカテゴリ:${topCategories.map((c) => c[0]).join(",")}
未着用点数:${neverWorn.length}
出力JSON: { "comment": "string(120字以内)" }`;
    const r = await provider.chatJson([
      { role: "system", content: "出力は必ずJSONで。" },
      { role: "user", content: prompt },
    ]);
    aiProvider = r.provider;
    aiModel = r.model;
    try {
      aiComment = JSON.parse(r.text).comment ?? "";
    } catch { aiComment = ""; }
  } catch { /* AI不通時は空 */ }

  if (!aiComment) {
    aiComment = `現在${total}点を登録中です。${neverWorn.length > 0 ? `未着用が${neverWorn.length}点あります。着回しを増やすチャンスです。` : "よく活用できています。"}`;
  }

  const output = {
    diagnosis_type: diagnosisType,
    total_items: total,
    top_colors: topColors.map(([color, count]) => ({ color, count })),
    top_categories: topCategories.map(([category, count]) => ({ category, count })),
    never_worn_count: neverWorn.length,
    never_worn_item_ids: neverWorn.slice(0, 20),
    bad_cost_items: badCostItems.sort((a, b) => b.costPerWear - a.costPerWear).slice(0, 5),
    ai_comment: aiComment,
  };

  // 保存
  await svc.from("ai_suggestions").insert({
    user_id: user.id,
    suggestion_type: "diagnosis",
    input_json: { diagnosis_type: diagnosisType },
    output_json: output,
    model_provider: aiProvider,
    model_name: aiModel,
  });
  await svc.from("feature_usage_logs").insert({
    user_id: user.id,
    feature_name: FEATURE.aiDiagnosis,
    api_provider: aiProvider,
    api_model: aiModel,
    success: true,
    latency_ms: Date.now() - started,
  });

  return jsonResponse(output);
});
