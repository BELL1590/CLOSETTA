// =============================================================
// Edge Function: register-push-token（FCM Token 登録・PROD-4）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - 本人は Authorization ヘッダの JWT から特定（body の user_id は受けない）
//  - token / platform / timezone / installation_id を検証してから保存
//  - installation_id 単位で upsert（複数端末対応・user単位で1件に潰さない）
//  - 同一 token_hash が他ユーザーに残っていれば削除（account switch）
//  - 簡易 rate limit（1ユーザー最大10 installation）
//  - Token をレスポンス・ログへ出さない（監査は sha256 hash のみ）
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
const PLATFORM_ALLOWLIST = new Set(["ios", "android"]);
const MAX_INSTALLATIONS_PER_USER = 10;

function isValidToken(token: unknown): token is string {
  return typeof token === "string" &&
    token.length >= 20 &&
    token.length <= 4096 &&
    !/\s/.test(token);
}

function isValidTimezone(tz: unknown): tz is string {
  if (typeof tz !== "string" || tz.length === 0 || tz.length > 64) {
    return false;
  }
  // IANA 名のみ（固定オフセット "+09:00" は不可・§14）
  if (!/^[A-Za-z][A-Za-z0-9_+\-/]*$/.test(tz)) return false;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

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

  const requestId = crypto.randomUUID();

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "認証が必要です" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const authClient = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    },
  );
  const { data: { user }, error: userError } = await authClient.auth.getUser();
  if (userError || !user) return json({ error: "認証が必要です" }, 401);

  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const token = body.token;
  const installationId = body.installation_id;
  const platform = String(body.platform ?? "");
  const timezone = body.timezone;
  const locale = typeof body.locale === "string"
    ? body.locale.slice(0, 32)
    : null;
  const permissionStatus = typeof body.permission_status === "string"
    ? body.permission_status.slice(0, 32)
    : null;

  if (!isValidToken(token)) return json({ error: "不正な token です" }, 400);
  if (typeof installationId !== "string" || !UUID_RE.test(installationId)) {
    return json({ error: "不正な installation_id です" }, 400);
  }
  if (!PLATFORM_ALLOWLIST.has(platform)) {
    return json({ error: "不正な platform です" }, 400);
  }
  if (!isValidTimezone(timezone)) {
    return json({ error: "不正な timezone です" }, 400);
  }

  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const tokenHash = await sha256Hex(token);

  // rate limit: 1ユーザーあたりの installation 数上限（新規のみブロック）
  const { count } = await admin
    .from("device_push_tokens")
    .select("id", { count: "exact", head: true })
    .eq("user_id", user.id);
  const { data: existing } = await admin
    .from("device_push_tokens")
    .select("id")
    .eq("user_id", user.id)
    .eq("installation_id", installationId)
    .maybeSingle();
  if (!existing && (count ?? 0) >= MAX_INSTALLATIONS_PER_USER) {
    console.warn("[push-register]", JSON.stringify({
      requestId,
      outcome: "rate_limited",
    }));
    return json({ error: "登録できる端末数の上限に達しました" }, 429);
  }

  // account switch: 同じ Token が別ユーザー/別 installation に残っていれば削除
  // （旧関連付けの無効化・§23。unique(token_hash) 衝突も防ぐ）
  await admin
    .from("device_push_tokens")
    .delete()
    .eq("token_hash", tokenHash)
    .neq("user_id", user.id);
  await admin
    .from("device_push_tokens")
    .delete()
    .eq("token_hash", tokenHash)
    .eq("user_id", user.id)
    .neq("installation_id", installationId);

  const now = new Date().toISOString();
  const { error: upsertError } = await admin
    .from("device_push_tokens")
    .upsert({
      user_id: user.id,
      installation_id: installationId,
      platform,
      token,
      token_hash: tokenHash,
      timezone,
      locale,
      permission_status: permissionStatus,
      invalidated_at: null,
      last_seen_at: now,
      last_refreshed_at: now,
      updated_at: now,
    }, { onConflict: "user_id,installation_id" });
  if (upsertError) {
    console.error("[push-register]", JSON.stringify({
      requestId,
      outcome: "db_error",
    }));
    return json({ error: "登録に失敗しました" }, 500);
  }

  console.info("[push-register]", JSON.stringify({
    requestId,
    outcome: "ok",
    platform,
  }));
  // Token はレスポンスへ載せない
  return json({ ok: true });
});
