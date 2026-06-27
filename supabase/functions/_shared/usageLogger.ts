// =============================================================
// 利用ログ保存 + Free/Premium 利用制限チェック
//   - feature_usage_logs / ai_suggestions への保存
//   - 日次/月次の利用回数判定
// =============================================================
import { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

export const FEATURE = {
  aiOutfit: "ai_outfit",
  aiDiagnosis: "ai_diagnosis",
  shoppingCheck: "ai_shopping_check",
  shareCard: "share_card",
  aiTagging: "ai_tagging",
} as const;

const DAILY = {
  free: { ai_outfit: 1, ai_outfit_reward_cap: 3, ai_tagging: 1 },
  premium: { ai_outfit: 10, ai_tagging: 100 },
};
const MONTHLY = {
  free: { ai_diagnosis: 1, ai_shopping_check: 1, share_card: 3 },
  premium: { ai_diagnosis: 100, ai_shopping_check: 100, share_card: 100 },
};

export interface UsageDecision {
  allowed: boolean;
  isPremium: boolean;
  usedToday: number;
  limit: number;
  reason?: string;
}

async function isPremium(db: SupabaseClient, userId: string): Promise<boolean> {
  const { data } = await db.from("users").select("plan").eq("id", userId).maybeSingle();
  return data?.plan === "premium";
}

/** AIコーデの日次利用可否（Freeは基本1回 + reward_credits、最大3回） */
export async function checkAiOutfitUsage(
  db: SupabaseClient,
  userId: string,
): Promise<UsageDecision> {
  const premium = await isPremium(db, userId);
  const { data: usedData } = await db.rpc("count_feature_usage_today", {
    p_user_id: userId,
    p_feature_name: FEATURE.aiOutfit,
  });
  const usedToday = (usedData as number) ?? 0;

  if (premium) {
    const limit = DAILY.premium.ai_outfit;
    return {
      allowed: usedToday < limit,
      isPremium: true,
      usedToday,
      limit,
      reason: usedToday < limit ? undefined : "本日のPremium利用回数に達しました。",
    };
  }
  const { data: bal } = await db
    .from("user_credit_balances")
    .select("reward_credits")
    .eq("user_id", userId)
    .maybeSingle();
  const reward = bal?.reward_credits ?? 0;
  const limit = Math.min(DAILY.free.ai_outfit + reward, DAILY.free.ai_outfit_reward_cap);
  return {
    allowed: usedToday < limit,
    isPremium: false,
    usedToday,
    limit,
    reason: usedToday < limit ? undefined : "無料プランのAIコーデ提案回数を使い切りました。",
  };
}

/** 月次機能（診断・買い物前チェック・共有カード）の利用可否 */
export async function checkMonthlyUsage(
  db: SupabaseClient,
  userId: string,
  feature: string,
): Promise<UsageDecision> {
  const premium = await isPremium(db, userId);
  const { data: usedData } = await db.rpc("count_feature_usage_this_month", {
    p_user_id: userId,
    p_feature_name: feature,
  });
  const usedToday = (usedData as number) ?? 0;
  const table = premium ? MONTHLY.premium : MONTHLY.free;
  const limit = (table as Record<string, number>)[feature] ?? 0;
  return {
    allowed: usedToday < limit,
    isPremium: premium,
    usedToday,
    limit,
    reason: usedToday < limit ? undefined : "今月の無料利用回数を使い切りました。",
  };
}

// ------------------------------------------------------------
// 保存ヘルパー（service_role クライアントで呼ぶ）
// ------------------------------------------------------------
export async function logFeatureUsage(admin: SupabaseClient, p: {
  userId: string;
  featureName: string;
  creditCost?: number;
  apiProvider?: string;
  apiModel?: string;
  estimatedApiCost?: number;
  success?: boolean;
  errorMessage?: string | null;
  latencyMs?: number;
}): Promise<void> {
  await admin.from("feature_usage_logs").insert({
    user_id: p.userId,
    feature_name: p.featureName,
    credit_cost: p.creditCost ?? 0,
    api_provider: p.apiProvider ?? null,
    api_model: p.apiModel ?? null,
    estimated_api_cost: p.estimatedApiCost ?? null,
    success: p.success ?? true,
    error_message: p.errorMessage ?? null,
    latency_ms: p.latencyMs ?? null,
  });
}

export async function logAiSuggestion(admin: SupabaseClient, p: {
  userId: string;
  suggestionType: string;
  input: unknown;
  output: unknown;
  provider?: string;
  model?: string;
  estimatedCost?: number;
}): Promise<void> {
  await admin.from("ai_suggestions").insert({
    user_id: p.userId,
    suggestion_type: p.suggestionType,
    input_json: p.input,
    output_json: p.output,
    model_provider: p.provider ?? null,
    model_name: p.model ?? null,
    estimated_cost: p.estimatedCost ?? null,
  });
}
