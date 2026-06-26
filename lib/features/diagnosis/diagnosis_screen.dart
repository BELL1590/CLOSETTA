import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/repositories/ai_repository.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/loading_skeleton.dart';
import '../../shared/widgets/section_card.dart';

/// DiagnosisScreen（仕様書 6.12）
class DiagnosisScreen extends ConsumerStatefulWidget {
  const DiagnosisScreen({super.key});

  @override
  ConsumerState<DiagnosisScreen> createState() => _DiagnosisScreenState();
}

class _DiagnosisScreenState extends ConsumerState<DiagnosisScreen> {
  bool _loading = false;
  Map<String, dynamic>? _result;

  Future<void> _runDiagnosis() async {
    setState(() {
      _loading = true;
      _result = null;
    });
    await AnalyticsService.log(AnalyticsEvents.diagnosisStarted);
    try {
      final res = await ref
          .read(aiRepositoryProvider)
          .runDiagnosis(diagnosisType: 'simple_closet');
      await AnalyticsService.log(AnalyticsEvents.diagnosisCompleted);
      setState(() => _result = res);
    } on LimitReachedException catch (e) {
      if (mounted) context.push(AppRoutes.paywall, extra: e.message);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('診断に失敗しました: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('診断')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // メニュー
          _menu(Icons.checklist_outlined, '簡易クローゼット診断',
              '登録状況・色・カテゴリ・未着用をチェック', _runDiagnosis),
          _menu(Icons.shopping_cart_outlined, '買い物前チェック',
              '購入予定と手持ちの相性をAI確認',
              () => context.push(AppRoutes.purchaseMemo)),
          _menu(Icons.note_alt_outlined, '購入予定メモ', '欲しいものを記録して買いすぎ防止',
              () => context.push(AppRoutes.purchaseMemo)),
          _CostAnalysisCard(),
          const SizedBox(height: 8),

          if (_loading) const LoadingCard(message: 'クローゼットを分析しています...'),
          if (_result != null) _DiagnosisResult(result: _result!),
        ],
      ),
    );
  }

  Widget _menu(IconData icon, String title, String subtitle, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SectionCard(
        onTap: onTap,
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: AppColors.background,
              child: Icon(icon, color: AppColors.primaryDark),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(subtitle,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.textSub)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.textSub),
          ],
        ),
      ),
    );
  }
}

/// コスパ分析（手持ちアイテムからローカル集計）
class _CostAnalysisCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(allWardrobeItemsProvider);
    return itemsAsync.maybeWhen(
      data: (items) {
        final priced = items.where((i) => i.purchasePrice != null).toList();
        final totalSpent =
            priced.fold<int>(0, (s, i) => s + (i.purchasePrice ?? 0));
        final worn = items.where((i) => i.wearCount > 0).toList();
        // 1回コストが高い順 TOP3
        final byCost = worn.where((i) => i.costPerWear != null).toList()
          ..sort((a, b) => b.costPerWear!.compareTo(a.costPerWear!));

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('コスパ分析'),
                Row(
                  children: [
                    _kpi('購入総額', '¥$totalSpent'),
                    _kpi('価格登録', '${priced.length}点'),
                    _kpi('着用済み', '${worn.length}点'),
                  ],
                ),
                if (byCost.isNotEmpty) ...[
                  const Divider(height: 24),
                  const Text('1回あたりコストが高いアイテム',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.textSub)),
                  const SizedBox(height: 8),
                  ...byCost.take(3).map((i) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Expanded(
                                child: Text(i.itemName ?? i.mainCategory,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis)),
                            Text('¥${i.costPerWear!.round()} / 回',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      )),
                ],
              ],
            ),
          ),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }

  Widget _kpi(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800)),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppColors.textSub)),
        ],
      ),
    );
  }
}

class _DiagnosisResult extends StatelessWidget {
  final Map<String, dynamic> result;
  const _DiagnosisResult({required this.result});

  @override
  Widget build(BuildContext context) {
    final topColors = (result['top_colors'] as List?) ?? [];
    final topCategories = (result['top_categories'] as List?) ?? [];
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('診断結果'),
          _row('登録点数', '${result['total_items'] ?? 0}点'),
          _row('未着用', '${result['never_worn_count'] ?? 0}点'),
          if (topColors.isNotEmpty)
            _row('よく使う色',
                topColors.map((c) => c['color']).join('、')),
          if (topCategories.isNotEmpty)
            _row('多いカテゴリ',
                topCategories.map((c) => c['category']).join('、')),
          const Divider(height: 24),
          Text(result['ai_comment']?.toString() ?? '',
              style: const TextStyle(height: 1.6)),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
              width: 96,
              child: Text(label,
                  style: const TextStyle(color: AppColors.textSub))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}
