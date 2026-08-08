// =============================================================
// Edge Function: send-notification-jobs（通知送信・PROD-4）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF（Cron 呼び出し）。
//    代わりに専用 Secret Header（x-notification-cron-token）を検証する。
//    pg_cron + pg_net から 5分ごとに呼ぶ（enqueue の後・チェックリスト参照）。
//
// 方針:
//  - claim_notification_jobs RPC で queued/retry を原子的に確保（sending ロック）
//    0029 で `scheduled_for <= now()` を追加したため、予約配信 Job は
//    予定時刻まで claim されない。cancelled Job も claim されない
//  - 一斉配信 Job は route_params の安全な配信対象条件で端末を絞る（OPS-NOTIFY）
//  - 送信直前に設定を再確認（master/種別 OFF なら skip）
//  - FCM HTTP v1（Legacy API は使わない）。OAuth 2.0 は Service Account の
//    JWT（RS256）で取得しモジュール内キャッシュ（±5分マージン）
//  - UNREGISTERED / INVALID_ARGUMENT の Token は無効化（永続エラー・§22）
//  - 一時エラー（429/5xx）は backoff リトライ 1分→5分→15分→60分・最大5回
//  - 2時間超遅延のジョブは skip（翌日にまとめて送らない）
//  - Private Key・OAuth Token・FCM Token・payload 全文をログへ出さない
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const CLAIM_BATCH_SIZE = 50;
const MAX_ATTEMPTS = 5;
const STALE_MS = 120 * 60 * 1000; // 2時間超は skip（§22）
// backoff: 1分 → 5分 → 15分 → 60分（attempt_count は claim 時に +1 済み）
const RETRY_BACKOFF_MINUTES = [1, 5, 15, 60];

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
      // Secret には \n がリテラルで入ることがある（Dashboard 貼り付け）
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
    return null; // 鍵不正・ネットワーク失敗（詳細はログに出さない）
  }
}

// ---- FCM HTTP v1 送信 ----
type SendOutcome = "sent" | "invalid_token" | "transient";

async function sendToToken(
  projectId: string,
  accessToken: string,
  fcmToken: string,
  job: {
    id: string;
    notification_type: string;
    title: string;
    body: string;
    route: string;
  },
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
        // payload は必要最小限（user_id・メール・URL を載せない・§17）
        body: JSON.stringify({
          message: {
            token: fcmToken,
            notification: { title: job.title, body: job.body },
            data: {
              type: job.notification_type,
              route: job.route,
              notificationId: job.id,
            },
            android: {
              notification: { channel_id: "reminders" },
            },
            apns: {
              payload: { aps: { sound: "default" } },
            },
          },
        }),
        signal: AbortSignal.timeout(10_000),
      },
    );
    if (res.ok) return "sent";
    // 永続エラー: 登録解除済み Token / 形式不正 → 無効化（§22）
    if (res.status === 404 || res.status === 400) {
      const text = await res.text();
      if (text.includes("UNREGISTERED") || text.includes("INVALID_ARGUMENT")) {
        return "invalid_token";
      }
      return "transient";
    }
    // 429 QUOTA_EXCEEDED / 5xx UNAVAILABLE 等 → backoff リトライ
    return "transient";
  } catch {
    return "transient";
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();
  const startedAt = Date.now();

  // Cron 専用 Secret（未設定は 500・不一致は 401・§15）
  const cronToken = Deno.env.get("NOTIFICATION_CRON_TOKEN") ?? "";
  if (!cronToken) {
    console.error("[notify-send]", JSON.stringify({
      requestId,
      outcome: "secret_not_configured",
    }));
    return json({ error: "サーバー設定エラー" }, 500);
  }
  if (req.headers.get("x-notification-cron-token") !== cronToken) {
    return json({ error: "認証が必要です" }, 401);
  }

  const projectId = Deno.env.get("FIREBASE_PROJECT_ID") ?? "";
  const clientEmail =
    Deno.env.get("FIREBASE_SERVICE_ACCOUNT_CLIENT_EMAIL") ?? "";
  const privateKey =
    Deno.env.get("FIREBASE_SERVICE_ACCOUNT_PRIVATE_KEY") ?? "";
  if (!projectId || !clientEmail || !privateKey) {
    console.error("[notify-send]", JSON.stringify({
      requestId,
      outcome: "fcm_not_configured",
    }));
    return json({ error: "サーバー設定エラー" }, 500);
  }

  const admin = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // queued / retry を原子的に確保（sending ロック・二重送信防止）
  const { data: jobs, error: claimError } = await admin
    .rpc("claim_notification_jobs", { p_limit: CLAIM_BATCH_SIZE });
  if (claimError) {
    console.error("[notify-send]", JSON.stringify({
      requestId,
      outcome: "claim_error",
    }));
    return json({ error: "ジョブを取得できませんでした" }, 500);
  }
  if (!jobs || jobs.length === 0) {
    return json({ ok: true, processed: 0 });
  }

  let sentCount = 0;
  let skippedCount = 0;
  let retryCount = 0;
  let failedCount = 0;
  let invalidTokenCount = 0;

  const nowIso = () => new Date().toISOString();

  async function finishJob(
    jobId: string,
    patch: Record<string, unknown>,
  ): Promise<void> {
    await admin
      .from("notification_jobs")
      .update({ ...patch, updated_at: nowIso() })
      .eq("id", jobId);
  }

  // 一斉配信ジョブの終端時、broadcast の件数を原子的に加算する（履歴表示用）。
  async function recordBroadcast(
    // deno-lint-ignore no-explicit-any
    job: any,
    kind: "sent" | "failed" | "skipped",
  ): Promise<void> {
    if (job.notification_type !== "admin_broadcast") return;
    const bid = job.route_params?.broadcast_id;
    if (!bid) return;
    try {
      await admin.rpc("increment_broadcast_counters", {
        p_broadcast_id: bid,
        p_sent: kind === "sent" ? 1 : 0,
        p_failed: kind === "failed" ? 1 : 0,
        p_skipped: kind === "skipped" ? 1 : 0,
      });
    } catch (_) {
      // 集計の失敗は配信本体を止めない（次回以降で整合）。
    }
  }

  for (const job of jobs) {
    // 2時間以上遅れたジョブは送らない（§22）
    const scheduledAt = new Date(job.scheduled_for).getTime();
    if (Number.isFinite(scheduledAt) && Date.now() - scheduledAt > STALE_MS) {
      skippedCount++;
      await recordBroadcast(job, "skipped");
      await finishJob(job.id, {
        status: "skipped",
        skipped_at: nowIso(),
        error_code: "stale",
      });
      continue;
    }

    // 送信直前に設定を再確認（enqueue 後の OFF を尊重・§15）
    const { data: settings } = await admin
      .from("notification_settings")
      // supabase-js は select() が単一の文字列リテラルのときだけ
      // 行の型を推論できる（連結すると GenericStringError になる）。
      .select(
        "master_enabled, daily_outfit_enabled, wear_log_enabled, announcement_enabled, support_reply_enabled",
      )
      .eq("user_id", job.user_id)
      .maybeSingle();
    const typeEnabled = job.notification_type === "daily_outfit_reminder"
      ? settings?.daily_outfit_enabled === true
      : job.notification_type === "wear_log_reminder"
      ? settings?.wear_log_enabled === true
      : job.notification_type === "admin_broadcast"
      ? settings?.announcement_enabled === true
      // Phase OPS-3.1: 問い合わせ返信通知（既定 ON）。
      : job.notification_type === "support_reply"
      ? settings?.support_reply_enabled === true
      : false;
    if (!settings || settings.master_enabled !== true || !typeEnabled) {
      skippedCount++;
      await recordBroadcast(job, "skipped");
      await finishJob(job.id, {
        status: "skipped",
        skipped_at: nowIso(),
        error_code: "disabled",
      });
      continue;
    }

    // 有効な Token（複数端末は全端末へ・§8）。
    // 一斉配信（admin_broadcast）だけは、enqueue 時に route_params へ保存した
    // 安全な配信対象条件（platform / app_version）で端末を絞る。
    // 任意 SQL は保存されておらず、allowlist 済みの値だけを等値比較する。
    let tokenQuery = admin
      .from("device_push_tokens")
      .select("id, token")
      .eq("user_id", job.user_id)
      .is("invalidated_at", null);
    if (job.notification_type === "admin_broadcast") {
      const targetPlatform = job.route_params?.target_platform;
      const targetAppVersion = job.route_params?.target_app_version;
      if (targetPlatform === "android" || targetPlatform === "ios") {
        tokenQuery = tokenQuery.eq("platform", targetPlatform);
      }
      if (typeof targetAppVersion === "string" && targetAppVersion.length > 0) {
        tokenQuery = tokenQuery.eq("app_version", targetAppVersion);
      }
    }
    const { data: tokens } = await tokenQuery;
    if (!tokens || tokens.length === 0) {
      skippedCount++;
      await recordBroadcast(job, "skipped");
      await finishJob(job.id, {
        status: "skipped",
        skipped_at: nowIso(),
        error_code: "no_token",
      });
      continue;
    }

    const accessToken = await getAccessToken(clientEmail, privateKey);
    if (!accessToken) {
      // OAuth 失敗は一時エラー扱い（次回リトライ・§25）
      retryCount++;
      const backoff = RETRY_BACKOFF_MINUTES[
        Math.min(job.attempt_count - 1, RETRY_BACKOFF_MINUTES.length - 1)
      ];
      await finishJob(job.id, {
        status: job.attempt_count >= MAX_ATTEMPTS ? "failed" : "retry",
        failed_at: job.attempt_count >= MAX_ATTEMPTS ? nowIso() : null,
        next_attempt_at: new Date(Date.now() + backoff * 60_000).toISOString(),
        error_code: "oauth_failed",
      });
      continue;
    }

    let success = 0;
    let transient = 0;
    for (const t of tokens) {
      const outcome = await sendToToken(projectId, accessToken, t.token, job);
      if (outcome === "sent") {
        success++;
      } else if (outcome === "invalid_token") {
        invalidTokenCount++;
        // 永続エラーの Token は無効化して以後の送信対象から外す（§22）
        await admin
          .from("device_push_tokens")
          .update({ invalidated_at: nowIso(), updated_at: nowIso() })
          .eq("id", t.id);
      } else {
        transient++;
      }
    }

    if (success > 0) {
      sentCount++;
      await recordBroadcast(job, "sent");
      await finishJob(job.id, {
        status: "sent",
        sent_at: nowIso(),
        error_code: null,
        next_attempt_at: null,
      });
    } else if (transient > 0 && job.attempt_count < MAX_ATTEMPTS) {
      retryCount++;
      // retry は終端ではないため broadcast 件数は加算しない。
      const backoff = RETRY_BACKOFF_MINUTES[
        Math.min(job.attempt_count - 1, RETRY_BACKOFF_MINUTES.length - 1)
      ];
      await finishJob(job.id, {
        status: "retry",
        next_attempt_at: new Date(Date.now() + backoff * 60_000).toISOString(),
        error_code: "fcm_transient",
      });
    } else {
      failedCount++;
      await recordBroadcast(job, "failed");
      await finishJob(job.id, {
        status: "failed",
        failed_at: nowIso(),
        error_code: transient > 0 ? "max_attempts" : "all_tokens_invalid",
      });
    }
  }

  // ログは件数のみ（Token・user_id・payload を出さない・§24）
  console.info("[notify-send]", JSON.stringify({
    requestId,
    outcome: "ok",
    processed: jobs.length,
    successCount: sentCount,
    skippedCount,
    retryCount,
    failureCount: failedCount,
    invalidTokenCount,
    durationMs: Date.now() - startedAt,
  }));
  return json({ ok: true, processed: jobs.length });
});
