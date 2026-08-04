// =============================================================
// Edge Function: get-public-faq-snapshot（公開FAQ Snapshot 取得・Phase OPS-2）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF でよい。
//    理由: 認証障害時・ログイン前でも FAQ を提供したいため。
//    返すのは「公開済み Snapshot」だけで、管理テーブルへは触らせない。
//
// 方針:
//  - draft / 未到達 scheduled / archived は Snapshot に含まれない（0031 の RPC 側）
//  - User 情報を要求しない。JWT があっても使わない
//  - locale は allowlist（ja のみ）
//  - currentSnapshotVersion / checksum が一致すれば updated:false（差分なし）
//  - ETag / Cache-Control を返す
//  - installation 単位の簡易 Rate Limit
//  - エラー詳細を返さない（固定コードのみ）
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, if-none-match",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const ALLOWED_LOCALES = new Set(["ja"]);
const MAX_PAYLOAD_BYTES = 2 * 1024 * 1024; // 2MB
const CACHE_CONTROL = "public, max-age=300, stale-while-revalidate=3600";

// 簡易 Rate Limit（インスタンス内メモリ・1分に 20 回）。
const RATE_WINDOW_MS = 60_000;
const RATE_LIMIT = 20;
const rateBuckets = new Map<string, number[]>();

function json(body: unknown, status = 200, extra: HeadersInit = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json", ...extra },
  });
}

function rateLimited(key: string): boolean {
  const now = Date.now();
  const hits = (rateBuckets.get(key) ?? []).filter(
    (t) => now - t < RATE_WINDOW_MS,
  );
  hits.push(now);
  rateBuckets.set(key, hits);
  // メモリを無制限に増やさない。
  if (rateBuckets.size > 5000) rateBuckets.clear();
  return hits.length > RATE_LIMIT;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "GET" && req.method !== "POST") {
    return json({ error: "GET or POST only", code: "FAQ_BAD_REQUEST" }, 405);
  }

  // 入力（GET はクエリ、POST は JSON）。
  let locale = "ja";
  let currentSnapshotVersion: number | null = null;
  let checksum: string | null = null;

  if (req.method === "GET") {
    const url = new URL(req.url);
    locale = url.searchParams.get("locale") ?? "ja";
    const v = url.searchParams.get("currentSnapshotVersion");
    currentSnapshotVersion = v === null ? null : Number(v);
    checksum = url.searchParams.get("checksum");
  } else {
    try {
      const body = await req.json();
      if (typeof body?.locale === "string") locale = body.locale;
      if (typeof body?.currentSnapshotVersion === "number") {
        currentSnapshotVersion = body.currentSnapshotVersion;
      }
      if (typeof body?.checksum === "string") checksum = body.checksum;
    } catch {
      // 本文なしは既定値で処理する。
    }
  }

  if (!ALLOWED_LOCALES.has(locale)) {
    return json({ error: "unsupported locale", code: "FAQ_BAD_REQUEST" }, 400);
  }

  // Rate Limit のキーは IP 相当のヘッダのみ（個人情報は使わない）。
  const rateKey = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ??
    "unknown";
  if (rateLimited(rateKey)) {
    return json({ error: "too many requests", code: "FAQ_RATE_LIMITED" }, 429);
  }

  const service = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const { data, error } = await service.rpc("get_public_faq_snapshot", {
    p_locale: locale,
  });
  if (error) {
    console.error("[faq-snapshot]", JSON.stringify({ outcome: "rpc_error" }));
    return json({ error: "failed", code: "FAQ_UNAVAILABLE" }, 500);
  }
  if (!data) {
    // まだ Snapshot が生成されていない（アプリは同梱 FAQ へフォールバックする）。
    return json({ updated: false, snapshotVersion: 0 }, 200, {
      "Cache-Control": CACHE_CONTROL,
    });
  }

  const snapshotVersion = Number(data.snapshotVersion ?? 0);
  const serverChecksum = String(data.checksum ?? "");
  const etag = `"faq-${locale}-${snapshotVersion}-${serverChecksum}"`;

  // クライアントが持つ版と同じなら本体を返さない。
  const ifNoneMatch = req.headers.get("if-none-match");
  const sameVersion = currentSnapshotVersion !== null &&
    Number.isFinite(currentSnapshotVersion) &&
    currentSnapshotVersion === snapshotVersion &&
    (checksum === null || checksum === serverChecksum);
  if (ifNoneMatch === etag || sameVersion) {
    return json({ updated: false, snapshotVersion }, 200, {
      ETag: etag,
      "Cache-Control": CACHE_CONTROL,
    });
  }

  const payloadText = JSON.stringify(data.payload ?? {});
  if (new TextEncoder().encode(payloadText).length > MAX_PAYLOAD_BYTES) {
    console.error("[faq-snapshot]", JSON.stringify({ outcome: "too_large" }));
    return json({ error: "failed", code: "FAQ_UNAVAILABLE" }, 500);
  }

  return json({
    updated: true,
    snapshot: data.payload,
    snapshotVersion,
    checksum: serverChecksum,
    generatedAt: data.generatedAt ?? null,
  }, 200, { ETag: etag, "Cache-Control": CACHE_CONTROL });
});
