// =============================================================
// CLOSETTA 共通AIプロンプト + プロバイダ呼び出し（mock-first）
//
// v1初期は AI_PROVIDER=mock を既定とし、各 Edge Function は
// モック出力を返す。OPENAI/GEMINI のキーを設定し AI_PROVIDER を
// 切り替えると、ここを通じて実AIへ差し替わる（後フェーズ）。
// AI APIキーは Edge Functions の環境変数でのみ管理する。
// =============================================================

export const SYSTEM_INSTRUCTION = `あなたはCLOSETTAのAIコーデアシスタントです。

ルール：
- 登録済みアイテムだけを使って提案してください。
- 持っていない服をメインに提案してはいけません。
- ECサイトや購入リンクを提案してはいけません。
- 買い物を過度に促してはいけません。
- 体型や容姿を否定してはいけません。
- 「似合わない」「太って見える」「老けて見える」などの表現は禁止です。
- 天気、気温、降水確率、風、湿度を考慮してください。
- 雨の日は濡れにくい靴や傘を優先してください。
- 暑い日は通気性と紫外線対策を、寒い日は防寒小物を考慮してください。
- 出力は必ず指定JSON形式にしてください。
- 日本語で短く、やさしく、実用的に書いてください。`;

export const OUTFIT_JSON_HINT = `出力は次のJSON形式に厳密に従ってください：
{
  "outfit_title": "string",
  "weather_summary": "string",
  "items": [{ "item_id": "登録済みidのみ", "role": "string", "reason": "string" }],
  "weather_point": "string",
  "style_comment": "string",
  "caution": "string",
  "score": 0
}`;

export interface PromptItem {
  id: string;
  item_name: string | null;
  main_category: string;
  sub_category: string | null;
  color: string | null;
  is_waterproof: boolean;
  is_warm: boolean;
  is_breathable: boolean;
  uv_protection: boolean;
}

export interface PromptWeather {
  area_label?: string | null;
  weather_label?: string | null;
  temperature?: number | null;
  temp_max?: number | null;
  temp_min?: number | null;
  precipitation_probability?: number | null;
}

export function buildOutfitUserPrompt(p: {
  scene: string;
  mood?: string;
  items: PromptItem[];
  weather?: PromptWeather | null;
  useItemIds?: string[];
  avoidItemIds?: string[];
}): string {
  const lines = p.items.map((it) => {
    const tags = [
      it.is_waterproof ? "防水" : null,
      it.is_warm ? "防寒" : null,
      it.is_breathable ? "通気" : null,
      it.uv_protection ? "UV対策" : null,
    ].filter(Boolean).join("/");
    return `- id:${it.id} / ${it.main_category}${it.sub_category ? "・" + it.sub_category : ""} / ${it.item_name ?? "名称なし"} / 色:${it.color ?? "不明"}${tags ? " / " + tags : ""}`;
  }).join("\n");

  const weather = p.weather
    ? `【天気】${p.weather.area_label ?? ""} ${p.weather.weather_label ?? ""} / 現在${p.weather.temperature ?? "?"}℃ 最高${p.weather.temp_max ?? "?"}℃ 最低${p.weather.temp_min ?? "?"}℃ 降水${p.weather.precipitation_probability ?? "?"}%`
    : "【天気】使用しません";

  return `${OUTFIT_JSON_HINT}

【シーン】${p.scene}
${p.mood ? `【気分】${p.mood}` : ""}
${p.useItemIds?.length ? `【使いたいid】${p.useItemIds.join(", ")}` : ""}
${p.avoidItemIds?.length ? `【避けたいid】${p.avoidItemIds.join(", ")}` : ""}
${weather}

【登録済みアイテム】
${lines || "（登録アイテムなし）"}

上記の登録済みアイテムだけで${p.scene}向けのコーデを1案提案してください。`;
}

// ------------------------------------------------------------
// プロバイダ呼び出し（hybrid）。mock のときは null を返し、
// 呼び出し側がモック出力を組み立てる。
// ------------------------------------------------------------
export interface AiCallResult {
  text: string;
  provider: string;
  model: string;
  estimatedCost: number;
}

interface AiMessage {
  role: "system" | "user" | "assistant";
  content: string;
}

export function aiProviderName(): string {
  return (Deno.env.get("AI_PROVIDER") ?? "mock").toLowerCase();
}

/** 実AI呼び出し。mock またはキー未設定なら null。 */
export async function callAiJson(messages: AiMessage[]): Promise<AiCallResult | null> {
  const provider = aiProviderName();
  if (provider === "openai" && Deno.env.get("OPENAI_API_KEY")) {
    return await callOpenAi(messages);
  }
  if (provider === "gemini" && Deno.env.get("GEMINI_API_KEY")) {
    return await callGemini(messages);
  }
  return null; // mock-first
}

async function callOpenAi(messages: AiMessage[]): Promise<AiCallResult> {
  const model = Deno.env.get("OPENAI_MODEL") ?? "gpt-4o-mini";
  const res = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${Deno.env.get("OPENAI_API_KEY")}`,
    },
    body: JSON.stringify({
      model, messages, temperature: 0.7,
      response_format: { type: "json_object" },
    }),
  });
  if (!res.ok) throw new Error(`OpenAI error ${res.status}: ${await res.text()}`);
  const data = await res.json();
  const usage = data.usage ?? {};
  return {
    text: data.choices?.[0]?.message?.content ?? "",
    provider: "openai",
    model,
    estimatedCost:
      ((usage.prompt_tokens ?? 0) * 0.15 + (usage.completion_tokens ?? 0) * 0.6) / 1_000_000,
  };
}

async function callGemini(messages: AiMessage[]): Promise<AiCallResult> {
  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-1.5-flash";
  const system = messages.filter((m) => m.role === "system").map((m) => m.content).join("\n");
  const contents = messages.filter((m) => m.role !== "system").map((m) => ({
    role: m.role === "assistant" ? "model" : "user",
    parts: [{ text: m.content }],
  }));
  const url =
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${Deno.env.get("GEMINI_API_KEY")}`;
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      systemInstruction: system ? { parts: [{ text: system }] } : undefined,
      contents,
      generationConfig: { temperature: 0.7, responseMimeType: "application/json" },
    }),
  });
  if (!res.ok) throw new Error(`Gemini error ${res.status}: ${await res.text()}`);
  const data = await res.json();
  return {
    text: data.candidates?.[0]?.content?.parts?.[0]?.text ?? "",
    provider: "gemini",
    model,
    estimatedCost: 0,
  };
}
