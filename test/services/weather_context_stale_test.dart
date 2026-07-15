import 'package:closetta/data/models/weather_context.dart';
import 'package:closetta/features/home/widgets/weather_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-1A：WeatherContext が isStale / observedAt を受け取り、
/// stale 時のみ Home 天気カードで前回データ表示を案内する。
void main() {
  Map<String, dynamic> payload({
    bool isFromCache = false,
    bool isStale = false,
    String? observedAt,
  }) =>
      {
        'provider': 'weatherapi',
        'prefecture': '埼玉県',
        'city': 'さいたま市',
        'current': {'tempC': 24, 'conditionText': 'くもり'},
        'today': {'maxTempC': 27, 'minTempC': 20, 'conditionText': '晴れ'},
        if (observedAt != null) 'observedAt': observedAt,
        'fetchedAt': '2026-07-15T09:00:00+09:00',
        'expiresAt': '2026-07-15T12:00:00+09:00',
        'isFromCache': isFromCache,
        'isStale': isStale,
      };

  group('fromJson', () {
    test('通常取得は isStale=false・observedAt を parse できる', () {
      final w = WeatherContext.fromJson(
          payload(observedAt: '2026-07-15T10:00:00+09:00'));
      expect(w.isStale, isFalse);
      expect(w.isFromCache, isFalse);
      expect(w.observedAt, isNotNull);
      // today.conditionText は現在天気と別（晴れ）
    });

    test('stale fallback は isFromCache=true かつ isStale=true', () {
      final w =
          WeatherContext.fromJson(payload(isFromCache: true, isStale: true));
      expect(w.isFromCache, isTrue);
      expect(w.isStale, isTrue);
    });

    test('observedAt 欠落でもクラッシュしない（null）', () {
      final w = WeatherContext.fromJson(payload());
      expect(w.observedAt, isNull);
    });
  });

  group('WeatherCard の stale 表示', () {
    Future<void> pump(WidgetTester tester, WeatherContext w) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: WeatherCard(weather: w)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('stale 時のみ「前回取得した天気情報を表示しています」を出す',
        (tester) async {
      await pump(tester,
          WeatherContext.fromJson(payload(isFromCache: true, isStale: true)));
      expect(find.text('前回取得した天気情報を表示しています'), findsOneWidget);
    });

    testWidgets('通常キャッシュ（isStale=false）は案内を出さない', (tester) async {
      await pump(tester,
          WeatherContext.fromJson(payload(isFromCache: true, isStale: false)));
      expect(find.text('前回取得した天気情報を表示しています'), findsNothing);
    });

    testWidgets('通常取得も案内を出さない', (tester) async {
      await pump(tester, WeatherContext.fromJson(payload()));
      expect(find.text('前回取得した天気情報を表示しています'), findsNothing);
    });
  });
}
