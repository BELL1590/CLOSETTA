import 'package:closetta/core/constants/weather_constants.dart';
import 'package:closetta/shared/data/japan_municipalities.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.14：地域データ（都道府県47件・市区町村）。
void main() {
  test('都道府県は47件', () {
    expect(WeatherConstants.prefectures.length, 47);
  });

  test('全国市区町村を網羅（1741件）', () {
    expect(JapanMunicipalities.totalMunicipalities, 1741);
  });

  test('東京都は23特別区＋市町村を収録', () {
    final tokyo = JapanMunicipalities.of('東京都');
    expect(tokyo, contains('千代田区'));
    expect(tokyo, contains('八丈町'));
    expect(tokyo, contains('小笠原村'));
  });

  test('埼玉県の市区町村に草加市が含まれる', () {
    final cities = JapanMunicipalities.of('埼玉県');
    expect(cities, contains('草加市'));
  });

  test('東京都の市区町村に渋谷区が含まれる', () {
    final cities = JapanMunicipalities.of('東京都');
    expect(cities, contains('渋谷区'));
  });

  test('of() は末尾に「その他」を付与する', () {
    final cities = JapanMunicipalities.of('東京都');
    expect(cities.last, JapanMunicipalities.other);
  });

  test('未知の都道府県でも「その他」のみ返す（クラッシュしない）', () {
    final cities = JapanMunicipalities.of('存在しない県');
    expect(cities, [JapanMunicipalities.other]);
  });

  test('全47都道府県に市区町村データ（その他のみではない）がある', () {
    for (final p in WeatherConstants.prefectures) {
      final cities = JapanMunicipalities.of(p);
      // その他 + 最低1件
      expect(cities.length, greaterThan(1), reason: '$p に市区町村が無い');
    }
  });
}
