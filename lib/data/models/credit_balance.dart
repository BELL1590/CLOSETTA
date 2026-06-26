/// public.user_credit_balances に対応するモデル
class CreditBalance {
  final int subscriptionCredits;
  final int purchasedCredits;
  final int rewardCredits;
  final int campaignCredits;

  const CreditBalance({
    this.subscriptionCredits = 0,
    this.purchasedCredits = 0,
    this.rewardCredits = 0,
    this.campaignCredits = 0,
  });

  int get total =>
      subscriptionCredits + purchasedCredits + rewardCredits + campaignCredits;

  factory CreditBalance.fromMap(Map<String, dynamic> map) {
    int toI(dynamic v) => (v is num) ? v.toInt() : 0;
    return CreditBalance(
      subscriptionCredits: toI(map['subscription_credits']),
      purchasedCredits: toI(map['purchased_credits']),
      rewardCredits: toI(map['reward_credits']),
      campaignCredits: toI(map['campaign_credits']),
    );
  }
}
