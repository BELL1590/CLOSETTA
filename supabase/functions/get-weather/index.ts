// =============================================================
// Edge Function: get-weather（WeatherAPI.com 実天気取得・キャッシュ）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//
// 方針（PROD-1A ハードニング済み）:
//  - user_id は Authorization ヘッダの JWT から取得する（body/query は信用しない）
//  - 緯度経度(weather_lat/weather_lon)があれば q=lat,lon を最優先（地名解決に頼らない）
//  - lat/lon が無い既存ユーザーのみ従来の日本語地名 query。英語fallbackは無し
//  - weather_cache を 3時間 TTL で利用。失敗時は24時間以内の直近cacheへ（stale）
//  - 通常cache(isStale:false) と 24h fallback(isStale:true) をレスポンスで区別
//  - 外部APIには timeout（WEATHER_REQUEST_TIMEOUT_MS 既定8000ms）
//  - user_id・座標・都市名・exact query・APIキーはログに出さない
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

/** WeatherAPI の last_updated（"YYYY-MM-DD HH:mm" 現地時間）を ISO 化する。
 *  parse できない場合は null。 */
function toObservedAtIso(lastUpdated: unknown): string | null {
  const s = nullIfBlank(lastUpdated);
  if (s === null) return null;
  // "2026-07-15 10:00" → Date が解釈できる形へ（環境差を避けT区切り）
  const d = new Date(s.replace(" ", "T"));
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
}

// deno-lint-ignore no-explicit-any
function normalize(
  api: any,
  region: RegionInput,
  query: string,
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
    observedAt: toObservedAtIso(current.last_updated),
    fetchedAt,
    expiresAt,
    isFromCache: false,
    isStale: false,
  };
}

// deno-lint-ignore no-explicit-any
function fromCacheRow(row: any, isStale: boolean) {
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
      // 日中予報の condition。旧行（未保存）は現在天気の condition_text へ後方互換。
      conditionText: row.today_condition_text ?? row.condition_text,
    },
    observedAt: null,
    fetchedAt: row.fetched_at,
    expiresAt: row.expires_at,
    isFromCache: true,
    isStale,
  };
}

/** 外部fetchのエラー分類（ログ・分岐用。秘密情報は含めない）。 */
function classifyFetchError(e: unknown): string {
  if (e instanceof DOMException && e.name === "TimeoutError") return "TIMEOUT";
  if (e instanceof DOMException && e.name === "AbortError") return "TIMEOUT";
  return "PROVIDER_UNAVAILABLE";
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const requestId = crypto.randomUUID();
  const startedAt = Date.now();

  // --- P0: 認証済みユーザーを JWT から特定（body/query の user_id は信用しない） ---
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return errorResponse("認証が必要です", 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data: { user }, error: userError } = await authClient.auth.getUser();
  if (userError || !user) return errorResponse("認証が必要です", 401);
  const userId = user.id;

  // service role クライアント（cache 読み書き）
  const admin = createClient(
    supabaseUrl,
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
  const reqLat = parseCoordinate(region.weather_lat);
  const reqLon = parseCoordinate(region.weather_lon);

  // --- P1: lat/lon のみのユーザーも許可。座標範囲も検証する ---
  const hasCoordinates = reqLat !== null && reqLon !== null;
  const hasPlaceName = Boolean(region.prefecture) ||
    Boolean(region.region_name) || Boolean(region.city);
  if (!hasCoordinates && !hasPlaceName) {
    return errorResponse("地域が未設定です", 400);
  }
  if (hasCoordinates) {
    const validLat = reqLat! >= -90 && reqLat! <= 90;
    const validLon = reqLon! >= -180 && reqLon! <= 180;
    if (!validLat || !validLon) {
      // 座標が不正でも地名があれば地名で継続。無ければエラー。
      if (!hasPlaceName) return errorResponse("座標が不正です", 400);
      region.weather_lat = null;
      region.weather_lon = null;
    }
  }
  const useLat = parseCoordinate(region.weather_lat);
  const useLon = parseCoordinate(region.weather_lon);
  const coordinateUsed = useLat !== null && useLon !== null;

  const finish = (
    outcome: string,
    errorCode: string | null,
    extra: Record<string, unknown>,
  ) => {
    console.info("[get-weather]", JSON.stringify({
      requestId,
      outcome,
      error_code: errorCode,
      coordinate_used: coordinateUsed,
      total_ms: Date.now() - startedAt,
      ...extra,
    }));
  };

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
  if (coordinateUsed) {
    cacheQuery = cacheQuery.eq("weather_lat", useLat).eq("weather_lon", useLon);
  }
  const { data: latest } = await cacheQuery
    .order("fetched_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (latest?.expires_at && new Date(latest.expires_at).getTime() > Date.now()) {
    finish("cache_hit", null, { cache_hit: true, stale_hit: false });
    return json(fromCacheRow(latest, false));
  }

  // --- WeatherAPI.com 呼び出し ---
  const apiKey = Deno.env.get("WEATHERAPI_KEY");
  if (!apiKey) {
    console.error("[get-weather]", JSON.stringify({
      requestId,
      outcome: "misconfigured",
      error_code: "AUTH_FAILED",
    }));
    if (
      latest?.fetched_at &&
      Date.now() - new Date(latest.fetched_at).getTime() < FALLBACK_MAX_AGE_MS
    ) {
      finish("stale_fallback", "AUTH_FAILED", { stale_hit: true });
      return json(fromCacheRow(latest, true));
    }
    return errorResponse("天気サービスが未設定です", 500);
  }

  const timeoutMs = Number(
    Deno.env.get("WEATHER_REQUEST_TIMEOUT_MS") ?? "8000",
  );

  const queries = buildQueries(region);
  let lastErrorCode: string | null = null;
  for (const q of queries) {
    const providerStart = Date.now();
    try {
      const reqUrl =
        `https://api.weatherapi.com/v1/forecast.json?key=${apiKey}` +
        `&q=${encodeURIComponent(q)}&days=3&aqi=no&alerts=no&lang=ja`;
      const resp = await fetch(reqUrl, {
        signal: AbortSignal.timeout(
          Number.isFinite(timeoutMs) ? timeoutMs : 8000,
        ),
      });
      if (!resp.ok) {
        // ステータスから分類（本文・URLはログに出さない）
        lastErrorCode = resp.status === 401 || resp.status === 403
          ? "AUTH_FAILED"
          : resp.status === 429
          ? "RATE_LIMITED"
          : resp.status >= 500
          ? "PROVIDER_UNAVAILABLE"
          : "NO_LOCATION";
        continue; // No location found 等 → 次の q
      }
      let api: unknown;
      try {
        api = await resp.json();
      } catch {
        lastErrorCode = "PARSE_FAILED";
        continue;
      }
      // deno-lint-ignore no-explicit-any
      if ((api as any)?.error) {
        lastErrorCode = "NO_LOCATION";
        continue;
      }

      const fetchedAt = new Date();
      const expiresAt = new Date(fetchedAt.getTime() + CACHE_TTL_MS);
      const normalized = normalize(
        api,
        region,
        q,
        fetchedAt.toISOString(),
        expiresAt.toISOString(),
      );

      // キャッシュ保存（service role）。失敗してもレスポンスは返す。
      // P2: raw は保存しない（容量・事業者依存・秘密混入を避ける）。
      try {
        await admin.from("weather_cache").insert({
          user_id: userId,
          prefecture: region.prefecture,
          city: region.city,
          region_name: region.region_name,
          weather_area: region.weather_area,
          weather_lat: useLat,
          weather_lon: useLon,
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
          today_condition_text: normalized.today.conditionText,
          fetched_at: fetchedAt.toISOString(),
          expires_at: expiresAt.toISOString(),
        });
      } catch (_e) {
        console.error("[get-weather]", JSON.stringify({
          requestId,
          error_code: "CACHE_WRITE_FAILED",
        }));
      }

      finish("provider_ok", null, {
        cache_hit: false,
        stale_hit: false,
        provider_ms: Date.now() - providerStart,
      });
      return json(normalized);
    } catch (e) {
      lastErrorCode = classifyFetchError(e);
      // 例外オブジェクトの中身（URL/クエリ）はログに出さない。
      console.error("[get-weather]", JSON.stringify({
        requestId,
        error_code: lastErrorCode,
        provider_ms: Date.now() - providerStart,
      }));
    }
  }

  // --- 全 query 失敗 → 24時間以内の直近キャッシュ（stale） ---
  if (
    latest?.fetched_at &&
    Date.now() - new Date(latest.fetched_at).getTime() < FALLBACK_MAX_AGE_MS
  ) {
    finish("stale_fallback", lastErrorCode, { stale_hit: true });
    return json(fromCacheRow(latest, true));
  }

  finish("failed", lastErrorCode ?? "PROVIDER_UNAVAILABLE", {});
  return errorResponse("天気情報を取得できませんでした", 502);
});
