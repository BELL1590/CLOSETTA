import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-1A：get-weather Edge Function のハードニングをソース検査で担保する
/// （deno 実行環境が無いためソースレベルの回帰防止）。
void main() {
  final src =
      File('supabase/functions/get-weather/index.ts').readAsStringSync();

  test('JWT から本人を特定する（getUser）', () {
    expect(src.contains('authClient.auth.getUser()'), isTrue);
    expect(src.contains('SUPABASE_ANON_KEY'), isTrue);
    expect(src.contains('Authorization'), isTrue);
  });

  test('body / query から user_id を取得しない', () {
    expect(src.contains('body.user_id'), isFalse);
    expect(src.contains('body.userId'), isFalse);
    expect(src.contains('params.get("user_id")'), isFalse);
    expect(src.contains('params.get("userId")'), isFalse);
  });

  test('user_id・地域・座標・exact query をログに出さない', () {
    expect(src.contains('received body'), isFalse);
    expect(src.contains('received query'), isFalse);
    expect(src.contains('resolved user_id'), isFalse);
    expect(src.contains('resolved region'), isFalse);
    expect(src.contains('WeatherAPI query:'), isFalse);
    // 完全 URL（APIキー入り）をログに出さない
    expect(
        src.contains('console.log(`[get-weather] WeatherAPI query'), isFalse);
  });

  test('lat/lon のみのユーザーを許可し、座標範囲を検証する', () {
    expect(src.contains('hasCoordinates'), isTrue);
    expect(src.contains('hasPlaceName'), isTrue);
    expect(src.contains('>= -90'), isTrue);
    expect(src.contains('<= 90'), isTrue);
    expect(src.contains('>= -180'), isTrue);
    expect(src.contains('<= 180'), isTrue);
  });

  test('外部 API に timeout がある', () {
    expect(src.contains('AbortSignal.timeout'), isTrue);
    expect(src.contains('WEATHER_REQUEST_TIMEOUT_MS'), isTrue);
  });

  test('通常cacheとstale fallbackを区別（isStale）', () {
    expect(src.contains('isStale'), isTrue);
    expect(src.contains('fromCacheRow(latest, false)'), isTrue); // 通常cache
    expect(src.contains('fromCacheRow(latest, true)'), isTrue); // stale
  });

  test('observedAt を返す・today.conditionText を分離保存', () {
    expect(src.contains('observedAt'), isTrue);
    expect(src.contains('today_condition_text'), isTrue);
    // 復元時は today 専用列を優先し、旧行は現在天気へ後方互換
    expect(
        src.contains('row.today_condition_text ?? row.condition_text'), isTrue);
  });

  test('raw を DB に保存しない・レスポンスに含めない', () {
    expect(src.contains('raw: api'), isFalse);
  });
}
