// =============================================================
// Edge Function: get-support-ticket-thread（問い合わせスレッド取得・Phase OPS-3）
//
// ※ 単一ファイル Deploy。Verify JWT は OFF でよい（Guest も使うため）。
//
// 方針:
//  - 認証済み: JWT の user_id 一致
//  - Guest: public_id + `x-ticket-access-token` の hash 一致
//    （**public_id だけでは閲覧できない**）
//  - 返すのは概要と「利用者向け Message」だけ
//  - 返さない: 内部メモ / admin ID / Audit / spam score / Email 全文 /
//    Guest Token hash
//  - Token を URL Query に入れない（Header で受け取る）
//
// Phase OPS-3.1: RPC が `unreadCount` と `latestMessageId` も返す。
//   既読化はこの応答の表示に成功した後、mark-support-ticket-read で行う
//   （画面を開く前に既読にしない）。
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

  // Guest Token は Header で受け取る（URL Query には入れない）。
  const accessToken = req.headers.get("x-ticket-access-token") ?? "";
  const tokenHash = accessToken.length >= 16 ? await sha256Hex(accessToken) : null;

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("get_support_ticket_thread", {
    p_public_id: publicId,
    p_user_id: userId,
    p_guest_token_hash: tokenHash,
  });

  if (error) {
    // 「存在しない」と「権限がない」を区別しない。
    console.warn("[ticket-thread]", JSON.stringify({ outcome: "denied" }));
    return json({ error: "not found", code: "TICKET_NOT_FOUND" }, 404);
  }

  return json({ ticket: data });
});
