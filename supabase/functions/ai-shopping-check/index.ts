// =============================================================
// Edge Function: ai-shopping-check（買い物前チェック）
// 色・カテゴリ・ブランド・価格を手持ちと比較。v1は簡易モック判定。
// =============================================================
import { handleCorsPreflight } from "../_shared/cors.ts";
import { errorResponse, limitReached, success, unauthorized, validationError } from "../_shared/response.ts";
import { getAuthUser } from "../_shared/auth.ts";
import { adminClient, userClient } from "../_shared/supabaseAdmin.ts";
import { isUuid, parseJsonBody } from "../_shared/validation.ts";
import { checkMonthlyUsage, FEATURE, logFeatureUsage } from "../_shared/usageLogger.ts";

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
  if (!isUuid(body.purchase_memo_id)) {
    return validationError("purchase_memo_id は必須（UUID）です");
  }
  const memoId = body.purchase_memo_id as string;

  const decision = await checkMonthlyUsage(db, user.id, FEATURE.shoppingCheck);
  if (!decision.allowed) {
    return limitReached(decision.reason ?? "利用上限に達しました", decision.isPremium);
  }

  const { data: memo, error: memoErr } = await db
    .from("purchase_memos").select("*").eq("id", memoId).maybeSingle();
  if (memoErr || !memo) return errorResponse("購入予定メモが見つかりません", 404);

  const { data: itemsData } = await db
    .from("wardrobe_items")
    .select("id, item_name, main_category, color")
    .eq("is_archived", false).eq("ownership_status", "owned");
  const items = itemsData ?? [];

  const similar = items.filter((it) =>
    (memo.category && it.main_category === memo.category) ||
    (memo.color && it.color === memo.color)
  );
  const sameColorCat = items.filter((it) =>
    memo.category && it.main_category === memo.category &&
    memo.color && it.color === memo.color
  );

  const similarityScore = Math.min(100, similar.length * 15 + sameColorCat.length * 25);
  const recommendation = similarityScore >= 60 ? "hold" : "ok";
  const aiComment = sameColorCat.length > 0
    ? `似た色の${memo.category ?? "アイテム"}がすでにあります。購入前に手持ち服で代用できるか確認してもよさそうです。`
    : "手持ちに似たものは少なめです。使うシーンが明確なら検討の価値があります。";

  const output = {
    recommendation_level: recommendation,
    similar_items: similar.slice(0, 10).map((i) => i.id),
    compatibility_score: Math.max(0, 100 - similarityScore),
    similarity_score: similarityScore,
    ai_comment: aiComment,
  };

  await admin.from("purchase_check_results").insert({
    user_id: user.id,
    purchase_memo_id: memoId,
    result_type: "shopping_check",
    similarity_score: output.similarity_score,
    compatibility_score: output.compatibility_score,
    recommendation_level: output.recommendation_level,
    similar_item_ids: output.similar_items,
    ai_comment: output.ai_comment,
  });
  await logFeatureUsage(admin, {
    userId: user.id, featureName: FEATURE.shoppingCheck,
    apiProvider: "mock", apiModel: "mock-1", success: true, latencyMs: Date.now() - started,
  });

  return success(output);
});
