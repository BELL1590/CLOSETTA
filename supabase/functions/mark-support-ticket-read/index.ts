// =============================================================
// Edge Function: mark-support-ticket-read（問い合わせの既読化・Phase OPS-3.1）
//
// ※ 単一ファイル Deploy。Verify JWT は OFF でよい（Guest も使うため）。
//
// 方針:
//  - 認証済み: JWT の user_id 一致（body の userId は受け取らない）
//  - Guest: `x-ticket-access-token` の hash 一致が必須
//    （**public_id だけでは既読化できない**）
//  - 既読化は「Thread の表示に成功した後」にアプリが呼ぶ
//  - Token をログにも応答にも出さない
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
  if (!PUBLIC_ID_RE.test(publicId)) {
    return json({ error: "invalid request", code: "TICKET_BAD_REQUEST" }, 400);
  }

  const rawMessageId = String(payload.lastReadMessageId ?? "");
  const lastReadMessageId = UUID_RE.test(rawMessageId) ? rawMessageId : null;

  const rawInstallation = String(payload.installationId ?? "");
  const installationId = UUID_RE.test(rawInstallation) ? rawInstallation : null;

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";

  // user_id は body から受け取らない。JWT からのみ解決する。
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

  // Guest Token は Header で受け取る（URL Query には入れない）。
  const accessToken = req.headers.get("x-ticket-access-token") ?? "";
  const tokenHash = accessToken.length >= 16
    ? await sha256Hex(accessToken)
    : null;

  if (userId === null && tokenHash === null) {
    return json({ error: "not found", code: "TICKET_NOT_FOUND" }, 404);
  }

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("mark_support_ticket_read", {
    p_public_id: publicId,
    p_user_id: userId,
    p_guest_token_hash: tokenHash,
    p_installation_id: installationId,
    p_last_read_message_id: lastReadMessageId,
  });

  if (error) {
    // 「存在しない」と「権限が無い」を区別しない。詳細は出さない。
    console.warn("[ticket-read]", JSON.stringify({ outcome: "denied" }));
    return json({ error: "not found", code: "TICKET_NOT_FOUND" }, 404);
  }

  return json({ success: true, unreadCount: data?.unreadCount ?? 0 });
});
