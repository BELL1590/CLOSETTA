// =============================================================
// Edge Function: share-card-text（SNS投稿文・ハッシュタグ生成）
// v1初期は mock 出力。フリマ出品文・販売文・商品リンクは生成しない。
// =============================================================
import { handleCorsPreflight } from "../_shared/cors.ts";
import { errorResponse, limitReached, success, unauthorized } from "../_shared/response.ts";
import { getAuthUser } from "../_shared/auth.ts";
import { adminClient, userClient } from "../_shared/supabaseAdmin.ts";
import { asString, parseJsonBody } from "../_shared/validation.ts";
import { checkMonthlyUsage, FEATURE, logFeatureUsage } from "../_shared/usageLogger.ts";
import { hasForbiddenText } from "../_shared/aiOutputValidator.ts";

const BASE_HASHTAGS = ["#CLOSETTA", "#クローゼッタ", "#今日のコーデ"];

const MOCK_TEXT: Record<string, string> = {
  weather_outfit: "今日は雨予報なので、濡れにくい靴と折りたたみ傘を合わせた通勤コーデにしました。",
  outfit: "今日のコーデを記録しました。お気に入りの組み合わせです。",
  diagnosis: "クローゼットを見直してみました。眠っている服も活用していきたいです。",
  overspend: "今月は買い足しを少し見送り。手持ちで着回しを楽しみます。",
  cost: "よく着る服のコスパを計算してみました。長く使えると嬉しい。",
};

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
  const cardType = asString(body.card_type, "outfit");

  const decision = await checkMonthlyUsage(db, user.id, FEATURE.shareCard);
  if (!decision.allowed) {
    return limitReached(decision.reason ?? "利用上限に達しました", decision.isPremium);
  }

  let text = MOCK_TEXT[cardType] ?? MOCK_TEXT.outfit;
  // 念のため禁止表現/URL混入チェック（安全側）
  if (hasForbiddenText(text)) text = MOCK_TEXT.outfit;

  const hashtags = Array.from(new Set([
    ...BASE_HASHTAGS,
    cardType === "weather_outfit" ? "#雨の日コーデ" : "#着回し",
    "#クローゼット管理",
  ]));

  await logFeatureUsage(admin, {
    userId: user.id, featureName: FEATURE.shareCard,
    apiProvider: "mock", apiModel: "mock-1", success: true, latencyMs: Date.now() - started,
  });

  return success({ text, hashtags });
});
