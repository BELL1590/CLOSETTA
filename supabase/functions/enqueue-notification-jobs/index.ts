// =============================================================
// Edge Function: enqueue-notification-jobs（通知ジョブ生成・PROD-4）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF（Cron 呼び出し）。
//    代わりに専用 Secret Header（x-notification-cron-token）を検証する。
//    pg_cron + pg_net から 5分ごとに呼ぶ（Vault に URL / Token を保存・
//    チェックリスト参照）。秒単位の正確さは約束しない。
//
// 方針:
//  - timezone（IANA）別にユーザーのローカル時刻を計算して対象判定
//  - master / 種別 / おやすみ時間（日付跨ぎ対応）を確認
//  - dedupe_key = type:user:localDate（同一日重複なし・§22）
//  - おやすみ時間・2時間超の遅延は skip（大量繰越ししない・§14/§22）
//  - 本文は固定文言のみ（個人情報・画像URL・AI生成なし・§3/§10）
//  - ログは件数・outcome のみ（user_id・Token を出さない）
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

// 遅延の許容幅（これを超えた朝/夜の通知は当日 skip・§22）
const LATE_WINDOW_MINUTES = 120;
const SETTINGS_PAGE_SIZE = 500;

// v1 の通知は 2 種類のみ（固定文言・route は allowlist から生成・§3/§17/§21）
const NOTIFICATION_TEMPLATES = {
  daily_outfit_reminder: {
    title: "今日のコーデを考えてみましょう",
    body: "天気に合わせた服装をCLOSETTAで確認できます",
    route: "/home",
    timeColumn: "daily_outfit_time",
    enabledColumn: "daily_outfit_enabled",
  },
  wear_log_reminder: {
    title: "今日着た服を記録しませんか？",
    body: "着用記録を残すとクローゼットを振り返りやすくなります",
    route: "/wear-log",
    timeColumn: "wear_log_time",
    enabledColumn: "wear_log_enabled",
  },
} as const;

type NotificationType = keyof typeof NOTIFICATION_TEMPLATES;

/** "HH:mm" / "HH:mm:ss" → 0..1439 分（不正は null）。 */
function parseMinutes(value: unknown): number | null {
  if (typeof value !== "string") return null;
  const m = /^(\d{1,2}):(\d{2})/.exec(value);
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return h * 60 + min;
}

/** timezone のローカル日付("YYYY-MM-DD")と分(0..1439)。不正TZは Asia/Tokyo。 */
function localParts(
  timezone: string,
  at: Date,
): { date: string; minutes: number } {
  let tz = timezone;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
  } catch {
    tz = "Asia/Tokyo";
  }
  const fmt = new Intl.DateTimeFormat("en-CA", {
    timeZone: tz,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  });
  const parts: Record<string, string> = {};
  for (const p of fmt.formatToParts(at)) parts[p.type] = p.value;
  const hour = Number(parts.hour) % 24; // "24:00" 表記対策
  return {
    date: `${parts.year}-${parts.month}-${parts.day}`,
    minutes: hour * 60 + Number(parts.minute),
  };
}

/** おやすみ時間内か（日付跨ぎ対応・§14）。start == end は常に false。 */
function inQuietHours(
  minutes: number,
  start: number,
  end: number,
): boolean {
  if (start === end) return false;
  if (start < end) return minutes >= start && minutes < end;
  return minutes >= start || minutes < end; // 22:00〜07:00 のような跨ぎ
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();

  // Cron 専用 Secret（未設定は 500・不一致は 401・§15）
  const cronToken = Deno.env.get("NOTIFICATION_CRON_TOKEN") ?? "";
  if (!cronToken) {
    console.error("[notify-enqueue]", JSON.stringify({
      requestId,
      outcome: "secret_not_configured",
    }));
    return json({ error: "サーバー設定エラー" }, 500);
  }
  if (req.headers.get("x-notification-cron-token") !== cronToken) {
    return json({ error: "認証が必要です" }, 401);
  }

  const admin = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const now = new Date();
  let scanned = 0;
  let enqueued = 0;
  let quietSkipped = 0;

  for (let page = 0;; page++) {
    const { data: rows, error } = await admin
      .from("notification_settings")
      // supabase-js は select() が単一の文字列リテラルのときだけ
      // 行の型を推論できる（連結すると GenericStringError になる）。
      .select(
        "user_id, master_enabled, daily_outfit_enabled, daily_outfit_time, wear_log_enabled, wear_log_time, quiet_hours_enabled, quiet_hours_start, quiet_hours_end, timezone",
      )
      .eq("master_enabled", true)
      .or("daily_outfit_enabled.eq.true,wear_log_enabled.eq.true")
      .order("user_id")
      .range(page * SETTINGS_PAGE_SIZE, (page + 1) * SETTINGS_PAGE_SIZE - 1);
    if (error) {
      console.error("[notify-enqueue]", JSON.stringify({
        requestId,
        outcome: "db_error",
      }));
      return json({ error: "設定を取得できませんでした" }, 500);
    }
    if (!rows || rows.length === 0) break;

    const jobs: Record<string, unknown>[] = [];
    for (const s of rows) {
      scanned++;
      const local = localParts(String(s.timezone ?? "Asia/Tokyo"), now);
      const quietStart = parseMinutes(s.quiet_hours_start) ?? 22 * 60;
      const quietEnd = parseMinutes(s.quiet_hours_end) ?? 7 * 60;

      for (const type of Object.keys(NOTIFICATION_TEMPLATES)) {
        const t = NOTIFICATION_TEMPLATES[type as NotificationType];
        if (s[t.enabledColumn] !== true) continue;
        const target = parseMinutes(s[t.timeColumn]);
        if (target === null) continue;
        const lateBy = local.minutes - target;
        // 予定時刻を過ぎてから許容幅までの間だけ対象（過ぎすぎは当日なし）
        if (lateBy < 0 || lateBy > LATE_WINDOW_MINUTES) continue;

        const dedupeKey = `${type}:${s.user_id}:${local.date}`;
        const scheduledFor = new Date(now.getTime() - lateBy * 60_000)
          .toISOString();

        // おやすみ時間内は当日 skip として記録（翌日へ大量繰越ししない）
        const quiet = s.quiet_hours_enabled === true &&
          inQuietHours(target, quietStart, quietEnd);
        if (quiet) quietSkipped++;
        jobs.push({
          user_id: s.user_id,
          notification_type: type,
          scheduled_for: scheduledFor,
          dedupe_key: dedupeKey,
          title: t.title,
          body: t.body,
          route: t.route,
          status: quiet ? "skipped" : "queued",
          skipped_at: quiet ? now.toISOString() : null,
          error_code: quiet ? "quiet_hours" : null,
        });
      }
    }

    if (jobs.length > 0) {
      // dedupe_key 衝突（同一日既生成）は無視 → 同一日重複なし（§22）
      const { error: insertError } = await admin
        .from("notification_jobs")
        .upsert(jobs, { onConflict: "dedupe_key", ignoreDuplicates: true });
      if (insertError) {
        console.error("[notify-enqueue]", JSON.stringify({
          requestId,
          outcome: "insert_error",
        }));
        return json({ error: "ジョブを作成できませんでした" }, 500);
      }
      enqueued += jobs.length;
    }

    if (rows.length < SETTINGS_PAGE_SIZE) break;
  }

  console.info("[notify-enqueue]", JSON.stringify({
    requestId,
    outcome: "ok",
    scanned,
    enqueued,
    quietSkipped,
  }));
  return json({ ok: true, scanned, enqueued });
});
