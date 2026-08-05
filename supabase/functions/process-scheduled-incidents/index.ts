// =============================================================
// Edge Function: process-scheduled-incidents（予定メンテナンスの反映・OPS-4）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF。
//    代わりに専用 Secret Header（x-incident-cron-token）を検証する。
//    既存の publish-scheduled-faq / process-support-ticket-notifications と
//    同じ Cron 保護パターン。
//
// ※ 本番の Cron 設定・Secret 設定は今回行わない（コードのみ用意する）。
//
// 処理:
//  1. 開始予定時刻を過ぎた scheduled を investigating へ進める
//  2. 終了予定時刻を過ぎたメンテナンスを「超過」として記録する
//     **自動で resolved にはしない**（誤解を招くため運営者が確定する）
//  3. 変化があれば Public Snapshot を再生成する
//  4. ログは件数のみ（Incident ID・本文・Secret を出さない）
//
// **ここから Push は一切送らない。**
// 告知は既存 OPS-NOTIFY（dryRun → テスト送信 → 二段階確認）で行う。
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();

  // Cron 専用 Secret（未設定は 500・不一致は 401）。
  const cronToken = Deno.env.get("INCIDENT_CRON_TOKEN") ?? "";
  if (!cronToken) {
    console.error("[incident-cron]", JSON.stringify({
      requestId,
      outcome: "secret_not_configured",
    }));
    return json({ error: "サーバー設定エラー" }, 500);
  }
  if (req.headers.get("x-incident-cron-token") !== cronToken) {
    return json({ error: "認証が必要です" }, 401);
  }

  const service = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("process_scheduled_incidents");
  if (error) {
    console.error("[incident-cron]", JSON.stringify({
      requestId,
      outcome: "rpc_error",
    }));
    return json({ error: "処理に失敗しました" }, 500);
  }

  const started = Number(data?.started ?? 0);
  const overdue = Number(data?.overdue ?? 0);

  // 件数のみ記録する（Incident ID・タイトル・本文を出さない）。
  console.log("[incident-cron]", JSON.stringify({
    requestId,
    started,
    overdue,
  }));

  return json({ started, overdue });
});
