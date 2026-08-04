// =============================================================
// Edge Function: cancel-admin-broadcast-notification（一斉配信のキャンセル）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - JWT 本人特定 → admin_users 再確認 → has_admin_permission('notification.send')
//    （管理者である / is_active / Role に権限 / AAL2 を一括で強制・0028）
//  - 未送信 Job（queued / retry）だけを cancelled にする
//  - sending / sent は変更しない（送信済み Push は取り消せない）
//  - 理由は reasonCode の allowlist のみ。自由文は受け取らない
//  - Push Token・メール・本文・User ID 一覧は返さない・ログにも出さない
//  - 監査ログ: notification.broadcast_cancelled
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

// 自由文の理由は受け取らない（監査ログへ個人情報・本文が混入しないようにする）。
const REASON_CODES = new Set([
  "operator_cancelled",
  "content_error",
  "audience_error",
  "schedule_change",
]);

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// キャンセル可能な broadcast の状態（完了済み・キャンセル済みは対象外）。
const CANCELLABLE_STATUSES = new Set(["queued", "processing"]);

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
    result: "success" | "failure" | "denied",
    // deno-lint-ignore no-explicit-any
    summary: Record<string, any> | null,
    targetId: string | null,
    reasonCode: string | null,
  ): Promise<void> {
    try {
      await authClient.rpc("log_admin_audit", {
        p_action: "notification.broadcast_cancelled",
        p_result: result,
        p_target_type: "notification_broadcasts",
        p_target_id: targetId,
        p_reason: reasonCode,
        p_before_summary: null,
        p_after_summary: summary,
        p_request_id: requestId,
        p_user_agent_summary: null,
      });
    } catch (_) {
      // 監査ログの失敗はキャンセル処理を止めない。
    }
  }

  // --- 管理者権限をサーバー側で再確認（DB が唯一の真実）---
  const { data: adminRow } = await admin
    .from("admin_users")
    .select("user_id")
    .eq("user_id", user.id)
    .maybeSingle();
  if (!adminRow) {
    console.warn("[admin-broadcast-cancel]", JSON.stringify({
      requestId,
      outcome: "forbidden",
    }));
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // --- Permission / AAL2 をサーバー側で強制（§6.3）---
  const { data: allowed, error: permError } = await authClient.rpc(
    "has_admin_permission",
    { p_permission_key: "notification.send" },
  );
  if (permError || allowed !== true) {
    console.warn("[admin-broadcast-cancel]", JSON.stringify({
      requestId,
      outcome: "forbidden_permission",
    }));
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // --- 入力検証 ---
  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }
  const broadcastId = String(payload.broadcastId ?? "");
  const reasonCode = String(payload.reasonCode ?? "operator_cancelled");
  if (!UUID_RE.test(broadcastId)) {
    return json({ error: "不正なリクエストです" }, 400);
  }
  if (!REASON_CODES.has(reasonCode)) {
    return json({ error: "不正な理由コードです" }, 400);
  }

  // --- Broadcast 取得 ---
  const { data: broadcast } = await admin
    .from("notification_broadcasts")
    .select("id, status, sent_count, cancelled_at")
    .eq("id", broadcastId)
    .maybeSingle();
  if (!broadcast) {
    return json({ error: "配信が見つかりません", code: "NOT_FOUND" }, 404);
  }
  if (!CANCELLABLE_STATUSES.has(String(broadcast.status))) {
    await logAudit("failure", { status: broadcast.status }, broadcastId, reasonCode);
    return json(
      { error: "この配信はキャンセルできません", code: "NOT_CANCELLABLE" },
      409,
    );
  }

  // --- 未送信 Job だけを cancelled にする ---
  // sending / sent / skipped / failed は変更しない（送信済みは取り消せない）。
  const nowIso = new Date().toISOString();
  const { data: cancelledJobs, error: jobError } = await admin
    .from("notification_jobs")
    .update({
      status: "cancelled",
      cancelled_at: nowIso,
      next_attempt_at: null,
      error_code: reasonCode,
      updated_at: nowIso,
    })
    .eq("notification_type", "admin_broadcast")
    .eq("route_params->>broadcast_id", broadcastId)
    .in("status", ["queued", "retry"])
    .select("id");
  if (jobError) {
    console.error("[admin-broadcast-cancel]", JSON.stringify({
      requestId,
      outcome: "job_update_error",
    }));
    await logAudit("failure", null, broadcastId, reasonCode);
    return json({ error: "キャンセルに失敗しました", code: "CANCEL_FAILED" }, 500);
  }
  const cancelledJobCount = cancelledJobs?.length ?? 0;

  // --- Broadcast を cancelled にする ---
  const { error: broadcastError } = await admin
    .from("notification_broadcasts")
    .update({
      status: "cancelled",
      cancelled_at: nowIso,
      cancelled_by: user.id,
      completed_at: nowIso,
    })
    .eq("id", broadcastId);
  if (broadcastError) {
    console.error("[admin-broadcast-cancel]", JSON.stringify({
      requestId,
      outcome: "broadcast_update_error",
    }));
    await logAudit("failure", { cancelledJobCount }, broadcastId, reasonCode);
    return json({ error: "キャンセルに失敗しました", code: "CANCEL_FAILED" }, 500);
  }

  const sentCount = Number(broadcast.sent_count ?? 0);
  const partiallySent = sentCount > 0;

  await logAudit("success", {
    cancelledJobCount,
    sentCountAtCancel: sentCount,
    partiallySent,
  }, broadcastId, reasonCode);

  console.info("[admin-broadcast-cancel]", JSON.stringify({
    requestId,
    outcome: "cancelled",
    cancelledJobCount,
    partiallySent,
  }));
  return json({
    success: true,
    broadcastId,
    cancelledJobCount,
    // 送信済みが 1 件でもあれば UI は「一部配信後に停止」と表示する。
    partiallySent,
    sentCountAtCancel: sentCount,
  });
});
