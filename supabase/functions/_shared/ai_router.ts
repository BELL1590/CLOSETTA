// =============================================================
// AI Router : Provider 抽象化
// 仕様書 2.3 / 11 に対応
// Flutter にAPIキーを埋め込まず、ここ（サーバー）からのみ呼ぶ。
// =============================================================

export interface AiMessage {
  role: "system" | "user" | "assistant";
  content: string;
}

export interface AiResult {
  text: string;
  provider: string;
  model: string;
  estimatedCost: number;
}

export interface AiProvider {
  name: string;
  defaultModel: string;
  // JSONモードでチャット補完を行い、生テキスト（JSON文字列）を返す
  chatJson(messages: AiMessage[], model?: string): Promise<AiResult>;
}

// -------------------------------------------------------------
// OpenAI Provider
// -------------------------------------------------------------
class OpenAiProvider implements AiProvider {
  name = "openai";
  defaultModel = "gpt-4o-mini";
  private apiKey = Deno.env.get("OPENAI_API_KEY") ?? "";

  async chatJson(messages: AiMessage[], model?: string): Promise<AiResult> {
    const usedModel = model ?? this.defaultModel;
    const res = await fetch("https://api.openai.com/v1/chat/completions", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${this.apiKey}`,
      },
      body: JSON.stringify({
        model: usedModel,
        messages,
        temperature: 0.7,
        response_format: { type: "json_object" },
      }),
    });
    if (!res.ok) {
      const body = await res.text();
      throw new Error(`OpenAI API error ${res.status}: ${body}`);
    }
    const data = await res.json();
    const text: string = data.choices?.[0]?.message?.content ?? "";
    const usage = data.usage ?? {};
    // ざっくりコスト見積（gpt-4o-mini想定, USD）
    const estimatedCost =
      ((usage.prompt_tokens ?? 0) * 0.15 + (usage.completion_tokens ?? 0) * 0.6) /
      1_000_000;
    return { text, provider: this.name, model: usedModel, estimatedCost };
  }
}

// -------------------------------------------------------------
// Gemini Provider
// -------------------------------------------------------------
class GeminiProvider implements AiProvider {
  name = "gemini";
  defaultModel = "gemini-1.5-flash";
  private apiKey = Deno.env.get("GEMINI_API_KEY") ?? "";

  async chatJson(messages: AiMessage[], model?: string): Promise<AiResult> {
    const usedModel = model ?? this.defaultModel;
    const systemText = messages
      .filter((m) => m.role === "system")
      .map((m) => m.content)
      .join("\n");
    const contents = messages
      .filter((m) => m.role !== "system")
      .map((m) => ({
        role: m.role === "assistant" ? "model" : "user",
        parts: [{ text: m.content }],
      }));

    const url =
      `https://generativelanguage.googleapis.com/v1beta/models/${usedModel}:generateContent?key=${this.apiKey}`;
    const res = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        systemInstruction: systemText
          ? { parts: [{ text: systemText }] }
          : undefined,
        contents,
        generationConfig: {
          temperature: 0.7,
          responseMimeType: "application/json",
        },
      }),
    });
    if (!res.ok) {
      const body = await res.text();
      throw new Error(`Gemini API error ${res.status}: ${body}`);
    }
    const data = await res.json();
    const text: string =
      data.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
    return { text, provider: this.name, model: usedModel, estimatedCost: 0 };
  }
}

// -------------------------------------------------------------
// モック Provider（APIキー未設定・ローカル開発用）
// -------------------------------------------------------------
class MockProvider implements AiProvider {
  name = "mock";
  defaultModel = "mock-1";

  // deno-lint-ignore require-await
  async chatJson(messages: AiMessage[]): Promise<AiResult> {
    // 呼び出し側でフォールバック生成するため、空JSONを返すだけにしておく
    const userMsg = messages.find((m) => m.role === "user")?.content ?? "";
    return {
      text: JSON.stringify({ _mock: true, _echo: userMsg.slice(0, 80) }),
      provider: this.name,
      model: this.defaultModel,
      estimatedCost: 0,
    };
  }
}

// -------------------------------------------------------------
// ルーティング
// 環境変数 AI_PROVIDER で切替（openai / gemini / mock）
// -------------------------------------------------------------
export function getAiProvider(): AiProvider {
  const provider = (Deno.env.get("AI_PROVIDER") ?? "openai").toLowerCase();
  switch (provider) {
    case "gemini":
      return Deno.env.get("GEMINI_API_KEY")
        ? new GeminiProvider()
        : new MockProvider();
    case "mock":
      return new MockProvider();
    case "openai":
    default:
      return Deno.env.get("OPENAI_API_KEY")
        ? new OpenAiProvider()
        : new MockProvider();
  }
}
