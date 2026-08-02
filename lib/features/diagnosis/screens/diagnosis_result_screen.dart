import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../domain/services/closet_diagnosis_service.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/app_retry_view.dart';
import '../widgets/color_balance_card.dart';
import '../widgets/cost_analysis_card.dart';
import '../widgets/diagnosis_result_card.dart';

/// DiagnosisResultScreen：simple_closet / cost_per_wear / color_balance（§11）
/// 集計はローカルサービスで行い、mockでも安定表示する。
class DiagnosisResultScreen extends ConsumerStatefulWidget {
  final int initialTab;
  const DiagnosisResultScreen({super.key, this.initialTab = 0});

  @override
  ConsumerState<DiagnosisResultScreen> createState() =>
      _DiagnosisResultScreenState();
}

class _DiagnosisResultScreenState extends ConsumerState<DiagnosisResultScreen> {
  @override
  void initState() {
    super.initState();
    ref.read(analyticsServiceProvider).log(AppEvents.diagnosisStarted);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(analyticsServiceProvider).log(AppEvents.diagnosisCompleted);
    });
  }

  @override
  Widget build(BuildContext context) {
    final itemsAsync = ref.watch(allItemsProvider);
    final userAsync = ref.watch(currentProfileProvider);
    final isPremium = userAsync.maybeWhen(
        data: (u) => u?.isPremium ?? false, orElse: () => false);

    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab.clamp(0, 2),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('診断結果'),
          bottom: const TabBar(
            labelColor: AppColors.primaryDark,
            indicatorColor: AppColors.primary,
            tabs: [
              Tab(text: '簡易診断'),
              Tab(text: '金額'),
              Tab(text: '色バランス'),
            ],
          ),
        ),
        body: itemsAsync.when(
          loading: () => const AppLoading(),
          error: (e, __) => AppRetryView(
              error: e, onRetry: () => ref.invalidate(allItemsProvider)),
          data: (items) {
            final diagSvc = ref.read(closetDiagnosisServiceProvider);
            final costSvc = ref.read(costAnalysisServiceProvider);
            final simple = diagSvc.simple(items);
            final color = diagSvc.colorBalance(items);
            final cost = costSvc.analyze(items);
            return TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    DiagnosisResultCard(
                      diag: simple,
                      comment: _simpleComment(simple),
                    ),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    CostAnalysisCard(analysis: cost, isPremium: isPremium),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [ColorBalanceCard(balance: color)],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _simpleComment(SimpleClosetDiagnosis diag) {
    final c = diag.itemCount;
    final unworn = diag.unwornCount;
    if (c == 0) return 'まだ登録がありません。よく着る服から登録してみましょう。';
    return '現在$c点を登録中です。'
        '${unworn > 0 ? '未着用が$unworn点あります。次のコーデに取り入れてみましょう。' : 'よく活用できています。'}';
  }
}
