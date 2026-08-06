// =============================================================
// Edge Function: get-public-release-policy（公開更新ポリシー取得・Phase OPS-7）
//
// ※ Web Dashboard で単一ファイルとして Deploy。**Verify JWT は OFF**。
//    未ログインでも更新案内を受け取れるようにするため。
//
// 方針:
//  - 返すのは **Public Snapshot だけ**（管理テーブルへは触らせない）
//  - Internal Summary / Checklist / Admin ID / Approval 履歴 /
//    Commit / Branch / Build Reference / Store Reference / Secret は
//    Snapshot に含まれていない（DB 側で除外済み）
//  - **Store URL は返さない。** アプリが Platform 固定設定から解決する
//  - User ID / installation ID を要求しない
//  - クライアントが持っている版と同じなら本文を返さない（ETag 相当）
//  - Rate Limit / Cache-Control / 1MB 上限
//  - **Client 入力を永続ログへ保存しない**（件数と結果コードだけ）
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, if-none-match",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const MAX_PAYLOAD_BYTES = 1_048_576;
const CACHE_CONTROL = "public, max-age=300";
const PLATFORMS = ["android", "ios"];

function json(
  body: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json",
      "Cache-Control": CACHE_CONTROL,
      ...extraHeaders,
    },
  });
}

// 簡易 Rate Limit（インスタンス内メモリ・1 分 10 回）。
// User ID / installation ID は要求しないので、既定は共有バケットになる。
const RATE_WINDOW_MS = 60_000;
const RATE_LIMIT = 60;
const hits = new Map<string, { count: number; resetAt: number }>();

function rateLimited(key: string): boolean {
  const now = Date.now();
  const entry = hits.get(key);
  if (entry === undefined || entry.resetAt <= now) {
    hits.set(key, { count: 1, resetAt: now + RATE_WINDOW_MS });
    return false;
  }
  entry.count += 1;
  return entry.count > RATE_LIMIT;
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

  // Rate Limit のキーは Platform 単位までに留める（端末を識別しない）。
  const rawPlatform = String(payload.platform ?? "");
  const platform = PLATFORMS.includes(rawPlatform) ? rawPlatform : "unknown";
  if (rateLimited(platform)) {
    return json({ error: "rate limited", code: "RELEASE_RATE_LIMITED" }, 429);
  }

  const rawVersion = Number(payload.currentSnapshotVersion ?? 0);
  const currentVersion = Number.isFinite(rawVersion) && rawVersion > 0
    ? Math.trunc(rawVersion)
    : null;

  const rawChecksum = String(payload.checksum ?? "");
  const checksum = /^[0-9a-f]{32}$/.test(rawChecksum) ? rawChecksum : null;

  const service = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("get_public_release_snapshot", {
    p_current_version: currentVersion,
    p_checksum: checksum,
  });

  if (error) {
    // 内部詳細は返さない。Client 入力もログへ残さない。
    console.error("[release]", JSON.stringify({ outcome: "rpc_error" }));
    return json({ error: "failed", code: "RELEASE_FETCH_FAILED" }, 500);
  }

  if (data?.updated !== true) {
    return json({
      updated: false,
      snapshotVersion: Number(data?.snapshotVersion ?? 0),
    });
  }

  const body = {
    updated: true,
    snapshot: data.snapshot,
    checksum: data.checksum,
    snapshotVersion: Number(data.snapshotVersion ?? 0),
    generatedAt: data.generatedAt,
  };

  // 1MB 上限（DB 側でも制約しているが、応答でも確認する）。
  const encoded = new TextEncoder().encode(JSON.stringify(body));
  if (encoded.byteLength > MAX_PAYLOAD_BYTES) {
    console.error("[release]", JSON.stringify({ outcome: "too_large" }));
    return json({ error: "failed", code: "RELEASE_FETCH_FAILED" }, 500);
  }

  return json(body, 200, {
    // ETag 相当。クライアントは checksum を保存して次回に送る。
    ETag: `"${data.checksum}"`,
  });
});
