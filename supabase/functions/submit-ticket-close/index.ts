// =============================================================
// Edge Function: submit-ticket-close（利用者による問い合わせクローズ・Phase OPS-3）
//
// ※ 単一ファイル Deploy。Verify JWT は OFF でよい（Guest も使うため）。
//
// 方針:
//  - 自分のチケットだけ閉じられる（JWT 一致 または Guest Token hash 一致）
//  - closed にするだけ。reopen は返信で行う（この関数では行わない）
//  - 他人のチケットは閉じられない（存在の有無も漏らさない）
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

  const accessToken = req.headers.get("x-ticket-access-token") ?? "";
  const tokenHash = accessToken.length >= 16 ? await sha256Hex(accessToken) : null;

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("close_user_ticket", {
    p_public_id: publicId,
    p_user_id: userId,
    p_guest_token_hash: tokenHash,
  });

  if (error) {
    console.warn("[ticket-close]", JSON.stringify({ outcome: "denied" }));
    return json({ error: "not found", code: "TICKET_NOT_FOUND" }, 404);
  }

  return json({
    success: true,
    status: data?.status ?? "closed",
    changed: data?.changed === true,
  });
});
