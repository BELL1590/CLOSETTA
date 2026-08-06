// =============================================================
// Edge Function: maintain-ai-ops-data（AI 運用データの集計と保持期限・OPS-6）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF。
//    代わりに専用 Secret Header（x-ai-ops-cron-token）を検証する。
//    既存の process-scheduled-incidents / publish-scheduled-faq と
//    同じ Cron 保護パターン。
//
// ※ 本番の Cron 設定・Secret 設定は今回行わない（コードのみ用意する）。
//
// 処理:
//  1. 前日ぶんの日次集計（aggregate_ai_daily_usage）
//  2. 保持期限の削除（cleanup_ai_ops_data）
//     Raw request logs 30 日 / Health logs 90 日 / Daily aggregates 13 か月
//     **Route Version と Audit Log は削除しない。**
//  3. ログは件数のみ（Prompt・画像・AI 出力・User ID・Secret を出さない）
//
// **ここから Incident 作成・Push 送信は一切行わない。**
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

  // Cron 専用 Secret（未設定は 500・不一致は 401）。値はログへ出さない。
  const cronToken = Deno.env.get("AI_OPS_CRON_TOKEN") ?? "";
  if (!cronToken) {
    console.error("[ai-ops-cron]", JSON.stringify({
      requestId,
      outcome: "secret_not_configured",
    }));
    return json({ error: "サーバー設定エラー" }, 500);
  }
  if (req.headers.get("x-ai-ops-cron-token") !== cronToken) {
    return json({ error: "認証が必要です" }, 401);
  }

  const service = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // 1) 前日ぶんの日次集計（UTC 基準）。
  const yesterday = new Date(Date.now() - 24 * 60 * 60 * 1000)
    .toISOString().slice(0, 10);
  const { data: aggData, error: aggError } = await service.rpc(
    "aggregate_ai_daily_usage",
    { p_date: yesterday },
  );
  if (aggError) {
    console.error("[ai-ops-cron]", JSON.stringify({
      requestId,
      outcome: "aggregate_failed",
      code: aggError.code ?? "unknown",
    }));
    return json({ error: "集計に失敗しました" }, 500);
  }

  // 2) 保持期限の削除。
  const { data: cleanupData, error: cleanupError } = await service.rpc(
    "cleanup_ai_ops_data",
  );
  if (cleanupError) {
    console.error("[ai-ops-cron]", JSON.stringify({
      requestId,
      outcome: "cleanup_failed",
      code: cleanupError.code ?? "unknown",
    }));
    return json({ error: "整理に失敗しました" }, 500);
  }

  const agg = (aggData ?? {}) as Record<string, unknown>;
  const cleanup = (cleanupData ?? {}) as Record<string, unknown>;

  // 3) 件数のみ記録する（Prompt・画像・AI 出力・User ID は出さない）。
  const summary = {
    requestId,
    usageDate: yesterday,
    aggregatedRows: Number(agg.rows ?? 0),
    deletedRequestLogs: Number(cleanup.deletedRequestLogs ?? 0),
    deletedHealthChecks: Number(cleanup.deletedHealthChecks ?? 0),
    deletedAggregates: Number(cleanup.deletedAggregates ?? 0),
  };
  console.log("[ai-ops-cron]", JSON.stringify(summary));

  return json(summary);
});
