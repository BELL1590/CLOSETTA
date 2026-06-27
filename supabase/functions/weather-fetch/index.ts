// =============================================================
// Edge Function: weather-fetch（天気取得・キャッシュ）
// 3時間以内のキャッシュがあれば再利用。なければ取得して保存。
// v1初期は WEATHER_PROVIDER=mock を既定とし、後で Open-Meteo へ差し替え。
// =============================================================
import { handleCorsPreflight } from "../_shared/cors.ts";
import { errorResponse, success, unauthorized, validationError } from "../_shared/response.ts";
import { getAuthUser } from "../_shared/auth.ts";
import { adminClient, userClient } from "../_shared/supabaseAdmin.ts";
import { isUuid, parseJsonBody } from "../_shared/validation.ts";

const CACHE_TTL_MS = 3 * 60 * 60 * 1000; // 3時間

function weatherLabel(code: number): string {
  if (code === 0) return "快晴";
  if (code <= 2) return "晴れ時々くもり";
  if (code === 3) return "くもり";
  if (code <= 48) return "霧";
  if (code <= 57) return "霧雨";
  if (code <= 67) return "雨";
  if (code <= 77) return "雪";
  if (code <= 82) return "にわか雨";
  if (code <= 86) return "にわか雪";
  return "雷雨";
}

const MOCK_WEATHER = {
  weather_label: "くもり時々雨",
  temperature: 24,
  temp_max: 27,
  temp_min: 20,
  precipitation_probability: 60,
  humidity: 78,
  wind_speed: 5,
  uv_index: 4,
};

Deno.serve(async (req) => {
  const pre = handleCorsPreflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const user = await getAuthUser(req);
  if (!user) return unauthorized();

  const db = userClient(req);
  const admin = adminClient();
  const body = await parseJsonBody(req);
  if (!isUuid(body.location_id)) return validationError("location_id は必須（UUID）です");
  const locationId = body.location_id as string;

  const { data: loc, error: locErr } = await db
    .from("user_locations")
    .select("id, latitude, longitude, area_label, city, timezone")
    .eq("id", locationId).maybeSingle();
  if (locErr || !loc) return errorResponse("地域が見つかりません", 404);

  const today = new Date().toISOString().slice(0, 10);

  // キャッシュ確認
  const { data: cached } = await db
    .from("weather_forecasts").select("*")
    .eq("location_id", loc.id).eq("forecast_date", today)
    .order("fetched_at", { ascending: false }).limit(1).maybeSingle();
  if (cached?.fetched_at) {
    const age = Date.now() - new Date(cached.fetched_at).getTime();
    if (age < CACHE_TTL_MS) {
      return success({ ...cached, area_label: loc.area_label ?? loc.city, cached: true });
    }
  }

  // 取得
  const provider = (Deno.env.get("WEATHER_PROVIDER") ?? "mock").toLowerCase();
  let record: Record<string, unknown>;

  if (provider === "open-meteo" && loc.latitude != null && loc.longitude != null) {
    try {
      const base = Deno.env.get("OPEN_METEO_BASE_URL") ?? "https://api.open-meteo.com/v1/forecast";
      const tz = loc.timezone ?? "Asia/Tokyo";
      const url = `${base}?latitude=${loc.latitude}&longitude=${loc.longitude}` +
        `&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m` +
        `&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max` +
        `&timezone=${encodeURIComponent(tz)}&forecast_days=1`;
      const res = await fetch(url);
      if (!res.ok) throw new Error(`open-meteo ${res.status}`);
      const api = await res.json();
      const cur = api.current ?? {};
      const daily = api.daily ?? {};
      const code = cur.weather_code ?? daily.weather_code?.[0] ?? 0;
      record = {
        location_id: loc.id, forecast_date: today, forecast_hour: null,
        weather_code: String(code), weather_label: weatherLabel(Number(code)),
        temperature: cur.temperature_2m ?? null,
        apparent_temperature: cur.apparent_temperature ?? null,
        temp_max: daily.temperature_2m_max?.[0] ?? null,
        temp_min: daily.temperature_2m_min?.[0] ?? null,
        precipitation_probability: daily.precipitation_probability_max?.[0] ?? null,
        humidity: cur.relative_humidity_2m ?? null,
        wind_speed: cur.wind_speed_10m ?? null,
        uv_index: daily.uv_index_max?.[0] ?? null,
        source: "open-meteo",
      };
    } catch (_) {
      record = { location_id: loc.id, forecast_date: today, ...MOCK_WEATHER, source: "mock-fallback" };
    }
  } else {
    record = { location_id: loc.id, forecast_date: today, ...MOCK_WEATHER, source: "mock" };
  }

  const { data: inserted } = await admin
    .from("weather_forecasts").insert(record).select().maybeSingle();

  return success({
    ...(inserted ?? record),
    area_label: loc.area_label ?? loc.city,
    cached: false,
  });
});
