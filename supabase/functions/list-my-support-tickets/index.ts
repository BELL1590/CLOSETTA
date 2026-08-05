// =============================================================
// Edge Function: list-my-support-tickets（自分の問い合わせ一覧・Phase OPS-3）
//
// ※ 単一ファイル Deploy。Verify JWT は OFF でよい（Guest も使うため）。
//
// 方針:
//  - 認証済み: JWT の user_id に一致するチケットだけ
//  - Guest: 端末に保存した publicId + Token の組を **個別照会**する。
//    全件検索は許可しない（public_id だけでは開けない）
//  - 個人情報（メール・admin ID・内部メモ・spam score）を返さない
//  - Token をログにも応答にも出さない
//
// Phase OPS-3.1: 各チケットに `unreadCount`（運営からの未読返信数）を足す。
//   内部メモは未読件数に含まれない（別テーブルのため元から入らない）。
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
const MAX_GUEST_LOOKUPS = 20;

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

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // --- 認証済み: 本人のチケットを返す ---
  if (userId !== null) {
    const { data, error } = await service.rpc("get_user_support_tickets", {
      p_user_id: userId,
    });
    if (error) {
      console.error("[ticket-list]", JSON.stringify({ outcome: "rpc_error" }));
      return json({ error: "failed", code: "TICKET_LIST_FAILED" }, 500);
    }
    return json({ tickets: data ?? [] });
  }

  // --- Guest: publicId + Token の組を個別照会する ---
  const raw = payload.tickets;
  if (!Array.isArray(raw) || raw.length === 0) {
    return json({ tickets: [] });
  }

  const tickets: unknown[] = [];
  for (const entry of raw.slice(0, MAX_GUEST_LOOKUPS)) {
    if (entry === null || typeof entry !== "object") continue;
    const publicId = String((entry as Record<string, unknown>).publicId ?? "");
    const token = String((entry as Record<string, unknown>).accessToken ?? "");
    if (!PUBLIC_ID_RE.test(publicId) || token.length < 16) continue;

    const { data, error } = await service.rpc("get_support_ticket_thread", {
      p_public_id: publicId,
      p_user_id: null,
      p_guest_token_hash: await sha256Hex(token),
    });
    // 不一致・存在しないものは黙って落とす（存在の有無を漏らさない）。
    if (error || !data) continue;

    const unreadCount = Number(data.unreadCount ?? 0);
    tickets.push({
      publicId: data.publicId,
      subject: data.subject,
      status: data.status,
      category: data.category,
      lastMessageAt: data.lastMessageAt,
      createdAt: data.createdAt,
      unread: unreadCount > 0,
      unreadCount: Number.isFinite(unreadCount) ? unreadCount : 0,
    });
  }

  return json({ tickets });
});
