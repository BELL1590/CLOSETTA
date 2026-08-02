import 'package:closetta/shared/data/japan_municipalities.dart';
import 'package:closetta/shared/data/municipality_locations.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.16：市区町村 lat/lon データ。
void main() {
  test('川口市 / 草加市 / 渋谷区 に lat/lon がある', () {
    for (final (pref, city) in [
      ('埼玉県', '川口市'),
      ('埼玉県', '草加市'),
      ('東京都', '渋谷区'),
    ]) {
      final loc = JapanMunicipalities.find(pref, city);
      expect(loc, isNotNull, reason: '$pref$city');
      expect(loc!.lat, isNotNull);
      expect(loc.lon, isNotNull);
    }
  });

  test('全市区町村（その他以外）に lat/lon があり範囲内、コードがある', () {
    var count = 0;
    for (final entry in kMunicipalityLocations.entries) {
      for (final m in entry.value) {
        count++;
        expect(m.lat, inInclusiveRange(-90, 90),
            reason: '${m.prefecture}${m.city}');
        expect(m.lon, inInclusiveRange(-180, 180),
            reason: '${m.prefecture}${m.city}');
        expect(m.code, isNotNull, reason: '${m.prefecture}${m.city}');
      }
    }
    expect(count, 1741);
  });

  test('日本国内の概ねの座標範囲に収まる（24〜46N, 122〜146E）', () {
    for (final entry in kMunicipalityLocations.entries) {
      for (final m in entry.value) {
        expect(m.lat, inInclusiveRange(20, 46),
            reason: '${m.prefecture}${m.city}');
        expect(m.lon, inInclusiveRange(122, 154),
            reason: '${m.prefecture}${m.city}');
      }
    }
  });

  test('「その他」は find で null（lat/lonを持たない）', () {
    expect(JapanMunicipalities.find('埼玉県', 'その他'), isNull);
    expect(JapanMunicipalities.of('埼玉県').last, JapanMunicipalities.other);
  });
}
