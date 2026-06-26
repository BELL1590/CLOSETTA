// =============================================================
// AIプロンプト定義
// 仕様書 11. AIプロンプト方針 に対応
// =============================================================

export const OUTFIT_SYSTEM_INSTRUCTION = `あなたはCLOSETTAのAIコーデアシスタントです。

ルール：
- 登録済みアイテムだけを使って提案してください。
- 持っていない服をメインに提案してはいけません。
- ECサイトや購入リンクを提案してはいけません。
- 買い物を過度に促してはいけません。
- 体型や容姿を否定してはいけません。
- 「似合わない」「太って見える」「老けて見える」などの表現は禁止です。
- 天気、気温、降水確率、風、湿度を考慮してください。
- 雨の日は濡れにくい靴や傘を優先してください。
- 暑い日は通気性と紫外線対策を考慮してください。
- 寒い日は防寒小物を考慮してください。
- 出力は必ず指定JSON形式にしてください。
- 日本語で短く、やさしく、実用的に書いてください。`;

export const OUTFIT_JSON_SCHEMA_HINT = `出力は次のJSON形式に厳密に従ってください：
{
  "outfit_title": "string",
  "weather_summary": "string",
  "items": [
    { "item_id": "string(登録済みアイテムのidのみ)", "role": "string", "reason": "string" }
  ],
  "weather_point": "string",
  "style_comment": "string",
  "caution": "string",
  "score": 0
}
items の item_id には、必ず下に渡す登録済みアイテム一覧の id だけを使ってください。`;

export interface WardrobeItemForPrompt {
  id: string;
  item_name: string | null;
  main_category: string;
  sub_category: string | null;
  color: string | null;
  season: unknown;
  scene: unknown;
  is_waterproof: boolean;
  is_warm: boolean;
  is_breathable: boolean;
  uv_protection: boolean;
}

export interface WeatherForPrompt {
  area_label?: string | null;
  weather_label?: string | null;
  temperature?: number | null;
  temp_max?: number | null;
  temp_min?: number | null;
  precipitation_probability?: number | null;
}

export function buildOutfitUserPrompt(params: {
  scene: string;
  mood?: string;
  items: WardrobeItemForPrompt[];
  weather?: WeatherForPrompt | null;
  useItemIds?: string[];
  avoidItemIds?: string[];
}): string {
  const { scene, mood, items, weather, useItemIds, avoidItemIds } = params;

  const itemLines = items
    .map((it) => {
      const tags = [
        it.is_waterproof ? "防水" : null,
        it.is_warm ? "防寒" : null,
        it.is_breathable ? "通気" : null,
        it.uv_protection ? "UV対策" : null,
      ]
        .filter(Boolean)
        .join("/");
      return `- id:${it.id} / ${it.main_category}${it.sub_category ? "・" + it.sub_category : ""} / ${it.item_name ?? "名称なし"} / 色:${it.color ?? "不明"}${tags ? " / " + tags : ""}`;
    })
    .join("\n");

  const weatherText = weather
    ? `【今日の天気】
地域: ${weather.area_label ?? "不明"}
天気: ${weather.weather_label ?? "不明"}
気温: 現在${weather.temperature ?? "?"}℃ / 最高${weather.temp_max ?? "?"}℃ / 最低${weather.temp_min ?? "?"}℃
降水確率: ${weather.precipitation_probability ?? "?"}%`
    : "【今日の天気】天気情報は使用しません。";

  return `${OUTFIT_JSON_SCHEMA_HINT}

【シーン】${scene}
${mood ? `【気分】${mood}` : ""}
${useItemIds && useItemIds.length ? `【できれば使いたいアイテムid】${useItemIds.join(", ")}` : ""}
${avoidItemIds && avoidItemIds.length ? `【避けたいアイテムid】${avoidItemIds.join(", ")}` : ""}

${weatherText}

【登録済みアイテム一覧】
${itemLines || "（登録アイテムがありません）"}

上記の登録済みアイテムだけを使って、${scene}向けのコーデを1案提案してください。`;
}
