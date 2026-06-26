// =============================================================
// Edge Function: weather-fetch
// 仕様書 10.4 に対応：地域に基づき天気を取得・キャッシュする
// データソース: Open-Meteo（APIキー不要）
// =============================================================
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { getAuthUser, serviceClient, userClient } from "../_shared/supabase.ts";

interface RequestBody {
  location_id?: string;
}

// WMO weather code → 日本語ラベル（簡易）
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

const CACHE_TTL_MS = 60 * 60 * 1000; // 1時間

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorResponse("POSTのみ対応しています", 405);

  const user = await getAuthUser(req);
  if (!user) return errorResponse("認証が必要です", 401);

  const supabase = userClient(req);
  const svc = serviceClient();

  let body: RequestBody = {};
  try {
    body = await req.json();
  } catch { /* noop */ }
  if (!body.location_id) return errorResponse("location_id が必要です", 400);

  // 所有確認（RLS経由）
  const { data: loc, error: locErr } = await supabase
    .from("user_locations")
    .select("id, latitude, longitude, area_label, city, timezone")
    .eq("id", body.location_id)
    .maybeSingle();
  if (locErr || !loc) return errorResponse("地域が見つかりません", 404);
  if (loc.latitude == null || loc.longitude == null) {
    return errorResponse("地域に緯度経度が設定されていません", 400);
  }

  const today = new Date().toISOString().slice(0, 10);

  // 1. キャッシュ確認
  const { data: cached } = await supabase
    .from("weather_forecasts")
    .select("*")
    .eq("location_id", loc.id)
    .eq("forecast_date", today)
    .order("fetched_at", { ascending: false })
    .limit(1)
    .maybeSingle();

  if (cached && cached.fetched_at) {
    const age = Date.now() - new Date(cached.fetched_at).getTime();
    if (age < CACHE_TTL_MS) {
      return jsonResponse({ ...cached, area_label: loc.area_label ?? loc.city, cached: true });
    }
  }

  // 2. Open-Meteo 呼び出し
  const tz = loc.timezone ?? "Asia/Tokyo";
  const url =
    `https://api.open-meteo.com/v1/forecast?latitude=${loc.latitude}&longitude=${loc.longitude}` +
    `&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m` +
    `&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max` +
    `&timezone=${encodeURIComponent(tz)}&forecast_days=1`;

  let api: Record<string, any>;
  try {
    const res = await fetch(url);
    if (!res.ok) return errorResponse(`天気API失敗: ${res.status}`, 502);
    api = await res.json();
  } catch (e) {
    return errorResponse(`天気API例外: ${e instanceof Error ? e.message : e}`, 502);
  }

  const cur = api.current ?? {};
  const daily = api.daily ?? {};
  const code = cur.weather_code ?? daily.weather_code?.[0] ?? 0;

  const record = {
    location_id: loc.id,
    forecast_date: today,
    forecast_hour: null as number | null,
    weather_code: String(code),
    weather_label: weatherLabel(Number(code)),
    temperature: cur.temperature_2m ?? null,
    apparent_temperature: cur.apparent_temperature ?? null,
    temp_max: daily.temperature_2m_max?.[0] ?? null,
    temp_min: daily.temperature_2m_min?.[0] ?? null,
    precipitation_probability: daily.precipitation_probability_max?.[0] ?? null,
    precipitation_amount: null as number | null,
    humidity: cur.relative_humidity_2m ?? null,
    wind_speed: cur.wind_speed_10m ?? null,
    uv_index: daily.uv_index_max?.[0] ?? null,
    source: "open-meteo",
  };

  // 3. 保存（service_role）
  const { data: inserted } = await svc
    .from("weather_forecasts")
    .insert(record)
    .select()
    .maybeSingle();

  // 4. 返却
  return jsonResponse({
    ...(inserted ?? record),
    area_label: loc.area_label ?? loc.city,
    cached: false,
  });
});
