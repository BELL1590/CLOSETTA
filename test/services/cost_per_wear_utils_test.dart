import 'package:closetta/core/utils/cost_per_wear_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CostPerWearUtils.calculate', () {
    test('price が null なら null', () {
      expect(CostPerWearUtils.calculate(purchasePrice: null, wearCount: 5),
          isNull);
    });
    test('wearCount が 0 なら null', () {
      expect(CostPerWearUtils.calculate(purchasePrice: 8900, wearCount: 0),
          isNull);
    });
    test('price あり・wearCount あり', () {
      expect(
        CostPerWearUtils.calculate(purchasePrice: 8900, wearCount: 42),
        closeTo(211.9, 0.1),
      );
    });
  });

  group('CostPerWearUtils.label', () {
    test('未着用は「未着用」', () {
      expect(
        CostPerWearUtils.label(purchasePrice: 8900, wearCount: 0),
        '未着用',
      );
    });
    test('価格未入力で未着用も「未着用」', () {
      expect(
        CostPerWearUtils.label(purchasePrice: null, wearCount: 0),
        '未着用',
      );
    });
    test('小数点を四捨五入して円表示', () {
      // 8900 / 42 = 211.9 → 212円
      expect(
        CostPerWearUtils.label(purchasePrice: 8900, wearCount: 42),
        '¥212 / 回',
      );
    });
  });
}
