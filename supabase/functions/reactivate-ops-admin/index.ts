// =============================================================
// Edge Function: reactivate-ops-admin（管理者の再有効化・Phase OPS-8）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// **処理順序が仕様（指示書 §9 再有効化）:**
//
//   1. admin.manage + AAL2（DB 側で確認）
//   2. `reactivate_admin` の Change Request が **二者承認済み**であること
//      （申請者 ≠ 承認者。DB 側が再確認する）
//   3. **先に Auth Unban を実行する**
//   4. **Unban に失敗したら Active にしない**（DB を触らずに終了）
//   5. 成功したときだけ DB を `is_active = true` にする
//   6. MFA verified 状態を返す。未登録なら MFA 登録導線だけを案内する
//
// **Auth User は削除しない。**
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
const CONFIRM_TEXT = "再有効化";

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
    changeRequestId?: string;
    adminUserId?: string;
    expectedVersion?: number;
    confirmText?: string;
  } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const changeRequestId = String(body.changeRequestId ?? "");
  const adminUserId = String(body.adminUserId ?? "");
  if (!UUID_RE.test(changeRequestId) || !UUID_RE.test(adminUserId)) {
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

  // ---- 1) **先に Auth Unban を実行する。** ----
  // **失敗したら DB を Active にしない。**
  let unbanSucceeded = true;
  let failureCode: string | null = null;
  try {
    const unbanned = await service.auth.admin.updateUserById(adminUserId, {
      ban_duration: "none",
    });
    if (unbanned.error) {
      unbanSucceeded = false;
      failureCode = "auth_unban_failed";
    }
  } catch (_) {
    unbanSucceeded = false;
    failureCode = "provider_error";
  }

  await service.rpc("record_ops_admin_auth_ban", {
    p_admin_user_id: adminUserId,
    p_actor_user_id: actorUserId,
    p_operation: "unban",
    p_succeeded: unbanSucceeded,
    p_failure_code: failureCode,
  });

  if (!unbanSucceeded) {
    console.error("[ops-admin-reactivate]", JSON.stringify({
      outcome: "auth_unban_failed",
      dbStillDisabled: true,
    }));
    // **Active にしない。**
    return json({ code: "OPS_ADMIN_AUTH_BAN_FAILED" }, 502);
  }

  // ---- 2) Unban に成功したときだけ DB を Active にする。 ----
  // 二者承認の確認は DB 側の RPC が行う。
  const { data: reactivated, error: reactivateError } = await service.rpc(
    "reactivate_ops_admin",
    {
      p_change_request_id: changeRequestId,
      p_actor_user_id: actorUserId,
      p_expected_version: expectedVersion,
    },
  );
  if (reactivateError || !reactivated) {
    const message = reactivateError?.message ?? "";
    if (message.includes("OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED")) {
      return json({ code: "OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED" }, 403);
    }
    if (message.includes("OPS_ADMIN_SELF_APPROVAL_FORBIDDEN")) {
      return json({ code: "OPS_ADMIN_SELF_APPROVAL_FORBIDDEN" }, 403);
    }
    if (message.includes("OPS_ADMIN_VERSION_CONFLICT")) {
      return json({ code: "OPS_ADMIN_VERSION_CONFLICT" }, 409);
    }
    if (message.includes("OPS_ADMIN_NOT_FOUND")) {
      return json({ code: "OPS_ADMIN_NOT_FOUND" }, 404);
    }
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 500);
  }

  const result = reactivated as { version: number; mfaVerified: boolean };

  console.log("[ops-admin-reactivate]", JSON.stringify({
    outcome: "reactivated",
    mfaVerified: result.mfaVerified,
  }));

  return json({
    success: true,
    isActive: true,
    version: result.version,
    // MFA が無ければ MFA 登録導線だけを案内する。
    mfaVerified: result.mfaVerified,
    requiresMfaEnrollment: result.mfaVerified !== true,
  });
});
