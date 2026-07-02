import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../domain/services/ai_output_validator.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_chip.dart';
import '../../../shared/widgets/app_loading.dart';
import '../widgets/ai_outfit_result_card.dart';

/// AIOutfitScreen：シーン/気分/天気反映 → 提案 → 保存/もう1案/共有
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
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final analytics = ref.read(analyticsServiceProvider);
    final outfitService = ref.read(aiOutfitServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    analytics.log(AppEvents.aiOutfitButtonTapped, properties: {'scene': _scene});
    try {
      final raw = await outfitService.generate(
        scene: _scene,
        mood: _mood,
        weatherEnabled: _weatherEnabled,
      );
      if (!mounted) return;
      // 出力検証：登録外item_id除外・禁止表現/URL/EC・score範囲（§21.4）
      final owned = await container.read(allItemsProvider.future);
      if (!mounted) return;
      final result = AiOutputValidator.filterOwnedItems(raw, owned);
      final validation = AiOutputValidator.validateOutfit(result, owned);
      if (!validation.isValid) {
        debugPrint('[ai-outfit] 検証警告: ${validation.errors.join(", ")}');
      }
      analytics.log(AppEvents.aiOutfitGenerated,
          properties: {'scene': _scene, 'score': result.score});
      setState(() => _result = result);
    } on LimitReachedError catch (e) {
      analytics.log(AppEvents.aiOutfitLimitReached);
      if (mounted) context.push(RouteNames.paywall, extra: e.message);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('生成に失敗しました: ${humanizeError(e)}')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_result == null) return;
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final outfitRepo = ref.read(outfitRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final id = await outfitRepo.saveAiOutfit(_result!, scene: _scene);
      analytics.log(AppEvents.aiOutfitSaved);
      container.invalidate(outfitsProvider(true));
      if (!mounted) return;
      setState(() => _savedOutfitId = id);
      if (mounted) {
        final itemIds = _result!.items.map((e) => e.itemId).toList();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('コーデを保存しました'),
            action: SnackBarAction(
              label: '着用記録',
              onPressed: () => context.push(RouteNames.wearLog, extra: {
                'outfit_id': id,
                'item_ids': itemIds,
              }),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存に失敗しました: $e')));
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
          const SectionTitle('シーン'),
          SingleSelectChips(
            options: AppConstants.scenes,
            selected: _scene,
            onSelect: (v) => setState(() => _scene = v ?? _scene),
          ),
          const SizedBox(height: 16),
          const SectionTitle('気分（任意）'),
          SingleSelectChips(
            options: AppConstants.moods,
            selected: _mood,
            allowDeselect: true,
            onSelect: (v) => setState(() => _mood = v),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: AppColors.primary,
            title: const Text('天気を反映する'),
            subtitle: const Text('気温や降水確率に合わせて提案します'),
            value: _weatherEnabled,
            onChanged: (v) => setState(() => _weatherEnabled = v),
          ),
          const SizedBox(height: 8),
          if (_loading) const AppLoadingCard(message: 'AIがコーデを考えています...'),
          if (_result != null) AiOutfitResultCard(result: _result!),
          const SizedBox(height: 24),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: _result == null
            ? AppButton(
                label: 'コーデを提案してもらう',
                icon: Icons.auto_awesome,
                loading: _loading,
                onPressed: _generate,
              )
            : Row(
                children: [
                  Expanded(
                    child: AppOutlinedButton(
                      label: 'もう1案',
                      loading: _loading,
                      onPressed: _generate,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppOutlinedButton(label: '保存', onPressed: _save),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppButton(
                      label: '共有',
                      onPressed: () {
                        ref
                            .read(analyticsServiceProvider)
                            .log(AppEvents.aiOutfitShared);
                        context.push(RouteNames.shareCard, extra: {
                          'card_type': 'weather_outfit',
                          'source_id': _savedOutfitId,
                        });
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
