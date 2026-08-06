// =============================================================
// Edge Function: execute-ops-admin-mfa-reset（MFA 復旧の実行・Phase OPS-8）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// **MFA Factor を auth.mfa_factors から直接 DELETE しない。**
// サーバー専用の Auth Admin API（listFactors / deleteFactor）だけを使う。
//
// 処理順序（指示書 §10）:
//   1. admin.manage + AAL2（DB 側で確認。admin.manage は owner だけ）
//   2. `mfa_factor_reset` の Change Request が **二者承認済み**であること
//      （申請者 ≠ 承認者。DB 側が再確認する）
//   3. **先に対象を `is_active = false` にする**（復旧の間は無効のまま）
//   4. Auth Admin API で verified Factor を取得し、削除する
//   5. 件数だけを記録する（**Factor ID は保存も返却もしない**）
//   6. **削除後も無効状態を維持する。**
//      対象者が再度 MFA を登録し、別 Owner が再有効化する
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
const CONFIRM_TEXT = "MFA復旧";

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

  let body: { changeRequestId?: string; confirmText?: string } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const changeRequestId = String(body.changeRequestId ?? "");
  if (!UUID_RE.test(changeRequestId)) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }
  if (String(body.confirmText ?? "").trim() !== CONFIRM_TEXT) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }

  const service = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  // ---- 1) 二者承認の確認 + **先に対象を無効化する** ----
  const { data: begun, error: beginError } = await service.rpc(
    "begin_ops_admin_mfa_reset",
    {
      p_change_request_id: changeRequestId,
      p_actor_user_id: actorUserId,
    },
  );
  if (beginError || !begun) {
    const message = beginError?.message ?? "";
    if (message.includes("OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED")) {
      return json({ code: "OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED" }, 403);
    }
    if (message.includes("OPS_ADMIN_SELF_APPROVAL_FORBIDDEN")) {
      return json({ code: "OPS_ADMIN_SELF_APPROVAL_FORBIDDEN" }, 403);
    }
    if (message.includes("OPS_ADMIN_NOT_FOUND")) {
      return json({ code: "OPS_ADMIN_NOT_FOUND" }, 404);
    }
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 500);
  }

  const target = begun as {
    targetAdminUserId: string;
    changeRequestPublicId: string;
  };

  // ---- 2) Auth Admin API で verified Factor を取得して削除する ----
  //    **auth.mfa_factors への直接 SQL は行わない。**
  //    **Factor ID はここから外へ出さない（件数だけ扱う）。**
  let deletedCount = 0;
  let succeeded = true;
  let failureCode: string | null = null;

  try {
    const listed = await service.auth.admin.mfa.listFactors({
      userId: target.targetAdminUserId,
    });
    if (listed.error) {
      succeeded = false;
      failureCode = "list_factors_failed";
    } else {
      const factors = listed.data?.factors ?? [];
      const verified = factors.filter((f) => f.status === "verified");
      if (verified.length === 0) {
        succeeded = false;
        failureCode = "factor_not_found";
      }
      for (const factor of verified) {
        const removed = await service.auth.admin.mfa.deleteFactor({
          userId: target.targetAdminUserId,
          id: factor.id,
        });
        if (removed.error) {
          succeeded = false;
          failureCode = "delete_factor_failed";
        } else {
          deletedCount += 1;
        }
      }
    }
  } catch (_) {
    // Provider Error 全文は返さない / ログにも出さない。
    succeeded = false;
    failureCode = "provider_error";
  }

  // ---- 3) 結果を記録する（**Factor ID は渡さない。件数だけ**）----
  const { error: completeError } = await service.rpc(
    "complete_ops_admin_mfa_reset",
    {
      p_change_request_id: changeRequestId,
      p_actor_user_id: actorUserId,
      p_deleted_factor_count: deletedCount,
      p_succeeded: succeeded,
      p_failure_code: failureCode,
    },
  );
  if (completeError) {
    console.error("[ops-admin-mfa-reset]", JSON.stringify({
      outcome: "record_failed",
      changeRequestPublicId: target.changeRequestPublicId,
    }));
  }

  if (!succeeded) {
    console.error("[ops-admin-mfa-reset]", JSON.stringify({
      outcome: "failed",
      failureCode,
      // **対象は無効のまま。**
      targetStillDisabled: true,
    }));
    return json({
      code: failureCode === "factor_not_found"
        ? "OPS_ADMIN_MFA_FACTOR_NOT_FOUND"
        : "OPS_ADMIN_UNEXPECTED",
      deletedFactorCount: deletedCount,
      targetStillDisabled: true,
    }, failureCode === "factor_not_found" ? 404 : 502);
  }

  console.log("[ops-admin-mfa-reset]", JSON.stringify({
    outcome: "deleted",
    deletedFactorCount: deletedCount,
  }));

  return json({
    success: true,
    // **Factor ID は返さない。件数だけ。**
    deletedFactorCount: deletedCount,
    // **削除後も無効状態を維持する。**
    // 対象者が MFA を登録し直し、別 Owner が再有効化する。
    targetStillDisabled: true,
    requiresReactivationApproval: true,
  });
});
