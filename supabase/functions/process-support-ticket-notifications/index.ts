// =============================================================
// Edge Function: process-support-ticket-notifications
// （問い合わせ返信通知 Outbox の処理・Phase OPS-3.1）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF。
//    代わりに専用 Secret Header（x-support-notification-token）を検証する。
//    既存の publish-scheduled-faq / send-notification-jobs と同じ保護パターン。
//
// ※ 本番の Cron 設定・Secret 設定は今回行わない（コードのみ用意する）。
//
// 処理:
//  1. claim_support_ticket_notification_outbox で対象を原子的に確保
//     （status in ('pending','retry') / next_attempt_at 到来 / skip locked）
//  2. 認証済み利用者 → notification_jobs へ support_reply を投入するだけ。
//     **Push をここから直接送らない。返信本文を載せない。**
//     route は固定の `/support/tickets`（Ticket ID 付き Route を作らない）
//  3. Guest → skipped（GUEST_NOTIFICATION_UNAVAILABLE）。
//     **絶対に sent 扱いにしない**（メール通知は後続 Phase）
//  4. 失敗は retry（1分 / 5分 / 30分 / 2時間）。上限超過で failed
//  5. ログは件数と固定コードのみ。本文・Token・メール・User ID を出さない
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const DEFAULT_LIMIT = 50;
const MAX_LIMIT = 200;

type OutboxRow = {
  id: string;
  recipient_kind: string;
  channel: string;
  attempt_count: number;
};

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();

  // Cron 専用 Secret（未設定は 500・不一致は 401）。
  const cronToken = Deno.env.get("SUPPORT_NOTIFICATION_CRON_TOKEN") ?? "";
  if (!cronToken) {
    console.error("[support-notify]", JSON.stringify({
      requestId,
      outcome: "secret_not_configured",
    }));
    return json({ error: "サーバー設定エラー" }, 500);
  }
  if (req.headers.get("x-support-notification-token") !== cronToken) {
    return json({ error: "認証が必要です" }, 401);
  }

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }
  const requested = Number(payload.limit ?? DEFAULT_LIMIT);
  const limit = Number.isFinite(requested)
    ? Math.min(Math.max(1, Math.trunc(requested)), MAX_LIMIT)
    : DEFAULT_LIMIT;

  const service = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data: claimed, error: claimError } = await service.rpc(
    "claim_support_ticket_notification_outbox",
    { p_limit: limit },
  );
  if (claimError) {
    console.error("[support-notify]", JSON.stringify({
      requestId,
      outcome: "claim_failed",
    }));
    return json({ error: "処理に失敗しました" }, 500);
  }

  const rows = (claimed ?? []) as OutboxRow[];
  let enqueued = 0;
  let duplicated = 0;
  let skipped = 0;
  let retried = 0;
  let failed = 0;

  async function complete(
    id: string,
    outcome: "sent" | "skipped" | "transient",
    errorCode: string | null,
  ): Promise<string | null> {
    const { data, error } = await service.rpc(
      "complete_support_ticket_notification",
      { p_outbox_id: id, p_outcome: outcome, p_error_code: errorCode },
    );
    if (error) {
      // 確定に失敗しても他の行の処理は続ける（次回 claim で再試行される）。
      console.error("[support-notify]", JSON.stringify({
        requestId,
        outcome: "complete_failed",
      }));
      return null;
    }
    return (data?.status as string | undefined) ?? null;
  }

  for (const row of rows) {
    // Guest はアプリ内通知の経路が無い。**sent にしない。**
    if (row.recipient_kind !== "authenticated_user" || row.channel !== "push") {
      await complete(row.id, "skipped", "GUEST_NOTIFICATION_UNAVAILABLE");
      skipped++;
      continue;
    }

    const { data, error } = await service.rpc(
      "enqueue_support_reply_push_job",
      { p_outbox_id: row.id },
    );

    if (error) {
      const status = await complete(row.id, "transient", "ENQUEUE_FAILED");
      if (status === "failed") failed++;
      else retried++;
      continue;
    }

    if (data?.enqueued === true) {
      await complete(row.id, "sent", null);
      enqueued++;
    } else if (data?.duplicate === true) {
      // 既に同じ dedupe_key の Job がある＝二重通知しない（冪等）。
      await complete(row.id, "sent", null);
      duplicated++;
    } else {
      await complete(row.id, "skipped", "NOT_PUSHABLE");
      skipped++;
    }
  }

  // 件数のみ記録する（Ticket ID・User ID・本文・Token を出さない）。
  console.log("[support-notify]", JSON.stringify({
    requestId,
    claimed: rows.length,
    enqueued,
    duplicated,
    skipped,
    retried,
    failed,
  }));

  return json({
    claimed: rows.length,
    enqueued,
    duplicated,
    skipped,
    retried,
    failed,
  });
});
