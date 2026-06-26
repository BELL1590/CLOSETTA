// =============================================================
// AIコーデ出力の検証
// 仕様書 10.1(7,8) / 14.5 / 16 に対応
// - 出力JSONのスキーマ検証
// - 登録外 item_id を必ず除外
// =============================================================

export interface OutfitItem {
  item_id: string;
  role: string;
  reason: string;
}

export interface OutfitResult {
  outfit_title: string;
  weather_summary: string;
  items: OutfitItem[];
  weather_point: string;
  style_comment: string;
  caution: string;
  score: number;
}

function asString(v: unknown, fallback = ""): string {
  return typeof v === "string" ? v : fallback;
}

function clampScore(v: unknown): number {
  const n = typeof v === "number" ? v : Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.max(0, Math.min(100, Math.round(n)));
}

/**
 * AIの生JSON文字列を検証・正規化する。
 * @param raw AIが返したJSON文字列
 * @param ownedItemIds ユーザーが実際に登録しているitem_idの集合
 * @returns 正規化済みの結果。パース不能なら null。
 */
export function validateOutfit(
  raw: string,
  ownedItemIds: Set<string>,
): OutfitResult | null {
  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(raw);
  } catch {
    return null;
  }
  if (typeof parsed !== "object" || parsed === null) return null;

  const rawItems = Array.isArray(parsed.items) ? parsed.items : [];
  const items: OutfitItem[] = [];
  for (const it of rawItems) {
    if (typeof it !== "object" || it === null) continue;
    const rec = it as Record<string, unknown>;
    const itemId = asString(rec.item_id);
    // 登録外 item_id は除外（必須要件）
    if (!itemId || !ownedItemIds.has(itemId)) continue;
    items.push({
      item_id: itemId,
      role: asString(rec.role),
      reason: asString(rec.reason),
    });
  }

  return {
    outfit_title: asString(parsed.outfit_title, "今日のコーデ"),
    weather_summary: asString(parsed.weather_summary),
    items,
    weather_point: asString(parsed.weather_point),
    style_comment: asString(parsed.style_comment),
    caution: asString(parsed.caution),
    score: clampScore(parsed.score),
  };
}
