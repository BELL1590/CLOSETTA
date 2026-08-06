// =============================================================
// Edge Function: invite-ops-admin（管理者招待・Phase OPS-8）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// **Browser から Supabase Auth Admin API を呼ばない。**
// 招待・Auth User 解決は service_role を持つこの Function だけが行う。
//
//   Ops Browser → JWT → この Function
//     → admin.manage + AAL2 を DB 側で確認
//     → Supabase Auth Admin API（service_role）
//
// 方針:
//  - 呼び出し元は JWT から特定する（body の user_id は受け取らない）
//  - **Full Email / Invite Token / 招待 URL を DB へ保存しない**
//    （DB には SHA-256 の Email Hash と Masked Email だけ）
//  - **owner を直接招待しない**（通常 Role で招待し、別承認で昇格）
//  - 既存 User でも **Auth User を重複作成しない / 削除しない**
//  - 外部 Invite 成功 + DB 失敗は `failed` として記録し、
//    **自動で Auth User を削除しない**（Reconciliation Runbook で対応）
//  - 返さない: Full Auth User Object / Email 全文 / Invite URL /
//    Token / Provider Error 全文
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

// **owner は allowlist に含めない。**
const INVITABLE_ROLES = new Set([
  "operations_admin",
  "support",
  "billing",
  "readonly",
]);

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

/// メールを正規化する（小文字化 + trim）。
function normalizeEmail(raw: string): string {
  return raw.trim().toLowerCase();
}

/// SHA-256 hex（**Full Email は DB へ渡さない**）。
async function sha256Hex(value: string): Promise<string> {
  const bytes = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/// 表示用のマスク（例: `a***@e***.com`）。**必ず `*` を含める。**
function maskEmail(email: string): string {
  const at = email.indexOf("@");
  if (at <= 0) return "***";
  const local = email.slice(0, at);
  const domain = email.slice(at + 1);
  const dot = domain.lastIndexOf(".");
  const domainHead = dot > 0 ? domain.slice(0, dot) : domain;
  const tld = dot > 0 ? domain.slice(dot) : "";
  const maskedLocal = `${local.slice(0, 1)}***`;
  const maskedDomain = `${domainHead.slice(0, 1)}***`;
  return `${maskedLocal}@${maskedDomain}${tld}`.slice(0, 64);
}

/// Provider のエラーを短い固定コードへ落とす（**全文は返さない**）。
function providerFailureCode(status: number | undefined): string {
  if (status === 422) return "already_registered";
  if (status === 429) return "provider_rate_limited";
  if (status === 400) return "invalid_request";
  if (status !== undefined && status >= 500) return "provider_error";
  return "invite_failed";
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

  // 1) 呼び出し元 JWT から本人を特定する。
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

  // 2) admin.manage + AAL2 を **DB 側で**確認する。
  const { data: allowed, error: permError } = await caller.rpc(
    "has_admin_permission",
    { p_permission_key: "admin.manage" },
  );
  if (permError || allowed !== true) {
    return json({ code: "OPS_ADMIN_FORBIDDEN" }, 403);
  }

  // 3) 入力
  let body: {
    email?: string;
    displayName?: string;
    role?: string;
    idempotencyKey?: string;
  } = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const email = normalizeEmail(String(body.email ?? ""));
  if (!EMAIL_RE.test(email) || email.length > 254) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }

  // 4) Role allowlist（**owner 招待を拒否する**）
  const role = String(body.role ?? "");
  if (!INVITABLE_ROLES.has(role)) {
    return json({ code: "OPS_ADMIN_INVALID_ROLE" }, 400);
  }

  const displayName = String(body.displayName ?? "").trim().slice(0, 40);
  if (displayName.includes("@")) {
    return json({ code: "OPS_ADMIN_UNEXPECTED" }, 400);
  }

  const emailHash = await sha256Hex(email);
  const emailMasked = maskEmail(email);

  const service = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  // 5) DB に `sending` の招待を作る（Rate Limit / 重複は DB が判定）。
  const { data: created, error: createError } = await service.rpc(
    "create_ops_admin_invitation",
    {
      p_actor_user_id: actorUserId,
      p_email_hash: emailHash,
      p_email_masked: emailMasked,
      p_requested_role: role,
      p_display_name: displayName === "" ? null : displayName,
    },
  );
  if (createError || !created) {
    const message = createError?.message ?? "";
    if (message.includes("OPS_ADMIN_INVITE_DUPLICATE")) {
      return json({ code: "OPS_ADMIN_INVITE_DUPLICATE" }, 409);
    }
    if (message.includes("OPS_ADMIN_INVALID_ROLE")) {
      return json({ code: "OPS_ADMIN_INVALID_ROLE" }, 400);
    }
    // 内部詳細は返さない。
    console.error("[ops-admin-invite]", JSON.stringify({
      outcome: "create_failed",
      code: createError?.code ?? "unknown",
    }));
    return json({ code: "OPS_ADMIN_INVITE_FAILED" }, 500);
  }

  const invitation = created as { id: string; publicId: string };

  // 6) Auth Admin API で招待する（**ここだけが service_role を使う**）。
  //    既存 User の場合は Auth 側が 422 を返す。その場合は
  //    Auth User を重複作成せず、サーバー側で ID を解決する。
  let authUserId: string | null = null;
  let failureCode: string | null = null;

  try {
    const invited = await service.auth.admin.inviteUserByEmail(email, {
      data: { ops_role: role },
    });
    if (invited.error) {
      const status = (invited.error as { status?: number }).status;
      if (status === 422) {
        // 既に Auth User が存在する。**重複作成しない。**
        // service_role でメールから User を解決する（一覧は返さない）。
        const listed = await service.auth.admin.listUsers({
          page: 1,
          perPage: 200,
        });
        if (!listed.error) {
          const hit = listed.data.users.find(
            (u) => (u.email ?? "").toLowerCase() === email,
          );
          authUserId = hit?.id ?? null;
        }
        if (authUserId === null) failureCode = "already_registered";
      } else {
        failureCode = providerFailureCode(status);
      }
    } else {
      authUserId = invited.data.user?.id ?? null;
      if (authUserId === null) failureCode = "invite_failed";
    }
  } catch (_) {
    // Provider Error 全文は返さない / ログにも出さない。
    failureCode = "provider_error";
  }

  // 7) 結果を確定する（成功時は admin_users を Upsert）。
  const { data: completed, error: completeError } = await service.rpc(
    "complete_ops_admin_invitation",
    {
      p_invitation_id: invitation.id,
      p_actor_user_id: actorUserId,
      p_auth_user_id: authUserId,
      p_outcome: authUserId !== null && failureCode === null
        ? "invited"
        : "failed",
      p_failure_code: failureCode,
    },
  );

  if (completeError) {
    // **外部 Invite 成功 / DB 失敗の不整合。**
    // 自動で Auth User を削除せず、記録だけ残して人が対応する。
    console.error("[ops-admin-invite]", JSON.stringify({
      outcome: "db_inconsistent",
      invitationPublicId: invitation.publicId,
    }));
    return json({
      code: "OPS_ADMIN_INVITE_FAILED",
      publicId: invitation.publicId,
      needsReconciliation: true,
    }, 500);
  }

  const result = (completed ?? {}) as { status?: string };
  if (result.status !== "invited") {
    return json({
      code: "OPS_ADMIN_INVITE_FAILED",
      publicId: invitation.publicId,
      failureCode,
    }, 502);
  }

  // 8) 返却（**Full Email / Auth User Object / Invite URL / Token を返さない**）。
  console.log("[ops-admin-invite]", JSON.stringify({
    outcome: "invited",
    invitationPublicId: invitation.publicId,
    role,
  }));
  return json({
    success: true,
    publicId: invitation.publicId,
    maskedEmail: emailMasked,
    requestedRole: role,
  });
});
