import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/price_utils.dart';
import '../../../shared/widgets/app_card.dart';
import '../widgets/diagnosis_menu_card.dart';

/// DiagnosisScreen：診断メニュー（結果は DiagnosisResultScreen）
class DiagnosisScreen extends ConsumerWidget {
  const DiagnosisScreen({super.key});

  void _premiumNotice(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('詳細な分析は Premium で利用できます')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('診断')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DiagnosisMenuCard(
            icon: Icons.checklist_outlined,
            title: '簡易クローゼット診断',
            subtitle: '登録状況・色・カテゴリ・未着用をチェック',
            onTap: () => context.push(RouteNames.diagnosisResult, extra: 0),
          ),
          DiagnosisMenuCard(
            icon: Icons.savings_outlined,
            title: '金額・コスパ分析',
            subtitle: '総額・1回あたりコスト・高額未着用',
            onTap: () => context.push(RouteNames.diagnosisResult, extra: 1),
          ),
          DiagnosisMenuCard(
            icon: Icons.palette_outlined,
            title: '色バランス分析',
            subtitle: '手持ちの色の偏りをチェック',
            onTap: () => context.push(RouteNames.diagnosisResult, extra: 2),
          ),
          DiagnosisMenuCard(
            icon: Icons.insights,
            title: '詳細クローゼット診断',
            subtitle: 'より深い分析とアドバイス',
            premiumOnly: true,
            onTap: () => _premiumNotice(context),
          ),
          DiagnosisMenuCard(
            icon: Icons.shopping_cart_outlined,
            title: '買い物前チェック',
            subtitle: '購入予定と手持ちの相性をAI確認',
            onTap: () => context.push(RouteNames.purchaseMemo),
          ),
          DiagnosisMenuCard(
            icon: Icons.note_alt_outlined,
            title: '購入予定メモ',
            subtitle: '欲しいものを記録して買いすぎ防止',
            onTap: () => context.push(RouteNames.purchaseMemo),
          ),
          const SizedBox(height: 4),
          _CostSummaryCard(),
        ],
      ),
    );
  }
}

/// クローゼット総額の簡易サマリ（ホームから一目で分かるよう常時表示）
class _CostSummaryCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(allItemsProvider);
    return itemsAsync.maybeWhen(
      data: (items) {
        final analysis = ref.read(costAnalysisServiceProvider).analyze(items);
        return AppCard(
          onTap: () => context.push(RouteNames.diagnosisResult, extra: 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('クローゼット総額'),
              Row(
                children: [
                  _kpi('総額', PriceUtils.yen(analysis.totalSpent)),
                  _kpi('価格入力済み', '${analysis.pricedCount}点'),
                  _kpi('着用済み', '${analysis.wornCount}点'),
                ],
              ),
            ],
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }

  Widget _kpi(String label, String value) => Expanded(
        child: Column(
          children: [
            Text(value,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text(label,
                style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
          ],
        ),
      );
}
