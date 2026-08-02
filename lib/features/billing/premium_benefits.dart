import '../../core/constants/plan_constants.dart';
import '../../data/models/usage_limits.dart';

/// Free / Premium 比較の1行（Phase UI-8 §5）。
///
/// 値は必ず [UsageLimits] / [PlanLimits] から導出する。
/// Paywall 側へ数値をハードコードしない。
class PremiumBenefit {
  const PremiumBenefit({
    required this.label,
    required this.freeValue,
    required this.premiumValue,
  });

  final String label;
  final String freeValue;
  final String premiumValue;
}

/// Paywall と課金完了画面が共有する Premium 特典モデル。
///
/// **v1 で確定している内容だけを扱う。**
/// 「無制限」「診断」「金額分析」「7日間コーデ」「無料トライアル」等は含めない。
/// 共有カードは無料でも使えるため Premium 専用として表示しない。
class PremiumBenefits {
  const PremiumBenefits._();

  /// Free / Premium の比較行（表示順）。
  static List<PremiumBenefit> get comparison => [
        const PremiumBenefit(
          label: 'クローゼット登録',
          freeValue: '${UsageLimits.freeMaxItems}件',
          premiumValue: '${UsageLimits.premiumMaxItems}件',
        ),
        const PremiumBenefit(
          label: '購入予定メモ',
          freeValue: '${UsageLimits.freeMaxPurchaseMemos}件',
          premiumValue: '${UsageLimits.premiumMaxPurchaseMemos}件',
        ),
        const PremiumBenefit(
          label: 'AIコーデ提案',
          freeValue: '1日${PlanLimits.freeAiOutfitPerDay}回',
          premiumValue: '1日${PlanLimits.premiumAiOutfitPerDay}回',
        ),
        const PremiumBenefit(
          label: '広告',
          freeValue: 'あり',
          premiumValue: 'なし',
        ),
      ];

  /// 課金完了画面などで出す Premium 側の要約（比較行から導出）。
  static List<String> get premiumHighlights => [
        'クローゼット登録${UsageLimits.premiumMaxItems}件',
        '購入予定メモ${UsageLimits.premiumMaxPurchaseMemos}件',
        'AIコーデ1日${PlanLimits.premiumAiOutfitPerDay}回',
        '広告なし',
      ];
}
