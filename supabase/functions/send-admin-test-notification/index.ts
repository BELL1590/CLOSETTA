// =============================================================
// Edge Function: send-admin-test-notification（管理者テストPush・本番FCM経路）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - JWT から本人を特定し、has_admin_permission('notification.preview') で
//    サーバー側判定（管理者である / is_active / Role に権限 / AAL2 を一括で強制）
//  - 送信対象は「ログイン中の管理者本人の有効 device_push_tokens」のみ
//    （全ユーザー一斉・任意 user_id・任意 token 指定は不可）
//  - FCM HTTP v1（Legacy 不使用）。OAuth は Service Account の JWT（RS256）
//  - deep link は allowlist の route（none /home /closet /settings /wear-log）のみ
//  - レート制限（10秒に1回・1時間30回）を admin_test_notification_logs で判定
//  - Token / OAuth Token / 本文 / メールはログ・レスポンスに出さない
//  - 管理操作を admin_audit_logs へ記録（notification.test_send・本文は入れない）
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

// deep link プリセット → 実 route（アプリの RouteNames / kPushRouteAllowlist と一致）。
// notification_settings は設定画面（/settings）に集約されているため /settings。
// none は「遷移しない」＝ route 空文字。任意URLは受け取らない。
const DEEP_LINK_ROUTES: Record<string, string> = {
  none: "",
  home: "/home",
  closet: "/closet",
  wear_log: "/wear-log",
  notification_settings: "/settings",
};

const RATE_WINDOW_MS = 10 * 1000; // 10秒に1回
const HOURLY_CAP = 30;
const MAX_TITLE = 60;
// 本文上限は一斉配信（enqueue-admin-broadcast-notification）と合わせる。
const MAX_BODY = 200;

// ---- OAuth 2.0 access token（Service Account・モジュール内キャッシュ）----
let cachedAccessToken: { token: string; expiresAt: number } | null = null;

function base64UrlEncode(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// TS 5.7 以降、`BufferSource` は `ArrayBufferView<ArrayBuffer>` を要求する。
// crypto.subtle.importKey へ渡せるよう、backing buffer の型を明示する。
function pemToPkcs8(pem: string): Uint8Array<ArrayBuffer> {
  const body = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const bin = atob(body);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

async function getAccessToken(
  clientEmail: string,
  privateKeyPem: string,
): Promise<string | null> {
  const now = Date.now();
  if (cachedAccessToken && cachedAccessToken.expiresAt > now + 5 * 60_000) {
    return cachedAccessToken.token;
  }
  try {
    const key = await crypto.subtle.importKey(
      "pkcs8",
      pemToPkcs8(privateKeyPem.replace(/\\n/g, "\n")),
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["sign"],
    );
    const iat = Math.floor(now / 1000);
    const header = base64UrlEncode(
      new TextEncoder().encode(JSON.stringify({ alg: "RS256", typ: "JWT" })),
    );
    const claims = base64UrlEncode(new TextEncoder().encode(JSON.stringify({
      iss: clientEmail,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat,
      exp: iat + 3600,
    })));
    const signature = await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      key,
      new TextEncoder().encode(`${header}.${claims}`),
    );
    const jwt = `${header}.${claims}.${
      base64UrlEncode(new Uint8Array(signature))
    }`;
    const res = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion: jwt,
      }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) return null;
    const data = await res.json();
    const token = typeof data.access_token === "string"
      ? data.access_token
      : null;
    if (!token) return null;
    const expiresIn = Number(data.expires_in ?? 3600);
    cachedAccessToken = { token, expiresAt: now + expiresIn * 1000 };
    return token;
  } catch {
    return null;
  }
}

type SendOutcome = "sent" | "invalid_token" | "transient";

async function sendToToken(
  projectId: string,
  accessToken: string,
  fcmToken: string,
  title: string,
  body: string,
  route: string,
): Promise<SendOutcome> {
  try {
    const res = await fetch(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token: fcmToken,
            notification: { title, body },
            // アプリのハンドラは data.route + data.type を参照する。
            data: { type: "admin_test", route },
            android: {
              priority: "HIGH",
              notification: { channel_id: "reminders" },
            },
            apns: {
              headers: { "apns-priority": "10" },
              payload: { aps: { sound: "default" } },
            },
          },
        }),
        signal: AbortSignal.timeout(10_000),
      },
    );
    if (res.ok) return "sent";
    if (res.status === 404 || res.status === 400) {
      const text = await res.text();
      if (text.includes("UNREGISTERED") || text.includes("INVALID_ARGUMENT")) {
        return "invalid_token";
      }
    }
    return "transient";
  } catch {
    return "transient";
  }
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

  const admin = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // --- 管理者権限をサーバー側で再確認（DB が唯一の真実・既存の防御を維持）---
  const { data: adminRow } = await admin
    .from("admin_users")
    .select("user_id")
    .eq("user_id", user.id)
    .maybeSingle();
  if (!adminRow) {
    console.warn("[admin-test-push]", JSON.stringify({
      requestId,
      outcome: "forbidden",
    }));
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // --- Permission / AAL2 をサーバー側で強制（OPS-NOTIFY §6.1）---
  // has_admin_permission は「管理者である / is_active / Role に権限がある /
  // AAL2（TOTP MFA 済み）」をまとめて確認する（0028）。UI 判定には依存しない。
  const { data: allowed, error: permError } = await authClient.rpc(
    "has_admin_permission",
    { p_permission_key: "notification.preview" },
  );
  if (permError || allowed !== true) {
    console.warn("[admin-test-push]", JSON.stringify({
      requestId,
      outcome: "forbidden_permission",
    }));
    return json({ error: "権限がありません", code: "FORBIDDEN" }, 403);
  }

  // --- レート制限（10秒に1回・1時間30回）---
  const nowMs = Date.now();
  const { data: recent } = await admin
    .from("admin_test_notification_logs")
    .select("created_at")
    .eq("admin_user_id", user.id)
    .gte("created_at", new Date(nowMs - 60 * 60 * 1000).toISOString())
    .order("created_at", { ascending: false });
  const logs = recent ?? [];
  if (logs.length >= HOURLY_CAP) {
    return json({ error: "本日の送信上限に達しました" }, 429);
  }
  if (
    logs.length > 0 &&
    nowMs - new Date(logs[0].created_at as string).getTime() < RATE_WINDOW_MS
  ) {
    return json({ error: "しばらくしてからお試しください" }, 429);
  }

  // --- 入力検証 ---
  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }
  const title = String(payload.title ?? "").trim().slice(0, MAX_TITLE);
  const bodyText = String(payload.body ?? "").trim().slice(0, MAX_BODY);
  const preset = String(payload.deepLink ?? payload.route ?? "none");
  if (!title || !bodyText) {
    return json({ error: "タイトルと本文を入力してください" }, 400);
  }
  // deep link は allowlist のプリセットのみ（任意URL・http(s)・任意IDは不可）。
  if (!Object.hasOwn(DEEP_LINK_ROUTES, preset)) {
    return json({ error: "不正な遷移先です" }, 400);
  }
  const route = DEEP_LINK_ROUTES[preset];

  // --- 本人の有効 device_push_tokens を取得 ---
  const { data: tokens } = await admin
    .from("device_push_tokens")
    .select("id, token")
    .eq("user_id", user.id)
    .is("invalidated_at", null);
  const targetCount = tokens?.length ?? 0;

  // --- FCM 設定 ---
  const projectId = Deno.env.get("FIREBASE_PROJECT_ID") ?? "";
  const clientEmail =
    Deno.env.get("FIREBASE_SERVICE_ACCOUNT_CLIENT_EMAIL") ?? "";
  const privateKey =
    Deno.env.get("FIREBASE_SERVICE_ACCOUNT_PRIVATE_KEY") ?? "";

  let sentCount = 0;
  let failedCount = 0;

  if (targetCount > 0 && projectId && clientEmail && privateKey) {
    const accessToken = await getAccessToken(clientEmail, privateKey);
    if (accessToken) {
      for (const t of tokens!) {
        const outcome = await sendToToken(
          projectId,
          accessToken,
          t.token as string,
          title,
          bodyText,
          route,
        );
        if (outcome === "sent") {
          sentCount++;
        } else {
          failedCount++;
          if (outcome === "invalid_token") {
            await admin
              .from("device_push_tokens")
              .update({ invalidated_at: new Date().toISOString() })
              .eq("id", t.id);
          }
        }
      }
    } else {
      failedCount = targetCount; // OAuth 失敗
    }
  } else {
    failedCount = targetCount; // FCM 未設定 or token なし
  }

  // --- 監査ログ（本文・token・メールは保存しない）---
  await admin.from("admin_test_notification_logs").insert({
    admin_user_id: user.id,
    target_count: targetCount,
    sent_count: sentCount,
    failed_count: failedCount,
    deep_link: route || null,
  });

  // --- Ops 監査ログ（0028・actor と aal は DB 側が auth.uid()/JWT から決める）---
  // title / body / Push Token は入れない。件数と遷移先プリセットのみ。
  try {
    await authClient.rpc("log_admin_audit", {
      p_action: "notification.test_send",
      p_result: sentCount > 0 ? "success" : "failure",
      p_target_type: "device_push_tokens",
      p_target_id: null,
      p_reason: null,
      p_before_summary: null,
      p_after_summary: {
        deepLink: preset,
        targetCount,
        sentCount,
        failedCount,
      },
      p_request_id: requestId,
      p_user_agent_summary: null,
    });
  } catch (_) {
    // 監査ログの失敗は送信結果を変えない（詳細はログへ出さない）。
  }

  console.info("[admin-test-push]", JSON.stringify({
    requestId,
    outcome: "ok",
    targetCount,
    sentCount,
    failedCount,
  }));
  return json({
    success: sentCount > 0,
    targetCount,
    sentCount,
    failedCount,
  });
});
