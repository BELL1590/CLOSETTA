import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/location_picker.dart';
import '../../item_form/widgets/item_form_parts.dart';

/// OnboardingScreen（Phase UI-9 §10）：目的 → 好きなスタイル → よく使うシーン → 地域。
///
/// 固定ブランド。旧 AppBar・AppColors・旧 AppButton は使わない。
/// 目的・スタイル・シーンの**複数選択は維持する**
/// （テーマ・配色の複数デザイン機能とは別物）。
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  static const nextButtonKey = Key('onboardingNext');
  static const backButtonKey = Key('onboardingBack');
  static const progressKey = Key('onboardingProgress');

  /// ステップ数（1..4）。
  static const int stepCount = 4;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _page = 0;

  final Set<String> _purposes = {};
  final Set<String> _styles = {};
  final Set<String> _scenes = {};
  String? _prefecture;
  String? _city;
  bool _saving = false;

  /// 地域は都道府県・市区町村の両方が必須（§12）。
  bool get _canFinish => _prefecture != null && _city != null;

  bool get _isLastPage => _page == OnboardingScreen.stepCount - 1;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsServiceProvider).log(AppEvents.onboardingStarted);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_saving) return;
    if (!_isLastPage) {
      _pageCtrl.nextPage(
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      return;
    }
    _finish();
  }

  void _back() {
    if (_saving || _page == 0) return;
    _pageCtrl.previousPage(
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _finish() async {
    if (_saving) return;
    if (_prefecture == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('都道府県を選択してください')),
      );
      return;
    }
    if (_city == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('市区町村を選択してください')),
      );
      return;
    }
    setState(() => _saving = true);
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final userRepo = ref.read(userRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final city = _city;
    try {
      // public.users が無ければ作成（Dashboard作成/旧ユーザー対応・初期化は一本化）
      await userRepo.ensureCurrentUserProfile();
      await userRepo.saveOnboarding(
        usagePurposes: _purposes.toList(),
        stylePreferences: _styles.toList(),
        frequentScenes: _scenes.toList(),
      );
      // 天気取得用に user_locations（緯度経度）も保存
      await userRepo.saveLocation(prefecture: _prefecture!, city: city);
      // 地域名は個人の居住地に近い情報のため analytics へ送らない（§14）。
      analytics.log(AppEvents.locationSet, properties: {'has_location': true});
      // public.users に地域を保存し onboarding_completed=true
      await userRepo.saveRegionAndComplete(
          prefecture: _prefecture!, city: city);
      analytics.log(AppEvents.onboardingCompleted);
      container.invalidate(currentProfileProvider);
      // 認証状態を再判定 → redirect が Home へ遷移させる（この後 ref は触らない）
      await authController.refresh();
    } catch (e) {
      // 例外全文・stack trace・地域名はログにも画面にも出さない（§14）。
      // Home へは逃がさず、この画面で再試行できるようにする。
      debugPrint('[onboarding] save failed type=${e.runtimeType}');
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('設定を保存できませんでした。通信状態を確認して、もう一度お試しください。'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 保存中は戻る操作で中断させない（§13）。
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        body: SafeArea(
          child: Column(
            children: [
              _header(),
              Expanded(
                child: PageView(
                  controller: _pageCtrl,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [
                    _chipPage('CLOSETTAで叶えたいことは？', AppConstants.usagePurposes,
                        _purposes),
                    _chipPage(
                        '好きなスタイルは？', AppConstants.stylePreferences, _styles),
                    _chipPage('よく使うシーンは？', AppConstants.scenes, _scenes),
                    _locationPage(),
                  ],
                ),
              ),
              ClosettaFormBottomBar(
                key: OnboardingScreen.nextButtonKey,
                label: _isLastPage ? 'CLOSETTAをはじめる' : '次へ',
                loading: _saving,
                // 地域ページ（最終）は都道府県+市区町村の両方選択で有効
                onPressed: (_isLastPage && !_canFinish) ? null : _next,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 背景と地続きのヘッダー（1 / 4 と進捗）。2ページ目以降だけ戻るを出す。
  Widget _header() {
    final step = _page + 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // 1ページ目は戻るを出さない（幅は揃える）。
              SizedBox(
                width: 48,
                height: 48,
                child: _page > 0
                    ? IconButton(
                        key: OnboardingScreen.backButtonKey,
                        onPressed: _saving ? null : _back,
                        icon: const Icon(Icons.arrow_back),
                        color: ClosettaBrand.textPrimary,
                        tooltip: '前へ戻る',
                      )
                    : null,
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  label: '${OnboardingScreen.stepCount}ステップ中 $step ステップ目',
                  child: Text(
                    '$step / ${OnboardingScreen.stepCount}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                key: OnboardingScreen.progressKey,
                value: step / OnboardingScreen.stepCount,
                minHeight: 6,
                backgroundColor: ClosettaBrand.secondarySurface,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(ClosettaBrand.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chipPage(String title, List<String> options, Set<String> selected) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.brand.screenPadding,
        24,
        DesignTokens.brand.screenPadding,
        24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title,
                style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                    color: ClosettaBrand.textPrimary)),
          ),
          const SizedBox(height: 6),
          const Text('複数選べます（あとから変更できます）',
              style:
                  TextStyle(fontSize: 13, color: ClosettaBrand.textSecondary)),
          const SizedBox(height: 24),
          // 複数選択は維持する（選択上限は追加しない・0件でも次へ進める）。
          ClosettaOptionChips(
            options: options,
            isSelected: selected.contains,
            onTap: (o) => setState(() =>
                selected.contains(o) ? selected.remove(o) : selected.add(o)),
          ),
        ],
      ),
    );
  }

  Widget _locationPage() {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        DesignTokens.brand.screenPadding,
        24,
        DesignTokens.brand.screenPadding,
        24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: const Text('お住まいの地域は？',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary)),
          ),
          const SizedBox(height: 12),
          const Text(
            '天気や気温に合わせたコーデ提案に使用します。\n'
            '正確な住所は保存せず、市区町村レベルの情報を使用します。\n'
            '地域はあとから設定で変更できます。',
            style: TextStyle(
                fontSize: 13, height: 1.7, color: ClosettaBrand.textSecondary),
          ),
          const SizedBox(height: 24),
          LocationPicker(
            prefecture: _prefecture,
            city: _city,
            onPrefectureChanged: (p) => setState(() {
              _prefecture = p;
              _city = null; // 都道府県変更で市区町村をリセット
            }),
            onCityChanged: (c) => setState(() => _city = c),
          ),
        ],
      ),
    );
  }
}
