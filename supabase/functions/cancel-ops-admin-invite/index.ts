// =============================================================
// Edge Function: cancel-ops-admin-invite（招待の取消・Phase OPS-8）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 要件（指示書 §7）:
//  - admin.manage + AAL2（DB 側で確認）
//  - 確認入力 `招待取消`
//  - **accepted は取消できない**
//  - **Auth User を削除しない**
//  - まだ admin_users が作られている場合は `is_active = false`
//  - Auth Ban を試行する（**失敗しても Active へは戻さない**）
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

const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/// 確認入力（誤操作防止）。
const CONFIRM_TEXT = "招待取消";

/// Ban の期間（Supabase Auth の `ban_duration`）。
/// **User を削除せず、ログインだけを止める。**
const BAN_DURATION = "876000h";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);

  const caller = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } = await caller.auth.getUser(jwt);
  const actorUserId = userData?.user?.id;
  if (userError || !actorUserId) {
    return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);
  }

  const { data: allowed, error: permError } = await caller.rpc(
    "has_admin_permission",
    { p_permission_key: "admin.manage" },
  );
  if (permError || allowed !== true) {
    return json({ code: "OPS_ADMIN_FORBIDDEN" }, 403);
  }

  let body: {
    invitationId?: string;
    expectedVersion?: number;
    confirmText?: string;
  } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const invitationId = String(body.invitationId ?? "");
  if (!UUID_RE.test(invitationId)) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }
  if (String(body.confirmText ?? "").trim() !== CONFIRM_TEXT) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }
  const expectedVersion = Number(body.expectedVersion);
  if (!Number.isInteger(expectedVersion)) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }

  const service = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  // 1) DB を先に確定する（accepted は DB 側が拒否する）。
  const { data: cancelled, error: cancelError } = await service.rpc(
    "cancel_ops_admin_invitation",
    {
      p_invitation_id: invitationId,
      p_actor_user_id: actorUserId,
      p_expected_version: expectedVersion,
    },
  );
  if (cancelError || !cancelled) {
    const message = cancelError?.message ?? "";
    if (message.includes("OPS_ADMIN_VERSION_CONFLICT")) {
      return json({ code: "OPS_ADMIN_VERSION_CONFLICT" }, 409);
    }
    if (message.includes("OPS_ADMIN_NOT_FOUND")) {
      return json({ code: "OPS_ADMIN_NOT_FOUND" }, 404);
    }
    return json({ code: "OPS_ADMIN_INVITE_FAILED" }, 400);
  }

  const result = cancelled as { authUserId: string | null };
  const targetUserId = result.authUserId;

  // 2) Auth Ban を試行する。**User は削除しない。**
  //    失敗しても DB の無効化は戻さない。
  let banSucceeded = true;
  let failureCode: string | null = null;
  if (targetUserId !== null) {
    try {
      const banned = await service.auth.admin.updateUserById(targetUserId, {
        ban_duration: BAN_DURATION,
      });
      if (banned.error) {
        banSucceeded = false;
        failureCode = "auth_ban_failed";
      }
    } catch (_) {
      banSucceeded = false;
      failureCode = "provider_error";
    }

    await service.rpc("record_ops_admin_auth_ban", {
      p_admin_user_id: targetUserId,
      p_actor_user_id: actorUserId,
      p_operation: "ban",
      p_succeeded: banSucceeded,
      p_failure_code: failureCode,
    });
  }

  console.log("[ops-admin-invite-cancel]", JSON.stringify({
    outcome: "cancelled",
    authBanSucceeded: banSucceeded,
  }));

  return json({
    success: true,
    authBanSucceeded: banSucceeded,
    // Ban に失敗しても招待は取消済み。管理権限は DB 側で停止している。
    ...(banSucceeded ? {} : { warningCode: "OPS_ADMIN_AUTH_BAN_FAILED" }),
  });
});
