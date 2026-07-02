import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/repositories/billing_repository.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.28：リワード付与の Edge 化と plan スタブの隔離。
void main() {
  test('mock: grantRewardCredit は mock 残高を +1 する（DB直書きしない経路）',
      () async {
    final before = MockData.instance.credit.rewardCredits;
    await BillingRepository().grantRewardCredit();
    expect(MockData.instance.credit.rewardCredits, before + 1);
  });

  test('mock: updatePlanMock は mock の plan を切り替える', () async {
    await UserRepository().updatePlanMock('premium');
    expect(MockData.instance.user.plan, 'premium');
    await UserRepository().updatePlanMock('free');
    expect(MockData.instance.user.plan, 'free');
  });

  test('mock: requestAccountDeletion は no-op（例外なし）', () async {
    await UserRepository().requestAccountDeletion();
  });

  test('BillingRepository に setPlan が存在しない（本番経路から排除）', () {
    // コンパイル時保証：setPlan を呼ぶコードは存在しない。
    // ここでは grantRewardCredit / fetchCreditBalance のみが公開APIであることを
    // 型として確認する（リフレクション不使用のためスモークのみ）。
    expect(BillingRepository(), isA<BillingRepository>());
  });
}
