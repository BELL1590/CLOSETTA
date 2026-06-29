import 'package:closetta/data/repositories/analytics_repository.dart';
import 'package:closetta/domain/services/analytics_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// MVPでは analytics Edge Function は無効（no-op）。404を出さず、
/// アプリ動作（起動・Home・Auth）に影響しないことを担保する。
void main() {
  test('analytics は MVP では無効（kAnalyticsEnabled=false）', () {
    expect(kAnalyticsEnabled, isFalse);
  });

  test('logEvent は no-op で例外を投げず完了する（Edge Functionを呼ばない）',
      () async {
    // flag false のため SupabaseClient へ触れず即 return（未初期化でも安全）
    await expectLater(
      AnalyticsRepository().logEvent('app_open', const {}),
      completes,
    );
  });

  test('AnalyticsService.log は app_open を呼んでも例外を投げない', () {
    final svc = AnalyticsService(AnalyticsRepository());
    expect(() => svc.log(AppEvents.appOpen), returnsNormally);
    expect(
        () => svc.log('item_added', properties: {'main_category': 'トップス'}),
        returnsNormally);
  });
}
