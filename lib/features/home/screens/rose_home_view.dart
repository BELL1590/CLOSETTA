import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../data/models/usage_limits.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/wardrobe_image.dart';
import '../../ads/widgets/ad_banner_slot.dart';
import '../widgets/weather_card.dart';

/// 時間帯別の挨拶（Phase UI-2・テスト可能な純関数）。
/// 05:00–10:59 おはよう / 11:00–17:59 こんにちは / それ以外 こんばんは。
String roseGreeting(DateTime now, String? displayName) {
  final h = now.hour;
  final String base;
  if (h >= 5 && h < 11) {
    base = 'おはよう';
  } else if (h >= 11 && h < 18) {
    base = 'こんにちは';
  } else {
    base = 'こんばんは';
  }
  final name = displayName?.trim() ?? '';
  if (name.isEmpty) {
    return base == 'おはよう' ? 'おはようございます' : base;
  }
  return '$base、$nameさん';
}

/// 30日以上着ていない（または未着用）の判定（Phase UI-2・共有ロジック）。
bool isLongUnworn(WardrobeItem item, DateTime now) {
  final last = item.lastWornDate;
  if (last == null) return true; // 未着用も「最近着ていない」に含める
  return now.difference(last).inDays >= 30;
}

/// CLOSETTA Rose 専用ホーム（Phase UI-2）。
/// 既存 Provider をそのまま使い、ロジックは複製しない。
/// 表示: 挨拶 → サマリー3枚 → AIコーデCTA → 天気 → 最近の着用 →
/// 最近着ていない服 → 購入メモ概要 → Premium導線(Free) → 広告枠(Free)。
class RoseHomeView extends ConsumerWidget {
  const RoseHomeView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final userAsync = ref.watch(currentProfileProvider);
    final itemsAsync = ref.watch(allItemsProvider);
    final weatherAsync = ref.watch(todayWeatherProvider);
    final profile = userAsync.valueOrNull;
    final isPremium = profile?.isPremium ?? false;

    return Scaffold(
      backgroundColor: colors.background,
      // Rose では右上のAIクレジットチップを出さない（サマリーカードの
      // 「AI残り」と重複し、下のカードと視覚的に被るため・UI-2 補正）。
      appBar: AppBar(
        title: const Text('CLOSETTA'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. 挨拶（通知ベルは通知機能未実装のため表示しない）
              Text(
                roseGreeting(DateTime.now(), profile?.displayName),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: colors.textMain,
                ),
              ),
              const SizedBox(height: 16),

              // 2. サマリーカード3枚
              _RoseSummaryRow(itemsAsync: itemsAsync),
              const SizedBox(height: 24),

              // 3. 今日のAIコーデCTA
              const _RoseAiOutfitCta(),
              const SizedBox(height: 24),

              // 4. 今日の天気（状態表示は既存カードを再利用）
              weatherAsync.when(
                data: (w) {
                  if (w != null) return WeatherCard(weather: w);
                  final hasRegion = profile?.prefecture != null &&
                      profile!.prefecture!.isNotEmpty;
                  return hasRegion
                      ? const WeatherUnavailableCard()
                      : WeatherSetRegionCard(
                          onTap: () => context.go(RouteNames.settings),
                        );
                },
                loading: () => const AppCard(
                  child: SizedBox(
                    height: 120,
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 10),
                          Text('天気情報を取得中です'),
                        ],
                      ),
                    ),
                  ),
                ),
                error: (_, __) => const WeatherUnavailableCard(),
              ),
              const SizedBox(height: 24),

              // 5. 最近の着用
              _RoseRecentWearSection(itemsAsync: itemsAsync),

              // 6. 最近着ていない服（0件ならセクションごと非表示）
              _RoseLongUnwornSection(itemsAsync: itemsAsync),

              // 7. 購入メモ概要
              _RosePurchaseMemoCard(isPremium: isPremium),

              // 8. Premium導線（Freeのみ）
              if (!isPremium) ...[
                const SizedBox(height: 24),
                const _RosePremiumCard(),
              ],

              // 9. 広告枠（中央ゲート：plan 不明/Premium は何も出さない・PROD-3）
              if (!isPremium) ...[
                const SizedBox(height: 24),
                const AdBannerSlot(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// サマリーカード3枚（登録アイテム / AI残り / 30日以上着ていない服）。
class _RoseSummaryRow extends ConsumerWidget {
  final AsyncValue<List<WardrobeItem>> itemsAsync;
  const _RoseSummaryRow({required this.itemsAsync});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creditAsync = ref.watch(creditBalanceProvider);
    final items = itemsAsync.valueOrNull ?? const <WardrobeItem>[];
    final now = DateTime.now();
    final longUnworn = items.where((i) => isLongUnworn(i, now)).length;
    // loading / error は「--」（例外を画面へ伝播させない）
    final credit = creditAsync.maybeWhen(
      data: (c) => '${c.total}',
      orElse: () => '--',
    );

    return Row(
      children: [
        _RoseSummaryCard(
          icon: Icons.checkroom,
          label: '登録アイテム',
          value: '${items.length}',
          unit: '点',
        ),
        const SizedBox(width: 10),
        _RoseSummaryCard(
          icon: Icons.auto_awesome,
          label: 'AI残り',
          value: credit,
          unit: '回',
        ),
        const SizedBox(width: 10),
        _RoseSummaryCard(
          icon: Icons.calendar_month_outlined,
          label: '30日以上',
          subLabel: '着ていない服',
          value: '$longUnworn',
          unit: '点',
        ),
      ],
    );
  }
}

class _RoseSummaryCard extends ConsumerWidget {
  final IconData icon;
  final String label;
  final String? subLabel;
  final String value;
  final String unit;
  const _RoseSummaryCard({
    required this.icon,
    required this.label,
    this.subLabel,
    required this.value,
    required this.unit,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    return Expanded(
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        child: Column(
          children: [
            Icon(icon, color: colors.primaryDark, size: 20),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: colors.textMain)),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2, left: 1),
                  child: Text(unit,
                      style: TextStyle(
                          fontSize: 10, color: colors.textSubtle)),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, color: colors.textSubtle)),
            if (subLabel != null)
              Text(subLabel!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: colors.textSubtle)),
          ],
        ),
      ),
    );
  }
}

/// 今日のAIコーデCTA（最も強い導線。タップではクレジットを消費しない）。
class _RoseAiOutfitCta extends ConsumerStatefulWidget {
  const _RoseAiOutfitCta();

  @override
  ConsumerState<_RoseAiOutfitCta> createState() => _RoseAiOutfitCtaState();
}

class _RoseAiOutfitCtaState extends ConsumerState<_RoseAiOutfitCta> {
  bool _navigating = false; // 二重タップでの多重遷移防止

  Future<void> _open() async {
    if (_navigating) return;
    setState(() => _navigating = true);
    ref.read(analyticsServiceProvider).log(AppEvents.aiOutfitButtonTapped);
    try {
      await context.push(RouteNames.aiOutfit);
    } finally {
      if (mounted) setState(() => _navigating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(colorTokensProvider);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [colors.surfaceSoft, colors.selectedBackground],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.auto_awesome, size: 18, color: colors.primaryDark),
              const SizedBox(width: 6),
              Expanded(
                child: Text('今日のコーデをAIで提案',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.textMain)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('手持ち服と天気から、今日に合う組み合わせを作ります',
              style: TextStyle(fontSize: 12.5, color: colors.textSubtle)),
          const SizedBox(height: 14),
          AppButton(label: '提案をみる', onPressed: _open),
        ],
      ),
    );
  }
}

/// 最近の着用（着用日があるアイテムを新しい順に最大4件・横スクロール）。
class _RoseRecentWearSection extends ConsumerWidget {
  final AsyncValue<List<WardrobeItem>> itemsAsync;
  const _RoseRecentWearSection({required this.itemsAsync});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final items = itemsAsync.valueOrNull ?? const <WardrobeItem>[];
    final worn = items.where((i) => i.lastWornDate != null).toList()
      ..sort((a, b) => b.lastWornDate!.compareTo(a.lastWornDate!));
    final recent = worn.take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RoseSectionHeader(
          title: '最近の着用',
          actionLabel: recent.isEmpty ? null : 'すべて見る',
          onAction: () => context.push(RouteNames.wearLog),
        ),
        const SizedBox(height: 10),
        if (recent.isEmpty)
          AppCard(
            child: Text('まだ着用記録がありません',
                style: TextStyle(color: colors.textSubtle, fontSize: 13)),
          )
        else
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recent.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final item = recent[i];
                return Semantics(
                  label: item.itemName ?? item.mainCategory,
                  child: SizedBox(
                    width: 96,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 文字サイズ拡大時も overflow しないよう画像側を可変に
                        Expanded(
                          child: SizedBox(
                            width: 96,
                            child: WardrobeImage(
                                item: item, preferThumbnail: true),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _md(item.lastWornDate!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: colors.textSubtle),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  String _md(DateTime d) => '${d.month}/${d.day} に着用';
}

/// 最近着ていない服（最大3件。0件ならセクションごと非表示）。
class _RoseLongUnwornSection extends ConsumerWidget {
  final AsyncValue<List<WardrobeItem>> itemsAsync;
  const _RoseLongUnwornSection({required this.itemsAsync});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final items = itemsAsync.valueOrNull ?? const <WardrobeItem>[];
    final now = DateTime.now();
    final unworn = items.where((i) => isLongUnworn(i, now)).take(3).toList();
    if (unworn.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _RoseSectionHeader(title: '最近着ていない服'),
        const SizedBox(height: 2),
        Text('クローゼットを見直してみましょう',
            style: TextStyle(fontSize: 12, color: colors.textSubtle)),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              for (var i = 0; i < unworn.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _row(context, colors, unworn[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _row(BuildContext context, dynamic colors, WardrobeItem item) {
    final last = item.lastWornDate;
    return Semantics(
      label: item.itemName ?? item.mainCategory,
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: WardrobeImage(item: item, preferThumbnail: true),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.itemName ?? item.mainCategory,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13)),
                Text(
                  last == null ? '未着用' : '最終着用 ${last.month}/${last.day}',
                  style: TextStyle(fontSize: 11, color: colors.textSubtle),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 購入メモ概要（件数 + 代表1件）。
class _RosePurchaseMemoCard extends ConsumerWidget {
  final bool isPremium;
  const _RosePurchaseMemoCard({required this.isPremium});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    final memosAsync = ref.watch(purchaseMemosProvider);
    final memos = memosAsync.valueOrNull ?? const [];
    final limit = (isPremium ? UsageLimits.premium : UsageLimits.free)
        .maxPurchaseMemos;
    final first = memos.isEmpty ? null : memos.first.itemName;

    return AppCard(
      onTap: () => context.push(RouteNames.purchaseMemo),
      child: Row(
        children: [
          Icon(Icons.sticky_note_2_outlined, color: colors.primaryDark),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('購入メモ ${memos.length} / $limit件',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14)),
                if (first != null && first.isNotEmpty)
                  Text(first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12, color: colors.textSubtle)),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: colors.textSubtle),
        ],
      ),
    );
  }
}

/// Premium 導線（Free のみ。価格・未実装特典は表示しない）。
class _RosePremiumCard extends ConsumerWidget {
  const _RosePremiumCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    return AppCard(
      onTap: () => context.push(RouteNames.paywall),
      child: Row(
        children: [
          Icon(Icons.workspace_premium_outlined, color: colors.primaryDark),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('CLOSETTA Premium',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                Text('広告なし・登録枠拡張・AI利用枠アップ',
                    style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
          Text('詳しく見る',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.primaryDark)),
        ],
      ),
    );
  }
}

/// セクション見出し（タイトル + 任意のアクション）。
class _RoseSectionHeader extends ConsumerWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  const _RoseSectionHeader({required this.title, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorTokensProvider);
    return Row(
      children: [
        Expanded(
          child: Text(title,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: colors.textMain)),
        ),
        if (actionLabel != null)
          GestureDetector(
            onTap: onAction,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Text(actionLabel!,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.primaryDark)),
            ),
          ),
      ],
    );
  }
}
