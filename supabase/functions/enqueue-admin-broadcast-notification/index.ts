// =============================================================
// Edge Function: enqueue-admin-broadcast-notification（管理者一斉配信・キュー投入）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - JWT 本人特定 → has_admin_permission でサーバー側判定
//      dryRun   : notification.preview
//      本送信   : notification.send
//    （管理者である / is_active / Role に権限 / AAL2 を一括で強制・0028）
//  - その場で全端末へ送信しない。notification_jobs へ投入して 202 を返す
//    （送信は既存 send-notification-jobs Cron が担う）
//  - 対象は「有効 Token かつ master_enabled かつ announcement_enabled」に加え、
//    固定 Schema の audience（plan / platform / appVersion）で絞り込む
//  - dryRun で対象件数プレビュー（送信しない）。実送信と同じ条件で数える
//  - 予約配信: scheduledFor（ISO 8601・UTC 保存・最大90日先・過去5分より古いと400）
//  - 冪等: notification_broadcasts.idempotency_key の unique 制約。再送は既存を返す
//  - レート制限（5分に1回・1日10回）。title/body/deepLink を検証（allowlist）
//  - Token・メール・JWT・本文全文はログ・監査ログ・レスポンスに出さない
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

// deep link プリセット → 実 route（アプリの kPushRouteAllowlist と一致）。
// 任意URL・http(s)・任意IDを含む route・Storage URL は受け取らない。
const DEEP_LINK_ROUTES: Record<string, string> = {
  none: "",
  home: "/home",
  closet: "/closet",
  wear_log: "/wear-log",
  notification_settings: "/settings",
};
// プリセット経由で得た route を、実 route 側でも二重に検証する。
const ROUTE_ALLOWLIST = new Set(Object.values(DEEP_LINK_ROUTES));

const RATE_WINDOW_MS = 5 * 60 * 1000; // 5分に1回
const DAILY_CAP = 10;
const MAX_TITLE = 60;
const MAX_BODY = 200;
const SCHEDULE_PAST_TOLERANCE_MS = 5 * 60 * 1000; // 過去5分までは即時扱い
const SCHEDULE_MAX_AHEAD_MS = 90 * 24 * 60 * 60 * 1000; // 最大90日先
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const APP_VERSION_RE = /^[0-9A-Za-z._+-]{1,20}$/;

const PLAN_VALUES = new Set(["all", "free", "premium"]);
const PLATFORM_VALUES = new Set(["all", "android", "ios"]);

type Audience = {
  plan: "all" | "free" | "premium";
  platform: "all" | "android" | "ios";
  appVersion: string | null;
};

/// 任意 SQL・任意カラム名・任意 JSONPath を受け取らない固定 Schema の検証。
function parseAudience(raw: unknown): Audience | null {
  const src = (raw ?? {}) as Record<string, unknown>;
  if (typeof src !== "object" || Array.isArray(src)) return null;
  const plan = String(src.plan ?? "all");
  const platform = String(src.platform ?? "all");
  if (!PLAN_VALUES.has(plan) || !PLATFORM_VALUES.has(platform)) return null;

  let appVersion: string | null = null;
  if (src.appVersion !== null && src.appVersion !== undefined) {
    const v = String(src.appVersion).trim();
    if (v.length > 0) {
      if (!APP_VERSION_RE.test(v)) return null;
      appVersion = v;
    }
  }
  return {
    plan: plan as Audience["plan"],
    platform: platform as Audience["platform"],
    appVersion,
  };
}

type ScheduleResult =
  | { ok: true; scheduledForIso: string; isScheduled: boolean }
  | { ok: false };

/// null / 現在以前 → 即時。未来 → 予約。過去5分より古い・90日超・不正形式 → 400。
function parseSchedule(raw: unknown, nowMs: number): ScheduleResult {
  if (raw === null || raw === undefined || raw === "") {
    return { ok: true, scheduledForIso: new Date(nowMs).toISOString(), isScheduled: false };
  }
  if (typeof raw !== "string") return { ok: false };
  const at = new Date(raw).getTime();
  if (!Number.isFinite(at)) return { ok: false };
  if (at < nowMs - SCHEDULE_PAST_TOLERANCE_MS) return { ok: false };
  if (at > nowMs + SCHEDULE_MAX_AHEAD_MS) return { ok: false };
  if (at <= nowMs) {
    return { ok: true, scheduledForIso: new Date(nowMs).toISOString(), isScheduled: false };
  }
  return { ok: true, scheduledForIso: new Date(at).toISOString(), isScheduled: true };
}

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

  async function logAudit(
    action: string,
    result: "success" | "failure" | "denied",
    // deno-lint-ignore no-explicit-any
    summary: Record<string, any> | null,
    targetId: string | null,
  ): Promise<void> {
    try {
      await authClient.rpc("log_admin_audit", {
        p_action: action,
        p_result: result,
        p_target_type: "notification_broadcasts",
        p_target_id: targetId,
        p_reason: null,
        p_before_summary: null,
        p_after_summary: summary,
        p_request_id: requestId,
        p_user_agent_summary: null,
      });
    } catch (_) {
      // 監査ログの失敗は配信処理を止めない。
    }
  }

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }
  const isDryRun = payload.dryRun === true;

  // --- 管理者権限をサーバー側で再確認（DB が唯一の真実・既存の防御を維持）---
  const { data: adminRow } = await admin
    .from("admin_users")
    .select("user_id")
    .eq("user_id", user.id)
    .maybeSingle();
  if (!adminRow) {
    console.warn("[admin-broadcast]", JSON.stringify({
      requestId,
      outcome: "forbidden",
    }));
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // --- Permission / AAL2 をサーバー側で強制（dryRun と本送信で分ける・§6.2）---
  const requiredPermission = isDryRun
    ? "notification.preview"
    : "notification.send";
  const { data: allowed, error: permError } = await authClient.rpc(
    "has_admin_permission",
    { p_permission_key: requiredPermission },
  );
  if (permError || allowed !== true) {
    console.warn("[admin-broadcast]", JSON.stringify({
      requestId,
      outcome: "forbidden",
    }));
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // --- 入力検証（dryRun でも実送信と同じ内容・条件を検証する）---
  const audience = parseAudience(payload.audience);
  if (audience === null) {
    return json({ error: "不正な配信対象です", code: "INVALID_AUDIENCE" }, 400);
  }
  const preset = String(payload.deepLink ?? payload.route ?? "none");
  if (!Object.hasOwn(DEEP_LINK_ROUTES, preset)) {
    return json({ error: "不正な遷移先です", code: "INVALID_ROUTE" }, 400);
  }
  const route = DEEP_LINK_ROUTES[preset];
  if (!ROUTE_ALLOWLIST.has(route)) {
    return json({ error: "不正な遷移先です", code: "INVALID_ROUTE" }, 400);
  }

  const nowMs = Date.now();
  const schedule = parseSchedule(payload.scheduledFor, nowMs);
  if (!schedule.ok) {
    return json(
      { error: "配信日時が不正です", code: "INVALID_SCHEDULE" },
      400,
    );
  }

  // --- 対象抽出（有効Token かつ master + announcement ON かつ audience 一致）---
  // device_push_tokens（有効・platform / app_version で絞り込み）
  let tokenQuery = admin
    .from("device_push_tokens")
    .select("user_id, platform, app_version")
    .is("invalidated_at", null);
  if (audience.platform !== "all") {
    tokenQuery = tokenQuery.eq("platform", audience.platform);
  }
  if (audience.appVersion !== null) {
    tokenQuery = tokenQuery.eq("app_version", audience.appVersion);
  }
  const { data: matchedTokens } = await tokenQuery;

  // 除外内訳の表示用に、条件を付けない有効 Token 数も取る（件数のみ）。
  const { count: activeTokenTotal } = await admin
    .from("device_push_tokens")
    .select("id", { count: "exact", head: true })
    .is("invalidated_at", null);
  const { count: invalidTokenTotal } = await admin
    .from("device_push_tokens")
    .select("id", { count: "exact", head: true })
    .not("invalidated_at", "is", null);

  const matchedUserIds = [
    ...new Set((matchedTokens ?? []).map((t) => t.user_id as string)),
  ];

  // notification_settings（master + announcement ON）
  let eligibleUserIds: string[] = [];
  if (matchedUserIds.length > 0) {
    const { data: settingsRows } = await admin
      .from("notification_settings")
      .select("user_id")
      .in("user_id", matchedUserIds)
      .eq("master_enabled", true)
      .eq("announcement_enabled", true);
    eligibleUserIds = (settingsRows ?? []).map((s) => s.user_id as string);
  }

  // plan（public.users.plan）
  if (audience.plan !== "all" && eligibleUserIds.length > 0) {
    const { data: planRows } = await admin
      .from("users")
      .select("id")
      .in("id", eligibleUserIds)
      .eq("plan", audience.plan);
    eligibleUserIds = (planRows ?? []).map((u) => u.id as string);
  }

  const eligibleSet = new Set(eligibleUserIds);
  const targetDeviceCount = (matchedTokens ?? [])
    .filter((t) => eligibleSet.has(t.user_id as string)).length;
  const targetUserCount = eligibleUserIds.length;

  // 除外内訳（件数のみ・User ID / Token は出さない）
  const conditionExcludedCount =
    Math.max(0, (activeTokenTotal ?? 0) - (matchedTokens?.length ?? 0));
  const settingsExcludedCount =
    Math.max(0, (matchedTokens?.length ?? 0) - targetDeviceCount);

  // --- dryRun: 件数のみ返す（送信しない）---
  if (isDryRun) {
    await logAudit("notification.broadcast_preview", "success", {
      audiencePlan: audience.plan,
      audiencePlatform: audience.platform,
      audienceAppVersion: audience.appVersion === null ? "all" : "exact",
      deepLink: preset,
      mode: schedule.isScheduled ? "scheduled" : "immediate",
      targetUserCount,
      targetDeviceCount,
    }, null);
    return json({
      success: true,
      targetUserCount,
      targetDeviceCount,
      settingsExcludedCount,
      invalidTokenCount: invalidTokenTotal ?? 0,
      conditionExcludedCount,
      // 旧クライアント互換（Flutter 管理画面）
      skippedCount: settingsExcludedCount + conditionExcludedCount,
    });
  }

  // --- 本送信（キュー投入）---
  const title = String(payload.title ?? "").trim().slice(0, MAX_TITLE);
  const bodyText = String(payload.body ?? "").trim().slice(0, MAX_BODY);
  const idempotencyKey = String(payload.idempotencyKey ?? "");
  if (!title || !bodyText) {
    return json({ error: "タイトルと本文を入力してください" }, 400);
  }
  if (!UUID_RE.test(idempotencyKey)) {
    return json({ error: "不正なリクエストです" }, 400);
  }
  if (targetUserCount === 0) {
    return json({ error: "配信対象がありません", code: "NO_TARGETS" }, 400);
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
  const { data: recent } = await admin
    .from("notification_broadcasts")
    .select("created_at")
    .eq("created_by", user.id)
    .gte("created_at", new Date(nowMs - 24 * 60 * 60 * 1000).toISOString())
    .order("created_at", { ascending: false });
  const logs = recent ?? [];
  if (logs.length >= DAILY_CAP) {
    return json(
      { error: "本日の配信上限に達しました", code: "RATE_LIMITED" },
      429,
    );
  }
  if (
    logs.length > 0 &&
    nowMs - new Date(logs[0].created_at as string).getTime() < RATE_WINDOW_MS
  ) {
    return json(
      { error: "しばらくしてから配信してください", code: "RATE_LIMITED" },
      429,
    );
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
      audience_config: {
        plan: audience.plan,
        platform: audience.platform,
        appVersion: audience.appVersion,
      },
      status: "queued",
      scheduled_for: schedule.scheduledForIso,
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
    await logAudit("notification.broadcast_queued", "failure", null, null);
    return json({ error: "配信の登録に失敗しました" }, 500);
  }

  // ユーザー単位で notification_jobs に投入（送信は Cron が各端末へ）。
  // route_params には「安全な配信対象条件」だけを保存する（任意 SQL は保存しない）。
  // send-notification-jobs は admin_broadcast の Job に限りこの条件で Token を絞る。
  const broadcastId = broadcast.id as string;
  const jobs = eligibleUserIds.map((uid) => ({
    user_id: uid,
    notification_type: "admin_broadcast",
    scheduled_for: schedule.scheduledForIso,
    dedupe_key: `broadcast:${broadcastId}:${uid}`,
    title,
    body: bodyText,
    route: route || "/home",
    route_params: {
      broadcast_id: broadcastId,
      target_platform: audience.platform,
      target_app_version: audience.appVersion,
    },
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

  await logAudit("notification.broadcast_queued", "success", {
    audiencePlan: audience.plan,
    audiencePlatform: audience.platform,
    audienceAppVersion: audience.appVersion === null ? "all" : "exact",
    deepLink: preset,
    mode: schedule.isScheduled ? "scheduled" : "immediate",
    scheduledFor: schedule.scheduledForIso,
    targetUserCount,
    targetDeviceCount,
  }, broadcastId);

  console.info("[admin-broadcast]", JSON.stringify({
    requestId,
    outcome: "queued",
    scheduled: schedule.isScheduled,
    targetUserCount,
    targetDeviceCount,
  }));
  return json({
    success: true,
    broadcastId,
    targetUserCount,
    targetDeviceCount,
    scheduledFor: schedule.scheduledForIso,
    scheduled: schedule.isScheduled,
  }, 202);
});
