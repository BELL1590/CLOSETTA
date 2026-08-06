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
import '../../../data/models/share_card_payload.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../data/models/weather_context.dart';
import '../../../domain/services/ai_output_validator.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../home/widgets/ai_credit_chip.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../../share_card/share_card_sheet.dart';
import '../widgets/ai_outfit_result_card.dart';

/// 画面内に表示する安全なエラー種別（ユーザー向け文言のみ・§17）。
enum AiOutfitErrorKind {
  notEnoughItems,
  insufficientCredit,

  /// AI 一時停止（Kill Switch / Runtime Config 取得失敗・Phase OPS-6）。
  /// **クレジット不足とは別扱い**にする（Paywall へ誘導しない）。
  temporarilyUnavailable,
  provider,
  timeout,
  invalidResponse,
  unexpected,
}

/// AiOutfitScreen（Phase UI-4 Part B/C）。
///
/// 条件入力 → 生成 → 結果（保存 / 別の提案 / 共有）。
/// 生成・検証・クレジット処理は既存サービスをそのまま使う。
class AiOutfitScreen extends ConsumerStatefulWidget {
  const AiOutfitScreen({super.key});

  @override
  ConsumerState<AiOutfitScreen> createState() => _AiOutfitScreenState();
}

class _AiOutfitScreenState extends ConsumerState<AiOutfitScreen> {
  /// AIコーデ提案に必要な最低アイテム数。
  static const int minItems = 3;

  String _scene = AppConstants.scenes.first;
  String? _mood;
  bool _weatherEnabled = true;
  final _note = TextEditingController();

  bool _loading = false;
  bool _saving = false;
  AiOutfitResult? _result;

  /// 保存済みコーデのID（重複保存の防止・別提案でリセット）。
  String? _savedOutfitId;

  /// 画面内に表示するエラー（SnackBar だけだと見逃すため）。
  AiOutfitErrorKind? _errorKind;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// SnackBar を短時間・重複なしで表示する。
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

  // ---- 生成 ----

  Future<void> _generate() async {
    if (_loading) return;

    // await 前に依存を退避（await 後は ref を触らない）
    final analytics = ref.read(analyticsServiceProvider);
    final outfitService = ref.read(aiOutfitServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);

    // アイテム不足の事前チェック（クレジットを消費しない）。
    final List<WardrobeItem> owned;
    try {
      owned = await container.read(allItemsProvider.future);
    } catch (e) {
      debugPrint('[ai-outfit-ui] アイテム一覧の取得に失敗 type=${e.runtimeType}');
      if (mounted) {
        _snack(messenger, 'アイテム一覧を取得できませんでした。通信状態を確認して、もう一度お試しください。');
      }
      return;
    }
    if (!mounted) return;
    if (owned.length < minItems) {
      setState(() => _errorKind = AiOutfitErrorKind.notEnoughItems);
      return;
    }

    setState(() {
      _loading = true;
      _result = null;
      _savedOutfitId = null;
      _errorKind = null;
    });
    analytics.log(AppEvents.aiOutfitButtonTapped, properties: {
      'scene': _scene,
      'weather_enabled': _weatherEnabled,
      'has_mood': _mood != null,
    });
    final note = _note.text.trim();
    try {
      final raw = await outfitService.generate(
        scene: _scene,
        note: note.isEmpty ? null : note,
        mood: _mood,
        weatherEnabled: _weatherEnabled,
      );
      if (!mounted) return;
      // クライアント側でも登録外item_idを再検証・除外（二重防御）
      final ownedNow = await container.read(allItemsProvider.future);
      if (!mounted) return;
      final result = AiOutputValidator.filterOwnedItems(raw, ownedNow);
      final validation = AiOutputValidator.validateOutfit(result, ownedNow);
      if (!validation.isValid) {
        debugPrint('[ai-outfit] 検証警告: ${validation.errors.length}件');
      }
      // 生成成功 → AIクレジット残高を更新
      invalidateAiCreditState(container);
      analytics.log(AppEvents.aiOutfitGenerated, properties: {
        'scene': _scene,
        'item_count': result.items.length,
      });
      setState(() => _result = result);
      if (mounted) _snack(messenger, 'AIコーデを作成しました', seconds: 2);
    } on NotEnoughItemsError catch (e) {
      debugPrint('[ai-outfit-ui] サーバー側アイテム不足 type=${e.runtimeType}');
      if (mounted) {
        setState(() => _errorKind = AiOutfitErrorKind.notEnoughItems);
      }
    } on AiTemporarilyUnavailableError catch (e) {
      // AI 停止中。**消費されていないので残高を減らさない**。
      // クレジット不足として扱わず、Paywall へも誘導しない（Phase OPS-6）。
      debugPrint('[ai-outfit-ui] AI一時停止 type=${e.runtimeType}');
      if (mounted) {
        setState(() => _errorKind = AiOutfitErrorKind.temporarilyUnavailable);
      }
    } on InsufficientCreditError catch (e) {
      // 残高不足（消費されていない）。
      debugPrint('[ai-outfit-ui] クレジット不足 type=${e.runtimeType}');
      if (mounted) {
        setState(() => _errorKind = AiOutfitErrorKind.insufficientCredit);
      }
    } on AiTimeoutError catch (e) {
      // タイムアウト。サーバー側で返却済み → 残高表示を更新。
      debugPrint('[ai-outfit-ui] AIタイムアウト（返却済み） type=${e.runtimeType}');
      invalidateAiCreditState(container);
      if (mounted) setState(() => _errorKind = AiOutfitErrorKind.timeout);
    } on AiProviderError catch (e) {
      // プロバイダー障害。サーバー側で返却済み → 残高表示を更新。
      // reason は **debugPrint のみ**。UI には Provider / Model / Status を出さない。
      debugPrint('[ai-outfit-ui] AIプロバイダーエラー（返却済み） '
          'type=${e.runtimeType} reason=${e.reason} scene=$_scene');
      invalidateAiCreditState(container);
      if (mounted) setState(() => _errorKind = AiOutfitErrorKind.provider);
    } on AiInvalidResponseError catch (e) {
      // サーバー側で返却済み。
      debugPrint('[ai-outfit-ui] AI応答不正（返却済み） type=${e.runtimeType}');
      invalidateAiCreditState(container);
      if (mounted) {
        setState(() => _errorKind = AiOutfitErrorKind.invalidResponse);
      }
    } catch (e) {
      // 通信失敗等。返却状況は不明なので「返却済み」と断定しない。
      debugPrint('[ai-outfit-ui] 生成失敗（想定外） type=${e.runtimeType} '
          'scene=$_scene');
      invalidateAiCreditState(container);
      if (mounted) setState(() => _errorKind = AiOutfitErrorKind.unexpected);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ---- 保存・共有 ----

  Future<void> _save() async {
    final result = _result;
    if (result == null || _saving) return;
    // 保存済みの結果は連打しても重複保存しない。
    if (_savedOutfitId != null) return;

    setState(() => _saving = true);
    // await 前に依存を退避
    final outfitRepo = ref.read(outfitRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await outfitRepo.saveAiOutfit(result, scene: _scene);
      analytics.log(AppEvents.aiOutfitSaved);
      container.invalidate(outfitsProvider(true));
      if (!mounted) return;
      setState(() => _savedOutfitId = id);
      final itemIds = result.items.map((e) => e.itemId).toList();
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: const Text('コーデを保存しました'),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: '着用を記録',
            onPressed: () => context.push(RouteNames.wearLog, extra: {
              'outfit_id': id,
              'item_ids': itemIds,
            }),
          ),
        ));
    } catch (e) {
      debugPrint('[ai-outfit-ui] 保存失敗 type=${e.runtimeType}');
      if (mounted) {
        _snack(messenger, 'コーデを保存できませんでした。通信状態を確認して、もう一度お試しください。');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 提案結果を実データの共有カードとして共有する。
  void _shareOutfit() {
    final result = _result;
    if (result == null) return;
    final all =
        ref.read(allItemsProvider).valueOrNull ?? const <WardrobeItem>[];
    final byId = {for (final i in all) i.id: i};
    final items = result.items
        .map((it) => byId[it.itemId])
        .whereType<WardrobeItem>()
        .toList();
    if (items.isEmpty) {
      _snack(ScaffoldMessenger.of(context), '共有できるアイテムがありませんでした。');
      return;
    }
    ref.read(analyticsServiceProvider).log(AppEvents.aiOutfitShared);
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

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    const tokens = DesignTokens.brand;
    final itemsAsync = ref.watch(allItemsProvider);
    final owned = itemsAsync.valueOrNull;
    final itemCount = owned?.length ?? 0;
    // 取得失敗・未取得のときは「生成可能」と決めつけない。
    final itemsReady = owned != null;
    final enoughItems = itemsReady && itemCount >= minItems;
    final result = _result;

    return PopScope(
      // 生成中の戻る事故を防ぐ（通信キャンセル機能は新設しない）。
      canPop: !_loading && !_saving,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        bottomNavigationBar: result == null
            ? ClosettaFormBottomBar(
                label: 'AIでコーデを提案',
                semanticsLabel: '選択した条件でAIコーデを作る',
                loading: _loading,
                stageMessage: 'AIがコーデを考えています',
                onPressed: enoughItems ? _generate : null,
              )
            : _resultActions(),
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClosettaScreenHeader(
                title: 'AIコーデ',
                onBack: (_loading || _saving) ? null : () => context.pop(),
                trailing: const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: AiCreditChip(),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                      tokens.screenPadding, 4, tokens.screenPadding, 24),
                  children: [
                    const Text(
                      '手持ちのアイテムからコーデを提案します',
                      style: TextStyle(
                          fontSize: 12, color: ClosettaBrand.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    if (_errorKind != null) ...[
                      _errorCard(_errorKind!),
                      SizedBox(height: tokens.sectionGap),
                    ],
                    // アイテム不足の事前表示（§10）
                    if (itemsReady && !enoughItems) ...[
                      _shortageCard(itemCount),
                      SizedBox(height: tokens.sectionGap),
                    ] else if (!itemsReady && itemsAsync.hasError) ...[
                      _itemsErrorCard(),
                      SizedBox(height: tokens.sectionGap),
                    ],
                    if (_loading) ...[
                      _generatingCard(),
                      SizedBox(height: tokens.sectionGap),
                    ],
                    if (result != null) ...[
                      AiOutfitResultCard(result: result),
                      SizedBox(height: tokens.sectionGap),
                      // 結果表示後、条件入力は優先度を下げて折りたたむ。
                      _conditionsSummary(),
                    ] else
                      _conditionsForm(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 生成前の条件入力（天気・シーン・気分・追加リクエスト）。
  Widget _conditionsForm() {
    const tokens = DesignTokens.brand;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _weatherCard(),
        SizedBox(height: tokens.sectionGap),
        ItemFormSection(
          title: 'どんな予定？',
          description: '今日のシーンを選んでください',
          child: ClosettaOptionChips(
            options: AppConstants.scenes,
            isSelected: (o) => _scene == o,
            onTap: _loading ? (_) {} : (o) => setState(() => _scene = o),
          ),
        ),
        SizedBox(height: tokens.sectionGap),
        ItemFormSection(
          title: '気分（任意）',
          child: ClosettaOptionChips(
            options: AppConstants.moods,
            isSelected: (o) => _mood == o,
            onTap: _loading
                ? (_) {}
                : (o) => setState(() => _mood = _mood == o ? null : o),
          ),
        ),
        SizedBox(height: tokens.sectionGap),
        ItemFormSection(
          title: '追加リクエスト',
          child: TextField(
            controller: _note,
            maxLength: 200,
            maxLines: 3,
            enabled: !_loading,
            decoration: const InputDecoration(
              hintText: '例：たくさん歩くので動きやすくしたい',
              counterText: '',
            ),
          ),
        ),
      ],
    );
  }

  /// 結果表示後の条件サマリ（優先度を下げる）。
  Widget _conditionsSummary() {
    return AppCard(
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 8),
          title: const Text(
            '条件を変えて作り直す',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          subtitle: Text(
            [
              _scene,
              if (_mood != null) _mood!,
              _weatherEnabled ? '天気を反映' : '天気なし',
            ].join('・'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 11, color: ClosettaBrand.textSecondary),
          ),
          children: [_conditionsForm()],
        ),
      ),
    );
  }

  /// 今日の天気カード（§11）。新しい天気APIは呼ばない。
  Widget _weatherCard() {
    final weather = ref.watch(todayWeatherProvider).valueOrNull;
    final summary = weatherSummaryOf(weather);

    return AppCard(
      child: Row(
        children: [
          Icon(
            weather == null
                ? Icons.cloud_off_outlined
                : Icons.wb_sunny_outlined,
            size: 20,
            color: ClosettaBrand.weatherAccent,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '今日の天気を反映',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, color: ClosettaBrand.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label: _weatherEnabled ? '天気を反映する、オン' : '天気を反映する、オフ',
            child: Switch(
              value: _weatherEnabled,
              onChanged:
                  _loading ? null : (v) => setState(() => _weatherEnabled = v),
            ),
          ),
        ],
      ),
    );
  }

  /// 天気の要約文（位置情報・住所は出さない）。
  static String weatherSummaryOf(WeatherContext? w) {
    if (w == null) return '天気情報を取得できませんでした';
    final parts = <String>[
      if (w.conditionText != null && w.conditionText!.isNotEmpty)
        w.conditionText!,
      if (w.tempC != null) '${w.tempC!.round()}℃',
      if (w.dailyChanceOfRain != null) '降水確率${w.dailyChanceOfRain}%',
    ];
    return parts.isEmpty ? '天気情報を取得できませんでした' : parts.join('・');
  }

  /// アイテム追加へ遷移し、戻ったらアイテム数を再確認する。
  Future<void> _openItemForm() async {
    final container = ProviderScope.containerOf(context, listen: false);
    await context.push(RouteNames.itemForm);
    invalidateWardrobe(container);
  }

  /// アイテム不足の事前案内（§10）。
  Widget _shortageCard(int count) {
    final need = minItems - count;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'AIコーデには3点以上の登録が必要です',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '現在$count点・あと$need点登録すると使えます',
            style: const TextStyle(
                fontSize: 12, color: ClosettaBrand.textSecondary),
          ),
          const SizedBox(height: 16),
          ClosettaSecondaryButton(
            label: 'アイテムを追加',
            icon: Icons.add,
            onPressed: _openItemForm,
          ),
        ],
      ),
    );
  }

  /// アイテム一覧の取得に失敗したときの案内（生成可能と決めつけない）。
  Widget _itemsErrorCard() {
    return AppCard(
      child: ClosettaEmptyState(
        icon: Icons.cloud_off_outlined,
        message: 'アイテムを読み込めませんでした',
        description: '通信状態を確認して、もう一度お試しください。',
        actionLabel: '再読み込み',
        onAction: () => ref.invalidate(allItemsProvider),
      ),
    );
  }

  /// 生成中の表示（§16）。進捗率や所要時間は断定しない。
  Widget _generatingCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'AIがコーデを考えています',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '手持ちの服と選んだ条件を確認しています…',
            style: TextStyle(fontSize: 12, color: ClosettaBrand.textSecondary),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, constraints) {
            const gap = 8.0;
            final w = (constraints.maxWidth - gap * 2) / 3;
            return Row(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: gap),
                  Expanded(
                    child: SizedBox(
                      height: w / (4 / 5),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ClosettaBrand.secondarySurface,
                          borderRadius:
                              BorderRadius.circular(DesignTokens.chipRadius),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          }),
        ],
      ),
    );
  }

  /// 種類別のエラーカード（§17）。技術的な詳細は出さない。
  Widget _errorCard(AiOutfitErrorKind kind) {
    final (title, body) = switch (kind) {
      AiOutfitErrorKind.notEnoughItems => (
          'アイテムが足りません',
          'トップス・ボトムス・靴などを登録してからお試しください。'
        ),
      AiOutfitErrorKind.insufficientCredit => (
          'AIコーデの残り回数がありません',
          '時間をおいて、もう一度お試しください。'
        ),
      // AI 停止中。**残り回数がない、とは言わない**（消費していないため）。
      AiOutfitErrorKind.temporarilyUnavailable => (
          'AI機能を一時的に利用できません',
          '${AiUserMessages.temporarilyUnavailable}\n'
              'アイテムの登録・編集・着用記録はそのままご利用いただけます。'
        ),
      AiOutfitErrorKind.provider => (
          'コーデを作成できませんでした',
          '${AiUserMessages.providerError}\nAIクレジットは返却されています。'
        ),
      AiOutfitErrorKind.timeout => (
          'AI処理に時間がかかっています',
          '${AiUserMessages.timeout}\nAIクレジットは返却されています。'
        ),
      AiOutfitErrorKind.invalidResponse => (
          'コーデを作成できませんでした',
          'AIクレジットは返却されています。もう一度お試しください。'
        ),
      // 返却状況が不明なケースでは「返却済み」と断定しない。
      AiOutfitErrorKind.unexpected => (
          'コーデを作成できませんでした',
          '通信状態を確認して、もう一度お試しください。'
        ),
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: ClosettaBrand.primarySoft,
        borderRadius: BorderRadius.circular(DesignTokens.brand.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
                fontSize: 12, height: 1.5, color: ClosettaBrand.textSecondary),
          ),
          const SizedBox(height: 16),
          if (kind == AiOutfitErrorKind.notEnoughItems)
            ClosettaSecondaryButton(
              label: 'アイテムを追加',
              icon: Icons.add,
              onPressed: _openItemForm,
            )
          else
            ClosettaSecondaryButton(
              label: 'もう一度試す',
              icon: Icons.refresh,
              loading: _loading,
              onPressed: _generate,
            ),
        ],
      ),
    );
  }

  /// 結果表示中の操作（§21）。横3分割にしない。
  Widget _resultActions() {
    final saved = _savedOutfitId != null;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: ClosettaBrand.surface,
        border: Border(top: BorderSide(color: ClosettaBrand.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 12, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClosettaPrimaryButton(
                label: saved ? '保存済み' : 'このコーデを保存',
                icon: saved ? Icons.check : Icons.bookmark_outline,
                loading: _saving,
                onPressed: saved ? null : _save,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ClosettaSecondaryButton(
                      label: '別の提案',
                      icon: Icons.refresh,
                      loading: _loading,
                      onPressed: _generate,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _shareOutfit,
                      icon: const Icon(Icons.ios_share, size: 16),
                      label: const Text('共有する',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
