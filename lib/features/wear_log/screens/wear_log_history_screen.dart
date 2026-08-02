import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/date_utils.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../data/models/wear_log.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading.dart';
import '../../../shared/widgets/closetta_components.dart';

/// 記録タブ（Phase UI-1 §6）。
///
/// 着用記録の一覧を新しい順に表示し、記録の追加は既存の [RouteNames.wearLog]
/// 画面へ遷移する（記録・集計ロジックは変更しない）。
class WearLogHistoryScreen extends ConsumerWidget {
  const WearLogHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const tokens = DesignTokens.brand;
    final logsAsync = ref.watch(wearLogsProvider);
    final itemsAsync = ref.watch(allItemsProvider);

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(wearLogsProvider);
            await ref.read(wearLogsProvider.future);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
                tokens.screenPadding, 16, tokens.screenPadding, 32),
            children: [
              const Text(
                '記録',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: ClosettaBrand.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '着た日を残すと、手持ちの活用度が見えてきます',
                style:
                    TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
              ),
              const SizedBox(height: 16),
              ClosettaPrimaryButton(
                label: '今日のコーデを記録する',
                icon: Icons.event_available_outlined,
                onPressed: () => context.push(RouteNames.wearLog),
              ),
              SizedBox(height: tokens.sectionGap),
              const ClosettaSectionHeader(title: '着用の記録'),
              const SizedBox(height: 8),
              logsAsync.when(
                loading: () => const AppLoading(),
                error: (_, __) => AppCard(
                  child: ClosettaEmptyState(
                    icon: Icons.error_outline,
                    message: '記録を読み込めませんでした',
                    actionLabel: '再読み込み',
                    onAction: () => ref.invalidate(wearLogsProvider),
                  ),
                ),
                data: (logs) {
                  if (logs.isEmpty) {
                    return const AppCard(
                      child: ClosettaEmptyState(
                        icon: Icons.event_note_outlined,
                        message: 'まだ記録がありません',
                        description: '着た日を記録すると、ここに並びます',
                      ),
                    );
                  }
                  final items =
                      itemsAsync.valueOrNull ?? const <WardrobeItem>[];
                  return Column(
                    children: [
                      for (final log in logs) ...[
                        _WearLogTile(log: log, items: items),
                        const SizedBox(height: 12),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WearLogTile extends StatelessWidget {
  const _WearLogTile({required this.log, required this.items});

  final WearLog log;
  final List<WardrobeItem> items;

  @override
  Widget build(BuildContext context) {
    final worn = [
      for (final id in log.itemIds) ...items.where((i) => i.id == id).take(1),
    ];
    final memo = log.memo;

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  AppDateUtils.ymdJa(log.wornDate),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ClosettaChip(label: '${log.itemIds.length}点'),
            ],
          ),
          if (worn.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: worn.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ClosettaItemThumbnail(
                  item: worn[i],
                  size: 64,
                  radius: DesignTokens.smallRadius,
                  semanticLabel: worn[i].itemName,
                ),
              ),
            ),
          ],
          if (memo != null && memo.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              memo,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, color: ClosettaBrand.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}
