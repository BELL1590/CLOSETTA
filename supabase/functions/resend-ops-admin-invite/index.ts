// =============================================================
// Edge Function: resend-ops-admin-invite（招待の再送・Phase OPS-8）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// **Browser から Supabase Auth Admin API を呼ばない。**
//
// 要件（指示書 §7）:
//  - admin.manage + AAL2（DB 側で確認）
//  - 15 分に 1 回・最大 5 回（DB 側の claim RPC が判定）
//  - `invited / failed / expired` のみ。**accepted は拒否**
//  - **Invite Token / 招待 URL を保存しない**
//  - Full Email は DB に無いため、送信先は Auth 側の User から解決する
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

async function sha256Hex(value: string): Promise<string> {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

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

  let body: { invitationId?: string } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }
  const invitationId = String(body.invitationId ?? "");
  if (!UUID_RE.test(invitationId)) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }

  const service = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  // Rate Limit と状態は DB 側の claim RPC が判定する。
  const { data: claimed, error: claimError } = await service.rpc(
    "claim_ops_admin_invite_resend",
    { p_invitation_id: invitationId },
  );
  if (claimError || !claimed) {
    const message = claimError?.message ?? "";
    if (message.includes("OPS_ADMIN_INVITE_RATE_LIMITED")) {
      return json({ code: "OPS_ADMIN_INVITE_RATE_LIMITED" }, 429);
    }
    if (message.includes("OPS_ADMIN_NOT_FOUND")) {
      return json({ code: "OPS_ADMIN_NOT_FOUND" }, 404);
    }
    return json({ code: "OPS_ADMIN_INVITE_FAILED" }, 400);
  }

  const invitation = claimed as {
    id: string;
    publicId: string;
    emailHash: string;
    maskedEmail: string;
    requestedRole: string;
  };

  // 送信先は Auth 側から解決する（**DB には Full Email が無い**）。
  // Email Hash が一致する User だけを対象にする。
  let email: string | null = null;
  let authUserId: string | null = null;
  let failureCode: string | null = null;
  try {
    const listed = await service.auth.admin.listUsers({ page: 1, perPage: 200 });
    if (listed.error) {
      failureCode = "provider_error";
    } else {
      for (const user of listed.data.users) {
        const candidate = (user.email ?? "").trim().toLowerCase();
        if (candidate === "") continue;
        if (await sha256Hex(candidate) === invitation.emailHash) {
          email = candidate;
          authUserId = user.id;
          break;
        }
      }
      if (email === null) failureCode = "user_not_found";
    }
  } catch (_) {
    failureCode = "provider_error";
  }

  if (email !== null) {
    try {
      const invited = await service.auth.admin.inviteUserByEmail(email, {
        data: { ops_role: invitation.requestedRole },
      });
      if (invited.error) {
        const status = (invited.error as { status?: number }).status;
        failureCode = status === 429 ? "provider_rate_limited" : "invite_failed";
      } else {
        authUserId = invited.data.user?.id ?? authUserId;
      }
    } catch (_) {
      failureCode = "provider_error";
    }
  }

  const { error: completeError } = await service.rpc(
    "complete_ops_admin_invitation",
    {
      p_invitation_id: invitation.id,
      p_actor_user_id: actorUserId,
      p_auth_user_id: authUserId,
      p_outcome: failureCode === null ? "invited" : "failed",
      p_failure_code: failureCode,
    },
  );
  if (completeError) {
    console.error("[ops-admin-invite-resend]", JSON.stringify({
      outcome: "db_inconsistent",
      invitationPublicId: invitation.publicId,
    }));
    return json({
      code: "OPS_ADMIN_INVITE_FAILED",
      publicId: invitation.publicId,
      needsReconciliation: true,
    }, 500);
  }

  if (failureCode !== null) {
    return json({
      code: "OPS_ADMIN_INVITE_FAILED",
      publicId: invitation.publicId,
      failureCode,
    }, 502);
  }

  console.log("[ops-admin-invite-resend]", JSON.stringify({
    outcome: "resent",
    invitationPublicId: invitation.publicId,
  }));
  return json({
    success: true,
    publicId: invitation.publicId,
    maskedEmail: invitation.maskedEmail,
  });
});
