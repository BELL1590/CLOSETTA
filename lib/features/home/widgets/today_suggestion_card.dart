import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../domain/services/ai_output_validator.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';

/// ホームの「今日のコーデ」カード（Phase UI-1 §5）。
///
/// 生成・検証（登録済みアイテムのみ）・保存は既存のサービス/リポジトリを
/// そのまま使う。AI が未生成でも空枠で成立させ、落ちないようにする。
class TodaySuggestionCard extends ConsumerStatefulWidget {
  const TodaySuggestionCard({super.key});

  @override
  ConsumerState<TodaySuggestionCard> createState() =>
      _TodaySuggestionCardState();
}

class _TodaySuggestionCardState extends ConsumerState<TodaySuggestionCard> {
  /// AIコーデ提案に必要な最低アイテム数（AI画面と揃える）。
  static const int _minItems = 3;

  /// 表示する画像の枠数（提案が少なくても枠は崩さない）。
  static const int _slots = 3;

  bool _loading = false;
  bool _saving = false;

  void _snack(ScaffoldMessengerState messenger, String text,
      {int seconds = 4}) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(text),
        duration: Duration(seconds: seconds),
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _generate() async {
    if (_loading) return;
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final analytics = ref.read(analyticsServiceProvider);
    final service = ref.read(aiOutfitServiceProvider);

    final List<WardrobeItem> owned;
    try {
      owned = await container.read(allItemsProvider.future);
    } catch (_) {
      if (mounted) {
        _snack(messenger, 'アイテム一覧を取得できませんでした。通信状態を確認してもう一度お試しください。');
      }
      return;
    }
    if (!mounted) return;
    if (owned.length < _minItems) {
      _snack(
          messenger,
          'AIコーデを作るには、もう少しアイテム登録が必要です。\n'
          '現在${owned.length}件・あと${_minItems - owned.length}件。');
      return;
    }

    setState(() => _loading = true);
    analytics.log(AppEvents.aiOutfitButtonTapped,
        properties: {'scene': AppConstants.scenes.first});
    try {
      final raw = await service.generate(scene: AppConstants.scenes.first);
      if (!mounted) return;
      // 登録外 item_id をクライアント側でも除外（二重防御）。
      final ownedNow = await container.read(allItemsProvider.future);
      if (!mounted) return;
      final result = AiOutputValidator.filterOwnedItems(raw, ownedNow);
      invalidateAiCreditState(container);
      analytics.log(AppEvents.aiOutfitGenerated,
          properties: {'scene': AppConstants.scenes.first});
      container.read(homeSuggestionProvider.notifier).state = result;
    } on NotEnoughItemsError {
      if (mounted) _snack(messenger, 'AIコーデを作るには、もう少しアイテム登録が必要です。');
    } on AiTemporarilyUnavailableError {
      // AI 停止中。**消費していないので残高を更新しない**。
      // クレジット不足とは別の固定文言を出す（Phase OPS-6）。
      if (mounted) _snack(messenger, AiUserMessages.temporarilyUnavailable);
    } on InsufficientCreditError {
      if (mounted) {
        _snack(messenger, 'AIクレジットが不足しています。時間をおいてもう一度お試しください。');
      }
    } on AiTimeoutError {
      invalidateAiCreditState(container);
      if (mounted) {
        _snack(messenger, '${AiUserMessages.timeout}\nAIクレジットは返却されました。');
      }
    } on AiProviderError {
      // Provider / Model / HTTP ステータスは表示しない（固定文言のみ）。
      invalidateAiCreditState(container);
      if (mounted) {
        _snack(messenger, '${AiUserMessages.providerError}\nAIクレジットは返却されました。');
      }
    } on AiInvalidResponseError {
      invalidateAiCreditState(container);
      if (mounted) {
        _snack(messenger, 'AIコーデの作成に失敗しました。\nAIクレジットは返却されました。');
      }
    } catch (e) {
      invalidateAiCreditState(container);
      if (mounted) _snack(messenger, '生成に失敗しました: ${humanizeError(e)}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(AiOutfitResult result) async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repo = ref.read(outfitRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    try {
      final id =
          await repo.saveAiOutfit(result, scene: AppConstants.scenes.first);
      analytics.log(AppEvents.aiOutfitSaved);
      container.invalidate(outfitsProvider(true));
      if (!mounted) return;
      final itemIds = result.items.map((e) => e.itemId).toList();
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: const Text('コーデを保存しました'),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: '着用記録',
            onPressed: () => context.push(RouteNames.wearLog, extra: {
              'outfit_id': id,
              'item_ids': itemIds,
            }),
          ),
        ));
    } catch (e) {
      if (mounted) _snack(messenger, '保存に失敗しました: ${humanizeError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(homeSuggestionProvider);
    final items =
        ref.watch(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];
    final byId = {for (final i in items) i.id: i};
    final resolved = result == null
        ? const <({AiOutfitItem ai, WardrobeItem? item})>[]
        : [
            for (final ai in result.items) (ai: ai, item: byId[ai.itemId]),
          ];
    final reason = result == null
        ? ''
        : [result.weatherPoint, result.styleComment]
            .where((s) => s.isNotEmpty)
            .join('\n');

    return AppCard(
      padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  '今日のコーデ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
              ),
              SizedBox(width: 8),
              ClosettaChip(label: 'AI提案', icon: Icons.auto_awesome),
            ],
          ),
          const SizedBox(height: 14),
          _images(resolved),
          const SizedBox(height: 10),
          _names(resolved),
          const SizedBox(height: 12),
          Text(
            reason.isNotEmpty ? reason : '手持ちのアイテムから、今日の天気に合わせたコーデを提案します。',
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: ClosettaBrand.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          ClosettaPrimaryButton(
            label: result == null ? 'コーデを提案してもらう' : 'この提案を保存',
            icon: result == null ? Icons.auto_awesome : Icons.bookmark_outline,
            loading: result == null ? _loading : _saving,
            onPressed: result == null ? _generate : () => _save(result),
          ),
          const SizedBox(height: 8),
          Center(
            child: ClosettaSecondaryButton(
              label: '別の提案',
              expand: false,
              loading: _loading,
              onPressed: _generate,
            ),
          ),
        ],
      ),
    );
  }

  /// 提案アイテムの画像（提案が無い/画像が無い場合も枠を保つ）。
  Widget _images(List<({AiOutfitItem ai, WardrobeItem? item})> resolved) {
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 8.0;
      final width = (constraints.maxWidth - gap * (_slots - 1)) / _slots;
      final side = width.clamp(48.0, 140.0);
      return Row(
        children: [
          for (var i = 0; i < _slots; i++) ...[
            if (i > 0) const SizedBox(width: gap),
            Expanded(
              child: SizedBox(
                height: side,
                child: ClosettaItemThumbnail(
                  item: i < resolved.length ? resolved[i].item : null,
                  semanticLabel: i < resolved.length
                      ? resolved[i].item?.itemName
                      : 'アイテム未選択',
                ),
              ),
            ),
          ],
        ],
      );
    });
  }

  /// 提案アイテム名（長い名前でも省略して1行に収める）。
  Widget _names(List<({AiOutfitItem ai, WardrobeItem? item})> resolved) {
    return Row(
      children: [
        for (var i = 0; i < _slots; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Text(
              i < resolved.length ? (resolved[i].item?.itemName ?? '—') : '—',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: ClosettaBrand.textPrimary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
