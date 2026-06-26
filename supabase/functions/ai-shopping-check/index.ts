// =============================================================
// Edge Function: ai-shopping-check
// 仕様書 10.3 に対応：購入予定アイテムと手持ち服の相性を確認する
// =============================================================
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { getAuthUser, serviceClient, userClient } from "../_shared/supabase.ts";
import { checkMonthlyUsage, FEATURE } from "../_shared/limits.ts";
import { getAiProvider } from "../_shared/ai_router.ts";

interface RequestBody {
  purchase_memo_id?: string;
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
  if (!body.purchase_memo_id) return errorResponse("purchase_memo_id が必要です", 400);

  const decision = await checkMonthlyUsage(supabase, user.id, FEATURE.shoppingCheck);
  if (!decision.allowed) {
    return jsonResponse(
      { error: decision.reason, code: "LIMIT_REACHED", limit_reached: true, is_premium: decision.isPremium },
      402,
    );
  }

  // 購入予定メモ取得（RLS）
  const { data: memo, error: memoErr } = await supabase
    .from("purchase_memos")
    .select("*")
    .eq("id", body.purchase_memo_id)
    .maybeSingle();
  if (memoErr || !memo) return errorResponse("購入予定メモが見つかりません", 404);

  // 手持ちアイテム
  const { data: itemsData } = await supabase
    .from("wardrobe_items")
    .select("id, item_name, main_category, sub_category, color")
    .eq("is_archived", false)
    .eq("ownership_status", "owned");
  const items = itemsData ?? [];

  // 似た服（同カテゴリ＋同系色）をサーバー側で粗く抽出
  const similar = items.filter(
    (it: any) =>
      (memo.category && it.main_category === memo.category) ||
      (memo.color && it.color === memo.color),
  );
  const sameColorSameCat = items.filter(
    (it: any) => memo.category && it.main_category === memo.category && memo.color && it.color === memo.color,
  );

  const similarityScore = Math.min(100, similar.length * 15 + sameColorSameCat.length * 25);

  // AIコメント
  const provider = getAiProvider();
  let aiProvider = provider.name;
  let aiModel = provider.defaultModel;
  let aiComment = "";
  let recommendation = similarityScore >= 60 ? "hold" : "ok";

  try {
    const itemList = items
      .slice(0, 40)
      .map((it: any) => `${it.main_category}/${it.item_name ?? ""}/色:${it.color ?? ""}`)
      .join("; ");
    const prompt = `あなたはCLOSETTAの買い物前チェックアシスタントです。買い物を過度に促さず、似た服があれば保留を、足りなければ前向きに後押しします。体型や容姿には触れません。
【購入検討中】カテゴリ:${memo.category ?? ""} 色:${memo.color ?? ""} 名前:${memo.item_name ?? ""} 理由:${memo.want_reason ?? ""}
【手持ち】${itemList}
出力JSON: { "recommendation_level": "ok|hold|skip", "comment": "string(150字以内)" }`;
    const r = await provider.chatJson([
      { role: "system", content: "出力は必ずJSONで。" },
      { role: "user", content: prompt },
    ]);
    aiProvider = r.provider;
    aiModel = r.model;
    const parsed = JSON.parse(r.text);
    aiComment = parsed.comment ?? "";
    if (["ok", "hold", "skip"].includes(parsed.recommendation_level)) {
      recommendation = parsed.recommendation_level;
    }
  } catch { /* fallback */ }

  if (!aiComment) {
    aiComment = sameColorSameCat.length > 0
      ? `同じ${memo.category ?? "カテゴリ"}で似た色の服が${sameColorSameCat.length}点あります。一度手持ちと比べてみると良いかもしれません。`
      : "手持ちに似たものは少なめです。使うシーンが明確なら検討の価値があります。";
  }

  const output = {
    similarity_score: similarityScore,
    compatibility_score: Math.max(0, 100 - similarityScore),
    recommendation_level: recommendation,
    similar_item_ids: similar.slice(0, 10).map((i: any) => i.id),
    ai_comment: aiComment,
  };

  // 結果保存
  await svc.from("purchase_check_results").insert({
    user_id: user.id,
    purchase_memo_id: memo.id,
    result_type: "shopping_check",
    similarity_score: output.similarity_score,
    compatibility_score: output.compatibility_score,
    recommendation_level: output.recommendation_level,
    similar_item_ids: output.similar_item_ids,
    ai_comment: output.ai_comment,
  });
  await svc.from("feature_usage_logs").insert({
    user_id: user.id,
    feature_name: FEATURE.shoppingCheck,
    api_provider: aiProvider,
    api_model: aiModel,
    success: true,
    latency_ms: Date.now() - started,
  });

  return jsonResponse(output);
});
