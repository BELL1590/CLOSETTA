// =============================================================
// Edge Function: disable-ops-admin（管理者の緊急無効化・Phase OPS-8）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// **処理順序が仕様（指示書 §9）:**
//
//   1. admin.manage + AAL2（DB 側で確認）
//   2. **先に DB の `admin_users.is_active = false` を確定する**
//      → この時点で `has_admin_permission()` が毎回拒否するため、
//        発行済み Access Token が残っていても管理操作は直ちに止まる
//   3. その後に Auth Admin API で対象 User を Ban する
//   4. Ban の結果を記録する
//
// **Auth Ban が失敗しても is_active を true へ戻さない。**
// **Auth User は削除しない**（管理者無効化 ≠ CLOSETTA アカウント削除）。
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
const CONFIRM_TEXT = "無効化";

/// Ban の期間。**User を削除せず、ログインだけを止める。**
const BAN_DURATION = "876000h";

const REASON_CODES = new Set([
  "employment_ended",
  "role_changed",
  "security_incident",
  "account_compromise",
  "mfa_lost",
  "inactive_account",
  "access_review",
  "manual_emergency",
]);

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
    adminUserId?: string;
    reasonCode?: string;
    expectedVersion?: number;
    confirmText?: string;
  } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const adminUserId = String(body.adminUserId ?? "");
  if (!UUID_RE.test(adminUserId)) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }
  const reasonCode = String(body.reasonCode ?? "");
  if (!REASON_CODES.has(reasonCode)) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }
  if (String(body.confirmText ?? "").trim() !== CONFIRM_TEXT) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }
  const expectedVersion = Number(body.expectedVersion);
  if (!Number.isInteger(expectedVersion)) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }

  // ---- 1) **先に DB の無効化を確定する。** ----
  // 自分自身・最終 Active Owner の保護は DB 側の RPC が判定する。
  const { data: disabled, error: disableError } = await caller.rpc(
    "disable_ops_admin",
    {
      p_admin_user_id: adminUserId,
      p_reason_code: reasonCode,
      p_expected_version: expectedVersion,
    },
  );
  if (disableError || !disabled) {
    const message = disableError?.message ?? "";
    if (message.includes("OPS_ADMIN_LAST_OWNER_PROTECTED")) {
      return json({ code: "OPS_ADMIN_LAST_OWNER_PROTECTED" }, 409);
    }
    if (message.includes("OPS_ADMIN_SELF_CHANGE_FORBIDDEN")) {
      return json({ code: "OPS_ADMIN_SELF_CHANGE_FORBIDDEN" }, 403);
    }
    if (message.includes("OPS_ADMIN_VERSION_CONFLICT")) {
      return json({ code: "OPS_ADMIN_VERSION_CONFLICT" }, 409);
    }
    if (message.includes("OPS_ADMIN_NOT_FOUND")) {
      return json({ code: "OPS_ADMIN_NOT_FOUND" }, 404);
    }
    if (message.includes("OPS_ADMIN_FORBIDDEN")) {
      return json({ code: "OPS_ADMIN_FORBIDDEN" }, 403);
    }
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 500);
  }

  const disableResult = disabled as { version: number };

  // ---- 2) その後に Auth Ban を試行する。 ----
  // **失敗しても DB を Active へ戻さない。**
  // **User を削除しない**（管理者無効化 ≠ アカウント削除）。
  const service = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  let banSucceeded = true;
  let failureCode: string | null = null;
  try {
    const banned = await service.auth.admin.updateUserById(adminUserId, {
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
    p_admin_user_id: adminUserId,
    p_actor_user_id: actorUserId,
    p_operation: "ban",
    p_succeeded: banSucceeded,
    p_failure_code: failureCode,
  });

  if (!banSucceeded) {
    // Ops へ警告を返す。**管理権限は DB 側で既に停止している。**
    console.error("[ops-admin-disable]", JSON.stringify({
      outcome: "auth_ban_failed",
      dbDisabled: true,
    }));
    return json({
      success: true,
      isActive: false,
      version: disableResult.version,
      authBanSucceeded: false,
      warningCode: "OPS_ADMIN_AUTH_BAN_FAILED",
    });
  }

  console.log("[ops-admin-disable]", JSON.stringify({
    outcome: "disabled",
    authBanSucceeded: true,
  }));
  return json({
    success: true,
    isActive: false,
    version: disableResult.version,
    authBanSucceeded: true,
  });
});
