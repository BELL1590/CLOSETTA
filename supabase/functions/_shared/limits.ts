// =============================================================
// Free / Premium 制限の定義
// 仕様書 12. Free制限ロジック に対応
// =============================================================
import { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

export const FEATURE = {
  aiOutfit: "ai_outfit",
  aiDiagnosis: "ai_diagnosis",
  shoppingCheck: "ai_shopping_check",
  shareCard: "share_card",
  aiTagging: "ai_tagging",
} as const;

// 1日あたりの上限
export const DAILY_LIMITS = {
  free: { ai_outfit: 1, ai_outfit_with_reward_max: 3, ai_tagging: 1 },
  premium: { ai_outfit: 10, ai_tagging: 100 },
};

// 1ヶ月あたりの上限
export const MONTHLY_LIMITS = {
  free: { ai_diagnosis: 1, ai_shopping_check: 1, share_card: 3 },
  premium: { ai_diagnosis: 100, ai_shopping_check: 100, share_card: 100 },
};

export interface UsageDecision {
  allowed: boolean;
  reason?: string;
  usedToday?: number;
  limit?: number;
  isPremium: boolean;
}

/** users.plan を取得して premium 判定 */
export async function isPremium(
  supabase: SupabaseClient,
  userId: string,
): Promise<boolean> {
  const { data } = await supabase
    .from("users")
    .select("plan")
    .eq("id", userId)
    .maybeSingle();
  return data?.plan === "premium";
}

/**
 * AIコーデの日次利用可否を判定。
 * リワード視聴で付与した reward_credits を「追加回数」として扱う。
 */
export async function checkAiOutfitUsage(
  supabase: SupabaseClient,
  userId: string,
): Promise<UsageDecision> {
  const premium = await isPremium(supabase, userId);

  const { data: usedTodayData } = await supabase.rpc(
    "count_feature_usage_today",
    { p_user_id: userId, p_feature_name: FEATURE.aiOutfit },
  );
  const usedToday = (usedTodayData as number) ?? 0;

  if (premium) {
    const limit = DAILY_LIMITS.premium.ai_outfit;
    return {
      allowed: usedToday < limit,
      usedToday,
      limit,
      isPremium: true,
      reason: usedToday < limit ? undefined : "本日のPremium利用回数に達しました。",
    };
  }

  // Free: 基本1回 + リワードクレジット分（最大3回まで）
  const { data: balance } = await supabase
    .from("user_credit_balances")
    .select("reward_credits")
    .eq("user_id", userId)
    .maybeSingle();
  const rewardCredits = balance?.reward_credits ?? 0;

  const base = DAILY_LIMITS.free.ai_outfit;
  const cap = DAILY_LIMITS.free.ai_outfit_with_reward_max;
  const effectiveLimit = Math.min(base + rewardCredits, cap);

  return {
    allowed: usedToday < effectiveLimit,
    usedToday,
    limit: effectiveLimit,
    isPremium: false,
    reason:
      usedToday < effectiveLimit
        ? undefined
        : "無料プランのAIコーデ提案回数を使い切りました。",
  };
}

/** 月次機能の利用可否（診断・買い物前チェック・共有カード） */
export async function checkMonthlyUsage(
  supabase: SupabaseClient,
  userId: string,
  feature: string,
): Promise<UsageDecision> {
  const premium = await isPremium(supabase, userId);
  const { data: usedData } = await supabase.rpc(
    "count_feature_usage_this_month",
    { p_user_id: userId, p_feature_name: feature },
  );
  const used = (usedData as number) ?? 0;
  const limits = premium ? MONTHLY_LIMITS.premium : MONTHLY_LIMITS.free;
  const limit = (limits as Record<string, number>)[feature] ?? 0;
  return {
    allowed: used < limit,
    usedToday: used,
    limit,
    isPremium: premium,
    reason: used < limit ? undefined : "今月の無料利用回数を使い切りました。",
  };
}
