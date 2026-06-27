// =============================================================
// Edge Function: log-event（アプリ内イベント保存）
// 認証は任意（未ログインは anonymous_id で計測）。
// =============================================================
import { handleCorsPreflight } from "../_shared/cors.ts";
import { errorResponse, success, validationError } from "../_shared/response.ts";
import { getAuthUser } from "../_shared/auth.ts";
import { adminClient } from "../_shared/supabaseAdmin.ts";
import { asString, isNonEmptyString, parseJsonBody } from "../_shared/validation.ts";

Deno.serve(async (req) => {
  const pre = handleCorsPreflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const body = await parseJsonBody(req);
  if (!isNonEmptyString(body.event_name)) {
    return validationError("event_name は必須です");
  }

  const user = await getAuthUser(req); // 任意
  const admin = adminClient();

  const props = (typeof body.properties === "object" && body.properties !== null)
    ? body.properties : {};

  const { error } = await admin.from("analytics_events").insert({
    user_id: user?.id ?? null,
    anonymous_id: asString(body.anonymous_id) || null,
    event_name: body.event_name as string,
    event_properties_json: props,
    platform: asString(body.platform) || null,
    device: asString(body.device) || null,
    app_version: asString(body.app_version) || null,
  });
  if (error) return errorResponse(`保存失敗: ${error.message}`, 500);

  return success({ ok: true });
});
