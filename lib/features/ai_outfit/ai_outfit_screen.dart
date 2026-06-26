import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/ai_outfit_result.dart';
import '../../data/models/wardrobe_item.dart';
import '../../data/repositories/ai_repository.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/item_thumbnail.dart';
import '../../shared/widgets/loading_skeleton.dart';
import '../../shared/widgets/section_card.dart';

/// AIOutfitScreen（仕様書 6.10 / 5.2）
class AiOutfitScreen extends ConsumerStatefulWidget {
  const AiOutfitScreen({super.key});

  @override
  ConsumerState<AiOutfitScreen> createState() => _AiOutfitScreenState();
}

class _AiOutfitScreenState extends ConsumerState<AiOutfitScreen> {
  String _scene = AppConstants.scenes.first;
  String? _mood;
  bool _weatherEnabled = true;

  bool _loading = false;
  AiOutfitResult? _result;
  String? _savedOutfitId;

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _result = null;
      _savedOutfitId = null;
    });
    await AnalyticsService.log(AnalyticsEvents.aiOutfitButtonTapped,
        properties: {'scene': _scene});
    try {
      final result = await ref.read(aiRepositoryProvider).generateOutfit(
            scene: _scene,
            mood: _mood,
            weatherEnabled: _weatherEnabled,
          );
      await AnalyticsService.log(AnalyticsEvents.aiOutfitGenerated,
          properties: {'scene': _scene, 'score': result.score});
      setState(() => _result = result);
    } on LimitReachedException catch (e) {
      await AnalyticsService.log(AnalyticsEvents.aiOutfitLimitReached);
      if (mounted) {
        context.push(AppRoutes.paywall, extra: e.message);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('生成に失敗しました: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_result == null) return;
    try {
      final id = await ref
          .read(outfitRepositoryProvider)
          .saveAiOutfit(_result!, scene: _scene);
      await AnalyticsService.log(AnalyticsEvents.aiOutfitSaved);
      setState(() => _savedOutfitId = id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('コーデを保存しました')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存に失敗しました: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('今日のAIコーデ')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 入力
          const SectionTitle('シーン'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppConstants.scenes.map((s) {
              return ChoiceChip(
                label: Text(s),
                selected: _scene == s,
                onSelected: (_) => setState(() => _scene = s),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          const SectionTitle('気分（任意）'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppConstants.moods.map((m) {
              return ChoiceChip(
                label: Text(m),
                selected: _mood == m,
                onSelected: (sel) => setState(() => _mood = sel ? m : null),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeColor: AppColors.primary,
            title: const Text('天気を反映する'),
            subtitle: const Text('気温や降水確率に合わせて提案します'),
            value: _weatherEnabled,
            onChanged: (v) => setState(() => _weatherEnabled = v),
          ),
          const SizedBox(height: 8),

          if (_loading) const LoadingCard(message: 'AIがコーデを考えています...'),
          if (_result != null) _ResultView(result: _result!),

          const SizedBox(height: 24),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: _result == null
            ? ElevatedButton.icon(
                onPressed: _loading ? null : _generate,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('コーデを提案してもらう'),
              )
            : Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _loading ? null : _generate,
                      child: const Text('もう1案'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _save,
                      child: const Text('保存'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        AnalyticsService.log(AnalyticsEvents.aiOutfitShared);
                        context.push(AppRoutes.shareCard, extra: {
                          'card_type': 'weather_outfit',
                          'source_id': _savedOutfitId,
                        });
                      },
                      child: const Text('共有'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// 結果表示（登録済みアイテムだけを表示）
class _ResultView extends ConsumerWidget {
  final AiOutfitResult result;
  const _ResultView({required this.result});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemsAsync = ref.watch(allWardrobeItemsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(result.outfitTitle,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('スコア ${result.score}',
                        style: const TextStyle(
                            color: AppColors.success,
                            fontWeight: FontWeight.w700,
                            fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 使用アイテム（登録済みのみ・存在しないidは表示しない）
              itemsAsync.maybeWhen(
                data: (items) {
                  final map = {for (final i in items) i.id: i};
                  final used = result.items
                      .map((r) => (r, map[r.itemId]))
                      .where((e) => e.$2 != null)
                      .toList();
                  if (used.isEmpty) {
                    return const Text('表示できる登録アイテムがありませんでした。',
                        style: TextStyle(color: AppColors.textSub));
                  }
                  return Column(
                    children: used.map((e) {
                      final WardrobeItem item = e.$2!;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 56,
                              height: 56,
                              child: ItemThumbnail(
                                  imageUrl: item.imageUrl,
                                  category: item.mainCategory),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      '${item.itemName ?? item.mainCategory}'
                                      '${e.$1.role.isNotEmpty ? '（${e.$1.role}）' : ''}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  if (e.$1.reason.isNotEmpty)
                                    Text(e.$1.reason,
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textSub)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
                orElse: () => const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (result.weatherPoint.isNotEmpty)
          _note(Icons.umbrella_outlined, '天気ポイント', result.weatherPoint),
        if (result.styleComment.isNotEmpty)
          _note(Icons.favorite_outline, 'スタイルコメント', result.styleComment),
        if (result.caution.isNotEmpty)
          _note(Icons.info_outline, '注意点', result.caution),
      ],
    );
  }

  Widget _note(IconData icon, String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SectionCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.primaryDark),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(body,
                      style: const TextStyle(
                          fontSize: 13, height: 1.5, color: AppColors.textMain)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
