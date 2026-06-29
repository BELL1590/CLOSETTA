// =============================================================
// Edge Function: get-weather（WeatherAPI.com 実天気取得・キャッシュ）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//
// 方針:
//  - Platform 側で Verify JWT を ON にする（認証はそこで担保）
//  - Flutter から body.user_id を受け取り、その user で cache を読み書き
//  - 緯度経度(weather_lat/weather_lon)があれば q=lat,lon を最優先（地名解決に頼らない）
//  - lat/lon が無い既存ユーザーのみ従来の日本語地名 query。英語fallbackは無し
//  - weather_cache を 3時間 TTL で利用。失敗時は24時間以内の直近cacheへ
//  - WEATHERAPI_KEY は Supabase secret（Flutter には置かない）
//    supabase secrets set WEATHERAPI_KEY=xxxx
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CACHE_TTL_MS = 3 * 60 * 60 * 1000; // 3時間
const FALLBACK_MAX_AGE_MS = 24 * 60 * 60 * 1000; // 24時間

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

function errorResponse(message: string, status = 400): Response {
  return json({ error: message }, status);
}

interface RegionInput {
  user_id?: string | null;
  prefecture?: string | null;
  city?: string | null;
  region_name?: string | null;
  weather_area?: string | null;
  weather_lat?: number | string | null;
  weather_lon?: number | string | null;
  municipality_code?: string | null;
}

/** 緯度経度を安全に数値化する。不正なら null。 */
function parseCoordinate(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  const n = Number(value);
  if (!Number.isFinite(n)) return null;
  return n;
}

/** 空文字・空白のみは null とみなす。 */
function nullIfBlank(value: unknown): string | null {
  if (value === null || value === undefined) return null;
  const s = String(value).trim();
  return s.length === 0 ? null : s;
}

/** WeatherAPI.com へ渡す q 候補（優先順）。
 *  - lat/lon が両方あれば最優先で `${lat},${lon}` のみ（地名解決に頼らない）
 *  - lat/lon が無い既存ユーザーのみ、従来の日本語地名 query
 *  - 英語地名 fallback は追加しない
 */
function buildQueries(r: RegionInput): string[] {
  const lat = parseCoordinate(r.weather_lat);
  const lon = parseCoordinate(r.weather_lon);
  if (lat !== null && lon !== null) {
    return [`${lat},${lon}`];
  }
  const qs: string[] = [];
  if (r.city && r.prefecture) qs.push(`${r.city},${r.prefecture},Japan`);
  if (r.region_name) qs.push(`${r.region_name},Japan`);
  if (r.prefecture) qs.push(`${r.prefecture},Japan`);
  if (r.city) qs.push(`${r.city},Japan`);
  return [...new Set(qs.filter((q) => q && q.trim().length > 0))];
}

// deno-lint-ignore no-explicit-any
function normalize(
  api: any,
  region: RegionInput,
  query: string,
  isFromCache: boolean,
  fetchedAt: string,
  expiresAt: string,
) {
  const current = api.current ?? {};
  const cond = current.condition ?? {};
  const day = api.forecast?.forecastday?.[0]?.day ?? {};
  const dayCond = day.condition ?? {};
  const date = api.forecast?.forecastday?.[0]?.date ?? null;
  const icon = cond.icon
    ? (String(cond.icon).startsWith("//") ? `https:${cond.icon}` : cond.icon)
    : null;
  return {
    provider: "weatherapi",
    query,
    locationName: api.location?.name ?? region.weather_area ?? region.city ??
      region.prefecture ?? null,
    prefecture: region.prefecture ?? null,
    city: region.city ?? null,
    weatherLat: parseCoordinate(region.weather_lat),
    weatherLon: parseCoordinate(region.weather_lon),
    municipalityCode: region.municipality_code ?? null,
    current: {
      tempC: current.temp_c ?? null,
      feelslikeC: current.feelslike_c ?? null,
      conditionText: cond.text ?? null,
      conditionIcon: icon,
      conditionCode: cond.code ?? null,
      humidity: current.humidity ?? null,
      precipMm: current.precip_mm ?? null,
      windKph: current.wind_kph ?? null,
      uv: current.uv ?? null,
      isDay: current.is_day === 1,
      lastUpdated: current.last_updated ?? null,
    },
    today: {
      date,
      maxTempC: day.maxtemp_c ?? null,
      minTempC: day.mintemp_c ?? null,
      dailyChanceOfRain: day.daily_chance_of_rain != null
        ? Number(day.daily_chance_of_rain)
        : null,
      conditionText: dayCond.text ?? null,
    },
    fetchedAt,
    expiresAt,
    isFromCache,
  };
}

// deno-lint-ignore no-explicit-any
function fromCacheRow(row: any, isFromCache: boolean) {
  return {
    provider: row.provider ?? "weatherapi",
    query: row.query,
    locationName: row.weather_area ?? row.city ?? row.prefecture ?? null,
    prefecture: row.prefecture ?? null,
    city: row.city ?? null,
    weatherLat: row.weather_lat ?? null,
    weatherLon: row.weather_lon ?? null,
    municipalityCode: null,
    current: {
      tempC: row.current_temp_c,
      feelslikeC: row.feelslike_c,
      conditionText: row.condition_text,
      conditionIcon: row.condition_icon,
      conditionCode: row.condition_code,
      humidity: row.humidity,
      precipMm: row.precip_mm,
      windKph: row.wind_kph,
      uv: row.uv,
      isDay: row.is_day === 1,
      lastUpdated: null,
    },
    today: {
      date: row.forecast_date,
      maxTempC: row.max_temp_c,
      minTempC: row.min_temp_c,
      dailyChanceOfRain: row.daily_chance_of_rain,
      conditionText: row.condition_text,
    },
    fetchedAt: row.fetched_at,
    expiresAt: row.expires_at,
    isFromCache,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  // service role クライアント（Edge ランタイムが既定で env を提供）
  const admin = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // body は届かない環境があるため、URL query を fallback として併用する。
  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    body = {};
  }
  const url = new URL(req.url);
  const params = url.searchParams;

  console.info("[get-weather] received body:", body);
  console.info(
    "[get-weather] received query:",
    Object.fromEntries(params.entries()),
  );

  // Verify JWT は Platform 側で ON。user_id は body 優先、無ければ query。
  const userId = nullIfBlank(
    body.user_id ?? body.userId ?? params.get("user_id") ??
      params.get("userId"),
  );
  console.info("[get-weather] resolved user_id:", userId);
  if (!userId) return errorResponse("user_id は必須です", 401);

  const region: RegionInput = {
    prefecture: nullIfBlank(body.prefecture ?? params.get("prefecture")),
    city: nullIfBlank(body.city ?? params.get("city")),
    region_name: nullIfBlank(body.region_name ?? params.get("region_name")),
    weather_area: nullIfBlank(body.weather_area ?? params.get("weather_area")),
    weather_lat: nullIfBlank(body.weather_lat ?? params.get("weather_lat")),
    weather_lon: nullIfBlank(body.weather_lon ?? params.get("weather_lon")),
    municipality_code: nullIfBlank(
      body.municipality_code ?? params.get("municipality_code"),
    ),
  };
  console.info("[get-weather] resolved region:", region);
  const reqLat = parseCoordinate(region.weather_lat);
  const reqLon = parseCoordinate(region.weather_lon);

  if (!region.prefecture && !region.region_name && !region.city) {
    return errorResponse("地域が未設定です", 400);
  }

  // --- キャッシュ確認 ---
  let cacheQuery = admin
    .from("weather_cache")
    .select("*")
    .eq("user_id", userId);
  cacheQuery = region.prefecture
    ? cacheQuery.eq("prefecture", region.prefecture)
    : cacheQuery.is("prefecture", null);
  cacheQuery = region.city
    ? cacheQuery.eq("city", region.city)
    : cacheQuery.is("city", null);
  if (reqLat !== null && reqLon !== null) {
    cacheQuery = cacheQuery.eq("weather_lat", reqLat).eq("weather_lon", reqLon);
  }
  const { data: latest } = await cacheQuery
    .order("fetched_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (latest?.expires_at && new Date(latest.expires_at).getTime() > Date.now()) {
    return json(fromCacheRow(latest, true));
  }

  // --- WeatherAPI.com 呼び出し ---
  const apiKey = Deno.env.get("WEATHERAPI_KEY");
  if (!apiKey) {
    console.error("WEATHERAPI_KEY is not configured");
    if (
      latest?.fetched_at &&
      Date.now() - new Date(latest.fetched_at).getTime() < FALLBACK_MAX_AGE_MS
    ) {
      return json(fromCacheRow(latest, true));
    }
    return errorResponse("天気サービスが未設定です", 500);
  }

  const queries = buildQueries(region);
  for (const q of queries) {
    try {
      console.log(`[get-weather] WeatherAPI query: ${q}`);
      const url = `https://api.weatherapi.com/v1/forecast.json?key=${apiKey}` +
        `&q=${encodeURIComponent(q)}&days=3&aqi=no&alerts=no&lang=ja`;
      const resp = await fetch(url);
      if (!resp.ok) continue; // No location found 等 → 次の q
      const api = await resp.json();
      if (api.error) continue;

      const fetchedAt = new Date();
      const expiresAt = new Date(fetchedAt.getTime() + CACHE_TTL_MS);
      const normalized = normalize(
        api,
        region,
        q,
        false,
        fetchedAt.toISOString(),
        expiresAt.toISOString(),
      );

      // キャッシュ保存（service role）。失敗してもレスポンスは返す。
      try {
        await admin.from("weather_cache").insert({
          user_id: userId,
          prefecture: region.prefecture,
          city: region.city,
          region_name: region.region_name,
          weather_area: region.weather_area,
          weather_lat: reqLat,
          weather_lon: reqLon,
          query: q,
          provider: "weatherapi",
          current_temp_c: normalized.current.tempC,
          feelslike_c: normalized.current.feelslikeC,
          condition_text: normalized.current.conditionText,
          condition_icon: normalized.current.conditionIcon,
          condition_code: normalized.current.conditionCode,
          humidity: normalized.current.humidity,
          precip_mm: normalized.current.precipMm,
          wind_kph: normalized.current.windKph,
          uv: normalized.current.uv,
          is_day: normalized.current.isDay ? 1 : 0,
          forecast_date: normalized.today.date,
          max_temp_c: normalized.today.maxTempC,
          min_temp_c: normalized.today.minTempC,
          daily_chance_of_rain: normalized.today.dailyChanceOfRain,
          raw: api,
          fetched_at: fetchedAt.toISOString(),
          expires_at: expiresAt.toISOString(),
        });
      } catch (e) {
        console.error("weather_cache insert failed", e);
      }

      return json(normalized);
    } catch (e) {
      console.error(`WeatherAPI fetch failed for q=${q}`, e);
    }
  }

  // --- 全 query 失敗 → 24時間以内の直近キャッシュ ---
  if (
    latest?.fetched_at &&
    Date.now() - new Date(latest.fetched_at).getTime() < FALLBACK_MAX_AGE_MS
  ) {
    return json(fromCacheRow(latest, true));
  }

  return errorResponse("天気情報を取得できませんでした", 502);
});
