// =============================================================
// Edge Function: share-card-text
// 仕様書 10.5 に対応：SNS共有カード用の投稿文とハッシュタグを生成する
// =============================================================
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { getAuthUser, serviceClient, userClient } from "../_shared/supabase.ts";
import { checkMonthlyUsage, FEATURE } from "../_shared/limits.ts";
import { getAiProvider } from "../_shared/ai_router.ts";

interface RequestBody {
  card_type?: string; // outfit | weather_outfit | diagnosis | overspend | cost
  source_id?: string;
}

const BASE_HASHTAGS = ["#CLOSETTA", "#クローゼッタ", "#今日のコーデ"];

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
  const cardType = body.card_type ?? "outfit";

  // 月次制限（共有カード作成）
  const decision = await checkMonthlyUsage(supabase, user.id, FEATURE.shareCard);
  if (!decision.allowed) {
    return jsonResponse(
      { error: decision.reason, code: "LIMIT_REACHED", limit_reached: true, is_premium: decision.isPremium },
      402,
    );
  }

  // ソース情報（コーデ）取得
  let context = "";
  if (body.source_id && (cardType === "outfit" || cardType === "weather_outfit")) {
    const { data: outfit } = await supabase
      .from("outfits")
      .select("name, scene, ai_comment")
      .eq("id", body.source_id)
      .maybeSingle();
    if (outfit) {
      context = `コーデ名:${outfit.name ?? ""} シーン:${outfit.scene ?? ""} コメント:${outfit.ai_comment ?? ""}`;
    }
  }

  const provider = getAiProvider();
  let text = "";
  let hashtags: string[] = [...BASE_HASHTAGS];
  let aiProvider = provider.name;
  let aiModel = provider.defaultModel;

  try {
    const prompt = `あなたはCLOSETTAのSNS投稿文アシスタントです。販売や購入を促さず、やさしい口調で短い投稿文を作ります。体型や容姿には触れません。
カードタイプ:${cardType}
${context}
出力JSON: { "text": "string(100字以内)", "hashtags": ["#...","#..."] }`;
    const r = await provider.chatJson([
      { role: "system", content: "出力は必ずJSONで。" },
      { role: "user", content: prompt },
    ]);
    aiProvider = r.provider;
    aiModel = r.model;
    const parsed = JSON.parse(r.text);
    if (typeof parsed.text === "string") text = parsed.text;
    if (Array.isArray(parsed.hashtags)) {
      hashtags = Array.from(
        new Set([...BASE_HASHTAGS, ...parsed.hashtags.filter((h: unknown) => typeof h === "string")]),
      ).slice(0, 8);
    }
  } catch { /* fallback */ }

  if (!text) {
    text = "今日のコーデを記録しました。お気に入りの組み合わせです。";
    hashtags = [...BASE_HASHTAGS, "#着回し", "#おうちクローゼット"];
  }

  await svc.from("feature_usage_logs").insert({
    user_id: user.id,
    feature_name: FEATURE.shareCard,
    api_provider: aiProvider,
    api_model: aiModel,
    success: true,
    latency_ms: Date.now() - started,
  });

  return jsonResponse({ text, hashtags });
});
