import 'package:closetta/domain/services/ads/ad_unit_ids.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-3：Ad Unit ID の解決・検証（Release はテストID/placeholder を拒否）。
void main() {
  const realId = 'ca-app-pub-1234567890123456/1111111111';

  group('Debug', () {
    test('useTestIds=true なら Google 公式テストIDを使う', () {
      final id = resolveAdUnitId(
        configured: realId,
        testId: AdmobTestIds.androidBanner,
        isRelease: false,
        useTestIds: true,
      );
      expect(id, AdmobTestIds.androidBanner);
    });

    test('useTestIds=false なら設定済み本番IDを使う', () {
      final id = resolveAdUnitId(
        configured: realId,
        testId: AdmobTestIds.androidBanner,
        isRelease: false,
        useTestIds: false,
      );
      expect(id, realId);
    });
  });

  group('Release', () {
    String? release(String configured) => resolveAdUnitId(
          configured: configured,
          testId: AdmobTestIds.androidBanner,
          isRelease: true,
          useTestIds: true, // Release では無視される
        );

    test('正しい本番IDは受理', () {
      expect(release(realId), realId);
    });

    test('Google 公式テストIDは拒否（広告なし・クラッシュしない）', () {
      for (final t in AdmobTestIds.all) {
        expect(release(t), isNull, reason: t);
      }
    });

    test('テスト publisher（3940256099942544）を含むIDは拒否', () {
      expect(release('ca-app-pub-3940256099942544/9999999999'), isNull);
    });

    test('空文字・placeholder・形式不正は拒否', () {
      expect(release(''), isNull);
      expect(release('   '), isNull);
      expect(release('YOUR_AD_UNIT_ID'), isNull);
      expect(release('ca-app-pub-XXXX/1234'), isNull);
      expect(release('ca-app-pub-123/456'), isNull); // 16桁でない
    });
  });
}
