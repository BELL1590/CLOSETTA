// =============================================================
// Edge Function: update-trend-dictionary（Trend Auto Update MVP・Phase 5.35）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//    **Verify JWT: OFF**（アプリユーザーは呼ばない。Cron / 管理者手動のみ）。
//    認証は x-trend-update-token ヘッダー === TREND_UPDATE_ADMIN_TOKEN。
//
// 流れ（AI検索 → 構造化 の2段階。Grounding と structured output を併用しない）:
//  Step 1: research  … Google Search Grounding 付きで調査メモを取得
//  Step 2: normalize … Grounding なしで responseMimeType + responseSchema により JSON 化
//  Step 3: sanitize  … 0018 の制約に合わせて検証・score丸め・重複排除
//  Step 4: save      … status='candidate' で upsert（既存 active は壊さない）
//  実行履歴は trend_update_runs に保存。dryRun=true は DB のトレンドを書かない。
//
// ログ禁止: APIキー / TREND_UPDATE_ADMIN_TOKEN / JWT / service_role /
//          research全文 / URL大量出力 / 個人情報
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-trend-update-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

// ---- 0018 trend_keywords の制約と同じ許可値（違う値は絶対に入れない）----
const TREND_TYPES = [
  "style", "item", "color", "material", "silhouette",
  "scene", "pattern", "brand_context", "other",
];
const SEASONS = ["spring", "summer", "autumn", "winter", "all"];
const GENDERS = ["all", "women", "men", "unisex"];

// モデル優先順位（research は検索向き・normalize は軽量でよい）
function researchModel(): string {
  return Deno.env.get("GEMINI_TREND_RESEARCH_MODEL") ??
    Deno.env.get("GEMINI_MODEL") ?? "gemini-2.5-flash";
}
function normalizeModel(): string {
  return Deno.env.get("GEMINI_TREND_NORMALIZE_MODEL") ??
    Deno.env.get("GEMINI_MODEL") ?? "gemini-2.5-flash-lite";
}

function geminiUrl(model: string, apiKey: string): string {
  const ver = Deno.env.get("GEMINI_API_VERSION") ?? "v1beta";
  const path = model.startsWith("models/") ? model : `models/${model}`;
  return `https://generativelanguage.googleapis.com/${ver}/${path}` +
    `:generateContent?key=${apiKey}`;
}

// Gemini 応答テキストから JSON を取り出す（ai-image-tagging 等と同一仕様）。
function extractJson(raw: string): Record<string, unknown> | null {
  let text = raw.trim();
  text = text.replace(/```json/gi, "```");
  if (text.includes("```")) {
    const inner = text.split("```").find((p) => p.includes("{"));
    if (inner !== undefined) text = inner.trim();
  }
  const tryParse = (s: string): Record<string, unknown> | null => {
    try {
      const v = JSON.parse(s);
      return (v !== null && typeof v === "object" && !Array.isArray(v))
        ? v as Record<string, unknown>
        : null;
    } catch (_) {
      return null;
    }
  };
  const direct = tryParse(text);
  if (direct) return direct;
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start >= 0 && end > start) return tryParse(text.slice(start, end + 1));
  return null;
}

// ---- 候補の検証・正規化（Phase 5.34B 制約に厳格に合わせる）----
interface TrendCandidate {
  keyword: string;
  normalizedKeyword: string;
  trendType: string;
  season: string;
  targetGender: string;
  score: number;
  evidenceCount: number;
  evidenceSummary: string | null;
  sourceUrls: string[];
  sourceQuery: string | null;
}

function normalizeKey(s: string): string {
  return s.toLowerCase().trim()
    .replace(/[^a-z0-9_]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 64);
}

// MVP では 50〜90 に丸める（0〜100 制約内に収める）
function clampScore(n: unknown): number {
  const v = typeof n === "number" && Number.isFinite(n) ? Math.round(n) : 50;
  return Math.max(50, Math.min(90, v));
}

function sanitizeCandidates(raw: unknown, limit: number): TrendCandidate[] {
  if (!Array.isArray(raw)) return [];
  const out: TrendCandidate[] = [];
  const seen = new Set<string>();
  for (const item of raw) {
    if (!item || typeof item !== "object") continue;
    const c = item as Record<string, unknown>;
    const keyword = String(c.keyword ?? "").trim().slice(0, 60);
    const normalizedKeyword = normalizeKey(String(c.normalizedKeyword ?? ""));
    if (!keyword || !normalizedKeyword) continue;
    // 0018 の制約に無い値は除外（勝手に別値へ丸めない）
    const trendType = String(c.trendType ?? "");
    if (!TREND_TYPES.includes(trendType)) continue;
    const season = String(c.season ?? "");
    if (!SEASONS.includes(season)) continue;
    const targetGender = String(c.targetGender ?? "all");
    if (!GENDERS.includes(targetGender)) continue;
    // unique (normalized_keyword, trend_type, season, target_gender) で重複排除
    const dupKey = `${normalizedKeyword}|${trendType}|${season}|${targetGender}`;
    if (seen.has(dupKey)) continue;
    seen.add(dupKey);
    const sourceUrls = Array.isArray(c.sourceUrls)
      ? (c.sourceUrls as unknown[]).filter((u): u is string =>
        typeof u === "string" && /^https?:\/\//.test(u)).slice(0, 5)
      : [];
    const evidenceCount =
      (typeof c.evidenceCount === "number" && c.evidenceCount >= 0)
        ? Math.round(c.evidenceCount)
        : 0;
    out.push({
      keyword,
      normalizedKeyword,
      trendType,
      season,
      targetGender,
      score: clampScore(c.score),
      evidenceCount,
      evidenceSummary: c.evidenceSummary == null
        ? null
        : String(c.evidenceSummary).slice(0, 300),
      sourceUrls,
      sourceQuery: c.sourceQuery == null
        ? null
        : String(c.sourceQuery).slice(0, 200),
    });
    if (out.length >= limit) break;
  }
  return out;
}

function seasonFromMonth(month: number): string {
  if (month >= 3 && month <= 5) return "spring";
  if (month >= 6 && month <= 8) return "summer";
  if (month >= 9 && month <= 11) return "autumn";
  return "winter";
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POSTのみ対応しています" }, 405);

  // ---- 認証：x-trend-update-token === TREND_UPDATE_ADMIN_TOKEN ----
  // アプリユーザーは呼ばない（Cron / 管理者手動のみ）。secret 未設定は fail-closed。
  const adminToken = Deno.env.get("TREND_UPDATE_ADMIN_TOKEN") ?? "";
  const givenToken = req.headers.get("x-trend-update-token") ?? "";
  if (!adminToken || !givenToken || givenToken !== adminToken) {
    return json(
      { success: false, code: "UNAUTHORIZED", message: "Unauthorized" },
      401,
    );
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const geminiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  if (!geminiKey) {
    return json({
      success: false,
      code: "TREND_RESEARCH_FAILED",
      message: "GEMINI_API_KEY が未設定です",
    }, 502);
  }
  const service = createClient(supabaseUrl, serviceKey);

  // ---- 入力（省略時は現在年月・現在季節・limit 20）----
  let body: Record<string, unknown> = {};
  try {
    body = await req.json() as Record<string, unknown>;
  } catch (_) { /* 全て既定値 */ }
  const dryRun = body.dryRun === true;
  const mode = dryRun ? "dry_run" : "candidate_only";
  const locale = typeof body.locale === "string" ? body.locale : "ja-JP";
  const targetRegion =
    typeof body.targetRegion === "string" ? body.targetRegion : "Japan";
  const now = new Date();
  const defaultPeriod = `${now.getUTCFullYear()}-` +
    `${String(now.getUTCMonth() + 1).padStart(2, "0")}`;
  const period =
    (typeof body.period === "string" && /^\d{4}-\d{2}$/.test(body.period))
      ? body.period
      : defaultPeriod;
  const season = (typeof body.season === "string" && SEASONS.includes(body.season))
    ? body.season
    : seasonFromMonth(now.getUTCMonth() + 1);
  const limit = (typeof body.limit === "number" && body.limit >= 1)
    ? Math.min(Math.round(body.limit), 50)
    : 20;

  const requestId = crypto.randomUUID();
  const t0 = performance.now();
  console.log(`[trend-auto-update] requestId=${requestId} start ` +
    `period=${period} locale=${locale} mode=${mode} dryRun=${dryRun}`);

  // ---- 実行履歴 run を作成（dryRun も status='dry_run' で履歴を残す）----
  const { data: runRow, error: runErr } = await service
    .from("trend_update_runs")
    .insert({
      source: "gemini_google_search",
      locale,
      target_region: targetRegion,
      period_yyyymm: period,
      mode: dryRun ? "dry_run" : "candidate_only",
      status: "running",
      model_research: researchModel(),
      model_normalize: normalizeModel(),
    })
    .select("id")
    .single();
  if (runErr || !runRow) {
    console.error(`[trend-auto-update] requestId=${requestId} failed ` +
      `step=run_insert error=${runErr?.message ?? "unknown"}`);
    return json({ success: false, code: "INTERNAL_ERROR" }, 500);
  }
  const runId = runRow.id as string;

  const failRun = async (step: string, code: string, message: string) => {
    console.error(`[trend-auto-update] requestId=${requestId} failed ` +
      `step=${step} error=${message.slice(0, 200)}`);
    await service.from("trend_update_runs").update({
      status: "failed",
      error_message: `${step}: ${message}`.slice(0, 500),
      finished_at: new Date().toISOString(),
    }).eq("id", runId);
    return json({ success: false, code, message: code === "TREND_RESEARCH_FAILED"
      ? "トレンド候補の取得に失敗しました"
      : "トレンド候補の整形に失敗しました" }, 502);
  };

  // ---- Step 1: research（Google Search Grounding・自由テキスト）----
  let researchText = "";
  {
    const model = researchModel();
    const sw = performance.now();
    try {
      const res = await fetch(geminiUrl(model, geminiKey), {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{
            role: "user",
            parts: [{
              text:
                "あなたは日本の一般消費者向けファッションアプリのトレンド調査担当です。\n" +
                `対象: ${targetRegion} / ${locale} / ${period} / ${season}\n\n` +
                "最新の公開情報をもとに、CLOSETTAの服タグ辞書に使える" +
                "トレンド候補を調査してください。\n\n" +
                "対象カテゴリ: color / material / silhouette / style / item / " +
                "pattern / scene\n\n" +
                "ルール:\n" +
                "- ブランド名・ショップ名・芸能人名は原則採用しない\n" +
                "- 購入誘導ではなく、服の属性・雰囲気・素材・色・形に正規化する\n" +
                "- 日本の一般ユーザーが登録服に使いやすい語にする\n" +
                "- 体型・体重・性的・医療・政治・差別的な語は除外する\n" +
                "- ランウェイだけで一般消費者に落ちていないものは低評価にする\n" +
                "- できるだけ複数ソースで共通するものを優先する\n\n" +
                "出力は調査メモでよい。JSONでなくてよい。候補ごとに、根拠、" +
                "見かけた文脈、信頼度、可能なら参照URLを含める。",
            }],
          }],
          // 検索付き生成（structured output とは併用しない・2段階方針）
          tools: [{ googleSearch: {} }],
          generationConfig: { temperature: 0.4, maxOutputTokens: 2048 },
        }),
      });
      if (!res.ok) {
        return await failRun("research", "TREND_RESEARCH_FAILED",
          `gemini_http_${res.status}`);
      }
      const data = await res.json();
      const parts: unknown[] = data?.candidates?.[0]?.content?.parts ?? [];
      researchText = parts
        .map((p) => String((p as Record<string, unknown>).text ?? ""))
        .join("\n").trim();
      if (!researchText) {
        return await failRun("research", "TREND_RESEARCH_FAILED",
          "empty_research_text");
      }
    } catch (e) {
      return await failRun("research", "TREND_RESEARCH_FAILED",
        e instanceof Error ? e.message : "unknown");
    }
    console.log(`[trend-auto-update] requestId=${requestId} ` +
      `research_ms=${Math.round(performance.now() - sw)} model=${model}`);
  }

  // ---- Step 2: normalize（Grounding なし・responseSchema で厳格JSON）----
  let candidates: TrendCandidate[] = [];
  {
    const model = normalizeModel();
    const sw = performance.now();
    try {
      const res = await fetch(geminiUrl(model, geminiKey), {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          systemInstruction: {
            parts: [{
              text: "あなたはファッショントレンドの調査メモを、服アプリの" +
                "タグ辞書candidateへ正規化する担当です。JSONのみ返す。" +
                "Markdown、説明文、コードブロックは禁止。" +
                "ブランド名・芸能人名・購入誘導語は除外する。",
            }],
          },
          contents: [{
            role: "user",
            parts: [{
              text: "次の調査メモを candidates JSON に正規化してください。\n" +
                `- trendType は ${JSON.stringify(TREND_TYPES)} のいずれか\n` +
                `- season は ${JSON.stringify(SEASONS)} のいずれか\n` +
                `- targetGender は ${JSON.stringify(GENDERS)} のいずれか\n` +
                "- normalizedKeyword は英小文字・数字・アンダースコアのみ\n" +
                "- score は 50〜90\n" +
                `- 最大 ${limit} 件\n\n` +
                "調査メモ:\n" + researchText.slice(0, 8000),
            }],
          }],
          generationConfig: {
            temperature: 0.2,
            maxOutputTokens: 4096,
            responseMimeType: "application/json",
            responseSchema: {
              type: "OBJECT",
              properties: {
                candidates: {
                  type: "ARRAY",
                  items: {
                    type: "OBJECT",
                    properties: {
                      keyword: { type: "STRING" },
                      normalizedKeyword: { type: "STRING" },
                      trendType: { type: "STRING", enum: TREND_TYPES },
                      season: { type: "STRING", enum: SEASONS },
                      targetGender: { type: "STRING", enum: GENDERS },
                      score: { type: "NUMBER" },
                      evidenceCount: { type: "NUMBER" },
                      evidenceSummary: { type: "STRING", nullable: true },
                      sourceUrls: {
                        type: "ARRAY",
                        items: { type: "STRING" },
                      },
                      sourceQuery: { type: "STRING", nullable: true },
                    },
                    required: [
                      "keyword", "normalizedKeyword", "trendType",
                      "season", "targetGender", "score",
                    ],
                  },
                },
                warnings: { type: "ARRAY", items: { type: "STRING" } },
              },
              required: ["candidates"],
            },
          },
        }),
      });
      if (!res.ok) {
        return await failRun("normalize", "TREND_NORMALIZE_FAILED",
          `gemini_http_${res.status}`);
      }
      const data = await res.json();
      const text: string =
        data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "";
      const parsed = extractJson(text);
      if (!parsed) {
        return await failRun("normalize", "TREND_NORMALIZE_FAILED",
          "invalid_json");
      }
      candidates = sanitizeCandidates(parsed.candidates, limit);
    } catch (e) {
      return await failRun("normalize", "TREND_NORMALIZE_FAILED",
        e instanceof Error ? e.message : "unknown");
    }
    const preview = candidates.slice(0, 3).map((c) => c.keyword).join(", ");
    console.log(`[trend-auto-update] requestId=${requestId} ` +
      `normalize_ms=${Math.round(performance.now() - sw)} model=${model} ` +
      `candidates=${candidates.length} candidatePreview=${preview}`);
  }

  // ---- Step 3: 保存（dryRun は書かない）----
  let inserted = 0, updated = 0, skipped = 0;
  const dbSw = performance.now();
  if (!dryRun && candidates.length > 0) {
    // 既存行を normalized_keyword でまとめて取得（複合キーは JS 側で照合）
    const keys = candidates.map((c) => c.normalizedKeyword);
    const { data: existingRows, error: exErr } = await service
      .from("trend_keywords")
      .select("id, normalized_keyword, trend_type, season, target_gender, " +
        "status, score")
      .in("normalized_keyword", keys);
    if (exErr) {
      return await failRun("db_select", "TREND_NORMALIZE_FAILED", exErr.message);
    }
    const existing = (existingRows ?? []) as Record<string, unknown>[];
    const findExisting = (c: TrendCandidate) =>
      existing.find((r) =>
        r.normalized_keyword === c.normalizedKeyword &&
        r.trend_type === c.trendType &&
        r.season === c.season &&
        r.target_gender === c.targetGender
      );

    const nowIso = new Date().toISOString();
    for (const c of candidates) {
      const meta = {
        source: "auto",
        source_kind: "gemini_google_search",
        source_query: c.sourceQuery,
        source_urls: c.sourceUrls,
        evidence_summary: c.evidenceSummary,
        evidence_count: c.evidenceCount,
        last_seen_at: nowIso,
        auto_batch_id: runId,
      };
      const ex = findExisting(c);
      if (!ex) {
        // 新規 → 必ず candidate（自動で active にしない）
        const { error } = await service.from("trend_keywords").insert({
          keyword: c.keyword,
          normalized_keyword: c.normalizedKeyword,
          label_ja: c.keyword,
          trend_type: c.trendType,
          season: c.season,
          target_gender: c.targetGender,
          score: c.score,
          status: "candidate",
          ...meta,
        });
        if (error) skipped++;
        else inserted++;
        continue;
      }
      const status = String(ex.status);
      if (status === "candidate") {
        // 既存 candidate → メタと score を更新（status 維持）
        const { error } = await service.from("trend_keywords")
          .update({ score: c.score, ...meta }).eq("id", ex.id);
        if (error) skipped++;
        else updated++;
      } else if (status === "active") {
        // 既存 active → status は active のまま。score は大きい方を採用
        const newScore = Math.max(Number(ex.score ?? 0), c.score);
        const { error } = await service.from("trend_keywords")
          .update({ score: newScore, ...meta }).eq("id", ex.id);
        if (error) skipped++;
        else updated++;
      } else {
        // expired / rejected → 原則戻さない。明確な再流行のみ candidate へ
        if (c.score >= 85 && c.evidenceCount >= 3) {
          const { error } = await service.from("trend_keywords")
            .update({ status: "candidate", score: c.score, ...meta })
            .eq("id", ex.id);
          if (error) skipped++;
          else updated++;
        } else {
          skipped++;
        }
      }
    }
  }
  console.log(`[trend-auto-update] requestId=${requestId} ` +
    `db_ms=${Math.round(performance.now() - dbSw)} ` +
    `inserted=${inserted} updated=${updated} skipped=${skipped}`);

  // ---- Step 4: run 履歴を確定 ----
  await service.from("trend_update_runs").update({
    status: dryRun ? "dry_run" : "success",
    candidate_count: candidates.length,
    inserted_count: inserted,
    updated_count: updated,
    skipped_count: skipped,
    summary: {
      preview: candidates.slice(0, 10).map((c) => c.keyword),
      season,
    },
    finished_at: new Date().toISOString(),
  }).eq("id", runId);

  console.log(`[trend-auto-update] requestId=${requestId} success ` +
    `total_ms=${Math.round(performance.now() - t0)}`);

  return json({
    success: true,
    runId,
    period,
    candidateCount: candidates.length,
    insertedCount: inserted,
    updatedCount: updated,
    skippedCount: skipped,
    dryRun,
    ...(dryRun ? { candidates } : {}),
  });
});
