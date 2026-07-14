import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/env.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../data/models/share_card_payload.dart';
import '../../share_card/share_card_sheet.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../data/models/ai_suggestion.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../domain/services/ai_output_validator.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_chip.dart';
import '../../../shared/widgets/app_loading.dart';
import '../widgets/ai_outfit_result_card.dart';
import '../widgets/rose_ai_outfit_result.dart';

/// AIOutfitScreen：シーン/気分/天気反映 → 提案 → 保存/もう1案/共有
class AiOutfitScreen extends ConsumerStatefulWidget {
  const AiOutfitScreen({super.key});

  @override
  ConsumerState<AiOutfitScreen> createState() => _AiOutfitScreenState();
}

class _AiOutfitScreenState extends ConsumerState<AiOutfitScreen> {
  /// AIコーデ提案に必要な最低アイテム数（§3-5）。
  static const int _minItems = 3;

  String _scene = AppConstants.scenes.first;
  String? _mood;
  bool _weatherEnabled = true;
  final _note = TextEditingController();

  bool _loading = false;
  AiOutfitResult? _result;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// SnackBar を短時間・重複なしで表示する（Hotfix: 通知残留・重なり防止）。
  /// 既存の通知を消してから表示し、`duration` で自動消滅させる。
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
    // 生成ボタンは AppButton(loading: _loading) のため、_loading 中のみ disabled。
    if (_loading) {
      debugPrint('[ai-outfit-ui] 生成中のため押下を無視（loading disabled）');
      return;
    }
    debugPrint('[ai-outfit-ui] 生成ボタン押下 scene=$_scene mood=$_mood '
        'useMock=${Env.useMock}');

    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final analytics = ref.read(analyticsServiceProvider);
    final outfitService = ref.read(aiOutfitServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);

    // アイテム不足の事前チェック（クレジットを消費しない・§3-5）。
    // 取得失敗で無音のまま止まらないよう、ここも try/catch してログを出す。
    final List<WardrobeItem> owned;
    try {
      owned = await container.read(allItemsProvider.future);
    } catch (e, st) {
      debugPrint('[ai-outfit-ui] アイテム一覧の取得に失敗（事前チェック中断）: $e');
      debugPrint('$st');
      if (mounted) {
        _snack(messenger, 'アイテム一覧を取得できませんでした。通信状態を確認してもう一度お試しください。');
      }
      return;
    }
    if (!mounted) return;
    debugPrint(
        '[ai-outfit-ui] 手持ちアイテム ${owned.length}件（必要$_minItems件）');
    if (owned.length < _minItems) {
      debugPrint('[ai-outfit-ui] アイテム不足のため生成中止（クレジット消費なし）: '
          '現在${owned.length}件 / 必要$_minItems件');
      _snack(
          messenger,
          'AIコーデを作るには、もう少しアイテム登録が必要です。\n'
          '現在${owned.length}件・あと${_minItems - owned.length}件。'
          'トップス・ボトムス・靴などを登録してからお試しください。');
      return;
    }

    setState(() {
      _loading = true;
      _result = null;
    });
    analytics.log(AppEvents.aiOutfitButtonTapped, properties: {'scene': _scene});
    final note = _note.text.trim();
    try {
      final raw = await outfitService.generate(
        scene: _scene,
        note: note.isEmpty ? null : note,
        mood: _mood,
        weatherEnabled: _weatherEnabled,
      );
      if (!mounted) return;
      // クライアント側でも登録外item_idを再検証・除外（二重防御・§8-2）
      final ownedNow = await container.read(allItemsProvider.future);
      if (!mounted) return;
      final result = AiOutputValidator.filterOwnedItems(raw, ownedNow);
      final validation = AiOutputValidator.validateOutfit(result, ownedNow);
      if (!validation.isValid) {
        debugPrint('[ai-outfit] 検証警告: ${validation.errors.join(", ")}');
      }
      // 生成成功 → AIクレジット残高を更新（AI n回表示に反映）
      invalidateAiCreditState(container);
      analytics.log(AppEvents.aiOutfitGenerated,
          properties: {'scene': _scene, 'score': result.score});
      setState(() => _result = result);
      // 成功通知は短時間で自動消滅（2秒・重複なし）。
      if (mounted) _snack(messenger, 'AIコーデを作成しました', seconds: 2);
    } on NotEnoughItemsError catch (e) {
      debugPrint('[ai-outfit-ui] サーバー側アイテム不足: ${e.message}');
      if (mounted) {
        _snack(
            messenger,
            'AIコーデを作るには、もう少しアイテム登録が必要です。\n'
            'トップス・ボトムス・靴などを登録してからお試しください。');
      }
    } on InsufficientCreditError catch (e) {
      // 残高不足（消費されていない）。簡易案内（本格Paywallは別Phase・§3-4）。
      final balance = container.read(creditBalanceProvider).valueOrNull;
      debugPrint('[ai-outfit-ui] クレジット不足: ${e.message} '
          '現在残高=${balance?.total ?? '不明'}');
      if (mounted) {
        _snack(
            messenger,
            'AIクレジットが不足しています'
            '${balance != null ? '（残り${balance.total}回）' : ''}。\n'
            'リワードで回復するか、今後追加予定のプランをご利用ください。');
      }
    } on AiProviderError catch (e) {
      // プロバイダー障害（モデル404等）。サーバー側で返却済み → 残高表示を更新
      debugPrint('[ai-outfit-ui] AIプロバイダーエラー（クレジット返却済み）: '
          '${e.message} reason=${e.reason}');
      invalidateAiCreditState(container);
      if (mounted) {
        _snack(
            messenger,
            'AIプロバイダーに接続できませんでした。\n'
            'AIクレジットは返却されました。時間をおいてもう一度お試しください。');
      }
    } on AiInvalidResponseError catch (e) {
      // サーバー側で返却済み → 残高表示を更新
      debugPrint('[ai-outfit-ui] AI応答不正（クレジット返却済み）: ${e.message}');
      invalidateAiCreditState(container);
      if (mounted) {
        _snack(
            messenger,
            'AIコーデの作成に失敗しました。\n'
            'AIクレジットは返却されました。時間をおいてもう一度お試しください。');
      }
    } catch (e, st) {
      // 通信失敗等。返却状況は不明なので残高を再取得して案内。
      debugPrint('[ai-outfit-ui] 生成失敗（想定外）: $e');
      debugPrint('$st');
      invalidateAiCreditState(container);
      if (mounted) {
        _snack(messenger, '生成に失敗しました: ${humanizeError(e)}');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 提案結果を実データの共有カードとして共有する（Phase 5.36）。
  void _shareOutfit() {
    final result = _result;
    if (result == null) return;
    ref.read(analyticsServiceProvider).log(AppEvents.aiOutfitShared);
    final all =
        ref.read(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];
    final byId = {for (final i in all) i.id: i};
    final items = result.items
        .map((it) => byId[it.itemId])
        .whereType<WardrobeItem>()
        .toList();
    showShareCardSheet(
      context,
      ref,
      ShareCardPayload.fromOutfit(
        title: result.outfitTitle.isNotEmpty ? result.outfitTitle : '今日のコーデ',
        items: items,
        weatherLabel:
            result.weatherSummary.isEmpty ? null : result.weatherSummary,
      ),
    );
  }

  Future<void> _save() async {
    if (_result == null) return;
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final outfitRepo = ref.read(outfitRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await outfitRepo.saveAiOutfit(_result!, scene: _scene);
      analytics.log(AppEvents.aiOutfitSaved);
      container.invalidate(outfitsProvider(true));
      if (!mounted) return;
      if (mounted) {
        final itemIds = _result!.items.map((e) => e.itemId).toList();
        // 既存通知を消してから表示（重なり防止）。操作用アクション付きのため 4 秒。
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
      }
    } catch (e) {
      if (mounted) {
        _snack(messenger, '保存に失敗しました: $e');
      }
    }
  }

  bool get _isRose =>
      ref.watch(designThemeProvider) == AppDesignTheme.closettaRose;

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
          const SectionTitle('メモ（任意）'),
          TextField(
            controller: _note,
            maxLength: 200,
            decoration: const InputDecoration(
              hintText: '例：今日は外出が多い',
              counterText: '',
            ),
          ),
          const SizedBox(height: 8),
          if (_loading)
            AppLoadingCard(
                message: _isRose
                    ? '手持ちの服からコーデを考えています\n天気とシーンを確認中'
                    : 'AIが今日のコーデを考えています...\n天気と登録アイテムをもとに提案しています'),
          if (_result != null)
            // CLOSETTA Rose 選択時のみ Rose 結果ビュー（Phase UI-5）。
            // 生成・クレジット・検証・保存・共有ロジックは共有し、表示のみ変える。
            _isRose
                ? RoseAiOutfitResultView(result: _result!, scene: _scene)
                : AiOutfitResultCard(result: _result!),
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
                      label: _isRose ? '別のコーデを見る' : 'もう1案',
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
                      onPressed: _shareOutfit,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
