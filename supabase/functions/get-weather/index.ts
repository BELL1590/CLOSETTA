// =============================================================
// Edge Function: get-weather（WeatherAPI.com 実天気取得・キャッシュ）
//
// - JWT を検証し、本人の登録地域（prefecture/city 等）で天気を取得
// - weather_cache を 3時間 TTL で利用。期限内ならAPIを呼ばない
// - API失敗時は 24時間以内の直近キャッシュへフォールバック
// - WEATHERAPI_KEY は Supabase secret（Flutter には置かない）
//   supabase secrets set WEATHERAPI_KEY=xxxx
// =============================================================
import { handleCorsPreflight } from "../_shared/cors.ts";
import { errorResponse, success, unauthorized } from "../_shared/response.ts";
import { getAuthUser } from "../_shared/auth.ts";
import { adminClient } from "../_shared/supabaseAdmin.ts";
import { parseJsonBody } from "../_shared/validation.ts";

const CACHE_TTL_MS = 3 * 60 * 60 * 1000; // 3時間
const FALLBACK_MAX_AGE_MS = 24 * 60 * 60 * 1000; // 24時間

interface RegionInput {
  user_id?: string | null;
  prefecture?: string | null;
  city?: string | null;
  region_name?: string | null;
  weather_area?: string | null;
}

/** WeatherAPI.com へ渡す q 候補（優先順）。null/空は除外。 */
function buildQueries(r: RegionInput): string[] {
  const qs: string[] = [];
  if (r.city && r.prefecture) qs.push(`${r.city},${r.prefecture},Japan`);
  if (r.region_name) qs.push(`${r.region_name},Japan`);
  if (r.prefecture) qs.push(`${r.prefecture},Japan`);
  if (r.city) qs.push(`${r.city},Japan`);
  // 重複除外
  return [...new Set(qs.filter((q) => q && q.trim().length > 0))];
}

function normalize(
  api: Record<string, any>,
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

/** weather_cache 行 → 正規化レスポンス（cache fallback用） */
function fromCacheRow(row: Record<string, any>, isFromCache: boolean) {
  return {
    provider: row.provider ?? "weatherapi",
    query: row.query,
    locationName: row.weather_area ?? row.city ?? row.prefecture ?? null,
    prefecture: row.prefecture ?? null,
    city: row.city ?? null,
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
  const pre = handleCorsPreflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const user = await getAuthUser(req);
  if (!user) return unauthorized();

  const admin = adminClient();
  const body = await parseJsonBody(req) as RegionInput;
  const region: RegionInput = {
    prefecture: body.prefecture ?? null,
    city: body.city ?? null,
    region_name: body.region_name ?? null,
    weather_area: body.weather_area ?? null,
  };
  // user_id は body 優先（Flutter から送る）。なければ JWT のユーザー。
  // 他人の user_id を指定して書き込めないよう、JWT ユーザーと一致を要求する。
  const userId = body.user_id ?? user.id;
  if (userId !== user.id) return unauthorized();

  if (!region.prefecture && !region.region_name && !region.city) {
    return errorResponse("地域が未設定です", 400);
  }

  // --- キャッシュ確認（user_id + prefecture + city の最新） ---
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
  const { data: latest } = await cacheQuery
    .order("fetched_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (latest?.expires_at && new Date(latest.expires_at).getTime() > Date.now()) {
    return success(fromCacheRow(latest, true));
  }

  // --- WeatherAPI.com 呼び出し ---
  const apiKey = Deno.env.get("WEATHERAPI_KEY");
  if (!apiKey) {
    console.error("WEATHERAPI_KEY is not configured");
    if (
      latest?.fetched_at &&
      Date.now() - new Date(latest.fetched_at).getTime() < FALLBACK_MAX_AGE_MS
    ) {
      return success(fromCacheRow(latest, true));
    }
    return errorResponse("天気サービスが未設定です", 500);
  }

  const queries = buildQueries(region);
  for (const q of queries) {
    try {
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

      return success(normalized);
    } catch (e) {
      console.error(`WeatherAPI fetch failed for q=${q}`, e);
      // 次の q へ
    }
  }

  // --- 全 query 失敗 → 24時間以内の直近キャッシュ ---
  if (
    latest?.fetched_at &&
    Date.now() - new Date(latest.fetched_at).getTime() < FALLBACK_MAX_AGE_MS
  ) {
    return success(fromCacheRow(latest, true));
  }

  return errorResponse("天気情報を取得できませんでした", 502);
});
