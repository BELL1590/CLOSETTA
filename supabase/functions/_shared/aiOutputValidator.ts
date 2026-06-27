// =============================================================
// AIコーデ出力の検証
// - スキーマ検証 / 必須項目
// - item_id が登録済みアイテムに存在するか（登録外は除外）
// - score 範囲（0〜100）
// - URL / ECワード / 禁止表現の混入チェック
// =============================================================
import { asString } from "./validation.ts";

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

const BANNED_WORDS = [
  "似合わない", "似合いません", "太って見える", "老けて見える",
  "買うべき", "買いましょう", "購入すべき",
];
const EC_WORDS = ["amazon", "楽天", "rakuten", "zozo", "yahoo", "メルカリ", "フリマ"];
const URL_RE = /https?:\/\/|www\./i;

function clampScore(v: unknown): number {
  const n = typeof v === "number" ? v : Number(v);
  if (!Number.isFinite(n)) return 0;
  return Math.max(0, Math.min(100, Math.round(n)));
}

/** 文字列に禁止表現・URL・ECワードが含まれないか */
export function hasForbiddenText(text: string): boolean {
  const lower = text.toLowerCase();
  if (URL_RE.test(text)) return true;
  if (EC_WORDS.some((w) => lower.includes(w.toLowerCase()))) return true;
  if (BANNED_WORDS.some((w) => text.includes(w))) return true;
  return false;
}

/** 禁止表現を含む文字列は空に落とす（安全側） */
function sanitize(text: string): string {
  return hasForbiddenText(text) ? "" : text;
}

/**
 * AIの生JSON文字列（または既にパース済みオブジェクト）を検証・正規化。
 * @param raw JSON文字列 or オブジェクト
 * @param ownedItemIds ユーザーが登録しているitem_id集合
 * @returns 正規化済み結果。パース不能なら null。
 */
export function validateOutfit(
  raw: string | Record<string, unknown>,
  ownedItemIds: Set<string>,
): OutfitResult | null {
  let parsed: Record<string, unknown>;
  if (typeof raw === "string") {
    try {
      parsed = JSON.parse(raw);
    } catch {
      return null;
    }
  } else {
    parsed = raw;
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
      reason: sanitize(asString(rec.reason)),
    });
  }

  return {
    outfit_title: asString(parsed.outfit_title, "今日のコーデ"),
    weather_summary: sanitize(asString(parsed.weather_summary)),
    items,
    weather_point: sanitize(asString(parsed.weather_point)),
    style_comment: sanitize(asString(parsed.style_comment)),
    caution: sanitize(asString(parsed.caution)),
    score: clampScore(parsed.score),
  };
}
