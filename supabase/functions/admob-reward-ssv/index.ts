// =============================================================
// Edge Function: admob-reward-ssv（AdMob Rewarded SSV callback・PROD-3）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF にする
//    （Google のサーバーから GET で呼ばれるため）。認証は Google の
//    ECDSA(P-256/SHA-256) 署名検証で行う。
//
// 検証仕様（https://developers.google.com/admob/android/ssv）:
//  - 署名対象 = クエリ文字列のうち `&signature=` より前の部分
//    （並び順・エンコーディングを変えずそのまま使う）
//  - signature: base64url(DER ECDSA署名) → WebCrypto 用に P1363 (r||s) へ変換
//  - 公開鍵: https://www.gstatic.com/admob/reward/verifier-keys.json を
//    key_id で引く（メモリキャッシュ・TTL 24h）
//
// 冪等・付与:
//  - transaction_id は consume_ad_reward_session RPC（unique）で冪等化。
//    再送・上限到達・セッション不正は 200 で応答して Google の再送を止める
//    （一時障害＝鍵取得失敗・DB例外のみ非2xxで再送に委ねる）
//  - custom_data = ad_reward_sessions.id（opaque・本人はセッション作成時に
//    JWT で紐付け済み）。callback の user_id は本人特定に使わない
//  - 付与は RPC が 1 トランザクションで行う（session消費＋grant_reward_credit）
//  - callback query 全文・署名はログに出さない
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const KEYS_URL = "https://www.gstatic.com/admob/reward/verifier-keys.json";
const KEYS_TTL_MS = 24 * 60 * 60 * 1000;

let cachedKeys: Map<string, CryptoKey> | null = null;
let cachedKeysAt = 0;

function base64UrlToBytes(s: string): Uint8Array {
  const b64 = s.replaceAll("-", "+").replaceAll("_", "/");
  const pad = b64.length % 4 === 0 ? "" : "=".repeat(4 - (b64.length % 4));
  const bin = atob(b64 + pad);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

// TS 5.7 以降、`BufferSource` は `ArrayBufferView<ArrayBuffer>` を要求する。
// crypto.subtle.importKey へ渡せるよう、backing buffer の型を明示する。
function base64ToBytes(s: string): Uint8Array<ArrayBuffer> {
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

/** DER ECDSA署名 (SEQUENCE{INTEGER r, INTEGER s}) → P1363 (r||s 各32byte)。 */
function derToP1363(der: Uint8Array): Uint8Array<ArrayBuffer> | null {
  try {
    let i = 0;
    if (der[i++] !== 0x30) return null;
    let seqLen = der[i++];
    if (seqLen & 0x80) {
      const n = seqLen & 0x7f;
      seqLen = 0;
      for (let k = 0; k < n; k++) seqLen = (seqLen << 8) | der[i++];
    }
    const readInt = (): Uint8Array | null => {
      if (der[i++] !== 0x02) return null;
      let len = der[i++];
      if (len & 0x80) {
        const n = len & 0x7f;
        len = 0;
        for (let k = 0; k < n; k++) len = (len << 8) | der[i++];
      }
      let v = der.slice(i, i + len);
      i += len;
      // 先頭 0x00 パディングを除去し、32byte へ左0詰め
      while (v.length > 32 && v[0] === 0x00) v = v.slice(1);
      if (v.length > 32) return null;
      const out = new Uint8Array(32);
      out.set(v, 32 - v.length);
      return out;
    };
    const r = readInt();
    const s = readInt();
    if (!r || !s) return null;
    const sig = new Uint8Array(64);
    sig.set(r, 0);
    sig.set(s, 32);
    return sig;
  } catch {
    return null;
  }
}

async function loadKeys(): Promise<Map<string, CryptoKey>> {
  const now = Date.now();
  if (cachedKeys && now - cachedKeysAt < KEYS_TTL_MS) return cachedKeys;
  const resp = await fetch(KEYS_URL, { signal: AbortSignal.timeout(8000) });
  if (!resp.ok) throw new Error("keys fetch failed");
  const data = await resp.json();
  const map = new Map<string, CryptoKey>();
  for (const k of data.keys ?? []) {
    try {
      const key = await crypto.subtle.importKey(
        "spki",
        base64ToBytes(String(k.base64)),
        { name: "ECDSA", namedCurve: "P-256" },
        false,
        ["verify"],
      );
      map.set(String(k.keyId), key);
    } catch {
      // 個別鍵の import 失敗はスキップ
    }
  }
  cachedKeys = map;
  cachedKeysAt = now;
  return map;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method !== "GET") return json({ error: "GET only" }, 405);

  const requestId = crypto.randomUUID();
  const url = new URL(req.url);
  const rawQuery = url.search.startsWith("?")
    ? url.search.slice(1)
    : url.search;

  // --- 署名対象は `&signature=` より前（並び順・encoding を保持）---
  const sigIndex = rawQuery.indexOf("&signature=");
  if (sigIndex < 0) return json({ error: "missing signature" }, 400);
  const message = rawQuery.substring(0, sigIndex);

  const params = url.searchParams;
  const signature = params.get("signature") ?? "";
  const keyId = params.get("key_id") ?? "";
  if (!signature || !keyId) return json({ error: "missing signature" }, 400);

  // --- Google 公開鍵で ECDSA 検証 ---
  let keys: Map<string, CryptoKey>;
  try {
    keys = await loadKeys();
  } catch {
    // 鍵取得の一時失敗は 503 → Google の再送に委ねる
    console.error("[ssv]", JSON.stringify({
      requestId,
      outcome: "keys_unavailable",
    }));
    return json({ error: "temporary failure" }, 503);
  }
  const key = keys.get(keyId);
  if (!key) {
    console.warn("[ssv]", JSON.stringify({
      requestId,
      outcome: "unknown_key",
    }));
    return json({ error: "unauthorized" }, 401);
  }
  const sigP1363 = derToP1363(base64UrlToBytes(signature));
  if (!sigP1363) return json({ error: "unauthorized" }, 401);
  const verified = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    sigP1363,
    new TextEncoder().encode(message),
  );
  if (!verified) {
    console.warn("[ssv]", JSON.stringify({
      requestId,
      outcome: "bad_signature",
    }));
    return json({ error: "unauthorized" }, 401);
  }

  // --- 検証済み: セッション消費＋付与（RPC・冪等・原子的）---
  const transactionId = params.get("transaction_id") ?? "";
  const sessionId = params.get("custom_data") ?? "";
  const adUnit = params.get("ad_unit") ?? "";
  const rewardAmount = params.get("reward_amount");
  if (!transactionId) return json({ error: "missing transaction" }, 400);
  if (!sessionId) {
    // セッション不明（custom_data 欠落）は付与しないが 200 で再送を止める
    console.warn("[ssv]", JSON.stringify({
      requestId,
      outcome: "no_session",
    }));
    return json({ received: true, granted: false });
  }

  const admin = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );
  try {
    const { data, error } = await admin.rpc("consume_ad_reward_session", {
      p_session_id: sessionId,
      p_transaction_id: transactionId,
      p_ad_unit: adUnit,
      p_reward_amount: rewardAmount === null ? null : Number(rewardAmount),
      p_key_id: keyId,
    });
    if (error) {
      // DB 一時失敗は 500 → 再送に委ねる
      console.error("[ssv]", JSON.stringify({
        requestId,
        outcome: "db_error",
      }));
      return json({ error: "temporary failure" }, 500);
    }
    const granted = (data as { granted?: boolean })?.granted === true;
    const duplicate = (data as { duplicate?: boolean })?.duplicate === true;
    console.info("[ssv]", JSON.stringify({
      requestId,
      outcome: granted ? "granted" : (duplicate ? "duplicate" : "rejected"),
    }));
    // 再送・上限・セッション不正は 200（Google の無限再送を避ける）
    return json({ received: true, granted });
  } catch (_e) {
    console.error("[ssv]", JSON.stringify({
      requestId,
      outcome: "exception",
    }));
    return json({ error: "temporary failure" }, 500);
  }
});
