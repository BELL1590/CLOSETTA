import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/credit_balance.dart';
import '../../../shared/widgets/app_card.dart';

/// AIクレジット残高カード
class CreditBalanceCard extends StatelessWidget {
  final CreditBalance balance;
  final VoidCallback? onTapPremium;
  const CreditBalanceCard({super.key, required this.balance, this.onTapPremium});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, color: AppColors.primaryDark),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('AIクレジット残高',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          Text('${balance.total}',
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDark)),
          const SizedBox(width: 4),
          const Text('回', style: TextStyle(color: AppColors.textSub)),
        ],
      ),
    );
  }
}
