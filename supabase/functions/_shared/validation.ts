// 入力検証ヘルパー
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

/** リクエストボディを JSON として安全にパース。失敗時は {}。 */
export async function parseJsonBody(req: Request): Promise<Record<string, unknown>> {
  try {
    const data = await req.json();
    return (typeof data === "object" && data !== null)
      ? data as Record<string, unknown>
      : {};
  } catch {
    return {};
  }
}

export function isNonEmptyString(v: unknown): v is string {
  return typeof v === "string" && v.trim().length > 0;
}

export function isUuid(v: unknown): v is string {
  return typeof v === "string" && UUID_RE.test(v);
}

export function asString(v: unknown, fallback = ""): string {
  return typeof v === "string" ? v : fallback;
}

export function asStringArray(v: unknown): string[] {
  return Array.isArray(v) ? v.filter((e) => typeof e === "string") as string[] : [];
}

/** 必須キーが揃っているか検証。欠けていれば最初のエラーメッセージを返す。 */
export function requireKeys(
  body: Record<string, unknown>,
  keys: string[],
): string | null {
  for (const k of keys) {
    if (body[k] === undefined || body[k] === null) {
      return `${k} は必須です`;
    }
  }
  return null;
}
