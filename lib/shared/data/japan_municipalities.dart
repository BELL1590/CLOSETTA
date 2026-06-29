import '../../data/models/municipality_location.dart';
import 'municipality_locations.dart';

/// 都道府県 → 市区町村の選択肢・位置（lat/lon）データ（v1・全国網羅版）。
///
/// 実データは [kMunicipalityLocations]（自動生成）を単一の真実とする。
/// 出典・代表点の定義は municipality_locations.dart 冒頭コメント参照（全1741市区町村、
/// 総務省 全国地方公共団体コード相当。政令市は市単位、東京都は23特別区を区単位）。
/// 一覧に無い場合のため末尾に「その他」を付与する（その他は lat/lon を持たない）。
class JapanMunicipalities {
  JapanMunicipalities._();

  /// 「市区町村が分からない / 一覧に無い」場合の選択肢。
  static const other = 'その他';

  /// 指定都道府県の市区町村名リスト（末尾に「その他」を付与）。
  static List<String> of(String prefecture) {
    final base =
        kMunicipalityLocations[prefecture]?.map((e) => e.city) ?? const [];
    return [...base, other];
  }

  /// 都道府県+市区町村から位置（lat/lon・コード）を解決。
  /// 「その他」や未知の組み合わせは null。
  static MunicipalityLocation? find(String prefecture, String? city) {
    if (city == null || city.isEmpty || city == other) return null;
    final list = kMunicipalityLocations[prefecture];
    if (list == null) return null;
    for (final m in list) {
      if (m.city == city) return m;
    }
    return null;
  }

  /// 収録市区町村の総数（テスト・表示用）。
  static int get totalMunicipalities =>
      kMunicipalityLocations.values.fold(0, (a, b) => a + b.length);
}
