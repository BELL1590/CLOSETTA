// =============================================================
// Edge Function: get-support-unread-summary（未読件数の集計・Phase OPS-3.1）
//
// ※ 単一ファイル Deploy。Verify JWT は OFF でよい（Guest も使うため）。
//
// 方針:
//  - 認証済み: JWT の user_id で集計（body の userId は受け取らない）
//  - Guest: 端末に保存した publicId + Token の組を **個別照会**する
//    （全件検索は許可しない。public_id だけでは開けない）
//  - 返すのは件数だけ。件名・本文・メール・Token を返さない
//  - 取得に失敗しても 0 と断定させないため、失敗時はエラーを返す
//    （アプリ側は Badge を非表示にする）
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

  // --- 認証済み: 本人分をまとめて集計 ---
  if (userId !== null) {
    const { data, error } = await service.rpc(
      "get_user_support_unread_summary",
      { p_user_id: userId },
    );
    if (error) {
      console.error("[support-unread]", JSON.stringify({ outcome: "rpc_error" }));
      return json({ error: "failed", code: "SUPPORT_UNREAD_FAILED" }, 500);
    }
    return json({
      totalUnread: Number(data?.totalUnread ?? 0),
      ticketCount: Number(data?.ticketCount ?? 0),
    });
  }

  // --- Guest: 端末に保存した組だけを個別照会 ---
  const raw = payload.tickets;
  if (!Array.isArray(raw) || raw.length === 0) {
    return json({ totalUnread: 0, ticketCount: 0 });
  }

  let totalUnread = 0;
  let ticketCount = 0;
  for (const entry of raw.slice(0, MAX_GUEST_LOOKUPS)) {
    if (entry === null || typeof entry !== "object") continue;
    const publicId = String((entry as Record<string, unknown>).publicId ?? "");
    const token = String((entry as Record<string, unknown>).accessToken ?? "");
    if (!PUBLIC_ID_RE.test(publicId) || token.length < 16) continue;

    const { data, error } = await service.rpc("get_guest_ticket_unread_count", {
      p_public_id: publicId,
      p_guest_token_hash: await sha256Hex(token),
    });
    // 不一致・存在しないものは黙って落とす（存在の有無を漏らさない）。
    if (error) continue;
    const count = Number(data ?? 0);
    if (!Number.isFinite(count) || count <= 0) continue;
    totalUnread += count;
    ticketCount += 1;
  }

  return json({ totalUnread, ticketCount });
});
