import '../../data/models/credit_balance.dart';
import '../../data/repositories/billing_repository.dart';

/// AIクレジット残高の取得・付与
class CreditService {
  final BillingRepository _repo;
  CreditService(this._repo);

  Future<CreditBalance> balance() => _repo.fetchCreditBalance();

  /// リワード広告視聴成功時の付与
  Future<void> grantReward() => _repo.grantRewardCredit();
}
