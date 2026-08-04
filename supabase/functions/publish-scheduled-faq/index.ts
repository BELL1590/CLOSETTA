// =============================================================
// Edge Function: publish-scheduled-faq（FAQ 予約公開・Phase OPS-2）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF。
//    代わりに専用 Secret Header（x-faq-cron-token）を検証する。
//    既存の send-notification-jobs と同じ Cron 保護パターン。
//
// ※ 本番の Cron 設定は Phase OPS-2 では行わない（コードのみ用意する）。
//
// 処理:
//  1. status = 'scheduled' かつ scheduled_at <= now() の記事を published へ
//  2. Version（published_version）を確定
//  3. Snapshot を再生成
//  4. 件数のみログへ出す
//  5. 冪等（対象が無ければ 0 件で正常終了）
//
// Ops から「予約記事を今すぐ反映」する機能は作らない（実装指示書 §7）。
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
  const cronToken = Deno.env.get("FAQ_CRON_TOKEN") ?? "";
  if (!cronToken) {
    console.error("[faq-scheduled]", JSON.stringify({
      requestId,
      outcome: "secret_not_configured",
    }));
    return json({ error: "サーバー設定エラー" }, 500);
  }
  if (req.headers.get("x-faq-cron-token") !== cronToken) {
    return json({ error: "認証が必要です" }, 401);
  }

  const service = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("publish_scheduled_faq_articles");
  if (error) {
    console.error("[faq-scheduled]", JSON.stringify({
      requestId,
      outcome: "rpc_error",
    }));
    return json({ error: "公開処理に失敗しました" }, 500);
  }

  const publishedCount = Number(data?.publishedCount ?? 0);
  console.info("[faq-scheduled]", JSON.stringify({
    requestId,
    outcome: "ok",
    publishedCount,
    snapshotVersion: data?.snapshotVersion ?? null,
  }));

  return json({
    ok: true,
    publishedCount,
    snapshotVersion: data?.snapshotVersion ?? null,
  });
});
