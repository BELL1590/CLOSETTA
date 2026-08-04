// =============================================================
// Edge Function: create-support-ticket（問い合わせチケット作成・Phase OPS-3）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF でよい。
//    理由: ログイン前でも問い合わせを作成できるようにするため。
//
// 方針:
//  - user_id を body から受け取らない。Authorization があれば JWT から取り出す
//  - 未認証（Guest）は contactEmail + installationId が必須
//  - Guest Token は 256bit のランダム値。**平文は作成レスポンスで 1 回だけ返し、
//    DB には sha-256 hash のみ保存する**。ログにも URL にも出さない
//  - Rate Limit は DB 側（installation / email_hash 単位）で判定
//  - 本文は plain text。HTML を解釈しない
//  - メール・Token・本文をログへ出さない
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

const CATEGORIES = new Set([
  "account_auth",
  "item_registration",
  "ai_features",
  "notifications",
  "premium_billing",
  "bug",
  "privacy_deletion",
  "feedback",
  "other",
]);
const PLATFORMS = new Set(["android", "ios"]);
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const APP_VERSION_RE = /^[0-9A-Za-z._+-]{1,20}$/;
const EMAIL_RE = /^[^@\s]{1,64}@[^@\s]{1,190}\.[A-Za-z]{2,}$/;

const MAX_SUBJECT = 120;
const MAX_BODY = 5000;

/// sha-256（Token / メールの hash 化に使う。平文は保存しない）。
async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/// 256bit のランダム Token（base64url）。
function generateGuestToken(): string {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/// 簡易 Spam スコア（URL 大量投稿・同文連投の兆候）。
function spamScore(subject: string, body: string): number {
  let score = 0;
  const urls = (body.match(/https?:\/\//gi) ?? []).length;
  if (urls >= 3) score += 30;
  if (urls >= 8) score += 40;
  // 同じ行の連投。
  const lines = body.split("\n").map((l) => l.trim()).filter((l) => l.length > 0);
  const unique = new Set(lines);
  if (lines.length >= 6 && unique.size <= 2) score += 30;
  if (subject.length <= 3) score += 10;
  return Math.min(score, 100);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }

  const category = String(payload.category ?? "");
  const subject = String(payload.subject ?? "").trim();
  const message = String(payload.message ?? "").trim();
  if (!CATEGORIES.has(category)) {
    return json({ error: "invalid category", code: "TICKET_BAD_REQUEST" }, 400);
  }
  if (subject.length < 1 || subject.length > MAX_SUBJECT) {
    return json({ error: "invalid subject", code: "TICKET_BAD_REQUEST" }, 400);
  }
  if (message.length < 1 || message.length > MAX_BODY) {
    return json({ error: "invalid message", code: "TICKET_BAD_REQUEST" }, 400);
  }

  const installationId = String(payload.installationId ?? "");
  if (installationId !== "" && !UUID_RE.test(installationId)) {
    return json({ error: "invalid installation", code: "TICKET_BAD_REQUEST" }, 400);
  }

  let platform: string | null = null;
  if (payload.platform != null && String(payload.platform) !== "") {
    const raw = String(payload.platform);
    if (!PLATFORMS.has(raw)) {
      return json({ error: "invalid platform", code: "TICKET_BAD_REQUEST" }, 400);
    }
    platform = raw;
  }

  let appVersion: string | null = null;
  if (payload.appVersion != null && String(payload.appVersion) !== "") {
    const raw = String(payload.appVersion);
    if (!APP_VERSION_RE.test(raw)) {
      return json({ error: "invalid version", code: "TICKET_BAD_REQUEST" }, 400);
    }
    appVersion = raw;
  }

  let clientMessageId: string | null = null;
  if (payload.clientMessageId != null && String(payload.clientMessageId) !== "") {
    const raw = String(payload.clientMessageId);
    if (!UUID_RE.test(raw)) {
      return json({ error: "invalid request", code: "TICKET_BAD_REQUEST" }, 400);
    }
    clientMessageId = raw;
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";

  // 認証済みなら JWT から user_id を取り出す（body からは受け取らない）。
  let userId: string | null = null;
  const authHeader = req.headers.get("Authorization");
  if (authHeader) {
    try {
      const authClient = createClient(
        supabaseUrl,
        Deno.env.get("SUPABASE_ANON_KEY") ?? "",
        {
          global: { headers: { Authorization: authHeader } },
          auth: { persistSession: false },
        },
      );
      const { data } = await authClient.auth.getUser();
      userId = data?.user?.id ?? null;
    } catch {
      userId = null;
    }
  }

  const contactEmailRaw = String(payload.contactEmail ?? "").trim();
  let contactEmail: string | null = null;
  if (contactEmailRaw !== "") {
    if (!EMAIL_RE.test(contactEmailRaw)) {
      return json({ error: "invalid email", code: "TICKET_BAD_REQUEST" }, 400);
    }
    contactEmail = contactEmailRaw;
  }

  const isGuest = userId === null;
  if (isGuest) {
    // 未認証は連絡先と端末 ID が必須（返信先と Rate Limit のため）。
    if (contactEmail === null || installationId === "") {
      return json(
        { error: "email and installation required", code: "TICKET_BAD_REQUEST" },
        400,
      );
    }
  }

  const emailHash = contactEmail === null
    ? null
    : await sha256Hex(contactEmail.toLowerCase());

  // Guest Token は平文を返すのは 1 回だけ。DB には hash のみ。
  const guestToken = isGuest ? generateGuestToken() : null;
  const guestTokenHash = guestToken === null ? null : await sha256Hex(guestToken);

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("create_support_ticket", {
    p_user_id: userId,
    p_contact_email: contactEmail,
    p_contact_email_hash: emailHash,
    p_guest_token_hash: guestTokenHash,
    p_installation_id: installationId === "" ? null : installationId,
    p_category: category,
    p_subject: subject,
    p_message: message,
    p_platform: platform,
    p_app_version: appVersion,
    p_locale: "ja",
    p_client_message_id: clientMessageId,
    p_source: isGuest ? "app_guest" : "app_authenticated",
    p_spam_score: spamScore(subject, message),
  });

  if (error) {
    const rateLimited = String(error.code ?? "") === "53400" ||
      String(error.message ?? "").includes("TICKET_RATE_LIMITED");
    if (rateLimited) {
      return json(
        { error: "too many requests", code: "TICKET_RATE_LIMITED" },
        429,
      );
    }
    // 例外本文は返さない（内部構造を漏らさない）。
    console.error("[ticket-create]", JSON.stringify({ outcome: "rpc_error" }));
    return json({ error: "failed", code: "TICKET_CREATE_FAILED" }, 500);
  }

  // ログには件数・種別のみ（public_id / Token / メール / 本文は出さない）。
  console.info("[ticket-create]", JSON.stringify({
    outcome: "created",
    guest: isGuest,
    category,
  }));

  return json({
    ticketId: data?.ticketId ?? null,
    publicId: data?.publicId ?? null,
    status: data?.status ?? "new",
    createdAt: data?.createdAt ?? null,
    // Guest のときだけ、この 1 回だけ平文 Token を返す。
    ...(guestToken === null ? {} : { guestAccessToken: guestToken }),
  }, 201);
});
