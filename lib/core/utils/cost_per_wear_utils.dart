import 'price_utils.dart';

/// 1回あたり着用コスト（購入価格 ÷ 着用回数）
class CostPerWearUtils {
  /// 着用回数0なら null（未着用）
  static double? calculate({int? purchasePrice, required int wearCount}) {
    if (purchasePrice == null || wearCount <= 0) return null;
    return purchasePrice / wearCount;
  }

  /// 表示用ラベル。未着用は「未着用」。
  static String label({int? purchasePrice, required int wearCount}) {
    final cpw = calculate(purchasePrice: purchasePrice, wearCount: wearCount);
    if (cpw == null) {
      return wearCount <= 0 ? '未着用' : '—';
    }
    return '${PriceUtils.yen(cpw.round())} / 回';
  }
}
