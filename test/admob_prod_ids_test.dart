import 'package:closetta/domain/services/ads/ad_unit_ids.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android / iOS の本番 Ad Unit ID が正しく、Release の検証を通ること。
void main() {
  test('本番IDは正しい publisher（5380554229603507）', () {
    const pub = '5380554229603507';
    expect(AdmobProdIds.androidAppId.contains(pub), isTrue);
    expect(AdmobProdIds.iosAppId.contains(pub), isTrue);
    expect(AdmobProdIds.androidBanner.contains(pub), isTrue);
    expect(AdmobProdIds.androidRewarded.contains(pub), isTrue);
    expect(AdmobProdIds.iosBanner.contains(pub), isTrue);
    expect(AdmobProdIds.iosRewarded.contains(pub), isTrue);
  });

  test('Android と iOS の広告ユニットは相互に流用していない', () {
    expect(AdmobProdIds.androidBanner, isNot(AdmobProdIds.iosBanner));
    expect(AdmobProdIds.androidRewarded, isNot(AdmobProdIds.iosRewarded));
    expect(AdmobProdIds.androidAppId, isNot(AdmobProdIds.iosAppId));
  });

  group('Release での解決（本番IDは受理・テストIDは拒否）', () {
    String? release(String configured, String testId) => resolveAdUnitId(
          configured: configured,
          testId: testId,
          isRelease: true,
          useTestIds: true, // Release では無視される
        );

    test('Android 本番バナー/リワードは受理', () {
      expect(release(AdmobProdIds.androidBanner, AdmobTestIds.androidBanner),
          AdmobProdIds.androidBanner);
      expect(
          release(AdmobProdIds.androidRewarded, AdmobTestIds.androidRewarded),
          AdmobProdIds.androidRewarded);
    });

    test('iOS 本番バナー/リワードは受理', () {
      expect(release(AdmobProdIds.iosBanner, AdmobTestIds.iosBanner),
          AdmobProdIds.iosBanner);
      expect(release(AdmobProdIds.iosRewarded, AdmobTestIds.iosRewarded),
          AdmobProdIds.iosRewarded);
    });

    test('Debug（useTestIds）ではテストIDを使う', () {
      expect(
          resolveAdUnitId(
            configured: AdmobProdIds.androidBanner,
            testId: AdmobTestIds.androidBanner,
            isRelease: false,
            useTestIds: true,
          ),
          AdmobTestIds.androidBanner);
    });
  });
}
