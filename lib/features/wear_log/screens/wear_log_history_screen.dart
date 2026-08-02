import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../data/models/wear_log.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../widgets/wear_log_detail_sheet.dart';
import '../widgets/wear_log_parts.dart';

/// 記録タブ（Phase UI-5 Part A）。
///
/// 着用履歴を月ごとにまとめて表示し、記録の追加は既存の
/// [RouteNames.wearLog] 画面へ遷移する（記録・集計ロジックは変更しない）。
class WearLogHistoryScreen extends ConsumerWidget {
  const WearLogHistoryScreen({super.key});

  void _openAdd(BuildContext context) => context.push(RouteNames.wearLog);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const tokens = DesignTokens.brand;
    final logsAsync = ref.watch(wearLogsProvider);
    final owned =
        ref.watch(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];
    final underused = [
      for (final i in owned)
        if (isUnderusedItem(i)) i,
    ];

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            // 履歴・アイテム画像・着用回数・最終着用日を更新する。
            ref.invalidate(wearLogsProvider);
            ref.invalidate(allItemsProvider);
            await ref.read(wearLogsProvider.future);
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '記録',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: ClosettaBrand.textPrimary,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '着た日を残すと、手持ちの活用度が見えてきます',
                            style: TextStyle(
                                fontSize: 12,
                                color: ClosettaBrand.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                          tokens.screenPadding, 16, tokens.screenPadding, 0),
                      child: _heroCta(context),
                    ),
                    if (underused.isNotEmpty) ...[
                      SizedBox(height: tokens.sectionGap),
                      UnderusedItemStrip(
                        items: underused,
                        onTapItem: (item) =>
                            context.push(RouteNames.itemDetail, extra: item.id),
                      ),
                    ],
                    SizedBox(height: tokens.sectionGap),
                  ],
                ),
              ),
              ...logsAsync.when(
                loading: () => [const _HistorySkeleton()],
                // 技術的なエラー全文は画面に出さない（§9）。
                error: (_, __) => [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                      child: AppCard(
                        child: ClosettaEmptyState(
                          icon: Icons.cloud_off_outlined,
                          message: '記録を読み込めませんでした',
                          description: '通信状態を確認して、もう一度お試しください。',
                          actionLabel: '再読み込み',
                          onAction: () => ref.invalidate(wearLogsProvider),
                        ),
                      ),
                    ),
                  ),
                ],
                data: (logs) => _historySlivers(context, logs, owned),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 記録追加のヒーローカード（§4）。
  Widget _heroCta(BuildContext context) {
    return Semantics(
      button: true,
      label: '着用記録を追加',
      child: Material(
        color: ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openAdd(context),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.event_available_outlined,
                        size: 20, color: ClosettaBrand.primary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '今日のコーデを記録',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: ClosettaBrand.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  '着たアイテムを選ぶだけで、着用回数も自動で更新されます',
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: ClosettaBrand.textSecondary),
                ),
                const SizedBox(height: 16),
                ClosettaPrimaryButton(
                  label: '記録を追加',
                  icon: Icons.add,
                  onPressed: () => _openAdd(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 履歴部分（月見出し＋カード）。
  List<Widget> _historySlivers(
    BuildContext context,
    List<WearLog> logs,
    List<WardrobeItem> owned,
  ) {
    if (logs.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            child: AppCard(
              child: ClosettaEmptyState(
                icon: Icons.event_note_outlined,
                message: 'まだ着用記録がありません',
                description: '着たアイテムを記録すると、ここに履歴が並びます',
                actionLabel: '最初の記録を追加',
                onAction: () => _openAdd(context),
              ),
            ),
          ),
        ),
      ];
    }

    final groups = groupWearLogsByMonth(logs);
    return [
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            '着用の記録',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
      ),
      for (final group in groups) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Text(
              monthLabel(group),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: ClosettaBrand.textSecondary,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.separated(
            itemCount: group.logs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) {
              final log = group.logs[i];
              final items = resolveWearLogItems(log, owned);
              return WearLogHistoryCard(
                log: log,
                items: items,
                onTap: () =>
                    showWearLogDetailSheet(context, log: log, items: items),
              );
            },
          ),
        ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
    ];
  }
}

/// 読み込み中のカード型スケルトン（真っ白にしない）。
class _HistorySkeleton extends StatelessWidget {
  const _HistorySkeleton();

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      sliver: SliverList.separated(
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, __) => AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bar(width: 120, height: 12),
              const SizedBox(height: 12),
              const WearLogThumbnailRow(items: []),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar({required double width, required double height}) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: ClosettaBrand.secondarySurface,
          borderRadius: BorderRadius.circular(6),
        ),
      );
}
