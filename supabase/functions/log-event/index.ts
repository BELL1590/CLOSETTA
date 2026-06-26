// =============================================================
// Edge Function: log-event
// 仕様書 10.6 / 13 に対応：アプリ内イベントを保存する
// =============================================================
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { getAuthUser, serviceClient } from "../_shared/supabase.ts";

interface RequestBody {
  event_name?: string;
  properties?: Record<string, unknown>;
  anonymous_id?: string;
  platform?: string;
  device?: string;
  app_version?: string;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  let body: RequestBody = {};
  try {
    body = await req.json();
  } catch { /* noop */ }

  if (!body.event_name) return errorResponse("event_name が必要です", 400);

  // 認証は任意（未ログイン時は anonymous_id で計測）
  const user = await getAuthUser(req);
  const svc = serviceClient();

  const { error } = await svc.from("analytics_events").insert({
    user_id: user?.id ?? null,
    anonymous_id: body.anonymous_id ?? null,
    event_name: body.event_name,
    event_properties_json: body.properties ?? {},
    platform: body.platform ?? null,
    device: body.device ?? null,
    app_version: body.app_version ?? null,
  });

  if (error) return errorResponse(`保存失敗: ${error.message}`, 500);
  return jsonResponse({ ok: true });
});
