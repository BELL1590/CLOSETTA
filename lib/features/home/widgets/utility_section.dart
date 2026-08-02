import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../shared/widgets/app_card.dart';

/// ホーム下部の「便利な機能」（Phase UI-6 §3）。
///
/// 購入予定メモへの一般ユーザー導線。下部ナビは4項目のまま増やさない。
class UtilitySection extends StatelessWidget {
  const UtilitySection({super.key});

  static const purchaseMemoKey = Key('homePurchaseMemoEntry');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 2),
          child: Text(
            '便利な機能',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          button: true,
          label: '購入予定メモを開く',
          child: AppCard(
            key: purchaseMemoKey,
            onTap: () => context.push(RouteNames.purchaseMemo),
            child: const Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: ClosettaBrand.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(10),
                    child: Icon(Icons.shopping_bag_outlined,
                        size: 20, color: ClosettaBrand.primary),
                  ),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '購入予定メモ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        '気になるアイテムを残して、買う前に整理',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12, color: ClosettaBrand.textSecondary),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8),
                Icon(Icons.chevron_right, color: ClosettaBrand.textSecondary),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
