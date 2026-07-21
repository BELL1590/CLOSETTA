// =============================================================
// Edge Function: enqueue-admin-broadcast-notification（管理者一斉配信・キュー投入）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - JWT 本人特定 → admin_users で管理者再確認（非adminは403）
//  - その場で全端末へ送信しない。notification_jobs へ投入して 202 を返す
//    （送信は既存 send-notification-jobs Cron が担う）
//  - 対象は「有効 Token かつ master_enabled かつ announcement_enabled」の
//    ユーザー（端末Token単位で送信。ユーザー単位のジョブ→各端末へ配信）
//  - dryRun で対象件数プレビュー（送信しない）
//  - 冪等: notification_broadcasts.idempotency_key の unique 制約。再送は既存を返す
//  - レート制限（5分に1回・1日10回）。title/body/route を検証（allowlist）
//  - Token・メール・JWT はログ・レスポンスに出さない
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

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

const DEEP_LINK_ROUTES: Record<string, string> = {
  home: "/home",
  closet: "/closet",
  notification_settings: "/settings",
  none: "",
};
const ROUTE_ALLOWLIST = new Set(["/home", "/closet", "/settings", ""]);

const RATE_WINDOW_MS = 5 * 60 * 1000; // 5分に1回
const DAILY_CAP = 10;
const MAX_TITLE = 60;
const MAX_BODY = 200;
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "認証が必要です" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const authClient = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    },
  );
  const { data: { user }, error: userError } = await authClient.auth.getUser();
  if (userError || !user) return json({ error: "認証が必要です" }, 401);

  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // 管理者権限をサーバー側で再確認
  const { data: adminRow } = await admin
    .from("admin_users")
    .select("user_id")
    .eq("user_id", user.id)
    .maybeSingle();
  if (!adminRow) return json({ error: "権限がありません" }, 403);

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }

  // --- 対象端末の集計（有効Token かつ master + announcement ON）---
  // device_push_tokens（有効）× notification_settings（ON）を突き合わせる。
  const { data: activeTokens } = await admin
    .from("device_push_tokens")
    .select("user_id")
    .is("invalidated_at", null);
  const tokenUserIds = [...new Set((activeTokens ?? []).map((t) => t.user_id))];
  const targetDeviceCountRaw = activeTokens?.length ?? 0;

  let eligibleUserIds: string[] = [];
  if (tokenUserIds.length > 0) {
    const { data: settingsRows } = await admin
      .from("notification_settings")
      .select("user_id")
      .in("user_id", tokenUserIds)
      .eq("master_enabled", true)
      .eq("announcement_enabled", true);
    eligibleUserIds = (settingsRows ?? []).map((s) => s.user_id);
  }
  const eligibleSet = new Set(eligibleUserIds);
  const targetDeviceCount = (activeTokens ?? [])
    .filter((t) => eligibleSet.has(t.user_id)).length;
  const targetUserCount = eligibleUserIds.length;
  const skippedCount = targetDeviceCountRaw - targetDeviceCount;

  // --- dryRun: 件数のみ返す（送信しない）---
  if (payload.dryRun === true) {
    return json({
      success: true,
      targetUserCount,
      targetDeviceCount,
      skippedCount,
    });
  }

  // --- 本送信（キュー投入）---
  const title = String(payload.title ?? "").trim().slice(0, MAX_TITLE);
  const bodyText = String(payload.body ?? "").trim().slice(0, MAX_BODY);
  const preset = String(payload.deepLink ?? payload.route ?? "none");
  const route = DEEP_LINK_ROUTES[preset] ?? "";
  const idempotencyKey = String(payload.idempotencyKey ?? "");
  if (!title || !bodyText) {
    return json({ error: "タイトルと本文を入力してください" }, 400);
  }
  if (!ROUTE_ALLOWLIST.has(route)) {
    return json({ error: "不正な遷移先です" }, 400);
  }
  if (!UUID_RE.test(idempotencyKey)) {
    return json({ error: "不正なリクエストです" }, 400);
  }

  // 冪等: 既存キーがあればそれを返す（二重配信しない）
  const { data: existing } = await admin
    .from("notification_broadcasts")
    .select("id, status, target_count, queued_count")
    .eq("idempotency_key", idempotencyKey)
    .maybeSingle();
  if (existing) {
    return json({
      success: true,
      broadcastId: existing.id,
      targetUserCount,
      targetDeviceCount,
      duplicate: true,
    }, 202);
  }

  // レート制限（5分に1回・1日10回）
  const nowMs = Date.now();
  const { data: recent } = await admin
    .from("notification_broadcasts")
    .select("created_at")
    .eq("created_by", user.id)
    .gte("created_at", new Date(nowMs - 24 * 60 * 60 * 1000).toISOString())
    .order("created_at", { ascending: false });
  const logs = recent ?? [];
  if (logs.length >= DAILY_CAP) {
    return json({ error: "本日の配信上限に達しました" }, 429);
  }
  if (
    logs.length > 0 &&
    nowMs - new Date(logs[0].created_at as string).getTime() < RATE_WINDOW_MS
  ) {
    return json({ error: "しばらくしてから配信してください" }, 429);
  }

  // broadcast 作成（unique 競合＝別リクエストが先行→既存を返す）
  const { data: broadcast, error: insertError } = await admin
    .from("notification_broadcasts")
    .insert({
      created_by: user.id,
      title,
      body: bodyText,
      route: route || null,
      audience: "all_active_users",
      status: "queued",
      target_count: targetDeviceCount,
      queued_count: targetUserCount,
      idempotency_key: idempotencyKey,
    })
    .select("id")
    .single();
  if (insertError || !broadcast) {
    // unique 違反（同時実行）→ 既存を返す
    const { data: dup } = await admin
      .from("notification_broadcasts")
      .select("id")
      .eq("idempotency_key", idempotencyKey)
      .maybeSingle();
    if (dup) {
      return json({
        success: true,
        broadcastId: dup.id,
        targetUserCount,
        targetDeviceCount,
        duplicate: true,
      }, 202);
    }
    console.error("[admin-broadcast]", JSON.stringify({
      requestId,
      outcome: "insert_error",
    }));
    return json({ error: "配信の登録に失敗しました" }, 500);
  }

  // ユーザー単位で notification_jobs に投入（送信は Cron が各端末へ）
  const broadcastId = broadcast.id;
  const nowIso = new Date().toISOString();
  const jobs = eligibleUserIds.map((uid) => ({
    user_id: uid,
    notification_type: "admin_broadcast",
    scheduled_for: nowIso,
    dedupe_key: `broadcast:${broadcastId}:${uid}`,
    title,
    body: bodyText,
    route: route || "/home",
    route_params: { broadcast_id: broadcastId },
    status: "queued",
  }));
  for (let i = 0; i < jobs.length; i += 500) {
    await admin
      .from("notification_jobs")
      .upsert(jobs.slice(i, i + 500), {
        onConflict: "dedupe_key",
        ignoreDuplicates: true,
      });
  }

  console.info("[admin-broadcast]", JSON.stringify({
    requestId,
    outcome: "queued",
    targetUserCount,
    targetDeviceCount,
  }));
  return json({
    success: true,
    broadcastId,
    targetUserCount,
    targetDeviceCount,
  }, 202);
});
