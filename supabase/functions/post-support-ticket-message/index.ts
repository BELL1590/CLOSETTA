// =============================================================
// Edge Function: post-support-ticket-message（利用者からの返信・Phase OPS-3）
//
// ※ 単一ファイル Deploy。Verify JWT は OFF でよい（Guest も使うため）。
//
// 方針:
//  - 認証済み User または Guest Token の一致が必須
//  - closed / spam のチケットは拒否。resolved は返信で reopen
//  - clientMessageId で冪等（二重送信しても 1 件だけ）
//  - 送信後は status を waiting_for_support、unread_by_admin = true
//  - 本文は plain text。1〜5000 文字
//  - 本文・Token をログへ出さない
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-ticket-access-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

const PUBLIC_ID_RE = /^CLST-[0-9]{8}-[0-9A-Z]{6}$/;
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_BODY = 5000;

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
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

  const publicId = String(payload.publicId ?? "");
  const body = String(payload.message ?? "").trim();
  const clientMessageId = String(payload.clientMessageId ?? "");
  if (!PUBLIC_ID_RE.test(publicId)) {
    return json({ error: "invalid request", code: "TICKET_BAD_REQUEST" }, 400);
  }
  if (body.length < 1 || body.length > MAX_BODY) {
    return json({ error: "invalid message", code: "TICKET_BAD_REQUEST" }, 400);
  }
  if (!UUID_RE.test(clientMessageId)) {
    return json({ error: "invalid request", code: "TICKET_BAD_REQUEST" }, 400);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";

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

  const accessToken = req.headers.get("x-ticket-access-token") ?? "";
  const tokenHash = accessToken.length >= 16 ? await sha256Hex(accessToken) : null;

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("post_user_ticket_message", {
    p_public_id: publicId,
    p_user_id: userId,
    p_guest_token_hash: tokenHash,
    p_body: body,
    p_client_message_id: clientMessageId,
  });

  if (error) {
    const message = String(error.message ?? "");
    if (message.includes("TICKET_ALREADY_CLOSED")) {
      return json({ error: "closed", code: "TICKET_ALREADY_CLOSED" }, 409);
    }
    if (message.includes("TICKET_RATE_LIMITED") ||
        String(error.code ?? "") === "53400") {
      return json({ error: "rate limited", code: "TICKET_RATE_LIMITED" }, 429);
    }
    console.warn("[ticket-message]", JSON.stringify({ outcome: "denied" }));
    return json({ error: "not found", code: "TICKET_NOT_FOUND" }, 404);
  }

  return json({
    success: true,
    duplicate: data?.duplicate === true,
    status: data?.status ?? "waiting_for_support",
  });
});
