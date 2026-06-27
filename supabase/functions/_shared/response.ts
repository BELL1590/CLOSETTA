// 共通レスポンスヘルパー（success / error / validation / limit）
import { corsHeaders } from "./cors.ts";

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

export function success(body: unknown, status = 200): Response {
  return json(body, status);
}

export function errorResponse(
  message: string,
  status = 400,
  code: string | null = null,
): Response {
  return json({ error: message, code }, status);
}

export function validationError(message: string): Response {
  return json({ error: message, code: "VALIDATION_ERROR" }, 400);
}

export function unauthorized(message = "認証が必要です"): Response {
  return json({ error: message, code: "AUTH_REQUIRED" }, 401);
}

/** Free/Premium 上限到達（402） */
export function limitReached(
  message: string,
  isPremium: boolean,
  extra: Record<string, unknown> = {},
): Response {
  return json(
    { error: message, code: "LIMIT_REACHED", limit_reached: true, is_premium: isPremium, ...extra },
    402,
  );
}
