// =============================================================
// Edge Function: admin-dashboard-summary（管理ダッシュボード集計）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//
// 方針（Phase 5.29）:
//  - Platform 側で Verify JWT を ON にする
//  - Authorization ヘッダの JWT から現在ユーザーを特定する
//  - admin_users に存在しなければ 403（クライアント判定は信用しない）
//  - さらに has_admin_permission('dashboard.read') で Permission と AAL2 を強制
//    （Phase OPS-MIGRATE-ADMIN・管理画面は CLOSETTA Ops のみ）
//  - 集計は service_role で行う（Flutter に service_role は置かない）
//  - 個別ユーザーのメール一覧・詳細行動履歴は返さない（集計のみ）
//  - 存在しないテーブルの集計はスキップして 0/null にする（全体を落とさない）
// =============================================================
import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

/// 件数集計。テーブルが無い・権限が無い等で失敗したら null（→ 呼び出し側で 0 扱い）。
async function safeCount(
  db: SupabaseClient,
  table: string,
  filter?: (q: any) => any,
): Promise<number | null> {
  try {
    let q = db.from(table).select("*", { count: "exact", head: true });
    if (filter) q = filter(q);
    const { count, error } = await q;
    if (error) {
      console.error(`count ${table} failed:`, error.message);
      return null;
    }
    return count ?? 0;
  } catch (e) {
    console.error(`count ${table} threw:`, e);
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return json({ error: "POSTのみ対応しています" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // 1) JWT から本人を特定
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です" }, 401);

  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } =
    await authClient.auth.getUser(jwt);
  const userId = userData?.user?.id;
  if (userError || !userId) return json({ error: "認証が必要です" }, 401);

  // 2) サーバー側で管理者確認（admin_users に存在しなければ 403）
  const service = createClient(supabaseUrl, serviceKey);
  const { data: adminRow, error: adminError } = await service
    .from("admin_users")
    .select("user_id, role")
    .eq("user_id", userId)
    .maybeSingle();
  if (adminError) {
    console.error("admin check failed:", adminError.message);
    return json({ error: "管理者確認に失敗しました" }, 500);
  }
  if (!adminRow) return json({ error: "権限がありません" }, 403);

  // 2b) Permission / AAL2 をサーバー側で強制（Phase OPS-MIGRATE-ADMIN）。
  // has_admin_permission は「管理者である / is_active / Role に権限がある /
  // AAL2（TOTP MFA 済み）」をまとめて確認する（0028）。
  // Flutter 管理画面を撤去したため、この Endpoint は Ops 専用になる。
  const { data: allowed, error: permError } = await authClient.rpc(
    "has_admin_permission",
    { p_permission_key: "dashboard.read" },
  );
  if (permError || allowed !== true) {
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // 3) 集計（service_role・個人情報は返さない）
  const now = new Date();
  const todayUtc = new Date(Date.UTC(
    now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())).toISOString();
  const sevenDaysAgo =
    new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000).toISOString();

  const notes: string[] = [];

  const [
    totalUsers,
    newUsersToday,
    newUsers7d,
    premiumUsers,
    onboardingCompleted,
    weatherEnabled,
    wardrobeItems,
    purchaseMemos,
    outfits,
    wearLogs,
    rewardGrantsToday,
    rewardGrants7d,
  ] = await Promise.all([
    safeCount(service, "users"),
    safeCount(service, "users", (q) => q.gte("created_at", todayUtc)),
    safeCount(service, "users", (q) => q.gte("created_at", sevenDaysAgo)),
    safeCount(service, "users", (q) => q.eq("plan", "premium")),
    safeCount(service, "users", (q) => q.eq("onboarding_completed", true)),
    safeCount(service, "users", (q) => q.eq("weather_enabled", true)),
    safeCount(service, "wardrobe_items"),
    safeCount(service, "purchase_memos"),
    safeCount(service, "outfits"),
    safeCount(service, "wear_logs"),
    safeCount(service, "credit_transactions", (q) =>
      q.eq("transaction_type", "grant").eq("source", "reward_ad")
        .gte("created_at", todayUtc)),
    safeCount(service, "credit_transactions", (q) =>
      q.eq("transaction_type", "grant").eq("source", "reward_ad")
        .gte("created_at", sevenDaysAgo)),
  ]);

  // クレジット残高の合計・保有人数（テーブルが無ければ 0）
  let totalRemainingCredits = 0;
  let usersWithCredits = 0;
  try {
    const { data, error } = await service
      .from("user_credit_balances")
      .select("reward_credits, subscription_credits")
      .limit(10000);
    if (error) {
      console.error("credit balances failed:", error.message);
      notes.push("クレジット残高の集計に失敗しました");
    } else {
      for (const row of data ?? []) {
        const sum = (Number(row.reward_credits) || 0) +
          (Number(row.subscription_credits) || 0);
        totalRemainingCredits += sum;
        if (sum > 0) usersWithCredits += 1;
      }
    }
  } catch (e) {
    console.error("credit balances threw:", e);
    notes.push("クレジット残高の集計に失敗しました");
  }

  const total = totalUsers ?? 0;
  const premium = premiumUsers ?? 0;
  const completed = onboardingCompleted ?? 0;

  // 削除済みユーザーは行ごと消える（即削除運用）ため件数は追跡できない。
  notes.push("削除ユーザー数は即削除運用のため追跡していません");
  notes.push("30日削除猶予は未実装（Phase 5.30候補）");

  return json({
    overview: {
      totalUsers: total,
      newUsersToday: newUsersToday ?? 0,
      newUsers7d: newUsers7d ?? 0,
      freeUsers: Math.max(total - premium, 0),
      premiumUsers: premium,
    },
    users: {
      onboardingCompleted: completed,
      onboardingNotCompleted: Math.max(total - completed, 0),
      weatherEnabled: weatherEnabled ?? 0,
    },
    usage: {
      wardrobeItems: wardrobeItems ?? 0,
      purchaseMemos: purchaseMemos ?? 0,
      outfits: outfits ?? 0,
      wearLogs: wearLogs ?? 0,
    },
    credits: {
      totalRemainingCredits,
      rewardCreditsGrantedToday: rewardGrantsToday ?? 0,
      rewardCreditsGranted7d: rewardGrants7d ?? 0,
      usersWithCredits,
    },
    account: {
      deletedUsers7d: 0,
      deleteAccountFunctionAvailable: true,
    },
    system: {
      generatedAt: now.toISOString(),
      environment: "supabase",
      notes,
    },
  });
});
