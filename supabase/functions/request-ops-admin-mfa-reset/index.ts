// =============================================================
// Edge Function: request-ops-admin-mfa-reset（MFA 復旧の申請・Phase OPS-8）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 要件（指示書 §10）:
//  - **owner のみ**（admin.manage は owner だけが持つ）
//  - AAL2
//  - **対象本人は申請できない**（DB 側の CHECK と RPC が拒否する）
//  - 申請者と承認者は別（承認は別 RPC で二者承認）
//  - 固定 Reason
//  - 確認入力 `MFA復旧`
//
// **この Function は Factor を削除しない。** 申請を作るだけ。
// 実行は execute-ops-admin-mfa-reset（二者承認済みのときだけ）。
// **Factor ID / MFA Secret は受け取らない・返さない・保存しない。**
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

const REASON_CODES = new Set([
  "mfa_lost",
  "account_compromise",
  "security_incident",
  "manual_emergency",
]);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";

  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);

  const caller = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } = await caller.auth.getUser(jwt);
  if (userError || !userData?.user?.id) {
    return json({ error: "認証が必要です", code: "UNAUTHORIZED" }, 401);
  }

  // admin.manage + AAL2 を DB 側で確認する（admin.manage は owner だけ）。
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
    reasonNote?: string;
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
  const reasonNote = String(body.reasonNote ?? "").trim().slice(0, 300);

  // 対象本人の申請拒否・重複 pending の拒否は DB 側の RPC が行う。
  const { data: created, error: createError } = await caller.rpc(
    "request_ops_admin_change",
    {
      p_admin_user_id: adminUserId,
      p_change_type: "mfa_factor_reset",
      p_reason_code: reasonCode,
      p_reason_note: reasonNote === "" ? null : reasonNote,
      p_after_snapshot: null,
    },
  );
  if (createError || !created) {
    const message = createError?.message ?? "";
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

  const request = created as { id: string; publicId: string; version: number };

  console.log("[ops-admin-mfa-reset-request]", JSON.stringify({
    outcome: "requested",
    changeRequestPublicId: request.publicId,
  }));

  return json({
    success: true,
    changeRequestId: request.id,
    publicId: request.publicId,
    version: request.version,
    // **別の管理者による承認が必要。**
    requiresSecondApproval: true,
  });
});
